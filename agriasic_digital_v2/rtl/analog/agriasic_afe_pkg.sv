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
// WHAT STILL READS THIS (2026-11-20). The AFE model in agriasic_afe_top.sv is
// now the analog team's full-chain handoff, which carries its own fitted
// gains, poles and delays as module parameters and does not import this
// package. Only the chip-top testbench does, for the supplies, references,
// converter scale, bias and model step it drives the macro with -- and the
// model checks those against its own nominal values at time zero.
//
// The sample-and-hold, voltage-path, current-path, excitation and converter-
// timing sections below are the LAST CHARACTERISED numbers the previous
// model was built on, kept as the record behind the GAP-A<n> entries. They do
// not describe the model in simulation: its voltage gain is 4.81x and its
// TIA codes 001/010/100/111 are 1637/12236/204999/1446 ohm, fitted at 10 MHz
// to an earlier compensation experiment (rtl/analog/README.md).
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

  // ---- Voltage sense path (differential PGA) --------------------------------
  // Voltage Sense Simulations slide: 4.1 dB, 266.9 MHz.
  parameter real PGA_GAIN_DB = 4.1;
  parameter real PGA_BW_HZ   = 266.9e6;

  // ---- Current sense path (TIA) ---------------------------------------------
  // CONFIRMED 2026-11-22 on the RESTRUCTURED path (lower feedback resistors
  // plus a fixed-gain stage after the PGA). Transimpedance in ohms is
  // 10 ** (dB / 20).
  //
  // These supersede the pre-restructure "Current Sense Simulations" slide
  // figures entirely -- those were 67.02 / 74.27 / 89.0 dB at 197.1 / 99.8 /
  // 13.0 MHz, and not one of them survives. Do not resurrect them; the
  // restructure changed the circuit, not just its tuning.
  //
  // TWO SETTINGS. The a3 switch is being removed from the macro, so
  // gain_decode in agriasic_rv32i_mmio.sv aliases AFE_CTRL codes 2 and 3 to
  // 3'b001 and never emits 3'b100 or 3'b111. See that function for why
  // a1||a2 (11.81 kohm, 3.2 dB below a1) was not used for the spares.
  parameter real TIA_GAIN_DB_A1  = 84.64;
  parameter real TIA_GAIN_DB_A2  = 91.69;
  parameter real TIA_GAIN_OHM_A1 = 17062.0;   // 10 ** (84.64 / 20)
  parameter real TIA_GAIN_OHM_A2 = 38412.0;   // 10 ** (91.69 / 20)
  parameter real TIA_BW_HZ_A1    = 28.13e6;
  parameter real TIA_BW_HZ_A2    = 20.60e6;

  // ONE pole per setting, not two. Measured phase at 10 MHz is -19.65 deg
  // (a1) and -26.38 deg (a2); a single pole at the cutoffs above predicts
  // -19.57 and -25.89, inside half a degree. The 2026-11-20 handoff model
  // cascaded two EQUAL poles, which at a1's cutoff predicts -25.8 deg --
  // wrong by 6 deg and in the one quantity this measurement depends on.
  // Analog measures under 1 deg below 500 kHz, consistent with either.
  parameter real TIA_TAU_NS_A1 = 5.6575;      // 1 / (2*pi*28.13 MHz)
  parameter real TIA_TAU_NS_A2 = 7.7260;      // 1 / (2*pi*20.60 MHz)

  // Input-referred noise current, measured 2026-11-22. Essentially FLAT
  // across a 2.25x gain change, which is the informative part: the feedback
  // resistor is not setting the floor. Rf's own thermal current noise is
  // sqrt(4kT/Rf), which FALLS as Rf rises -- 0.985 pA/rtHz at a1 and
  // 0.657 at a2 -- and integrated over each setting's (pi/2)*fc noise
  // bandwidth that is only 6.5 nA and 3.7 nA, under 1.5 % of what is
  // measured. Something Rf-independent dominates, so a higher-gain setting
  // would NOT have been noisier.
  //
  // At the converter: 2.00 LSB (a1) and 4.46 LSB (a2), both above the
  // quantisation floor, so averaging still pays. REG_PAIR_LOG2 = 6 (64
  // pairs, the clamp in measurement_fsm.sv) is worth 8x. Firmware sets 2.
  parameter real TIA_INOISE_A_A1 = 458.0e-9;
  parameter real TIA_INOISE_A_A2 = 454.0e-9;
  parameter real TIA_INOISE_A     = 458.0e-9;  // worst of the two, for benches

  // Output DC operating point. PROVISIONAL: reported 2026-11-22 as "around
  // 0.86" for BOTH settings, from memory rather than a sim run.
  //
  // That it does not move with gain is what matters. A DC input current
  // through Rf would droop 2.25x more at a2 than at a1; it does not, so the
  // offset is Rf-independent and the pre-restructure 0.59 V figure cannot be
  // extrapolated to this path. GAP-A10 is closed by the restructure.
  //
  // A static offset costs no accuracy -- dv_i = sum[D(0 deg) - D(180 deg)]
  // cancels it exactly -- only headroom. Against the 0.5 .. 1.3 V fast path
  // (GAP-A9) it leaves 360 mV down (92 LSB) and 440 mV up (113 LSB), giving
  // 5.5 effective bits at a1 and 4.4 at a2, or 8.5 and 7.4 with 64 pairs.
  parameter real TIA_VOUT_DC_V = 0.86;

  // Net phase error reaching Z = dV / I is the current channel's lag MINUS
  // the voltage channel's (266.9 MHz, so 2.15 deg at 10 MHz). De-embedded
  // off die, never corrected in RTL. Only sweep point 0 needs it:
  //   10 MHz   -> a1 17.5 deg, |Z| +6.1 %   a2 24.2 deg, |Z| +11.5 %
  //    1 MHz   -> a1  1.8 deg, +0.06 %      a2  2.6 deg, +0.12 %
  //  <=312 kHz -> under 1 deg both, negligible
  //
  // What limits the correction is how well the cutoff is KNOWN, not how big
  // the uncorrected error is. At a2, d(phase)/d(fc) = -f/(fc^2+f^2) is
  // -1.09 deg/MHz, so a +/-10 % corner spread leaves +/-1.7 % on |Z| and a
  // +/-20 % spread leaves +3.1 / -5.0 %. That spread is what GAP-A8 asks
  // for, and it is now the largest remaining term in the current path.

  // ---- Excitation drive ------------------------------------------------------
  // GAP-A5. The E1 drive excursion is not specified anywhere. afe_sine_code_o
  // is documented as offset binary with mid-code 128 = VCM, which fixes the
  // centre but not the span. 0.45 V half-swing keeps the drive inside the
  // rails with margin; it is a PLACEHOLDER.
  parameter real E1_HALF_SWING_V = 0.45;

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
