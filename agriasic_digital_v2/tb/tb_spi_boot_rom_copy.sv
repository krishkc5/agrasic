// -----------------------------------------------------------------------------
// Unit test: the golden-ROM shadow-load in agriasic_spi_boot.
//
// The full-chip benches (boot_rom_e2e, flash_boot) always grant the copier's
// writes at once, because nothing else uses the bus while the core is held in
// reset. This bench drives agriasic_spi_boot on its own, with the real golden
// ROM table and a bus that can refuse grants, and checks every IMEM write:
//   - the address is the next word (0, 4, 8, ...), the data is that word of
//     fw/golden/agriasic_fw_golden.hex, and there are exactly ROM_USED_WORDS;
//   - the boot ends in S_DONE, from the golden ROM, with no error.
// Two boots per run: the strap boot with every write granted at once, then a
// BOOT_CTRL.boot_rom re-run with STALL_PCT percent of cycles refused.
//
// ROM_MODEL_LATENCY selects the ROM the copier sees: 0 is the gate table as it
// is on the die; 1 registers the table's output, as a synchronous ROM macro
// would (address sampled on the clock edge, word valid the next cycle).
// DUT_LATENCY is the copier's ROM_READ_LATENCY. They should match. Building
// with them different is how to see the bench catch a copier that takes the
// ROM word a cycle early or late.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ns

module tb_spi_boot_rom_copy #(
  parameter int unsigned DUT_LATENCY       = 0,
  parameter int unsigned ROM_MODEL_LATENCY = DUT_LATENCY,
  parameter int unsigned STALL_PCT         = 40
);
  localparam int unsigned ROM_WORDS = 256;
  localparam int unsigned USED      = 148;   // must match agriasic_boot_rom
  localparam logic [3:0]  S_DONE    = 4'd7;
  localparam logic [3:0]  S_FAIL    = 4'd8;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  // --------------------------------------------------------------------------
  // DUT
  // --------------------------------------------------------------------------
  logic [31:0] rom_addr, rom_comb, rom_data;
  logic        req, we, gnt, rvalid;
  logic [3:0]  be;
  logic [31:0] addr, wdata;
  logic        fw_valid, boot_fail;
  logic        boot_rom_pulse = 1'b0;
  logic [31:0] boot_status, spi_ctrl, spi_status;
  logic [7:0]  spi_rx;
  logic        sck, cs_n, mosi;

  agriasic_spi_boot #(
    .IMEM_BYTES        (4 * ROM_WORDS),
    .BOOT_DELAY_CYCLES (16),
    .IMEM_PRELOADED    (1'b0),
    .ROM_USED_WORDS    (USED),
    .ROM_READ_LATENCY  (DUT_LATENCY)
  ) dut (
    .clk              (clk),
    .rst_n            (rst_n),
    .boot_sel_i       (1'b0),            // strap low: golden ROM
    .rom_addr_o       (rom_addr),
    .rom_data_i       (rom_data),
    .spi_sck_o        (sck),
    .spi_cs_n_o       (cs_n),
    .spi_mosi_o       (mosi),
    .spi_miso_i       (1'b0),
    .bus_req_o        (req),
    .bus_we_o         (we),
    .bus_be_o         (be),
    .bus_addr_o       (addr),
    .bus_wdata_o      (wdata),
    .bus_gnt_i        (gnt),
    .bus_rvalid_i     (rvalid),
    .bus_rdata_i      (32'd0),
    .bus_err_i        (1'b0),
    .fw_valid_o       (fw_valid),
    .boot_fail_o      (boot_fail),
    .ctrl_release_i   (1'b0),
    .ctrl_retry_i     (1'b0),
    .ctrl_boot_rom_i  (boot_rom_pulse),
    .spi_ctrl_we_i    (1'b0),
    .spi_ctrl_wdata_i (16'd0),
    .spi_data_we_i    (1'b0),
    .spi_data_wdata_i (8'd0),
    .boot_status_o    (boot_status),
    .spi_ctrl_o       (spi_ctrl),
    .spi_rx_o         (spi_rx),
    .spi_status_o     (spi_status)
  );

  wire [3:0] state = 4'(dut.state_q);
  wire [2:0] err   = dut.err_q;

  // --------------------------------------------------------------------------
  // ROM: the real golden table, optionally registered (synchronous macro)
  // --------------------------------------------------------------------------
  agriasic_boot_rom #(.NUM_WORDS(ROM_WORDS), .USED_WORDS(USED)) u_rom (
    .addr_i (rom_addr),
    .data_o (rom_comb)
  );

  if (ROM_MODEL_LATENCY == 0) begin : g_rom_comb
    assign rom_data = rom_comb;
  end else begin : g_rom_sync
    logic [31:0] rom_q = 32'd0;
    always_ff @(posedge clk) rom_q <= rom_comb;
    assign rom_data = rom_q;
  end

  // --------------------------------------------------------------------------
  // Bus: grants a request unless this cycle is a stall. The stall decision is
  // registered so the grant stays a function of the request, as in
  // agriasic_rv32i_bus.
  // --------------------------------------------------------------------------
  int unsigned stall_pct = 0;
  logic        stall_q   = 1'b0;
  always_ff @(posedge clk) stall_q <= ($urandom_range(99) < stall_pct);
  assign gnt = req && !stall_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rvalid <= 1'b0;
    else        rvalid <= gnt;
  end

  // --------------------------------------------------------------------------
  // Monitor: every granted write is the next word of the golden image.
  // --------------------------------------------------------------------------
  logic [31:0] exp_img [0:ROM_WORDS-1];
  initial begin
    for (int i = 0; i < ROM_WORDS; i++) exp_img[i] = 32'h0000_0013;
    $readmemh("agriasic_fw_golden.hex", exp_img);
  end

  logic        clear = 1'b0;
  int unsigned writes, bad, stalls;
  always_ff @(posedge clk) begin
    if (clear) begin
      writes <= 0; bad <= 0; stalls <= 0;
    end else begin
      if (req && !gnt) stalls <= stalls + 1;
      if (req && gnt) begin
        if (!we || be != 4'hF || addr != 32'(writes * 4) || wdata != exp_img[writes]) begin
          if (bad < 4)
            $error("write %0d: we=%0b be=%h addr=0x%08x data=0x%08x, expected addr=0x%08x data=0x%08x",
                   writes, we, be, addr, wdata, writes * 4, exp_img[writes]);
          bad <= bad + 1;
        end
        writes <= writes + 1;
      end
    end
  end

  // --------------------------------------------------------------------------
  // Stimulus
  // --------------------------------------------------------------------------
  int errors = 0;

  task automatic expect_eq(input string what, input int unsigned got, input int unsigned exp);
    if (got !== exp) begin
      $error("%s: got %0d, expected %0d", what, got, exp);
      errors++;
    end else begin
      $display("[TB]   %s = %0d OK", what, got);
    end
  endtask

  task automatic wait_boot(input string name, output int unsigned cycles);
    cycles = 0;
    while (state != S_DONE && state != S_FAIL && cycles < 20000) begin
      @(posedge clk); cycles++;
    end
    @(posedge clk);   // let the monitor's last update land
    $display("[TB] %s: boot finished in %0d cycles, state=%0d err=%0d, %0d writes, %0d stalled cycles",
             name, cycles, state, err, writes, stalls);
  endtask

  task automatic check_boot(input string name);
    expect_eq({name, " state DONE"}, state, S_DONE);
    expect_eq({name, " error code"}, err, 0);
    expect_eq({name, " source = golden ROM"}, (boot_status >> 12) & 32'h3, 1);
    expect_eq({name, " IMEM writes"}, writes, USED);
    expect_eq({name, " bad writes"}, bad, 0);
  endtask

  initial begin
    int unsigned cycles;
    $display("[TB] ROM copy unit test: copier ROM_READ_LATENCY=%0d, ROM model latency=%0d, stalls %0d%%",
             DUT_LATENCY, ROM_MODEL_LATENCY, STALL_PCT);

    // A. Strap boot, every write granted at once.
    clear = 1'b1;
    repeat (5) @(posedge clk);
    rst_n = 1'b1;
    @(posedge clk);
    clear = 1'b0;
    wait_boot("A (strap, no stalls)", cycles);
    check_boot("A");
    expect_eq("A fw_valid", fw_valid, 1);

    // B. BOOT_CTRL.boot_rom re-run with refused grants.
    clear     = 1'b1;
    stall_pct = STALL_PCT;
    @(posedge clk);
    clear          = 1'b0;
    boot_rom_pulse = 1'b1;
    @(posedge clk);
    boot_rom_pulse = 1'b0;
    while (state == S_DONE) @(posedge clk);
    wait_boot("B (re-run, stalls)", cycles);
    check_boot("B");
    if (STALL_PCT > 0 && stalls == 0) begin
      $error("B: no write was ever refused, so the stall path was not exercised");
      errors++;
    end

    if (errors == 0) $display("[TB] BOOT_COPY_PASS -- ROM_READ_LATENCY=%0d", DUT_LATENCY);
    else             $display("[TB] BOOT_COPY_FAIL -- %0d error(s), ROM_READ_LATENCY=%0d", errors, DUT_LATENCY);
    $finish;
  end

endmodule
