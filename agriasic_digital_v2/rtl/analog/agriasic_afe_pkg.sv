// -----------------------------------------------------------------------------
// Package: agriasic_afe_pkg
// Purpose:
//   Shared electrical constants for the AgriASIC analog front-end behavioural
//   models. SIMULATION ONLY -- nothing in rtl/analog/ is ever read by
//   synthesis; see rtl/analog/README.md.
//
// Provenance of every number below is stated inline. Where a value is a
// placeholder rather than a measurement it carries a GAP-A<n> tag that is
// written up in docs/analog_integration_gaps.md. Replace placeholders from
// the analog team's characterisation, not by guessing.
//
// WHAT READS THIS (2026-12-12). The AFE model in agriasic_afe_top.sv started
// as the analog team's 2026-11-20 full-chain handoff. Its wrapper now passes
// BOTH sense paths down from this package -- gain, pole and output DC for the
// voltage path and for each of the three TIA settings -- so the package is the
// single source of truth for them. The chip-top testbench also imports it, for
// the supplies, references, converter scale, bias and model step it drives the
// macro with, and the model checks those against its own nominal values at
// time zero.
//
// Since 2026-12-17 the wrapper also passes the excitation down (swing and one
// pole, from the driver candidate). The sample-and-hold and converter-timing
// sections are still the last characterised numbers behind the GAP-A<n>
// entries; the model keeps its own S/H and converter timing
// (rtl/analog/README.md).
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

package agriasic_afe_pkg;

  // ---- Supplies and references ---------------------------------------------
  // VDDA / VCM: docs/interface_contract.md, "mid-code 128 = VCM (0.9 V)".
  parameter real VDDA_NOM_V = 1.80;
  parameter real VSSA_NOM_V = 0.00;
  parameter real VCM_NOM_V  = 0.90;

  // GAP-A1 CLOSED (2026-11-19). These were back-derived from the sampling
  // slide's 1.953 mV half-LSB; the analog side has since confirmed the
  // converter range directly as 0.4 V to 1.4 V, so the derivation was right
  // and every absolute voltage below rests on a confirmed number.
  parameter real VREFH_NOM_V = 1.40;
  parameter real VREFL_NOM_V = 0.40;

  // The FAST sampling path is targeted at a narrower window than the full
  // converter range (2026-11-19). Outside it a conversion still returns a
  // code, but that code is not trustworthy at speed -- which the digital
  // cannot currently tell, because sar_controller flags overrange only at
  // code 0 and code 255. See GAP-A9.
  parameter real ADC_FAST_VLO_V = 0.50;
  parameter real ADC_FAST_VHI_V = 1.30;

  // ---- Converter scale ------------------------------------------------------
  parameter int unsigned ADC_BITS  = 8;
  parameter real         ADC_FS_V  = VREFH_NOM_V - VREFL_NOM_V;   // 1.000 V
  parameter real         ADC_CODES = 256.0;                       // 2 ** ADC_BITS
  parameter real         ADC_LSB_V = ADC_FS_V / ADC_CODES;        // 3.906 mV

  // The fast-path window above, in codes: 26 .. 230 of 0 .. 255.
  parameter int unsigned ADC_FAST_CODE_LO = 26;
  parameter int unsigned ADC_FAST_CODE_HI = 230;

  // ---- Bias -----------------------------------------------------------------
  // Sampling + SAR ADC subsystem slide: "IBIAS=4.6uA, IBIAS_ADC=60uA total".
  parameter real IBIAS_NOM_A     = 4.6e-6;
  parameter real IBIAS_ADC_NOM_A = 60.0e-6;
  parameter real IBIAS_TOL       = 0.20;   // +/-20% before the models complain

  // ---- Sample and hold ------------------------------------------------------
  // Hold-node capacitance from the subsystem slide: 2.0396 pF.
  parameter real SH_CHOLD_F = 2.0396e-12;
  // GAP-A2. Acquisition time constant. The sampling slide shows the storage
  // capacitor settling below half an LSB roughly 40-50 ns after the input
  // ramp for a 10 ohm source, which implies tau ~= 7 ns (settling to half an
  // LSB of full scale takes ln(512) ~= 6.24 tau). Back-annotate from
  // extraction; this is read off a plot.
  parameter real SH_TAU_NS = 7.2;

  // ---- POST-EXTRACTION FIGURES (2026-12-12) ---------------------------------
  // Both sense paths below are the sensing block's post-parasitic-extraction
  // simulations, reported by analog (Vidhu) on 2026-12-12. They supersede the
  // 2026-11-22 schematic figures, which are kept at the end of each section as
  // the record. Changes analog reported with them: the a3 gain was LOWERED so it
  // works after extraction, its output DC was fixed, and the voltage sense was
  // re-compensated. Operation is otherwise unchanged.
  //
  // Magnitude plots only: no phase was reported this time. The model uses ONE
  // pole per path at the reported -3 dB bandwidth, as before -- see the a1
  // caveat below.

  // ---- Voltage sense path (differential amplifier on E2/E3) ----------------
  // Post-extraction: 3.87 dB, 664 MHz, output DC 1.04 V.
  // (2026-11-22 schematic slide: 4.1 dB, 266.9 MHz. The 2026-11-20 handoff
  // model ran this path at 4.81x / 2.39 ns, fitted to an earlier compensation
  // experiment; until 2026-12-12 the model still did, because nothing passed
  // the package's figure down. It does now.)
  parameter real PGA_GAIN_DB    = 3.87;
  parameter real PGA_BW_HZ      = 664.0e6;
  parameter real PGA_GAIN       = 1.561349;    // 10 ** (3.87 / 20)
  parameter real PGA_TAU_NS     = 0.239691;    // 1 / (2*pi*664 MHz)
  parameter real PGA_VOUT_DC_V  = 1.04;        // with E2 = E3
  // Input-referred noise as reported: "0.15 uV IRVN over BW". Units/meaning to
  // confirm with analog; nothing in simulation reads it.
  parameter real PGA_VNOISE_REPORTED_V = 0.15e-6;

  // ---- Current sense path (TIA) ---------------------------------------------
  // Transimpedance in ohms is 10 ** (dB / 20). Three settings, one switch each
  // (a1 in bit 0); gain_decode in agriasic_rv32i_mmio.sv maps AFE_CTRL codes
  // 0/1/2 to 3'b001/3'b010/3'b100 and aliases code 3 to a1.
  //
  //            dB(ohm)  ohm       -3 dB BW    output DC   "IRIN over BW"
  //   a1 001   82.4     13183     290.2 MHz   0.932 V     0.3 pA
  //   a2 010   89.6     30200      32.5 MHz   0.981 V     0.17 pA
  //   a3 100   98.1     80353      17.6 MHz   1.06 V      0.16 pA
  //
  // a3 IS BACK. From 2026-11-30 the RTL treated a3 as removed from the macro;
  // it stayed in the layout and is characterised here, so it is a setting again.
  // The gain range is now 6.1x (0.78 decades) instead of 2.25x.
  //
  // a1 CAVEAT. The post-extraction a1 curve is not single-pole: it shelves from
  // about 10 MHz down to roughly 80 dB and only then rolls off, so the 290 MHz
  // figure is where it finally crosses -3 dB. One pole there predicts -2.0 deg
  // at 10 MHz; the real a1 phase at 10 MHz is probably larger. Ask for phase at
  // the sweep points (GAP-A8) before trusting a1's sweep point 0.
  parameter real TIA_GAIN_DB_A1  = 82.4;
  parameter real TIA_GAIN_DB_A2  = 89.6;
  parameter real TIA_GAIN_DB_A3  = 98.1;
  parameter real TIA_GAIN_OHM_A1 = 13182.6;   // 10 ** (82.4 / 20)
  parameter real TIA_GAIN_OHM_A2 = 30199.5;   // 10 ** (89.6 / 20)
  parameter real TIA_GAIN_OHM_A3 = 80352.6;   // 10 ** (98.1 / 20)
  parameter real TIA_BW_HZ_A1    = 290.2e6;
  parameter real TIA_BW_HZ_A2    = 32.5e6;
  parameter real TIA_BW_HZ_A3    = 17.6e6;
  parameter real TIA_TAU_NS_A1   = 0.548434;  // 1 / (2*pi*290.2 MHz)
  parameter real TIA_TAU_NS_A2   = 4.897083;  // 1 / (2*pi*32.5 MHz)
  parameter real TIA_TAU_NS_A3   = 9.042887;  // 1 / (2*pi*17.6 MHz)

  // Output DC operating point, per setting. It now RISES with gain (0.932 /
  // 0.981 / 1.06 V), so the 2026-11-22 conclusion that the offset is
  // Rf-independent (GAP-A10) no longer holds after extraction. Still a static
  // offset, so it cancels in dv_i = sum[D(0 deg) - D(180 deg)] and costs
  // headroom only. Against the 0.5 .. 1.3 V fast path (GAP-A9) the UPPER side
  // binds, because a current into E4 raises the output:
  //   a1  368 mV up =  94 LSB = 27.9 uA     432 mV down
  //   a2  319 mV up =  82 LSB = 10.6 uA     481 mV down
  //   a3  240 mV up =  61 LSB =  2.99 uA    560 mV down
  parameter real TIA_VOUT_DC_V_A1 = 0.932;
  parameter real TIA_VOUT_DC_V_A2 = 0.981;
  parameter real TIA_VOUT_DC_V_A3 = 1.06;

  // Input-referred noise as reported, "IRIN over BW". UNITS TO CONFIRM: these
  // are below Rf's own thermal noise density (sqrt(4kT/Rf) = 1.12 / 0.74 /
  // 0.45 pA/rtHz), so they are neither an integrated current nor a density in
  // the usual sense. Nothing in simulation reads them. The 2026-11-22
  // schematic measurement was 458 nA (a1) and 454 nA (a2) integrated.
  parameter real TIA_INOISE_REPORTED_A_A1 = 0.3e-12;
  parameter real TIA_INOISE_REPORTED_A_A2 = 0.17e-12;
  parameter real TIA_INOISE_REPORTED_A_A3 = 0.16e-12;

  // Net phase error reaching Z = dV / I is the current channel's lag MINUS the
  // voltage channel's (664 MHz, 0.86 deg at 10 MHz). De-embedded off die, never
  // corrected in RTL. With one pole per path at the figures above:
  //   10 MHz   -> a1  1.1 deg   a2 16.2 deg   a3 28.7 deg   (|Z| +0.0 / +4.6 / +15.0 %)
  //    1 MHz   -> a1  0.1 deg   a2  1.7 deg   a3  3.2 deg
  //  <=312 kHz -> a3 1.0 deg, the others under 0.6 deg
  // What limits the correction is how well each cutoff is KNOWN (GAP-A8).
  //
  // Superseded, kept as the record (2026-11-22, schematic, two settings):
  //   a1 84.64 dB = 17.06 kohm, 28.13 MHz, 458 nA; a2 91.69 dB = 38.41 kohm,
  //   20.60 MHz, 454 nA; output DC "around 0.86 V" at both. Earlier still, the
  //   pre-restructure slide's 67.02 / 74.27 / 89.0 dB at 197.1 / 99.8 / 13.0 MHz.

  // ---- Excitation drive ------------------------------------------------------
  // GAP-A5, NARROWED 2026-12-17. The E1 driver is a resistor DAC with no
  // amplifier, so E1 is a Thevenin source: the ladder's open-circuit level
  // behind its output resistance, into whatever capacitance sits on E1. These
  // are the candidate design's figures (1 kohm ladder, 10 pF of MIM on E1,
  // pull-ups trimmed for mid-code at VCM), Spectre on the schematic,
  // 2026-12-17. It is NOT laid out or extracted yet.
  //
  //   E1_HALF_SWING_V  open-circuit excursion of the end codes about VCM. The
  //                    ladder is sized for this; unchanged from the placeholder.
  //   E1_ROUT_OHM      1046 ohm measured on the same ladder before the pull-up
  //                    trim, which raises it by under 1 %.
  //   E1_C_ONCHIP_F    the ten MIMs on E1.
  //   E1_C_PAD_F       pad, bond pad and the route to the AFE. Rounded estimate.
  //   E1_C_BOARD_F     PLACEHOLDER: no board or probe exists. About 2-5 pF with
  //                    the probe next to the chip and low-capacitance ESD parts;
  //                    50-150 pF through a metre of cable or a general-purpose
  //                    TVS diode.
  //
  // The model drives E1 through ONE pole, E1_TAU_NS = Rout x total C, and
  // neglects the load current through Rout. Against the full Thevenin source
  // into the chip-top bench's loads (20 kohm contacts and up, so Rout is under
  // 2 % of the load) the reported Z differs by at most about 0.05 deg and
  // 0.02 %, and E1 reads about 2 % high. With 1 kohm contacts the one pole is off by up to
  // 1 deg; the chip-top bench has no such load.
  //
  // What the time constant buys: it smooths the 16-step staircase, so a load
  // with low contact resistance no longer settles inside each step and reads
  // as if at DC. Spectre, 1 kohm contacts, 1 MHz: 16 deg of phase error at
  // about 320 ohm and 5 pF, 4.3 deg at 1 kohm with 10 + 5 pF.
  parameter real E1_HALF_SWING_V = 0.45;
  parameter real E1_ROUT_OHM     = 1050.0;
  parameter real E1_C_ONCHIP_F   = 10.0e-12;
  parameter real E1_C_PAD_F      = 0.5e-12;
  parameter real E1_C_BOARD_F    = 5.0e-12;
  parameter real E1_TAU_NS =
      E1_ROUT_OHM * (E1_C_ONCHIP_F + E1_C_PAD_F + E1_C_BOARD_F) * 1.0e9;   // 16.3 ns

  // ---- Converter timing ------------------------------------------------------
  // GAP-A3 CLOSED for the interface, PROVISIONAL for the numbers
  // (2026-11-19). The macro now takes afe_adc_dac_o as the trial code and
  // returns one comparator decision, generating its switching controls
  // internally with no second SAR search and no code-out pin -- which is the
  // contract. (An earlier macro version DID run its own successive
  // approximation; confirm the new one is what goes to layout.)
  //
  // Both numbers below are referenced to OUR CODE EDGE, which is the only
  // reference the digital boundary has:
  //   - enable arrived 6.25 ns after the code edge, and DAC settling was
  //     measured 3.125 ns after enable -> 9.375 ns from the edge
  //   - comparator: 0.96 ns, worst of five corners at +/-1 mV input
  // Total 10.3 ns. sar_controller waits S_TRIAL_SET + (conv_cycles+1), so
  // 3 cycles = 18.75 ns at REG_CONV = 1 -- adequate, with 8.4 ns of margin.
  // REG_CONV = 0 would give 12.5 ns and only 2.2 ns of margin: too tight.
  //
  // PROVISIONAL because the 6.25 ns enable offset was measured on the OLD
  // sequencer. The new interface's offset is still being characterised.
  parameter real CDAC_SETTLE_NS = 9.375;
  parameter real COMP_REGEN_NS  = 0.96;

  // Input-referred comparator offset. The ADC simulation slide reports
  // 7.42-bit ENOB (voltage) and 7.52-bit (current) against 8 bits nominal;
  // 0 V here models the ideal converter, so raise it to explore that loss.
  parameter real COMP_OFFSET_V = 0.0;

  // ---- Model stepping --------------------------------------------------------
  // The AFE boundary carries no clock, so the continuous-time blocks advance
  // on their own timestep. 0.5 ns resolves the 6.25 ns sample strobe into
  // about a dozen points, which is what GAP-A6 needs to be measurable.
  parameter real ANALOG_STEP_NS = 0.5;

endpackage
