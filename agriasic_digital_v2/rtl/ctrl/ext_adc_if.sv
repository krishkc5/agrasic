// -----------------------------------------------------------------------------
// Module: ext_adc_if
// Purpose:
//   Fallback converter path. Stands in for sar_controller when the on-die ADC
//   or sense amplifiers do not work: it answers the measurement FSM's sample
//   requests from an external two-channel simultaneous-sampling SAR ADC, over
//   four pins the chip already has (see agriasic_digital_rv32i_top).
//
//   Written to the TI ADS9327 / ADS9326 datasheet (SBASAX3B): CS and CONVST
//   tied together, one data lane, SPI mode 0. Channel A carries dV, channel B
//   the return current.
//
// One phase point:
//   The falling edge of the shared select/convert pin samples BOTH channels
//   (sample N), but the frame that edge opens carries sample N-1. So a point
//   takes two falling edges:
//
//     sel  _/~~\____/~~~~~~~~~\_____________________________/~~
//               ^sample        ^frame: 48 clocks read the sample above
//               |<-- SAMPLE -->|<- wait ->|
//
//   The second edge also starts a conversion nobody reads. Data on the single
//   lane is A[15:0], 0x00, B[15:0], 0x00. The two pad bytes are checked: a
//   non-zero pad means the ADC is not configured for one lane, or is absent
//   with the line pulled high (link_err_o, sticky).
//
//   A request with take_sample_i = 0 starts nothing: it returns the channel
//   already read. That keeps measurement_fsm's one-strobe / two-conversion
//   contract, and both channels really are from the same instant.
//
// Serial timing (mode 0): MOSI changes on the SCK fall and the ADC latches it
//   on the rise. The ADC launches each bit on the SCK RISE (the first on select
//   falling), so MISO is captured on the same clk edge that raises SCK, a full
//   SCK period after launch. That period, 2 * half_i clk, has to cover pad out
//   + 17 ns + pad in + board.
//
// Register frames: frame_start_i sends 24 bits, address then data, with the
//   received bits in frame_rx_o. The ADC powers up in four-lane mode, so it
//   must be configured this way before the first measurement.
//
// Code mapping: two's complement, shifted left by gain_i with saturation, top
//   8 bits, MSB inverted. Zero input is code 128, as on the on-die converter.
//   overrange_o means what it means there: the code sits on a rail.
// -----------------------------------------------------------------------------
module ext_adc_if #(
  parameter int unsigned ADC_WIDTH = 8
) (
  input  logic                 clk,
  input  logic                 rst_n,
  input  logic                 enable_i,       // static while a run is in flight

  // Measurement FSM side, same contract as sar_controller.
  input  logic                 sample_req_i,
  input  logic                 take_sample_i,
  input  logic [1:0]           channel_i,      // 0 = dV (ADC A), else current (ADC B)
  input  logic                 abort_i,
  output logic                 sample_done_o,
  output logic [ADC_WIDTH-1:0] code_o,
  output logic                 overrange_o,

  // Configuration
  input  logic [7:0]           half_i,         // SCK half period, clk (0 acts as 1)
  input  logic [7:0]           wait_i,         // select high between sample and read, clk
  input  logic [1:0]           gain_i,         // digital gain 1, 2, 4, 8
  input  logic                 clear_err_i,

  // 24-bit register frame
  input  logic                 frame_start_i,  // ignored while busy_o
  input  logic [23:0]          frame_tx_i,
  output logic [23:0]          frame_rx_o,

  output logic                 busy_o,
  output logic                 link_err_o,
  output logic [31:0]          raw_o,          // last point: {B, A}

  // Pins, all straight from flops
  output logic                 sel_o,          // active high: selected / sampling
  output logic                 sck_o,
  output logic                 mosi_o,
  input  logic                 miso_i
);

  // Select low time of the sampling pulse. 10 ns minimum at the ADC; 4 clk is
  // 25 ns, leaving room for unequal pad and inverter edges.
  localparam logic [8:0] SAMPLE_CYCLES = 9'd4;
  localparam logic [5:0] POINT_BITS    = 6'd48;
  localparam logic [5:0] FRAME_BITS    = 6'd24;

  typedef enum logic [2:0] {
    S_IDLE,
    S_SAMPLE,   // select asserted: both channels sampled on its edge
    S_CONVERT,  // select released while the ADC converts
    S_LEAD,     // select asserted, first bit settling
    S_HIGH,     // SCK high
    S_LOW,      // SCK low
    S_FINISH    // select released, result handed over
  } state_t;

  state_t      state_q;
  logic [8:0]  cnt_q;
  logic [5:0]  bits_q;
  logic [47:0] sh_q;
  logic        miso_q;
  logic        is_frame_q;

  wire [8:0] half_m1 = (half_i == 8'd0) ? 9'd0 : {1'b0, half_i} - 9'd1;
  // Twice the half period from select to the first rise: the first bit is
  // launched by select, and it gets the same full period as every other bit.
  wire [8:0] lead_m1 = (half_i == 8'd0) ? 9'd1 : {half_i, 1'b0} - 9'd1;
  wire       cnt_done = (cnt_q == 9'd0);

  assign mosi_o = sh_q[47];
  assign busy_o = (state_q != S_IDLE);

  // --------------------------------------------------------------------------
  // Code mapping
  // --------------------------------------------------------------------------
  function automatic logic [ADC_WIDTH-1:0] to_code(input logic [15:0] raw,
                                                   input logic [1:0]  gain);
    logic signed [18:0] scaled;
    scaled = $signed({{3{raw[15]}}, raw}) <<< gain;
    if (scaled > 19'sd32767)       scaled = 19'sd32767;
    else if (scaled < -19'sd32768) scaled = -19'sd32768;
    return {~scaled[15], scaled[14 -: ADC_WIDTH-1]};
  endfunction

  wire [ADC_WIDTH-1:0] code_a = to_code(raw_o[15:0],  gain_i);
  wire [ADC_WIDTH-1:0] code_b = to_code(raw_o[31:16], gain_i);
  wire [ADC_WIDTH-1:0] code_w = (channel_i == 2'd0) ? code_a : code_b;

  // --------------------------------------------------------------------------
  // Sequencer
  // --------------------------------------------------------------------------
  // As in sar_controller: the FSM holds its request until it sees done, so a
  // request in the cycle done is reported is the old one.
  wire accept = enable_i && sample_req_i && !sample_done_o && !abort_i;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q       <= S_IDLE;
      cnt_q         <= 9'd0;
      bits_q        <= 6'd0;
      sh_q          <= 48'd0;
      miso_q        <= 1'b0;
      is_frame_q    <= 1'b0;
      sel_o         <= 1'b0;
      sck_o         <= 1'b0;
      sample_done_o <= 1'b0;
      code_o        <= '0;
      overrange_o   <= 1'b0;
      raw_o         <= 32'd0;
      frame_rx_o    <= 24'd0;
      link_err_o    <= 1'b0;
    end else begin
      sample_done_o <= 1'b0;
      if (clear_err_i) link_err_o <= 1'b0;
      if (!cnt_done)   cnt_q <= cnt_q - 9'd1;

      if ((abort_i && !is_frame_q) || !enable_i) begin
        // The ADC's register map is locked during measurements, so a short
        // frame cannot write anything.
        state_q    <= S_IDLE;
        sel_o      <= 1'b0;
        sck_o      <= 1'b0;
        sh_q       <= 48'd0;
        is_frame_q <= 1'b0;
      end else begin
        unique case (state_q)
          S_IDLE: begin
            if (accept) begin
              if (take_sample_i) begin
                sel_o   <= 1'b1;
                cnt_q   <= SAMPLE_CYCLES - 9'd1;
                state_q <= S_SAMPLE;
              end else begin
                state_q <= S_FINISH;
              end
            end else if (frame_start_i) begin
              is_frame_q <= 1'b1;
              sel_o      <= 1'b1;
              sh_q       <= {frame_tx_i, 24'd0};
              bits_q     <= FRAME_BITS;
              cnt_q      <= lead_m1;
              state_q    <= S_LEAD;
            end
          end

          S_SAMPLE: if (cnt_done) begin
            sel_o   <= 1'b0;
            cnt_q   <= {1'b0, wait_i};
            state_q <= S_CONVERT;
          end

          S_CONVERT: if (cnt_done) begin
            sel_o   <= 1'b1;
            bits_q  <= POINT_BITS;
            cnt_q   <= lead_m1;
            state_q <= S_LEAD;
          end

          S_LEAD, S_LOW: if (cnt_done) begin
            if (bits_q == 6'd0) begin
              sel_o   <= 1'b0;
              sh_q    <= 48'd0;
              state_q <= S_FINISH;
              if (is_frame_q) begin
                frame_rx_o <= sh_q[23:0];
              end else begin
                raw_o <= {sh_q[23:8], sh_q[47:32]};
                if ((sh_q[31:24] != 8'd0) || (sh_q[7:0] != 8'd0)) link_err_o <= 1'b1;
              end
            end else begin
              sck_o   <= 1'b1;
              miso_q  <= miso_i;
              cnt_q   <= half_m1;
              state_q <= S_HIGH;
            end
          end

          S_HIGH: if (cnt_done) begin
            sck_o   <= 1'b0;
            sh_q    <= {sh_q[46:0], miso_q};
            bits_q  <= bits_q - 6'd1;
            cnt_q   <= half_m1;
            state_q <= S_LOW;
          end

          S_FINISH: begin
            state_q    <= S_IDLE;
            is_frame_q <= 1'b0;
            if (!is_frame_q) begin
              sample_done_o <= 1'b1;
              code_o        <= code_w;
              overrange_o   <= (code_w == '0) || (&code_w);
            end
          end

          default: state_q <= S_IDLE;
        endcase
      end
    end
  end

endmodule
