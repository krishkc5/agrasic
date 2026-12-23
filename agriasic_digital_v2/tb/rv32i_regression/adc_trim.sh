#!/bin/bash
# On-die ADC corrections (ADC_TRIM): exact results against half-step trims.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="$(cd "$SCRIPT_DIR/../.." && pwd)"
W="$HOME/agriasic_adc_trim"
rm -rf "$W"; mkdir -p "$W"; cd "$W" || exit 1
cp "$BASE/tb/tb_adc_trim.sv" "$BASE/rtl/agriasic_digital_top.sv" .
cp "$BASE/rtl/ctrl/measurement_fsm.sv" "$BASE/rtl/ctrl/excitation_ctrl.sv" "$BASE/rtl/ctrl/sar_controller.sv" .
verilator --binary --timing --assert -j 4 -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-TIMESCALEMOD -Wno-INITIALDLY \
  --top-module tb_adc_trim -o sim_trim tb_adc_trim.sv agriasic_digital_top.sv measurement_fsm.sv \
  excitation_ctrl.sv sar_controller.sv > build.log 2>&1 \
  || { echo "BUILD FAILED"; tail -15 build.log; exit 1; }
./obj_dir/sim_trim 2>&1 | grep -E "^\[TB\]|ADC_TRIM_|TIMEOUT|Error" | head -20
