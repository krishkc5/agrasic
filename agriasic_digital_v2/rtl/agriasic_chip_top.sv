// -----------------------------------------------------------------------------
// Module: agriasic_chip_top
// Purpose:
//   Pad-level chip top: the signal pads of the pad ring around
//   agriasic_asic_top. Every off-chip signal of agriasic_asic_top passes
//   through exactly one TSMC I/O cell here, and every port of this module is
//   a signal bond pad.
//
// SIGNAL PADS ONLY. RTL has no power nets, so the cells that only carry
// supply are physical-only and are not in this file:
//   supply pads (VDD, VSS, VDDIO, VSSIO, POC, VDDA, VSSA), PRCUTA cut cells
//   and PCORNER corners    created by the Innovus I/O file
//   PCLAMPAC               the ESD clamp for the VDDA/VSSA pair, added in the
//                          floorplan inside the ring between those two pads
//                          and wired to them in METAL3
//   I/O fillers            addIoFiller
//   tpb018v bond pads      placed over each I/O cell
// Innovus connects their supply pins, and the AFE's vdda_i / vssa_i, with
// globalNetConnect. That is also why afe_vdda_i and afe_vssa_i are left open
// on u_core below: they are power pins in lib/agriasic_afe_top.lib.
//
// PAD ORDER (draft 2026-12-03, under review with the analog team). The pads
// below are written in clockwise ring order from the north-west corner; the
// I/O file lists the same instances in the same order, with the physical-only
// supply and cut cells between them. The pads are grouped by interface:
//   north  SPI flash, then boot select and boot fail
//   east   the 1.8 V analog section, on the side next to the AFE, between
//          two PRCUTA cut cells with a core VDD pad outside each
//   south  JTAG
//   west   host SPI, then clock, reset and start. The clock is on the side
//          opposite the analog section, between two ground pads.
// Each digital side has its own I/O supply pair (VDDIO/VSSIO).
//
// STRUCTURAL ONLY: pad instances, the nets between them and agriasic_asic_top,
// constants on pad control pins, and one standard-cell inverter. No logic.
//
// LIBRARIES (TSMC 0.18 um, TSMCHOME/digital on Betty)
//   tph018nv3_sl  standard I/O, digital and analog pads in one library
//                 (release 280b; 1.8 V core and 1.8 V I/O):
//                 PDDW0408SCDG, PDDW0408CDG  digital I/O
//                 PDB3AC                     analog I/O at core voltage, for
//                                            the 1.8 V analog domain
//   tcb018gbwp7t  INVD1BWP7T: the MISO output-enable inversion
//   tpb018v       bond pads, over each I/O cell (physical only)
//
// DIGITAL PADS. PDDW0408[S]CDG pins: I, OEN, IE, DS, PE in; C out; PAD inout.
//   input pad   OEN = 1, IE = 1, I = 0; C drives the core
//   output pad  OEN = 0, IE = 0; the core drives I
//   MISO        OEN = ~gpio_spi_miso_oe_o, so the pad drives only while the
//               host selects this chip
//   DS = 0 and PE = 0 (pull resistor off) on every pad. Both are placeholders
//   until the drive strengths and pulls are chosen from the tph018nv3_sl
//   databook.
//   CLK uses the non-Schmitt PDDW0408CDG; every other pad the Schmitt-trigger
//   PDDW0408SCDG. The constants become tie cells (addTieHiLo) in Innovus.
//
// ANALOG PADS. PDB3AC has one pin, AIO: the bond pad and the AFE pin are the
// same net.
//
// NOT FOR THE BEHAVIOURAL AFE BUILD. The analog nets here are wires; the
// real-valued model selected by AGRIASIC_AFE_BEHAVIORAL cannot pass through a
// pad cell. Chip-level simulation stays on tb_agriasic_asic_top.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ns

module agriasic_chip_top (
  // ---- North: SPI flash and boot ---------------------------------------------
  inout wire pad_flash_cs_n,
  inout wire pad_flash_sck,
  inout wire pad_flash_mosi,
  inout wire pad_flash_miso,
  inout wire pad_boot_sel,
  inout wire pad_boot_fail,

  // ---- East: 1.8 V analog section ---------------------------------------------
  inout wire pad_vin_t,
  inout wire pad_vrefh,
  inout wire pad_vrefl,
  inout wire pad_e1,
  inout wire pad_e2,
  inout wire pad_e3,
  inout wire pad_e4,
  inout wire pad_vcm,
  inout wire pad_ibias,

  // ---- South: JTAG ------------------------------------------------------------
  inout wire pad_jtag_tck,
  inout wire pad_jtag_tms,
  inout wire pad_jtag_tdi,
  inout wire pad_jtag_tdo,
  inout wire pad_jtag_trst_n,

  // ---- West: host SPI, clock, reset, start ------------------------------------
  inout wire pad_spi_sclk,
  inout wire pad_spi_cs_n,
  inout wire pad_spi_mosi,
  inout wire pad_spi_miso,
  inout wire pad_clk,
  inout wire pad_rst_n,
  inout wire pad_start
);

  // ---------------------------------------------------------------------------
  // Core-side nets, named after the agriasic_asic_top ports they connect to.
  // ---------------------------------------------------------------------------
  wire clk, rst_n, gpio_start_i;
  wire gpio_jtag_tck_i, gpio_jtag_tms_i, gpio_jtag_trst_ni, gpio_jtag_tdi_i, gpio_jtag_tdo_o;
  wire gpio_boot_sel_i, gpio_flash_sck_o, gpio_flash_cs_n_o, gpio_flash_mosi_o, gpio_flash_miso_i;
  wire gpio_boot_fail_o;
  wire gpio_spi_sclk_i, gpio_spi_cs_n_i, gpio_spi_mosi_i, gpio_spi_miso_o, gpio_spi_miso_oe_o;
  wire spi_miso_oen;   // active-low output enable for the MISO pad

  // ---------------------------------------------------------------------------
  // The core: digital block and AFE macro. Default parameters only, as
  // asic-top/scripts/gen_top.py requires.
  // ---------------------------------------------------------------------------
  agriasic_asic_top u_core (
    .clk                     (clk),
    .rst_n                   (rst_n),
    .gpio_start_i            (gpio_start_i),

    .gpio_jtag_tck_i         (gpio_jtag_tck_i),
    .gpio_jtag_tms_i         (gpio_jtag_tms_i),
    .gpio_jtag_trst_ni       (gpio_jtag_trst_ni),
    .gpio_jtag_tdi_i         (gpio_jtag_tdi_i),
    .gpio_jtag_tdo_o         (gpio_jtag_tdo_o),

    .gpio_boot_sel_i         (gpio_boot_sel_i),
    .gpio_flash_sck_o        (gpio_flash_sck_o),
    .gpio_flash_cs_n_o       (gpio_flash_cs_n_o),
    .gpio_flash_mosi_o       (gpio_flash_mosi_o),
    .gpio_flash_miso_i       (gpio_flash_miso_i),
    .gpio_boot_fail_o        (gpio_boot_fail_o),

    .gpio_spi_sclk_i         (gpio_spi_sclk_i),
    .gpio_spi_cs_n_i         (gpio_spi_cs_n_i),
    .gpio_spi_mosi_i         (gpio_spi_mosi_i),
    .gpio_spi_miso_o         (gpio_spi_miso_o),
    .gpio_spi_miso_oe_o      (gpio_spi_miso_oe_o),

    .afe_e1_drive_o          (pad_e1),
    .afe_e2_sense_i          (pad_e2),
    .afe_e3_sense_i          (pad_e3),
    .afe_e4_iin_i            (pad_e4),
    .afe_vin_t_i             (pad_vin_t),
    .afe_vdda_i              (),          // power pin: globalNetConnect to VDDA
    .afe_vssa_i              (),          // power pin: globalNetConnect to VSSA
    .afe_vrefh_i             (pad_vrefh),
    .afe_vrefl_i             (pad_vrefl),
    .afe_vcm_i               (pad_vcm),
    .afe_ibias_i             (pad_ibias),

    // Observation outputs: not pads (see agriasic_asic_top).
    .dbg_busy_o              (),
    .dbg_done_o              (),
    .dbg_result_dv_i_o       (),
    .dbg_result_dv_q_o       (),
    .dbg_result_cur_i_o      (),
    .dbg_result_cur_q_o      (),
    .dbg_cfg_pair_log2_o     (),
    .dbg_cfg_settle_cycles_o (),
    .dbg_cfg_exc_divider_o   (),
    .dbg_cfg_conv_cycles_o   (),
    .dbg_cfg_mux_settle_o    (),
    .dbg_cfg_amplitude_o     ()
  );

  // ===========================================================================
  // North side, west to east
  // ===========================================================================
  PDDW0408SCDG u_pad_f_cs   (.PAD(pad_flash_cs_n), .C(),                  .I(gpio_flash_cs_n_o), .OEN(1'b0), .IE(1'b0), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_f_sck  (.PAD(pad_flash_sck),  .C(),                  .I(gpio_flash_sck_o),  .OEN(1'b0), .IE(1'b0), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_f_mosi (.PAD(pad_flash_mosi), .C(),                  .I(gpio_flash_mosi_o), .OEN(1'b0), .IE(1'b0), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_f_miso (.PAD(pad_flash_miso), .C(gpio_flash_miso_i), .I(1'b0),              .OEN(1'b1), .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_b_sel  (.PAD(pad_boot_sel),   .C(gpio_boot_sel_i),   .I(1'b0),              .OEN(1'b1), .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_b_fail (.PAD(pad_boot_fail),  .C(),                  .I(gpio_boot_fail_o),  .OEN(1'b0), .IE(1'b0), .DS(1'b0), .PE(1'b0));

  // ===========================================================================
  // East side, north to south: the 1.8 V analog signal pads
  // ===========================================================================
  PDB3AC u_pad_vin_t (.AIO(pad_vin_t));
  PDB3AC u_pad_vrefh (.AIO(pad_vrefh));
  PDB3AC u_pad_vrefl (.AIO(pad_vrefl));
  PDB3AC u_pad_e1    (.AIO(pad_e1));
  PDB3AC u_pad_e2    (.AIO(pad_e2));
  PDB3AC u_pad_e3    (.AIO(pad_e3));
  PDB3AC u_pad_e4    (.AIO(pad_e4));
  PDB3AC u_pad_vcm   (.AIO(pad_vcm));
  PDB3AC u_pad_ibias (.AIO(pad_ibias));

  // ===========================================================================
  // South side, east to west
  // ===========================================================================
  PDDW0408SCDG u_pad_tck  (.PAD(pad_jtag_tck),    .C(gpio_jtag_tck_i),   .I(1'b0),            .OEN(1'b1), .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_tms  (.PAD(pad_jtag_tms),    .C(gpio_jtag_tms_i),   .I(1'b0),            .OEN(1'b1), .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_tdi  (.PAD(pad_jtag_tdi),    .C(gpio_jtag_tdi_i),   .I(1'b0),            .OEN(1'b1), .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_tdo  (.PAD(pad_jtag_tdo),    .C(),                  .I(gpio_jtag_tdo_o), .OEN(1'b0), .IE(1'b0), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_trst (.PAD(pad_jtag_trst_n), .C(gpio_jtag_trst_ni), .I(1'b0),            .OEN(1'b1), .IE(1'b1), .DS(1'b0), .PE(1'b0));

  // ===========================================================================
  // West side, south to north
  // ===========================================================================
  PDDW0408SCDG u_pad_s_sck  (.PAD(pad_spi_sclk), .C(gpio_spi_sclk_i), .I(1'b0),            .OEN(1'b1),         .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_s_cs   (.PAD(pad_spi_cs_n), .C(gpio_spi_cs_n_i), .I(1'b0),            .OEN(1'b1),         .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_s_mosi (.PAD(pad_spi_mosi), .C(gpio_spi_mosi_i), .I(1'b0),            .OEN(1'b1),         .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_s_miso (.PAD(pad_spi_miso), .C(),                .I(gpio_spi_miso_o), .OEN(spi_miso_oen), .IE(1'b0), .DS(1'b0), .PE(1'b0));
  PDDW0408CDG  u_pad_clk    (.PAD(pad_clk),      .C(clk),             .I(1'b0),            .OEN(1'b1),         .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_rst    (.PAD(pad_rst_n),    .C(rst_n),           .I(1'b0),            .OEN(1'b1),         .IE(1'b1), .DS(1'b0), .PE(1'b0));
  PDDW0408SCDG u_pad_start  (.PAD(pad_start),    .C(gpio_start_i),    .I(1'b0),            .OEN(1'b1),         .IE(1'b1), .DS(1'b0), .PE(1'b0));

  // MISO output enable: the digital block's enable is active high, the pad's
  // OEN active low.
  INVD1BWP7T u_miso_oen_inv (.I(gpio_spi_miso_oe_o), .ZN(spi_miso_oen));

endmodule
