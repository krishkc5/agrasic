// -----------------------------------------------------------------------------
// tb_ext_adc -- external-ADC fallback and E1 driver test features
//
// The chip top on a board where the on-die converter is dead (its comparator is
// tied low), with a TI ADS9327 on the flash pins:
//
//   FLASH_SCK/MOSI -> flash and ADC      BOOT_FAIL -> inverter -> CS + CONVST
//   FLASH_MISO     <- flash or ADC, whichever is selected
//
// The drive is an external signal generator: right frequency, and a phase that
// jumps at every run. Firmware is fw/ built with -DAGRIASIC_FW_EXT_ADC=1, booted
// from the flash that shares the pins.
//
//   A. Flash boot with the ADC attached: no contention, image runs.
//   B. The ADC powers up late; firmware retries until it reads its setting back.
//   C. Full sweep: |Z| and phase per point, against the generator model, with a
//      different generator phase in every run.
//   D. Every code the FSM gets is the sample taken for THAT request, with the
//      selected gain and saturation (checked on all conversions, gains 1..8).
//   E. Host port: registers locked during a run, raw readout, the direct
//      (no inverter) polarity, LINK_ERR set by a broken data line and cleared.
//   F. E1 tests: fixed code, and the sine running with no measurement.
//   G. Re-boot from flash takes the pins back and works.
//
// +sweep runs A-D over the whole sweep; +host runs the rest, cutting its sweeps
// short with a host abort. ext_adc.sh runs both, side by side.
//
// The ADC model checks the datasheet limits it can see at its pins (SBASAX3B
// section 6.8): CONVST high/low, cycle time, SCLK period, SDI setup/hold and
// register frame length.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module tb_ads9327_model #(
  parameter realtime T_POWER_UP = 800us     // 130 ms in the part; here just after the boot
) (
  input  logic               cs_n_i,        // CS and CONVST tied together
  input  logic               sclk_i,
  input  logic               sdi_i,
  output logic               d3_o,
  output logic               d3_oe_o,
  input  logic signed [15:0] ain_a_i,
  input  logic signed [15:0] ain_b_i,
  output logic signed [15:0] out_a_o,       // the sample the current frame carries
  output logic signed [15:0] out_b_o,
  output realtime            out_time_o,
  output int                 violations_o
);
  logic signed [15:0] s_a = 0, s_b = 0;
  realtime     s_time = 0;
  logic        one_lane = 0, reg_read = 0, bank1 = 0;
  logic [1:0]  lock_step = 0;               // 2 = unlocked
  logic [15:0] reg09 = 0;
  logic [7:0]  read_addr = 0;
  logic [47:0] sh_out = 0;
  logic [47:0] sh_in = 0;
  int          nclk = 0;
  realtime     t_fall = -1us, t_rise = -1us, t_sck = -1us, t_sdi = -1us;
  logic        alive = 0;
  initial #(T_POWER_UP) alive = 1;

  initial begin d3_o = 0; d3_oe_o = 0; violations_o = 0; out_a_o = 0; out_b_o = 0; out_time_o = 0; end

  task automatic bad(string what);
    $error("ADC_TIMING: %s at %0t", what, $realtime);
    violations_o++;
  endtask

  always @(negedge cs_n_i) begin
    if (alive) begin
      if ($realtime - t_rise < 10)  bad("CONVST high under 10 ns");
      if ($realtime - t_fall < 200) bad("cycle under 200 ns");
    end
    t_fall = $realtime;
    out_a_o = s_a; out_b_o = s_b; out_time_o = s_time;   // frame carries N-1
    s_a = ain_a_i; s_b = ain_b_i; s_time = $realtime;    // sample N
    nclk = 0; sh_in = 0;
    if (reg_read)      sh_out = {(read_addr == 8'h09) ? reg09 : 16'hDEAD, 32'd0};
    else if (one_lane) sh_out = {out_a_o, 8'h00, out_b_o, 8'h00};
    else               sh_out = {out_a_o[15:8], 40'd0};  // four lanes: D3 has A[15:8]
    d3_oe_o <= #1 alive;
    d3_o    <= #16 sh_out[47];
  end

  always @(posedge sclk_i) if (!cs_n_i) begin
    if (alive) begin
      if ($realtime - t_sck < 12.5) bad("SCLK period under 12.5 ns");
      if ($realtime - t_sdi < 3)    bad("SDI setup under 3 ns");
      if ($realtime - t_fall < 10)  bad("CS to SCLK under 10 ns");
    end
    t_sck = $realtime;
    sh_in = {sh_in[46:0], sdi_i};
    sh_out = sh_out << 1;
    nclk++;
    d3_o <= #17 sh_out[47];
  end
  always @(sdi_i) begin
    if (alive && !cs_n_i && ($realtime - t_sck < 1)) bad("SDI hold under 1 ns");
    t_sdi = $realtime;
  end

  always @(posedge cs_n_i) begin
    if (alive && ($realtime - t_fall < 10)) bad("CONVST low under 10 ns");
    t_rise = $realtime;
    d3_oe_o <= #7.5 1'b0;
    if (alive && (nclk == 24 || nclk == 48)) begin
      logic [7:0]  a; logic [15:0] d;
      a = sh_in[23:16]; d = sh_in[15:0];
      if (a == 8'hFE) begin
        if (d == 16'hB38F)                        lock_step = 1;
        else if (d == 16'hABCD && lock_step == 1) lock_step = 2;
        else                                      lock_step = 0;
      end else if (lock_step == 2) begin
        case (a)
          8'h01: begin reg_read = d[0]; read_addr = d[15:8]; end
          8'h02: bank1 = (d == 16'h0002);
          8'h09: if (bank1) begin reg09 = d; one_lane = (d[6:4] == 3'b110); end
          default: bad("write to an unexpected register");
        endcase
      end
    end else if (alive && nclk != 0 && lock_step == 2) bad("bad frame length while unlocked");
  end
endmodule


module tb_ext_adc;
  localparam real         PI    = 3.14159265358979;
  localparam realtime     T_CLK = 6.25;        // 160 MHz
  localparam int          NPTS  = 8;
  localparam int          EXP_DIV [0:7] = '{1, 10, 32, 100, 316, 1000, 3162, 10000};

  logic clk = 0, rst_n, start_i;
  int   errors = 0;
  always #(T_CLK/2) clk = ~clk;

  logic hsclk = 0, hcs_n = 1, hmosi = 0;
  wire  hmiso;
  logic [7:0] sine_code;
  logic busy, done, sar_sample;
  wire  fsck, fcs_n, fmosi, bfail;
  logic fmiso;

  agriasic_digital_rv32i_top #(
    .BOOT_DELAY_CYCLES (64),
    .IMEM_PRELOADED    (1'b0),
    .IMEM_INIT_FILE    ("")
  ) dut (
    .clk(clk), .rst_n(rst_n), .gpio_start_i(start_i),
    .afe_conv_start_o(), .afe_sine_code_o(sine_code), .afe_mux_sel_o(),
    .afe_adc_enable_o(), .afe_sample_o(sar_sample), .afe_adc_dac_o(),
    .afe_adc_comp_i(1'b0),                     // on-die converter dead
    .dbg_busy_o(busy), .dbg_done_o(done),
    .dbg_result_dv_i_o(), .dbg_result_dv_q_o(), .dbg_result_cur_i_o(), .dbg_result_cur_q_o(),
    .dbg_cfg_pair_log2_o(), .dbg_cfg_settle_cycles_o(), .dbg_cfg_exc_divider_o(),
    .dbg_cfg_conv_cycles_o(), .dbg_cfg_mux_settle_o(), .dbg_cfg_amplitude_o(), .afe_tia_rf_o(),
    .gpio_jtag_tck_i(1'b0), .gpio_jtag_tms_i(1'b1), .gpio_jtag_trst_ni(rst_n),
    .gpio_jtag_tdi_i(1'b0), .gpio_jtag_tdo_o(),
    .gpio_boot_sel_i(1'b1),
    .gpio_flash_sck_o(fsck), .gpio_flash_cs_n_o(fcs_n), .gpio_flash_mosi_o(fmosi),
    .gpio_flash_miso_i(fmiso), .gpio_boot_fail_o(bfail),
    .gpio_spi_sclk_i(hsclk), .gpio_spi_cs_n_i(hcs_n), .gpio_spi_mosi_i(hmosi),
    .gpio_spi_miso_o(hmiso), .gpio_spi_miso_oe_o()
  );

  // --------------------------------------------------------------------------
  // Board: 3 ns out through a pad (plus 2 ns of inverter), 5 ns back in
  // --------------------------------------------------------------------------
  logic board_direct = 0, break_line = 0;
  logic b_sck = 0, b_mosi = 0, b_sel_n = 1;
  always @(fsck)  b_sck  <= #3 fsck;
  always @(fmosi) b_mosi <= #3 fmosi;
  wire sel_n_w = board_direct ? bfail : ~bfail;
  always @(sel_n_w) b_sel_n <= #5 sel_n_w;

  wire flash_miso, adc_d3, adc_oe;
  tb_spi_flash_model #(.IMAGE("agriasic_fw_flash.hex")) flash (
    .sck_i(fsck), .cs_n_i(fcs_n), .mosi_i(fmosi), .miso_o(flash_miso));

  wire line = break_line ? 1'b1 : adc_oe ? adc_d3 : !fcs_n ? flash_miso : 1'b0;
  always @(line) fmiso <= #5 line;
  always @(posedge clk) if (rst_n && adc_oe && !fcs_n) begin
    $error("CONTENTION: flash and ADC both drive MISO"); errors++;
  end

  // --------------------------------------------------------------------------
  // Generator, soil and external amplifiers
  // --------------------------------------------------------------------------
  real gen_phase = 0.3;
  real amp_a = 20000.0, amp_b = 14000.0;
  int  runs = 0;
  always @(posedge busy) begin
    gen_phase = 2.0 * PI * real'($urandom_range(0, 9999)) / 10000.0;
    runs++;
  end
  function automatic real z_phase(int n);      // phase of dV against I
    return 0.2 + 0.08 * $ln(real'(n));
  endfunction
  function automatic logic signed [15:0] sat(real v);
    return (v > 32767.0) ? 16'sd32767 : (v < -32768.0) ? -16'sd32768 : 16'($rtoi(v));
  endfunction
  logic signed [15:0] ain_a, ain_b;
  // Evaluated at the sampling edge only; a continuous cosine would be slow.
  always @(sel_n_w) if (!sel_n_w) begin
    automatic int  n  = int'(dut.dbg_cfg_exc_divider_o);
    automatic real th = 2.0 * PI * $realtime / (16.0 * n * T_CLK) + gen_phase;
    ain_a = sat(amp_a * $cos(th + z_phase(n)));
    ain_b = sat(amp_b * $cos(th));
  end

  wire signed [15:0] out_a, out_b;
  realtime out_time;
  int      adc_viol;
  tb_ads9327_model adc (
    .cs_n_i(b_sel_n), .sclk_i(b_sck), .sdi_i(b_mosi), .d3_o(adc_d3), .d3_oe_o(adc_oe),
    .ain_a_i(ain_a), .ain_b_i(ain_b), .out_a_o(out_a), .out_b_o(out_b),
    .out_time_o(out_time), .violations_o(adc_viol));

  // --------------------------------------------------------------------------
  // D. Every conversion: right sample, right channel, right code
  // --------------------------------------------------------------------------
  function automatic int ref_code(int raw, int g);
    int v = raw * (1 << g);
    if (v > 32767) v = 32767;
    if (v < -32768) v = -32768;
    return (v + 32768) / 256;
  endfunction
  int      conv_checked = 0, conv_sat = 0, code_bad = 0, late_bad = 0, sar_strobes = 0;
  int      gains_seen = 0;
  realtime req_time = 0;
  logic    req_q = 0;
  wire     req_take = dut.ext_req && dut.ext_take;
  always @(posedge clk) begin
    req_q <= req_take;
    if (req_take && !req_q) req_time = $realtime;
    if (sar_sample) sar_strobes++;
    if (dut.ext_done && !break_line) begin
      automatic int g = int'(dut.ext_gain);
      automatic int e = ref_code((dut.ext_channel == 0) ? int'(out_a) : int'(out_b), g);
      conv_checked++;
      gains_seen = gains_seen | (1 << g);
      if (e == 0 || e == 255) conv_sat++;
      if (int'(dut.ext_code) != e || dut.ext_overrange != (e == 0 || e == 255)) begin
        if (code_bad < 5) $error("CODE_FAIL: ch%0d gain %0d raw %0d/%0d code %0d, expected %0d",
                                 dut.ext_channel, 1 << g, out_a, out_b, dut.ext_code, e);
        code_bad++;
      end
      if (out_time < req_time || out_time - req_time > 4 * T_CLK) begin
        if (late_bad < 5) $error("SAMPLE_FAIL: sample at %0t for a request at %0t", out_time, req_time);
        late_bad++;
      end
    end
  end

  // --------------------------------------------------------------------------
  // Host SPI master (as in tb_agriasic_spi_host)
  // --------------------------------------------------------------------------
  // One process serves every access. Verilator inlines a timed task at each
  // call, and this one at every register access made the build take minutes.
  logic        h_req = 0, h_ack = 0;
  logic [71:0] h_tx, h_rx;                     // command, address, four data bytes
  int          h_bytes = 9;
  always @(h_req) begin
    hcs_n = 0; #480;
    for (int k = 0; k < h_bytes; k++) begin
      for (int b = 0; b < 8; b++) begin
        hmosi = h_tx[71]; h_tx = h_tx << 1;
        #80; hsclk = 1; #40; h_rx = {h_rx[70:0], hmiso}; #40; hsclk = 0; #80;
      end
      #480;
    end
    hcs_n = 1; #800;
    h_ack = h_req;
  end
  function automatic logic [31:0] swap(input logic [31:0] w);
    return {w[7:0], w[15:8], w[23:16], w[31:24]};
  endfunction
  task automatic hwrite(input logic [31:0] a, input logic [31:0] d);
    h_tx = {8'h02, a, swap(d)}; h_req = !h_req; wait (h_ack == h_req);
  endtask
  task automatic hread(input logic [31:0] a, output logic [31:0] d);
    h_tx = {8'h03, a, 32'd0}; h_req = !h_req; wait (h_ack == h_req); d = swap(h_rx[31:0]);
  endtask
  task automatic check(string what, logic ok);
    if (ok) $display("[TB]   ok: %s", what);
    else begin $error("CHECK_FAIL: %s", what); errors++; end
  endtask

  localparam logic [31:0] R_CTRL = 32'h8000_0000, R_DIV = 32'h8000_000C, R_BOOT = 32'h8000_0024,
                          R_EXT = 32'h8000_0040, R_FRAME = 32'h8000_0044, R_RAW = 32'h8000_0048,
                          R_EXC = 32'h8000_004C, R_TRIM = 32'h8000_0050;

  function automatic int ram(int off);
    return int'(dut.u_control_shell.u_mmio.u_dmem.ram_array[off / 4]);
  endfunction
  wire fw_done = dut.u_control_shell.done_o;

  task automatic wait_fw(int unsigned max_cycles);
    int unsigned n = 0;
    while (!fw_done && n < max_cycles) begin @(posedge clk); n++; end
    if (!fw_done) begin $error("TIMEOUT: firmware not done after %0d cycles", n); errors++; end
  endtask

  // Z = (dv_i - j dv_q) / (cur_i - j cur_q)
  task automatic check_sweep(int npts);
    check($sformatf("OUT_NUM_POINTS = %0d", ram('h004)), ram('h004) == npts);
    check($sformatf("one run per result (OUT_COUNT = %0d)", ram('h000)), ram('h000) == 1);
    for (int p = 0; p < npts; p++) begin
      real vr, vi, ir, ii, mag, ph, eph;
      vr = ram('h040 + 4*p); vi = -ram('h060 + 4*p);
      ir = ram('h080 + 4*p); ii = -ram('h0A0 + 4*p);
      mag = $sqrt((vr*vr + vi*vi) / (ir*ir + ii*ii + 1e-9));
      ph  = ($atan2(vi, vr) - $atan2(ii, ir)) * 180.0 / PI;
      eph = z_phase(EXP_DIV[p]) * 180.0 / PI;
      while (ph - eph >  180.0) ph -= 360.0;
      while (ph - eph < -180.0) ph += 360.0;
      check($sformatf("N=%0d: |Z| %.4f (expected %.4f), phase %.2f deg (expected %.2f), AFE word %06x",
                      ram('h020 + 4*p), mag, amp_a / amp_b, ph, eph, ram('h0C0 + 4*p)),
            ram('h020 + 4*p) == EXP_DIV[p] &&
            mag / (amp_a / amp_b) > 0.97 && mag / (amp_a / amp_b) < 1.03 &&
            ph - eph < 1.5 && ph - eph > -1.5 &&
            ((ram('h0C0 + 4*p) >> 16) & 'h3F) == 'h04);
    end
  endtask

  // Let the firmware store npts points, then abort it: it parks, as it would
  // after a full sweep.
  task automatic short_sweep(int npts);
    int r0 = runs;
    for (int i = 0; i < 96; i++) dut.u_control_shell.u_mmio.u_dmem.ram_array[i] = 32'd0;
    for (int n = 0; n < 1_000_000 && runs < r0 + npts + 1; n++) @(posedge clk);
    hwrite(R_CTRL, 32'h2);
    wait_fw(10_000);
    check_sweep(npts);
  endtask

  int unsigned adc_frames_before_up = 0;
  always @(negedge b_sel_n) if (rst_n && !adc.alive) adc_frames_before_up++;

  initial begin
    // 1 -> 0 -> 1 reset, see tb_agriasic_rv32i_e2e
    rst_n = 1; start_i = 1; repeat (12) @(posedge clk);
    rst_n = 0; start_i = 0; repeat (10) @(posedge clk);
    rst_n = 1; repeat (5) @(posedge clk);
    start_i = 1;

    if ($test$plusargs("sweep")) run_sweep(); else run_host();
    check($sformatf("%0d conversions checked, %0d on a rail, %0d wrong codes, %0d wrong samples",
                    conv_checked, conv_sat, code_bad, late_bad),
          conv_checked > 200 && code_bad == 0 && late_bad == 0);
    check("on-die SAR never strobed", sar_strobes == 0);
    check("ADC timing limits met", adc_viol == 0);
    if (errors == 0) $display("[TB] EXT_ADC_HALF_PASS -- all checks passed");
    else             $display("[TB] EXT_ADC_FAIL -- %0d error(s)", errors);
    $finish;
  end

  task automatic run_sweep;
    $display("[TB] A/B/C: flash boot, late ADC, sweep with a generator phase per run");
    wait_fw(6_000_000);
    check($sformatf("ADC was still powering up for %0d frames, then answered", adc_frames_before_up),
          adc_frames_before_up > 7);
    check_sweep(NPTS);
    check($sformatf("%0d runs", runs), runs == NPTS);
  endtask

  task automatic run_host;
    logic [31:0] v;
    short_sweep(4);

    $display("[TB] D/E: host-started runs at each gain, both select polarities");
    hwrite(R_DIV, 32'd10);
    for (int g = 0; g < 4; g++) begin
      hwrite(R_EXT, 32'h0028_0401 | (g << 4));
      hwrite(R_CTRL, 32'h1);
      wait (!busy);
    end
    hread(R_RAW, v);
    check($sformatf("raw readout %08x", v), v == {out_b, out_a});

    hread(R_TRIM, v);
    check($sformatf("ADC_TRIM reset value %03x", v), v == 32'h100);
    hwrite(R_TRIM, 32'hFFFF_FFFF);
    hread(R_TRIM, v);
    check($sformatf("ADC_TRIM keeps its own bits only (%08x)", v), v == 32'h3177);
    hwrite(R_TRIM, 32'h100);

    hwrite(R_DIV, 32'd1000);
    hwrite(R_CTRL, 32'h1);
    hwrite(R_EXT, 32'h0);
    hwrite(R_EXC, 32'h1FF);
    hwrite(R_TRIM, 32'h0);
    hread(R_EXT, v);
    check($sformatf("registers locked during a run (EXT_ADC %08x)", v), busy && v == 32'h8028_0431);
    hread(R_EXC, v);
    check("EXC_TEST locked during a run", busy && v == 0);
    hread(R_TRIM, v);
    check("ADC_TRIM locked during a run", busy && v == 32'h100);
    hwrite(R_CTRL, 32'h2);                     // abort
    #2000;
    check("abort leaves the serial pins idle", !busy && !fsck && !bfail && !dut.ext_busy);
    hwrite(R_CTRL, 32'h80);

    hwrite(R_DIV, 32'd10);
    hwrite(R_EXT, 32'h0028_0403);
    board_direct = 1; #1000;
    check("direct mode idles high", bfail);
    begin
      automatic int n0 = conv_checked;
      hwrite(R_CTRL, 32'h1); #1000; wait (!busy);
      check($sformatf("direct mode: %0d conversions", conv_checked - n0), conv_checked - n0 == 32);
    end
    hwrite(R_EXT, 32'h0028_0401);
    board_direct = 0; #1000;

    hread(R_FRAME, v);
    check("no LINK_ERR so far", !v[30]);
    break_line = 1;
    hwrite(R_CTRL, 32'h1); #1000; wait (!busy);
    hread(R_FRAME, v);
    check("LINK_ERR when the data line is stuck high", v[30]);
    break_line = 0;
    hwrite(R_EXT, 32'h0028_0401);
    hread(R_FRAME, v);
    check("LINK_ERR cleared by an EXT_ADC write", !v[30]);

    $display("[TB] F: E1 driver tests");
    check("E1 parked at mid code", sine_code == 8'd128);
    hwrite(R_EXC, 32'h1C3);
    check($sformatf("E1 held at %0d", sine_code), sine_code == 8'hC3);
    #20000 check("still held", sine_code == 8'hC3);
    hwrite(32'h8000_003C, 32'h0000_0200);     // AFE_CTRL full drive: the sweep leaves it at half
    hwrite(R_EXC, 32'h200);
    begin
      automatic int lo = 255, hi = 0, crossings = 0;
      automatic logic [7:0] prev = sine_code;
      repeat (1600) begin                      // ten periods at N = 10
        @(posedge clk);
        if (int'(sine_code) < lo) lo = int'(sine_code);
        if (int'(sine_code) > hi) hi = int'(sine_code);
        if (prev < 128 && sine_code >= 128) crossings++;
        prev = sine_code;
      end
      check($sformatf("free-running sine: %0d..%0d, %0d periods, no measurement", lo, hi, crossings),
            lo <= 2 && hi >= 254 && crossings >= 9 && crossings <= 11 && !busy);
    end
    hwrite(R_EXC, 32'h0);
    check("E1 back at mid code", sine_code == 8'd128);

    $display("[TB] G: re-boot from flash with the pins handed over");
    hwrite(R_BOOT, 32'h2);
    #5000 check("loader took the pins back", !dut.u_control_shell.ext_active);
    short_sweep(4);
    check("boot did not fail", !dut.u_control_shell.boot_fail);
    check("all four gains used, with saturation", gains_seen == 15 && conv_sat > 0);
  endtask

  initial begin
    #200ms $display("[TB] EXT_ADC_FAIL -- global timeout"); $finish;
  end
endmodule
