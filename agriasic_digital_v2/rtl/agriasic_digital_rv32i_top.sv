// -----------------------------------------------------------------------------
// Module: agriasic_digital_rv32i_top
// Purpose:
//   Reference top-level RTL for the RV32I-programmable architecture.
//   This integrates the RV32I control shell (Ibex core + RISC-V debug module)
//   with the existing measurement engine so the RTL tree reflects the updated
//   on-die controller partition. Phase 2 added the five JTAG pins; Phase 3
//   added the boot strap, the four flash SPI pins and gpio_boot_fail_o.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ns

module agriasic_digital_rv32i_top #(
  parameter int unsigned ADC_WIDTH         = 8,
  parameter int unsigned BOOT_DELAY_CYCLES = 800_000,  // flash power-up wait, shortened in simulation
  parameter bit          IMEM_PRELOADED    = 1'b0,     // simulation only: skip-boot releases the core
  parameter              IMEM_INIT_FILE    = "agriasic_fw.hex", // simulation only ("" = start empty)
  parameter int unsigned ROM_WORDS         = 256,      // golden boot ROM depth
  parameter int unsigned ROM_USED_WORDS    = 152       // words the golden image occupies
) (
  input  logic                 clk,
  input  logic                 rst_n,
  input  logic                 gpio_start_i,

  output logic                 afe_conv_start_o,
  output logic [ADC_WIDTH-1:0] afe_sine_code_o,     // Rev 5: sine DAC code -> E1 drive buffer
  output logic [1:0]           afe_mux_sel_o,       // Rev 5: 0 = dV (PGA), 1 = I (TIA)
  output logic                 afe_adc_enable_o,
  output logic                 afe_sample_o,
  output logic [ADC_WIDTH-1:0] afe_adc_dac_o,
  input  logic                 afe_adc_comp_i,
  output logic                 dbg_busy_o,
  output logic                 dbg_done_o,
  output logic signed [15:0]   dbg_result_dv_i_o,   // Rev 5: dV in-phase
  output logic signed [15:0]   dbg_result_dv_q_o,   // Rev 5: dV quadrature
  output logic signed [15:0]   dbg_result_cur_i_o,  // Rev 5: current in-phase
  output logic signed [15:0]   dbg_result_cur_q_o,  // Rev 5: current quadrature

  output logic [3:0]           dbg_cfg_pair_log2_o,
  output logic [7:0]           dbg_cfg_settle_cycles_o,
  output logic [13:0]          dbg_cfg_exc_divider_o,  // Rev 4.3 Phase 4.2: widened 8->14 bits, see GAP-1
  output logic [7:0]           dbg_cfg_conv_cycles_o,
  output logic [7:0]           dbg_cfg_mux_settle_o,   // Rev 5: analog mux + S/H settling
  output logic [1:0]           dbg_cfg_amplitude_o,    // Rev 5: sine excursion select
  output logic [2:0]           afe_tia_rf_o,       // TIA Rf: 3 switch wires
                                                   // (the diff PGA gain is fixed)

  // JTAG debug port (Phase 2): 5-wire IEEE 1149.1 into the RISC-V debug
  // module inside the control shell. TRST_N is the TAP's own async reset;
  // it is independent of rst_n so a debugger can attach across a chip reset.
  input  logic                 gpio_jtag_tck_i,
  input  logic                 gpio_jtag_tms_i,
  input  logic                 gpio_jtag_trst_ni,
  input  logic                 gpio_jtag_tdi_i,
  output logic                 gpio_jtag_tdo_o,

  // SPI-flash boot (Phase 3): boot strap, 4-wire SPI master to the external
  // NOR flash, and a boot-failure flag (also readable in BOOT_STATUS).
  input  logic                 gpio_boot_sel_i,
  output logic                 gpio_flash_sck_o,
  output logic                 gpio_flash_cs_n_o,
  output logic                 gpio_flash_mosi_o,
  input  logic                 gpio_flash_miso_i,
  output logic                 gpio_boot_fail_o,

  // Host SPI port (chip is the slave). Separate pads from the flash port
  // above: the two run opposite directions on every wire.
  input  logic                 gpio_spi_sclk_i,
  input  logic                 gpio_spi_cs_n_i,
  input  logic                 gpio_spi_mosi_i,
  output logic                 gpio_spi_miso_o,
  output logic                 gpio_spi_miso_oe_o
);

  // Rev 4.3 Phase 2.1: rst_n is the raw, possibly-asynchronous chip pin.
  // Everything internal runs off rst_n_sync, released synchronously to clk.
  logic rst_n_sync;
  rst_sync u_rst_sync (
    .clk     (clk),
    .rst_n_i (rst_n),
    .rst_n_o (rst_n_sync)
  );

  logic meas_overrange_dv, meas_overrange_cur;
  logic shell_busy;
  logic shell_done;
  logic shell_start_pulse;
  logic shell_abort_pulse;
  logic shell_sys_rst_n;
  logic shell_clear_errors;
  logic signed [15:0] shell_result_dv_i;
  logic signed [15:0] shell_result_dv_q;
  logic signed [15:0] shell_result_cur_i;
  logic signed [15:0] shell_result_cur_q;

  // E1 driver test and fallback converter
  logic        exc_hold, exc_free_run;
  logic [7:0]  exc_hold_code;
  logic        cur_vin_t;
  logic              adc_pre_step;
  logic [1:0]        phase_shift;
  logic signed [2:0] adc_trim_b3, adc_trim_b4;
  logic        ext_en, ext_clear_err, ext_frame_start, ext_busy, ext_link_err;
  logic [1:0]  ext_gain, ext_channel;
  logic [7:0]  ext_half, ext_wait;
  logic [23:0] ext_frame_tx, ext_frame_rx;
  logic [31:0] ext_raw;
  logic        ext_req, ext_take, ext_done, ext_overrange;
  logic [ADC_WIDTH-1:0] ext_code;
  logic        ext_sel, ext_sck, ext_mosi;

  agriasic_rv32i_control_shell #(
    .ADC_WIDTH         (ADC_WIDTH),
    .BOOT_DELAY_CYCLES (BOOT_DELAY_CYCLES),
    .IMEM_PRELOADED    (IMEM_PRELOADED),
    .IMEM_INIT_FILE    (IMEM_INIT_FILE),
    .ROM_WORDS         (ROM_WORDS),
    .ROM_USED_WORDS    (ROM_USED_WORDS)
  ) u_control_shell (
    .clk                     (clk),
    .rst_n                   (rst_n_sync),
    .gpio_start_i                 (gpio_start_i),
    .measurement_done_i      (dbg_done_o),
    .measurement_overrange_dv_i  (meas_overrange_dv),
    .measurement_overrange_cur_i (meas_overrange_cur),
    .measurement_result_dv_i_i  (dbg_result_dv_i_o),
    .measurement_result_dv_q_i  (dbg_result_dv_q_o),
    .measurement_result_cur_i_i (dbg_result_cur_i_o),
    .measurement_result_cur_q_i (dbg_result_cur_q_o),
    .busy_o                  (shell_busy),
    .done_o                  (shell_done),
    .start_pulse_o           (shell_start_pulse),
    .abort_pulse_o           (shell_abort_pulse),
    .sys_rst_n_o             (shell_sys_rst_n),
    .clear_errors_o          (shell_clear_errors),
    .cfg_pair_log2_o         (dbg_cfg_pair_log2_o),
    .cfg_settle_cycles_o     (dbg_cfg_settle_cycles_o),
    .cfg_exc_divider_o       (dbg_cfg_exc_divider_o),
    .cfg_conv_cycles_o       (dbg_cfg_conv_cycles_o),
    .cfg_mux_settle_o        (dbg_cfg_mux_settle_o),
    .cfg_amplitude_o         (dbg_cfg_amplitude_o),
    .afe_tia_rf_o            (afe_tia_rf_o),
    .exc_hold_o              (exc_hold),
    .exc_hold_code_o         (exc_hold_code),
    .exc_free_run_o          (exc_free_run),
    .ext_en_o                (ext_en),
    .cur_vin_t_o             (cur_vin_t),
    .adc_pre_step_o          (adc_pre_step),
    .phase_shift_o           (phase_shift),
    .adc_trim_b3_o           (adc_trim_b3),
    .adc_trim_b4_o           (adc_trim_b4),
    .ext_gain_o              (ext_gain),
    .ext_half_o              (ext_half),
    .ext_wait_o              (ext_wait),
    .ext_clear_err_o         (ext_clear_err),
    .ext_frame_start_o       (ext_frame_start),
    .ext_frame_tx_o          (ext_frame_tx),
    .ext_busy_i              (ext_busy),
    .ext_link_err_i          (ext_link_err),
    .ext_frame_rx_i          (ext_frame_rx),
    .ext_raw_i               (ext_raw),
    .ext_sel_i               (ext_sel),
    .ext_sck_i               (ext_sck),
    .ext_mosi_i              (ext_mosi),
    .result_dv_i_o           (shell_result_dv_i),
    .result_dv_q_o           (shell_result_dv_q),
    .result_cur_i_o          (shell_result_cur_i),
    .result_cur_q_o          (shell_result_cur_q),
    .gpio_jtag_tck_i              (gpio_jtag_tck_i),
    .gpio_jtag_tms_i              (gpio_jtag_tms_i),
    .gpio_jtag_trst_ni            (gpio_jtag_trst_ni),
    .gpio_jtag_tdi_i              (gpio_jtag_tdi_i),
    .gpio_jtag_tdo_o              (gpio_jtag_tdo_o),
    .gpio_boot_sel_i              (gpio_boot_sel_i),
    .gpio_flash_sck_o             (gpio_flash_sck_o),
    .gpio_flash_cs_n_o            (gpio_flash_cs_n_o),
    .gpio_flash_mosi_o            (gpio_flash_mosi_o),
    .gpio_flash_miso_i            (gpio_flash_miso_i),
    .gpio_boot_fail_o             (gpio_boot_fail_o),
    .gpio_spi_sclk_i              (gpio_spi_sclk_i),
    .gpio_spi_cs_n_i              (gpio_spi_cs_n_i),
    .gpio_spi_mosi_i              (gpio_spi_mosi_i),
    .gpio_spi_miso_o              (gpio_spi_miso_o),
    .gpio_spi_miso_oe_o           (gpio_spi_miso_oe_o)
  );

  // Fallback converter: an external two-channel ADC on the flash / BOOT_FAIL
  // pins, for the case where the on-die converter or sense amplifiers fail.
  // Off out of reset, and then nothing outside this block sees it.
  ext_adc_if #(
    .ADC_WIDTH(ADC_WIDTH)
  ) u_ext_adc (
    .clk           (clk),
    .rst_n         (shell_sys_rst_n),
    .enable_i      (ext_en),
    .sample_req_i  (ext_req),
    .take_sample_i (ext_take),
    .channel_i     (ext_channel),
    .abort_i       (shell_abort_pulse),
    .sample_done_o (ext_done),
    .code_o        (ext_code),
    .overrange_o   (ext_overrange),
    .half_i        (ext_half),
    .wait_i        (ext_wait),
    .gain_i        (ext_gain),
    .clear_err_i   (ext_clear_err),
    .frame_start_i (ext_frame_start),
    .frame_tx_i    (ext_frame_tx),
    .frame_rx_o    (ext_frame_rx),
    .busy_o        (ext_busy),
    .link_err_o    (ext_link_err),
    .raw_o         (ext_raw),
    .sel_o         (ext_sel),
    .sck_o         (ext_sck),
    .mosi_o        (ext_mosi),
    .miso_i        (gpio_flash_miso_i)
  );

  agriasic_digital_top #(
    .ADC_WIDTH(ADC_WIDTH)
  ) u_measurement_top (
    .clk                (clk),
    // The engine sits in the SAME reset domain as the MMIO bridge that reports
    // it, not the wider rst_n_sync. Previously a debugger's ndmreset cleared the
    // bridge's busy/done state while the engine kept running, so the next
    // completion set done in a bridge that had never seen a start -- a stale
    // result presented as a fresh one. The debug module and TAP stay on
    // rst_n_sync because they must survive a system reset; the engine need not.
    .rst_n              (shell_sys_rst_n),
    .start              (shell_start_pulse),
    .abort_i            (shell_abort_pulse),
    .cfg_pair_log2_i    (dbg_cfg_pair_log2_o),
    .cfg_settle_cycles_i(dbg_cfg_settle_cycles_o),
    .cfg_exc_divider_i  (dbg_cfg_exc_divider_o),
    .cfg_conv_cycles_i   (dbg_cfg_conv_cycles_o),
    .cfg_mux_settle_i    (dbg_cfg_mux_settle_o),
    .cfg_amplitude_i     (dbg_cfg_amplitude_o),
    .exc_hold_i          (exc_hold),
    .exc_hold_code_i     (ADC_WIDTH'(exc_hold_code)),
    .exc_free_run_i      (exc_free_run),
    .cur_vin_t_i         (cur_vin_t),
    .adc_pre_step_i      (adc_pre_step),
    .phase_shift_i       (phase_shift),
    .adc_trim_b3_i       (adc_trim_b3),
    .adc_trim_b4_i       (adc_trim_b4),
    .ext_en_i            (ext_en),
    .ext_req_o           (ext_req),
    .ext_take_o          (ext_take),
    .ext_channel_o       (ext_channel),
    .ext_done_i          (ext_done),
    .ext_code_i          (ext_code),
    .ext_overrange_i     (ext_overrange),
    .afe_conv_start_o       (afe_conv_start_o),
    .afe_sine_code_o        (afe_sine_code_o),
    .afe_mux_sel_o          (afe_mux_sel_o),
    .afe_adc_enable_o       (afe_adc_enable_o),
    .afe_sample_o       (afe_sample_o),
    .afe_adc_dac_o          (afe_adc_dac_o),
    .afe_adc_comp_i         (afe_adc_comp_i),
    .busy_o             (dbg_busy_o),
    .done_o             (dbg_done_o),
    .result_dv_i_o      (dbg_result_dv_i_o),
    .result_dv_q_o      (dbg_result_dv_q_o),
    .result_cur_i_o     (dbg_result_cur_i_o),
    .result_cur_q_o     (dbg_result_cur_q_o),
    .overrange_dv_o     (meas_overrange_dv),
    .overrange_cur_o    (meas_overrange_cur)
  );

endmodule
