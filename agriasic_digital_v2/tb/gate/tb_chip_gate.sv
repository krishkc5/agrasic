// -----------------------------------------------------------------------------
// tb_chip_gate -- post-route netlist of agriasic_chip_top (pads included) with
// SDF delays, everything checked at the bond pads.
//
//   +ext      firmware built with -DAGRIASIC_FW_EXT_ADC=1: an ADS9327 on the
//             flash pins, a signal generator as the drive. Then the host
//             switches to the on-die converter and back, and tests E1.
//   +exttia   shipped firmware, on-die converter, current from an external TIA
//             on VIN_T: the host sets EXT_ADC[2] during the boot delay and the
//             on-die current channel is dead. Routing only; the analog delay of
//             that path is in tb_agriasic_asic_top (+ext_tia).
//   +rom      BOOT_SEL low: the firmware in the on-die boot ROM, on-die converter.
//   (none)    shipped firmware, on-die converter (agriasic_afe_top stub below).
//
// The flash boot delay is the real 5 ms. Pad inputs change 2 ns after a clock edge,
// as the SDC assumes, so a timing violation is a real one, not a synchroniser.
// Host results come over the host SPI pins; the hierarchy is only used for
// dbg_busy (not bonded out) and the AFE pins.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

// Digital face of the AFE: samples both channels on afe_sample, captures the
// selected one at conv_start, compares COMP_NS after a DAC change. The default is
// the slow-corner delay of the extracted AFE, code edge to comparator edge.
`ifndef COMP_NS
`define COMP_NS 23.5
`endif
module agriasic_afe_top (
  input  [7:0] afe_sine_code_i, input [1:0] afe_mux_sel_i, input afe_sample_i, afe_adc_enable_i,
  input  [7:0] afe_adc_dac_i, output reg afe_adc_comp_o, input afe_conv_start_i,
  input  [2:0] afe_tia_rf_i, output e1_drive_o,
  input  e2_sense_i, e3_sense_i, e4_iin_i, vin_t_i, vdda_i, vssa_i, vrefh_i, vrefl_i, vcm_i, ibias_i
);
  real held_v = 128, held_i = 128, held_t = 128, conv = 128;
  int  strobes = 0, conv_i = 0, conv_t = 0;
  bit  tia_dead = 0;
  assign e1_drive_o = 1'bz;
  initial afe_adc_comp_o = 0;
  always @(posedge afe_sample_i) begin
    held_v = 128.0 + 0.70 * (real'(afe_sine_code_i) - 127.5);
    held_i = tia_dead ? 128.0 : 128.0 + 0.49 * (real'(afe_sine_code_i) - 127.5);
    held_t = 128.0 + 0.35 * (real'(afe_sine_code_i) - 127.5);
    strobes++;
  end
  always @(posedge afe_conv_start_i) begin
    if (afe_mux_sel_i == 2'd1) conv_i++;
    if (afe_mux_sel_i == 2'd2) conv_t++;
    #3 conv = (afe_mux_sel_i == 2'd1) ? held_i : (afe_mux_sel_i == 2'd2) ? held_t : held_v;
  end
  always @(afe_adc_dac_i, conv, afe_adc_enable_i)
    afe_adc_comp_o <= #(`COMP_NS) (afe_adc_enable_i === 1'b1) && (conv >= real'(afe_adc_dac_i));
endmodule


module tb_chip_gate;
  localparam real     PI    = 3.14159265358979;
  localparam realtime T_CLK = 6.25;
  localparam int      NPTS  = 4;
  localparam int      EXP_DIV [0:7] = '{1, 10, 32, 100, 316, 1000, 3162, 10000};

  logic clk = 0, rst_n = 1, start_i = 1;
  int   errors = 0;
  bit   ext, exttia, rom;
  always #(T_CLK/2) clk = ~clk;

  logic hsclk = 0, hcs_n = 1, hmosi = 0, fmiso = 0;
  wire  pad_clk = clk, pad_rst_n = rst_n, pad_start = start_i;
  wire  pad_spi_sclk = hsclk, pad_spi_cs_n = hcs_n, pad_spi_mosi = hmosi, pad_spi_miso;
  wire  pad_flash_miso = fmiso, pad_flash_sck, pad_flash_cs_n, pad_flash_mosi, pad_boot_fail;
  wire  pad_boot_sel = !rom, pad_jtag_tck = 1'b0, pad_jtag_tms = 1'b1, pad_jtag_tdi = 1'b0;
  wire  pad_jtag_trst_n = rst_n, pad_jtag_tdo;
  wire  pad_vin_t, pad_vrefh, pad_vrefl, pad_e1, pad_e2, pad_e3, pad_e4, pad_vcm, pad_ibias;

  agriasic_chip_top dut (.*);

  wire       busy      = dut.u_core.dbg_busy_o;
  wire [7:0] sine_code = dut.u_core.u_afe.afe_sine_code_i;

  // Board: 3 ns out, 5 ns more through the inverter, 5 ns back
  logic b_sck = 0, b_mosi = 0, b_sel_n = 1;
  always @(pad_flash_sck)  b_sck   <= #3 pad_flash_sck;
  always @(pad_flash_mosi) b_mosi  <= #3 pad_flash_mosi;
  wire sel_n_w = ext ? ~pad_boot_fail : 1'b1;
  always @(sel_n_w)        b_sel_n <= #5 sel_n_w;

  wire flash_miso, adc_d3, adc_oe;
  tb_spi_flash_model #(.IMAGE("flash.hex")) flash (
    .sck_i(pad_flash_sck), .cs_n_i(pad_flash_cs_n), .mosi_i(pad_flash_mosi), .miso_o(flash_miso));
  wire line = adc_oe ? adc_d3 : (pad_flash_cs_n === 1'b0) ? flash_miso : 1'b0;
  always @(line) fmiso <= #5 line;
  always @(posedge clk) if (rst_n && adc_oe && pad_flash_cs_n !== 1'b1) begin
    $error("CONTENTION: flash and ADC both drive MISO"); errors++;
  end

  // Generator and external amplifiers, as tb_ext_adc
  real gen_phase = 0.3, amp_a = 20000.0, amp_b = 14000.0;
  int  runs = 0, div_now = 1;
  always @(posedge busy) if (rst_n) begin
    gen_phase = 2.0 * PI * real'($urandom_range(0, 9999)) / 10000.0;
    runs++;
  end
  function automatic real z_phase(int n);
    return 0.2 + 0.08 * $ln(real'(n));
  endfunction
  function automatic logic signed [15:0] sat(real v);
    return (v > 32767.0) ? 16'sd32767 : (v < -32768.0) ? -16'sd32768 : 16'($rtoi(v));
  endfunction
  logic signed [15:0] ain_a = 0, ain_b = 0;
  always @(negedge sel_n_w) begin
    automatic int  n  = int'(dut.u_core.dbg_cfg_exc_divider_o);
    automatic real th = 2.0 * PI * $realtime / (16.0 * n * T_CLK) + gen_phase;
    if (n > 0) begin
      ain_a = sat(amp_a * $cos(th + z_phase(n)));
      ain_b = sat(amp_b * $cos(th));
    end
  end
  wire signed [15:0] out_a, out_b;
  realtime out_time;
  int      adc_viol;
  tb_ads9327_model #(.T_POWER_UP(5.8ms)) adc (
    .cs_n_i(b_sel_n), .sclk_i(b_sck), .sdi_i(b_mosi), .d3_o(adc_d3), .d3_oe_o(adc_oe),
    .ain_a_i(ain_a), .ain_b_i(ain_b), .out_a_o(out_a), .out_b_o(out_b),
    .out_time_o(out_time), .violations_o(adc_viol));

  // Host SPI, on the clock grid
  task automatic d(int n);
    repeat (n) @(posedge clk);
    #2;
  endtask
  task automatic hxfer(input logic [71:0] tx, output logic [71:0] rx);
    d(1); hcs_n = 0; d(77);
    for (int k = 0; k < 9; k++) begin
      for (int b = 0; b < 8; b++) begin
        hmosi = tx[71]; tx = tx << 1;
        d(13); hsclk = 1; d(7); rx = {rx[70:0], pad_spi_miso}; d(6); hsclk = 0; d(13);
      end
      d(77);
    end
    hcs_n = 1; d(128);
  endtask
  function automatic logic [31:0] swap(input logic [31:0] w);
    return {w[7:0], w[15:8], w[23:16], w[31:24]};
  endfunction
  task automatic hwrite(input logic [31:0] a, input logic [31:0] v);
    logic [71:0] rx;
    hxfer({8'h02, a, swap(v)}, rx);
  endtask
  task automatic hread(input logic [31:0] a, output logic [31:0] v);
    logic [71:0] rx;
    hxfer({8'h03, a, 32'd0}, rx); v = swap(rx[31:0]);
  endtask
  task automatic check(string what, logic ok);
    if (ok === 1'b1) $display("[TB]   ok: %s", what);
    else begin $display("[TB] FAIL: %s", what); errors++; end
  endtask

  localparam logic [31:0] RAM = 32'h0001_0000, R_CTRL = 32'h8000_0000, R_DIV = 32'h8000_000C,
      R_CONV = 32'h8000_0010,
      R_BSTAT = 32'h8000_0020, R_BOOT = 32'h8000_0024, R_EXT = 32'h8000_0040,
      R_FRAME = 32'h8000_0044, R_RAW = 32'h8000_0048, R_EXC = 32'h8000_004C;

  task automatic check_z(string what, int dvi, int dvq, int ci, int cq, real emag, real eph);
    real vr, vi, ir, ii, mag, ph;
    vr = dvi; vi = -dvq; ir = ci; ii = -cq;
    mag = $sqrt((vr*vr + vi*vi) / (ir*ir + ii*ii + 1e-9));
    ph  = ($atan2(vi, vr) - $atan2(ii, ir)) * 180.0 / PI;
    while (ph - eph >  180.0) ph -= 360.0;
    while (ph - eph < -180.0) ph += 360.0;
    check($sformatf("%s: |Z| %.4f (expected %.4f), phase %.2f deg (expected %.2f)", what, mag, emag, ph, eph),
          mag / emag > 0.97 && mag / emag < 1.03 && ph - eph < 1.5 && ph - eph > -1.5);
  endtask

  // Let the firmware store NPTS points, abort it over SPI, read the results.
  task automatic short_sweep(int meas);
    logic [31:0] v, n, a, r [0:3];
    int r0 = runs;
    fork : wait_runs
      wait (runs >= r0 + NPTS * meas + 1);
      begin #9ms; check("sweep finished in time", 1'b0); end
    join_any
    disable wait_runs;
    $display("[TB]   %0d runs by %0t", runs - r0, $realtime);
    hwrite(R_CTRL, 32'h2);
    d(4000);
    hread(RAM + 32'h4, v); check($sformatf("points stored %0d", v), v == NPTS);
    hread(RAM + 32'h0, v); check($sformatf("runs per result %0d", v), v == meas);
    for (int p = 0; p < NPTS; p++) begin
      hread(RAM + 32'h20 + 4*p, n);
      for (int k = 0; k < 4; k++) hread(RAM + 32'h40 + 32*k + 4*p, r[k]);
      hread(RAM + 32'hC0 + 4*p, a);
      check($sformatf("point %0d is N=%0d, AFE word %06x", p, n, a),
            n == EXP_DIV[p] && a[17:16] == 0 && a[18] == ext);
      if (ext) check_z($sformatf("N=%0d external ADC", n), r[0], r[1], r[2], r[3],
                       amp_a / amp_b, z_phase(EXP_DIV[p]) * 180.0 / PI);
      else     check_z($sformatf("N=%0d on-die ADC", n), r[0], r[1], r[2], r[3],
                       exttia ? 0.70 / 0.35 : 0.70 / 0.49, 0.0);
    end
  endtask

  task automatic host_run(string what, real emag, real eph);
    logic [31:0] a, b, c, e;
    hwrite(R_CTRL, 32'h1); wait (busy === 1'b0); d(20);
    hread(32'h8000_0018, a); hread(32'h8000_001C, b); hread(32'h8000_0034, c); hread(32'h8000_0038, e);
    check_z(what, a, b, c, e, emag, eph);
  endtask

  initial begin
    logic [31:0] v;
    int s0;
    exttia = $test$plusargs("exttia");
    rom    = $test$plusargs("rom");
    ext    = $test$plusargs("ext") && !exttia;   // plusargs match by prefix
    dut.u_core.u_afe.tia_dead = exttia;
    d(12); rst_n = 0; start_i = 0; d(10); rst_n = 1; d(5); start_i = 1;
    if (exttia) begin
      #100us;
      hwrite(R_EXT, 32'h0028_0404);
      hread(R_EXT, v); check($sformatf("EXT_ADC reads %08x", v), v == 32'h0028_0404);
      #5.1ms;
    end else if (rom) #1us;
    else #5.2ms;
    short_sweep(ext ? 1 : 2);
    hread(R_BSTAT, v);
    if (rom) check($sformatf("boot status %08x: done, from ROM, no fail", v), v[3:0] == 7 && v[13:12] == 1 && !v[10]);
    else     check($sformatf("boot status %08x: done, from flash, no fail", v), v[3:0] == 7 && !v[10]);
    hread(R_CONV, v); check($sformatf("firmware set REG_CONV to %0d", v), v == 2);

    if (exttia) begin
      check($sformatf("current only from VIN_T: %0d conversions there, %0d on the on-die TIA",
                      dut.u_core.u_afe.conv_t, dut.u_core.u_afe.conv_i),
            dut.u_core.u_afe.conv_t > 0 && dut.u_core.u_afe.conv_i == 0);
    end

    if (ext) begin
      check("on-die converter idle so far", dut.u_core.u_afe.strobes == 0);
      check("ADC timing limits met", adc_viol == 0);
      hread(R_FRAME, v); check("no LINK_ERR", !v[30]);

      $display("[TB] select the on-die converter, then the external one again");
      hwrite(R_CTRL, 32'h80);
      hwrite(R_DIV, 32'd10);
      hwrite(R_EXT, 32'h0);
      hread(R_EXT, v); check($sformatf("pins released (EXT_ADC %08x)", v), !v[31]);
      host_run("N=10 on-die ADC selected", 0.70 / 0.49, 0.0);
      s0 = dut.u_core.u_afe.strobes;
      check($sformatf("on-die strobes %0d", s0), s0 > 0);
      hwrite(R_EXT, 32'h0028_0401);
      host_run("N=10 external ADC selected", amp_a / amp_b, z_phase(10) * 180.0 / PI);
      check("no on-die strobe in that run", dut.u_core.u_afe.strobes == s0);
      hread(R_RAW, v); check($sformatf("raw readout %08x", v), v == {out_b, out_a});

      $display("[TB] E1 test registers");
      hwrite(R_EXC, 32'h1C3); d(200);
      check($sformatf("E1 held at %0d", sine_code), sine_code == 8'hC3);
      hwrite(32'h8000_003C, 32'h0000_0200);  // AFE_CTRL full drive: the sweep leaves it at half
      hwrite(R_EXC, 32'h200);
      begin
        automatic int lo = 255, hi = 0;
        repeat (1600) begin
          @(negedge clk);
          if (int'(sine_code) < lo) lo = int'(sine_code);
          if (int'(sine_code) > hi) hi = int'(sine_code);
        end
        check($sformatf("free-running sine %0d..%0d", lo, hi), lo <= 2 && hi >= 254 && busy === 1'b0);
      end
      hwrite(R_EXC, 32'h0); d(200);
      check("E1 back at mid code", sine_code == 8'd128);
    end
    if (errors == 0) $display("[TB] CHIP_GATE_PASS");
    else             $display("[TB] CHIP_GATE_FAIL -- %0d error(s)", errors);
    $finish;
  end
  initial begin #30ms; $display("[TB] CHIP_GATE_FAIL -- global timeout"); $finish; end
endmodule
