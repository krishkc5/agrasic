`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// Testbench: tb_adc_trim
// Purpose:
//   On-die ADC corrections in agriasic_digital_top (MMIO ADC_TRIM): the half
//   step added when code bit 3 or bit 4 is set, the doubled accumulation behind
//   it, and the rounded halving at the results. The comparator is ideal and
//   answers one chosen code per phase point and channel, so every result has an
//   exact expected value.
// -----------------------------------------------------------------------------
module tb_adc_trim;
  logic clk = 0, rst_n = 0, start = 0;
  logic [3:0] pair_log2 = 0;
  logic pre = 1;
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
    .adc_pre_step_i(pre), .adc_trim_b3_i(t3), .adc_trim_b4_i(t4),
    .ext_req_o(), .ext_take_o(), .ext_channel_o(), .ext_done_i(1'b0), .ext_code_i(8'd0), .ext_overrange_i(1'b0),
    .afe_conv_start_o(), .afe_sine_code_o(), .afe_adc_enable_o(), .afe_sample_o(sample),
    .afe_mux_sel_o(mux), .afe_adc_dac_o(dac), .afe_adc_comp_i(tgt[pt][mux[0]] >= dac),
    .busy_o(busy), .done_o(done),
    .result_dv_i_o(dv_i), .result_dv_q_o(dv_q), .result_cur_i_o(cur_i), .result_cur_q_o(cur_q),
    .overrange_dv_o(ov_dv), .overrange_cur_o(ov_cur));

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
      t3 = 3'($urandom); t4 = 3'($urandom);
      if (k < 12) begin t3 = -3'sd1; t4 = 3'sd1; end  // -1/2 step on bit 3, +1/2 on bit 4
      foreach (tgt[i, j]) tgt[i][j] = 8'($urandom);
      run($sformatf("random %0d (b3 %0d, b4 %0d, pairs %0d)", k, t3, t4, 1 << pair_log2));
    end
    $display("[TB] 60 random code sets, 1 to 8 pairs, throwaway step on and off");
    if (errors == 0) $display("ADC_TRIM_PASS"); else $display("ADC_TRIM_FAIL: %0d error(s)", errors);
    $finish;
  end
endmodule
