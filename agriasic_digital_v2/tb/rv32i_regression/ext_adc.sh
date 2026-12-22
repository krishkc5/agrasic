#!/bin/bash
# External-ADC fallback: chip top, firmware rebuilt with -DAGRIASIC_FW_EXT_ADC=1
# and booted from flash, an ADS9327 model on the shared flash pins.
# FW_EXT_EXTRA adds firmware flags for one-off experiments.
set -e
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$SCRIPT_DIR/waves.sh"
W="$HOME/agriasic_ext_adc${EXT_ADC_SUFFIX:-}"
rm -rf "$W"; mkdir -p "$W"
cd "$W"
wave_setup tb_ext_adc ext_adc
source "$SCRIPT_DIR/ibex_sources.sh"
mkdir fw_build
cp "$BASE/fw/start.S" "$BASE/fw/fw.c" "$BASE/fw/link.ld" \
   "$BASE/fw/report_elf_memory.py" "$BASE/fw/build.sh" fw_build/
if ! FW_EXTRA_CFLAGS="-DAGRIASIC_FW_EXT_ADC=1 ${FW_EXT_EXTRA:-}" bash fw_build/build.sh > fw_build/build.log 2>&1; then
  tail -20 fw_build/build.log
  echo "EXT_ADC_FAIL (firmware build)"
  exit 1
fi
grep -E "^wrote agriasic_fw.hex" fw_build/build.log
cp fw_build/agriasic_fw_flash.hex .
cp "$BASE/tb/tb_ext_adc.sv" "$BASE/tb/tb_spi_flash_model.sv" .
cp "$BASE/rtl/"*.sv .
cp "$BASE/rtl/ctrl/"*.sv .
cp "$BASE/rtl/rv32i/agriasic_imem.sv" "$BASE/rtl/rv32i/agriasic_dmem.sv" "$BASE/rtl/rv32i/agriasic_rv32i_mmio.sv" "$BASE/rtl/rv32i/agriasic_rv32i_bus.sv" "$BASE/rtl/rv32i/agriasic_spi_boot.sv" "$BASE/rtl/rv32i/agriasic_boot_rom.sv" "$BASE/rtl/rv32i/agriasic_spi_host.sv" .
stage_ibex
echo "=== building external-ADC simulation ==="
verilator $WAVE_ARGS --binary --timing --assert -j 5 -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-TIMESCALEMOD \
  --top-module tb_ext_adc -o sim_ext_adc \
  $IBEX_ARGS tb_ext_adc.sv tb_spi_flash_model.sv $AGRIASIC_RV32I_SOURCES \
  2>&1 | grep -E "^%(Error|Warning)" | grep -vE "UNUSED(PARAM|SIGNAL)|DECLFILENAME|UNOPTFLAT" | head -20 || true
echo "=== running ==="
# Two independent halves of the bench, one build. Both must pass.
./obj_dir/sim_ext_adc +host  > host.log  2>&1 &
./obj_dir/sim_ext_adc +sweep > sweep.log 2>&1 || true
wait $! || true
tail -50 host.log; tail -30 sweep.log
if grep -q EXT_ADC_HALF_PASS host.log && grep -q EXT_ADC_HALF_PASS sweep.log; then
  echo "EXT_ADC_PASS"
else
  echo "EXT_ADC_FAIL"
fi
wave_report
