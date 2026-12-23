`timescale 1ns/1ns

// -----------------------------------------------------------------------------
// Testbench: tb_sar_bit_trial
// Purpose:
//   Unit regression for the Rev 4.3 sar_controller bit-trial rewrite. Exercises
//   the successive-approximation search directly (no excitation_ctrl or
//   measurement_fsm in the loop) against a behavioral comparator model, and
//   checks that the converged code matches the target exactly for a set of
//   edge-case and representative targets on both phases.
//
// Comparator model:
//   adc_comp_i = (target_code >= adc_dac_o), which is exactly the sense
//   documented in sar_controller's header ("1 = input >= current trial code").
//   Binary search with this comparator convention converges to the target
//   exactly for any integer target in range -- this test's real job is
//   confirming the RTL's bit sequencing and regeneration-wait handshake
//   implement that correctly, not the arithmetic itself.
// -----------------------------------------------------------------------------
module tb_sar_bit_trial;
  localparam int unsigned ADC_WIDTH = 8;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic sample_req_i = 1'b0;
  logic take_sample_i = 1'b1;
  logic [1:0] channel_i = 2'd0;
  logic pre_step_i = 1'b0;            // throwaway step before the MSB trial
  logic [7:0] conv_cycles_i = 8'd2;  // regeneration wait per bit trial

  logic conv_start_o, sample_done_o, busy_o;
  logic [ADC_WIDTH-1:0] code_o;
  logic [1:0] mux_sel_o;
  logic adc_enable_o, adc_sample_o;
  logic [ADC_WIDTH-1:0] adc_dac_o;
  logic adc_comp_i;
  logic overrange_o;

  logic [ADC_WIDTH-1:0] target_code;
  int errors = 0;

  always #5 clk = ~clk;

  sar_controller #(
    .ADC_WIDTH(ADC_WIDTH)
  ) dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .sample_req_i   (sample_req_i),
    .take_sample_i  (take_sample_i),
    .abort_i        (1'b0),
    .channel_i      (channel_i),
    .mux_settle_cycles_i (8'd2),
    .pre_step_i     (pre_step_i),
    .conv_cycles_i  (conv_cycles_i),
    .conv_start_o   (conv_start_o),
    .sample_done_o  (sample_done_o),
    .busy_o         (busy_o),
    .code_o         (code_o),
    .overrange_o    (overrange_o),
    .mux_sel_o      (mux_sel_o),
    .adc_enable_o   (adc_enable_o),
    .adc_sample_o   (adc_sample_o),
    .adc_dac_o      (adc_dac_o),
    .adc_comp_i     (adc_comp_i)
  );

  // Behavioral comparator: see header note on the convergence argument.
  // Second comparator model, for the AFE as extracted: it decides two clocks
  // after conv_start and after each code CHANGE, holds that decision in between,
  // and its first decision of a conversion reads 2 LSB high (input unsettled).
  logic afe_model = 1'b0, comp_q = 1'b0, conv_on = 1'b0, first_q = 1'b0;
  logic [1:0] fire_q = '0;
  logic [ADC_WIDTH-1:0] dac_q = '0;
  always_ff @(posedge clk) begin
    dac_q  <= adc_dac_o;
    fire_q <= {fire_q[0], conv_start_o || (conv_on && adc_dac_o != dac_q)};
    if (conv_start_o) begin conv_on <= 1'b1; first_q <= 1'b1; end
    else if (!adc_enable_o) conv_on <= 1'b0;
    if (fire_q[1]) begin
      comp_q  <= int'(target_code) + (first_q ? 2 : 0) >= int'(adc_dac_o);
      first_q <= 1'b0;
    end
  end
  assign adc_comp_i = afe_model ? comp_q : (target_code >= adc_dac_o);

  task automatic convert(input logic [ADC_WIDTH-1:0] target, output logic [ADC_WIDTH-1:0] got);
    target_code = target;
    @(negedge clk) sample_req_i = 1'b1;
    do @(negedge clk); while (!sample_done_o);
    got = code_o;
    sample_req_i = 1'b0;
    repeat (2) @(negedge clk);
  endtask

  // adc_sample_o (the track-and-hold strobe) must be a single-cycle pulse.
  property p_sample_single_cycle;
    @(posedge clk) disable iff (!rst_n)
      adc_sample_o |=> !adc_sample_o;
  endproperty
  assert property (p_sample_single_cycle)
    else $error("ASSERT_FAIL: adc_sample_o must be single-cycle");

  task automatic run_one(input logic [ADC_WIDTH-1:0] target, input logic phase, input int unsigned budget);
    int unsigned n;
    logic [ADC_WIDTH-1:0] got;
    begin
      target_code    = target;
      channel_i = {1'b0, phase};   // reuse the sweep's phase bit as the mux channel
      @(negedge clk);
      sample_req_i = 1'b1;
      @(negedge clk);
      // Hold the request the way measurement_fsm does: until done is observed.
      n = 0;
      while (!sample_done_o && n < budget) begin
        @(negedge clk);
        n++;
      end
      if (!sample_done_o) begin
        $error("SAR_TIMEOUT: target=%0d phase=%0d did not complete in %0d cycles", target, phase, budget);
        errors++;
      end else if (mux_sel_o !== {1'b0, phase}) begin
        $error("MUX_FAIL: requested channel %0d but mux_sel_o = %0d", phase, mux_sel_o);
        errors++;
      end else begin
        got = code_o;
        if (got !== target) begin
          $error("SAR_MISMATCH: target=%0d phase=%0d got=%0d", target, phase, got);
          errors++;
        end else begin
          $display("[TB]   target=%0d channel=%0d -> converged=%0d OK (%0d cycles)%s",
                   target, phase, got, n, overrange_o ? "  [OVERRANGE]" : "");
        end
        // Overrange must be set for, and only for, a converged code sitting on
        // a rail. The gain controls exist to fix that, so firmware has to be
        // able to see it happen.
        if (overrange_o !== ((got == '0) || (&got))) begin
          $error("OVERRANGE_FAIL: code=%0d but overrange_o=%0b", got, overrange_o);
          errors++;
        end
      end
      sample_req_i = 1'b0;
      @(negedge clk);
    end
  endtask

  initial begin
    rst_n = 1'b0;
    repeat (4) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);

    $display("[TB] SAR bit-trial convergence sweep (conv_cycles=%0d)", conv_cycles_i);
    run_one(8'd0,   1'b1, 200);
    run_one(8'd255, 1'b0, 200);
    run_one(8'd1,   1'b1, 200);
    run_one(8'd254, 1'b0, 200);
    run_one(8'd128, 1'b1, 200);
    run_one(8'd127, 1'b0, 200);
    run_one(8'd180, 1'b1, 200);
    run_one(8'd60,  1'b0, 200);
    run_one(8'd200, 1'b1, 200);
    run_one(8'd100, 1'b0, 200);

    // Also confirm the regeneration wait is actually honored: with
    // conv_cycles_i=0 each trial should still converge (zero-wait is legal),
    // just faster.
    conv_cycles_i = 8'd0;
    run_one(8'd180, 1'b1, 200);

    begin
      logic [ADC_WIDTH-1:0] got;
      int bad;
      conv_cycles_i = 8'd2;
      afe_model = 1'b1;
      convert(8'd126, got);
      if (got !== 8'd128) begin
        $error("SAR_PRE_FAIL: the AFE model should turn 126 into 128 without the throwaway step, got %0d", got);
        errors++;
      end
      pre_step_i = 1'b1;
      for (int m = 0; m < 2; m++) begin
        afe_model = (m == 0);
        bad = 0;
        for (int v = 0; v < 256; v++) begin
          convert(8'(v), got);
          if (got !== 8'(v)) bad++;
        end
        errors += bad;
        $display("[TB]   throwaway step, %s comparator: %0d of 256 codes wrong", afe_model ? "AFE-like" : "ideal", bad);
      end
    end

    if (errors == 0) begin
      $display("SAR_BIT_TRIAL_PASS");
    end else begin
      $display("SAR_BIT_TRIAL_FAIL: %0d error(s)", errors);
    end
    $finish;
  end
endmodule
