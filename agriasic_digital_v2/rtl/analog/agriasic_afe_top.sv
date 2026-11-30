`timescale 1ns/1ps
// Full-chain FUNCTIONAL model, not a transistor/extracted equivalence claim.
module agriasic_afe_integrated_model #(
 parameter real STEP_NS=0.125,
 parameter real PGA_GAIN=4.8117816703, PGA_TAU_NS=2.38879559573, PGA_OFFSET=-0.000536366033023,
 // Transimpedance in ohms and ONE pole per setting in ns. Overridden from
 // agriasic_afe_pkg by the wrapper below, which is the single source of truth;
 // these defaults only keep the module elaborable on its own.
 parameter real TIA_G_A1=17062.0, TIA_T_A1=5.6575,
 parameter real TIA_G_A2=38412.0, TIA_T_A2=7.7260,
 // Output DC offset from VCM: measured 0.86 V against a 0.9 V VCM, and it does
 // not move with gain, so one constant covers both settings.
 parameter real TIA_OFFSET=-0.04,
 // Excitation values are placeholders inherited from the digital model.
 parameter real EXC_HALF_SWING=0.45, EXC_TAU_NS=2.0,
 parameter bit PHYSICAL_REFERENCES=1
)(
 input wire [7:0] afe_sine_code_i,
 input wire [1:0] afe_mux_sel_i,
 input wire afe_sample_i,afe_adc_enable_i,
 input wire [7:0] afe_adc_dac_i,
 output wire afe_adc_comp_o,
 input wire afe_conv_start_i,
 input wire [2:0] afe_tia_rf_i,
 output real e1_drive_o,
 input real e2_sense_i,e3_sense_i,e4_iin_i,vin_t_i,
 input real vdda_i,vssa_i,vddm_i,vssm_i,vrefh_i,vrefl_i,vcm_i,ibias_i
);
 function automatic real absr(input real x);return x<0?-x:x;endfunction
 real pga_v=0.9,tia_v=0.9,tia_stage=0.0,exc_v=0.9;
 real gain,tau,offset,target,alpha;
 function automatic real clip(input real v);
   if(v<vssa_i+0.1)return vssa_i+0.1;
   if(v>vdda_i-0.1)return vdda_i-0.1;
   return v;
 endfunction
 // ONE pole per setting. The 2026-11-20 handoff cascaded two EQUAL poles; the
 // 2026-11-22 phase measurements contradict that by about 6 deg at 10 MHz --
 // see TIA_TAU_NS_A1 in agriasic_afe_pkg.sv. Still a nominal functional model,
 // not a validated broadband/power/noise model of the real cells.
 //
 // The fallback arm selects a1 rather than zero gain. A silent zero is a trap:
 // it presents as a dead current path with no diagnostic. The check further
 // down reports a switch pattern that should never arrive.
 //
 // if/else rather than case: a real selected by a narrow vector can be folded
 // into an integer-typed lookup table. See the trap note in README.md.
 initial forever begin
   #(STEP_NS);
   if(afe_tia_rf_i==3'b010)begin gain=TIA_G_A2;tau=TIA_T_A2;end
   else begin gain=TIA_G_A1;tau=TIA_T_A1;end
   offset=TIA_OFFSET;
   alpha=1.0-$exp(-STEP_NS/tau);
   tia_stage=tia_stage+alpha*(gain*e4_iin_i-tia_stage);
   tia_v=clip(vcm_i+offset+tia_stage);
   target=clip(vcm_i+PGA_OFFSET+PGA_GAIN*(e2_sense_i-e3_sense_i));
   pga_v=pga_v+(1.0-$exp(-STEP_NS/PGA_TAU_NS))*(target-pga_v);
   target=clip(vcm_i+(real'(afe_sine_code_i)-128.0)/128.0*EXC_HALF_SWING);
   exc_v=exc_v+(1.0-$exp(-STEP_NS/EXC_TAU_NS))*(target-exc_v);
 end
 assign e1_drive_o=exc_v;
 // a3 is removed from the macro, and gain_decode aliases AFE_CTRL codes 2 and
 // 3 to 3'b001, so only 001 and 010 can arrive. Triggered on a change rather
 // than per step, so it cannot spam, and the === guards keep it quiet on X
 // before reset is released.
 always @(afe_tia_rf_i)
   if(afe_tia_rf_i===3'b000 || afe_tia_rf_i[2]===1'b1)
     $error("%m: afe_tia_rf_i=%b -- a3 is removed, only 001 and 010 exist; falling back to a1",afe_tia_rf_i);
 sh_adc_behavioral sense(.afe_mux_sel_i(afe_mux_sel_i),.afe_sample_i(afe_sample_i),
 .afe_adc_enable_i(afe_adc_enable_i),.afe_adc_dac_i(afe_adc_dac_i),
 .afe_conv_start_i(afe_conv_start_i),.afe_adc_comp_o(afe_adc_comp_o),
 .vin_v_i(pga_v),.vin_i_i(tia_v),.vin_t_i(vin_t_i));
 initial begin
  #1;
  if(absr(vdda_i-vssa_i-1.8)>0.01 || absr(vddm_i-vssm_i-1.8)>0.01)
    $warning("Nominal-only model: supplies differ from1.8V");
  if(absr(ibias_i-4.6e-6)>1e-6)$warning("Bias differs from nominal4.6uA");
  if(absr(vcm_i-0.9)>0.001)$fatal(1,"Model uses fixed0.9V common-mode calibration");
  if(PHYSICAL_REFERENCES)begin
   if(absr(vrefh_i-1.15)>0.001 || absr(vrefl_i-0.65)>0.001)
    $fatal(1,"Physical references must be1.15/0.65V; effective input span0.4..1.4V");
  end else if(absr(vrefh_i-1.4)>0.001 || absr(vrefl_i-0.4)>0.001)
    $fatal(1,"Legacy effective-span reference inputs must be1.4/0.4V");
 end
endmodule

// Adapter matching the saved GitHub agriasic_afe_top signal/pad port list.
// Do not compile alongside the repository's other definition of this module.
// Mixed rails are tied ONLY in this functional adapter, not in Cadence/layout.
module agriasic_afe_top #(
 parameter int unsigned ADC_WIDTH=8,
 parameter string SH_STROBE_MODE="FREEZE_ON_RISE",
 parameter real SH_HOLD_NS=460.0,
 parameter string COMP_INVALID_POLICY="HOLD",
 parameter bit QUIET=0,
 parameter bit PHYSICAL_REFERENCES=0
)(
 input wire [ADC_WIDTH-1:0] afe_sine_code_i,
 input wire [1:0] afe_mux_sel_i,
 input wire afe_sample_i,afe_adc_enable_i,
 input wire [ADC_WIDTH-1:0] afe_adc_dac_i,
 output wire afe_adc_comp_o,
 input wire afe_conv_start_i,
 input wire [2:0] afe_tia_rf_i,
 output real e1_drive_o,
 input real e2_sense_i,e3_sense_i,e4_iin_i,vin_t_i,
 input real vdda_i,vssa_i,vrefh_i,vrefl_i,vcm_i,ibias_i
);
 initial begin
  if(ADC_WIDTH!=8 || SH_STROBE_MODE!="FREEZE_ON_RISE" || COMP_INVALID_POLICY!="HOLD")
    $fatal(1,"Unsupported model configuration");
  if(!QUIET)$display("AFE model: SH_HOLD_NS ignored; shared hold releases after current capture. Nominal behavioral model only.");
 end
 // Electrical numbers come from agriasic_afe_pkg so there is ONE source of
 // truth. Until 2026-11-30 the package carried one set of figures and this
 // model another with nothing comparing them, and they had silently diverged
 // by more than 10x on transimpedance.
 agriasic_afe_integrated_model #(
 .PHYSICAL_REFERENCES(PHYSICAL_REFERENCES),
 .TIA_G_A1(agriasic_afe_pkg::TIA_GAIN_OHM_A1),
 .TIA_T_A1(agriasic_afe_pkg::TIA_TAU_NS_A1),
 .TIA_G_A2(agriasic_afe_pkg::TIA_GAIN_OHM_A2),
 .TIA_T_A2(agriasic_afe_pkg::TIA_TAU_NS_A2),
 .TIA_OFFSET(agriasic_afe_pkg::TIA_VOUT_DC_V-agriasic_afe_pkg::VCM_NOM_V)
 ) chain(
 .afe_sine_code_i(afe_sine_code_i),.afe_mux_sel_i(afe_mux_sel_i),
 .afe_sample_i(afe_sample_i),.afe_adc_enable_i(afe_adc_enable_i),
 .afe_adc_dac_i(afe_adc_dac_i),.afe_adc_comp_o(afe_adc_comp_o),
 .afe_conv_start_i(afe_conv_start_i),.afe_tia_rf_i(afe_tia_rf_i),
 .e1_drive_o(e1_drive_o),.e2_sense_i(e2_sense_i),.e3_sense_i(e3_sense_i),
 .e4_iin_i(e4_iin_i),.vin_t_i(vin_t_i),.vdda_i(vdda_i),.vssa_i(vssa_i),
 .vddm_i(vdda_i),.vssm_i(vssa_i),.vrefh_i(vrefh_i),.vrefl_i(vrefl_i),
 .vcm_i(vcm_i),.ibias_i(ibias_i));
endmodule
