`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// Testbench: tb_adc_trim
// Purpose:
//   On-die ADC corrections in agriasic_digital_top (MMIO ADC_TRIM): the half
//   step added when code bit 3 or bit 4 is set, the doubled accumulation behind
//   it, and the rounded halving at the results. The comparator is ideal and
//   answers one chosen code per phase point and channel, so every result has an
//   exact expected value. A second part lets the held inputs follow the drive
//   sine and checks the sampling shift: right phase states, raw sums turned by
//   22.5 deg per step, Z unchanged and closer to the truth when averaged.
// -----------------------------------------------------------------------------
module tb_adc_trim;
  logic clk = 0, rst_n = 0, start = 0;
  logic [3:0] pair_log2 = 0;
  logic pre = 1;
  logic [1:0] shift = 0;
  logic wave = 0;                      // 0: tgt[][] codes, 1: sampled sine
  real held [2], ampl [2], ang [2], ofs [2];
  int strobes = 0;
  localparam real PI = 3.14159265358979;
  logic signed [2:0] t3 = 0, t4 = 0;
  logic [7:0] dac;
  logic [1:0] mux;
  logic sample, busy, done, ov_dv, ov_cur;
  logic signed [15:0] dv_i, dv_q, cur_i, cur_q;
  logic [7:0] tgt [4][2];
  int pt = 3, errors = 0;

  always #3.125 clk = ~clk;
  always @(posedge clk) if (start) pt <= 3; else if (sample) pt <= (pt + 1) % 4;

  agriasic_digital_top dut (
    .clk(clk), .rst_n(rst_n), .start(start), .abort_i(1'b0),
    .cfg_pair_log2_i(pair_log2), .cfg_settle_cycles_i(8'd1), .cfg_exc_divider_i(14'd1),
    .cfg_conv_cycles_i(8'd2), .cfg_mux_settle_i(8'd4), .cfg_amplitude_i(2'd1),
    .exc_hold_i(1'b0), .exc_hold_code_i(8'd0), .exc_free_run_i(1'b0),
    .ext_en_i(1'b0), .cur_vin_t_i(1'b0),
    .adc_pre_step_i(pre), .phase_shift_i(shift), .adc_trim_b3_i(t3), .adc_trim_b4_i(t4),
    .ext_req_o(), .ext_take_o(), .ext_channel_o(), .ext_done_i(1'b0), .ext_code_i(8'd0), .ext_overrange_i(1'b0),
    .afe_conv_start_o(), .afe_sine_code_o(), .afe_adc_enable_o(), .afe_sample_o(sample),
    .afe_mux_sel_o(mux), .afe_adc_dac_o(dac), .afe_adc_comp_i(wave ? held[mux[0]] >= real'(dac) : tgt[pt][mux[0]] >= dac),
    .busy_o(busy), .done_o(done),
    .result_dv_i_o(dv_i), .result_dv_q_o(dv_q), .result_cur_i_o(cur_i), .result_cur_q_o(cur_q),
    .overrange_dv_o(ov_dv), .overrange_cur_o(ov_cur));

  // The FSM's strobe request: the phase state it saw must be 0/8/4/12 + shift.
  localparam logic [3:0] WANT [4] = '{4'd0, 4'd8, 4'd4, 4'd12};
  int fsm_pt = 0;
  always @(negedge clk)
    if (start) fsm_pt = 0;
    else if (3'(dut.u_measurement_fsm.state_q) == 3'd2 && dut.sample_req) begin
      strobes++;
      if (dut.exc_phase_index != (WANT[fsm_pt] | 4'(shift))) begin
        errors++;
        $error("PHASE_SHIFT_MISMATCH point %0d shift %0d: sampled at state %0d", fsm_pt, shift, dut.exc_phase_index);
      end
      for (int c = 0; c < 2; c++)
        held[c] = ofs[c] + ampl[c] * $cos(2.0 * PI * dut.exc_phase_index / 16.0 + ang[c]);
      fsm_pt = (fsm_pt + 1) % 4;
    end

  function automatic real wrap(real a);
    while (a > 180.0) a -= 360.0;
    while (a < -180.0) a += 360.0;
    return a;
  endfunction

  // One impedance at all four shifts. Results are I - jQ, as the host uses them.
  // Adds the squared size (%) and phase (deg) errors of one shift and of the mean.
  task automatic wave_case(int k, ref real e1, ref real e4);
    real vr, vi, ir, ii, d, zr, zi, sr, si, a0, m, p;
    sr = 0; si = 0;
    for (int s = 0; s < 4; s++) begin
      shift = 2'(s);
      @(negedge clk) start = 1;
      @(negedge clk) start = 0;
      while (!done) @(negedge clk);
      @(negedge clk);
      vr = dv_i; vi = -dv_q; ir = cur_i; ii = -cur_q;
      // every raw sum turns by 22.5 deg per step
      a0 = wrap(($atan2(vi, vr) - ang[0]) * 180.0 / PI - 22.5 * s);
      if (a0 > 4.0 || a0 < -4.0) begin errors++; $error("SHIFT_ANGLE case %0d shift %0d: %0.2f deg off", k, s, a0); end
      d = ir * ir + ii * ii;
      // Z over the true Z
      m = $sqrt((vr * vr + vi * vi) / d) / (ampl[0] / ampl[1]);
      p = wrap(($atan2(vi, vr) - $atan2(ii, ir) - ang[0] + ang[1]) * 180.0 / PI);
      zr = m * $cos(p * PI / 180.0); zi = m * $sin(p * PI / 180.0);
      if (m < 0.9 || m > 1.1 || p > 6.0 || p < -6.0) begin errors++; $error("SHIFT_Z case %0d shift %0d: size %0.3f phase %0.2f", k, s, m, p); end
      e1 += (100.0 * (m - 1.0)) ** 2 + p ** 2;
      sr += zr / 4.0; si += zi / 4.0;
    end
    m = $sqrt(sr * sr + si * si); p = $atan2(si, sr) * 180.0 / PI;
    e4 += (100.0 * (m - 1.0)) ** 2 + p ** 2;
  endtask

  // Points are visited 0, 180, 90, 270 degrees. Halves round up (+1/2 -> 1).
  function automatic int expect_sum(int ch, int p, int n);
    real a, b;
    a = tgt[p][ch] + (tgt[p][ch][3] ? 0.5 * t3 : 0.0) + (tgt[p][ch][4] ? 0.5 * t4 : 0.0);
    b = tgt[n][ch] + (tgt[n][ch][3] ? 0.5 * t3 : 0.0) + (tgt[n][ch][4] ? 0.5 * t4 : 0.0);
    return int'($floor((a - b) * (1 << pair_log2) + 0.5));
  endfunction

  task automatic run(string what);
    int e[4];
    int n;
    @(negedge clk) start = 1;
    @(negedge clk) start = 0;
    n = 0;
    while (!done && n < 200000) begin @(negedge clk); n++; end
    if (!done) begin $error("TIMEOUT %s", what); $finish; end
    @(negedge clk);
    e[0] = expect_sum(0, 0, 1);
    e[1] = expect_sum(0, 2, 3);
    e[2] = expect_sum(1, 0, 1);
    e[3] = expect_sum(1, 2, 3);
    if (int'(dv_i) != e[0] || int'(dv_q) != e[1] || int'(cur_i) != e[2] || int'(cur_q) != e[3]) begin
      errors++;
      $error("ADC_TRIM_MISMATCH %s: got %0d %0d %0d %0d, expected %0d %0d %0d %0d", what,
             dv_i, dv_q, cur_i, cur_q, e[0], e[1], e[2], e[3]);
    end
  endtask

  initial begin
    repeat (4) @(negedge clk);
    rst_n = 1;
    // Largest sums the accumulators can see, both signs, with 64 pairs.
    pair_log2 = 4'd6; t3 = 3'sd3; t4 = 3'sd3;
    tgt = '{'{8'd255, 8'd0}, '{8'd0, 8'd255}, '{8'd0, 8'd255}, '{8'd255, 8'd0}};
    run("full scale, +1.5 steps on both");
    t3 = -3'sd4; t4 = -3'sd4;
    run("full scale, -2 steps on both");
    t3 = 0; t4 = 0;
    run("full scale, no trim");
    $display("[TB] full scale: 64 pairs of +/-255 with trims at both limits and at zero");
    for (int k = 0; k < 60; k++) begin
      pair_log2 = 4'(k % 4); pre = $urandom_range(1);
      t3 = 3'($urandom); t4 = 3'($urandom); shift = 2'($urandom);
      if (k < 12) begin t3 = -3'sd1; t4 = 3'sd1; end  // -1/2 step on bit 3, +1/2 on bit 4
      foreach (tgt[i, j]) tgt[i][j] = 8'($urandom);
      run($sformatf("random %0d (b3 %0d, b4 %0d, pairs %0d)", k, t3, t4, 1 << pair_log2));
    end
    $display("[TB] 60 random code sets, 1 to 8 pairs, throwaway step on and off");
    begin
      real e1, e4;
      wave = 1; t3 = 0; t4 = 0; pair_log2 = 0; e1 = 0; e4 = 0;
      for (int k = 0; k < 200; k++) begin
        ampl[0] = 25.0 + $urandom_range(300) / 10.0; ampl[1] = 20.0 + $urandom_range(150) / 10.0;
        ofs[0] = 125.0 + $urandom_range(250) / 10.0; ofs[1] = 118.0 + $urandom_range(170) / 10.0;
        ang[0] = $urandom_range(6283) / 1000.0; ang[1] = $urandom_range(6283) / 1000.0;
        wave_case(k, e1, e4);
      end
      e1 = $sqrt(e1 / 800.0); e4 = $sqrt(e4 / 200.0);
      $display("[TB] sampling shift: 200 impedances x 4 shifts, %0d strobes checked, rms error %0.2f for one shift, %0.2f for the mean of four", strobes, e1, e4);
      if (e4 > 0.7 * e1) begin errors++; $error("SHIFT_NO_GAIN"); end
      if (strobes < 3200) begin errors++; $error("SHIFT_STROBES %0d", strobes); end
    end
    if (errors == 0) $display("ADC_TRIM_PASS"); else $display("ADC_TRIM_FAIL: %0d error(s)", errors);
    $finish;
  end
endmodule
