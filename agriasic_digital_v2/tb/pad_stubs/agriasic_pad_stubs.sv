// -----------------------------------------------------------------------------
// LINT-ONLY STAND-INS for the library cells agriasic_chip_top instantiates.
//
// These are NOT the TSMC models. They are written in this repository from the
// cell and pin names in the LEF only, so that agriasic_chip_top can be
// elaborated and linted off Betty (tb/rv32i_regression/lint_chip_top.sh).
// The behaviour is the minimum needed to check connectivity and direction:
//   digital pad   PAD = OEN ? 'z : I;  C = PAD & IE   (DS and PE ignored)
//   analog pad    one inout pin, AIO
//   supply / cut  the LEF's supply pin as an inout, never driven
// Never put this file in a synthesis, P&R or gate-level simulation filelist:
// the real cells come from tpd018nv, tpa018nv and tcb018gbwp7t on Betty.
//
// Also here: a wire-port agriasic_afe_top for the non-behavioural build, where
// the AFE is a .lib blackbox with no Verilog view.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ns

// ---- tpd018nv: bidirectional digital pads ------------------------------------
module PDDW0408SCDG (
  inout  wire PAD,
  input  wire I,
  input  wire OEN,
  input  wire IE,
  input  wire DS,
  input  wire PE,
  output wire C
);
  assign PAD = OEN ? 1'bz : I;
  assign C   = PAD & IE;
  wire unused_ok = &{1'b0, DS, PE};
endmodule

module PDDW0408CDG (
  inout  wire PAD,
  input  wire I,
  input  wire OEN,
  input  wire IE,
  input  wire DS,
  input  wire PE,
  output wire C
);
  assign PAD = OEN ? 1'bz : I;
  assign C   = PAD & IE;
  wire unused_ok = &{1'b0, DS, PE};
endmodule

// ---- tpd018nv: supply pads ---------------------------------------------------
module PVDD1CDG (inout wire VDD);    endmodule   // core VDD
module PVSS1CDG (inout wire VSS);    endmodule   // core VSS
module PVDD2CDG (inout wire VDDPST); endmodule   // I/O VDD
module PVSS2CDG (inout wire VSSPST); endmodule   // I/O VSS
module PVDD2POC (inout wire VDDPST); endmodule   // I/O VDD with power-on control

// ---- tpa018nv: 1.8 V analog domain -------------------------------------------
module PDB3AC  (inout wire AIO);                    endmodule
module PVDD3AC (inout wire AVDD, inout wire TACVDD); endmodule
module PVSS3AC (inout wire AVSS);                   endmodule
module PCLAMP  (inout wire VDDESD, inout wire VSSESD); endmodule
module PRCUTA;                                      endmodule

// ---- tcb018gbwp7t ------------------------------------------------------------
module INVD1BWP7T (input wire I, output wire ZN);
  assign ZN = ~I;
endmodule

// ---- AFE macro, non-behavioural view -----------------------------------------
// Same ports as rtl/analog/agriasic_afe_top.sv and lib/agriasic_afe_top.lib,
// with the analog pins as wires. The comparator output is held low.
module agriasic_afe_top (
  input  wire [7:0] afe_sine_code_i,
  input  wire [1:0] afe_mux_sel_i,
  input  wire       afe_sample_i,
  input  wire       afe_adc_enable_i,
  input  wire [7:0] afe_adc_dac_i,
  output wire       afe_adc_comp_o,
  input  wire       afe_conv_start_i,
  input  wire [2:0] afe_tia_rf_i,

  output wire e1_drive_o,
  input  wire e2_sense_i,
  input  wire e3_sense_i,
  input  wire e4_iin_i,
  input  wire vin_t_i,

  input  wire vdda_i,
  input  wire vssa_i,
  input  wire vrefh_i,
  input  wire vrefl_i,
  input  wire vcm_i,
  input  wire ibias_i
);
  assign afe_adc_comp_o = 1'b0;
  assign e1_drive_o     = 1'bz;
  wire unused_ok = &{1'b0, afe_sine_code_i, afe_mux_sel_i, afe_sample_i, afe_adc_enable_i,
                     afe_adc_dac_i, afe_conv_start_i, afe_tia_rf_i, e2_sense_i, e3_sense_i,
                     e4_iin_i, vin_t_i, vdda_i, vssa_i, vrefh_i, vrefl_i, vcm_i, ibias_i};
endmodule
