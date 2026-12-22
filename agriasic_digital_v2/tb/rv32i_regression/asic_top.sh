#!/bin/bash
# Chip-top simulation: firmware + digital + the analog front-end macro.
#
# Behavioural AFE build. AGRIASIC_AFE_BEHAVIORAL selects the real-valued
# model in rtl/analog/ and the real-valued analog ports on agriasic_asic_top;
# the synthesis build defines nothing and uses lib/agriasic_afe_top.lib.
#
# Usage: asic_top.sh [a1|a2|a3|a1low|exttia]
#   a1 (default)  the committed firmware image, TIA code 0 -> switches 001
#   a2            firmware rebuilt from fw/ with -DAGRIASIC_FW_TIA_CODE=1,
#                 TIA code 1 -> switches 010. Needs riscv64-unknown-elf-gcc.
#   a3            the same with code 2 -> switches 100.
#   a1low         a1 with 1 kohm contacts instead of 20 kohm (+contact_ohm),
#                 load x3: the low-contact-resistance case, where the E1
#                 drive's time constant matters (GAP-A5).
#   exttia        a1 with the on-die TIA dead and an external one on VIN_T
#                 (+ext_tia); the committed firmware image, one host write.
# The bench is told which switch pattern to expect (+tia_rf) and fails if the
# run was at any other, so a firmware build that silently kept code 0 cannot
# pass as an a2 or a3 run. Each setting runs against the electrode load scaled
# by LOAD (+load_scale): higher gain, higher-impedance soil, less current. See
# the load in tb_agriasic_asic_top.sv for the sizing.
set -e
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="$(cd "$SCRIPT_DIR/../.." && pwd)"
SETTING="${1:-a1}"
CONTACT=20000
EXTRA=
case "$SETTING" in
  a1)    TIA_CODE=0; TIA_RF=001; LOAD=1; W="$HOME/agriasic_asic_top" ;;
  a2)    TIA_CODE=1; TIA_RF=010; LOAD=2; W="$HOME/agriasic_asic_top_a2" ;;
  a3)    TIA_CODE=2; TIA_RF=100; LOAD=5; W="$HOME/agriasic_asic_top_a3" ;;
  a1low) TIA_CODE=0; TIA_RF=001; LOAD=3; CONTACT=1000; W="$HOME/agriasic_asic_top_a1low" ;;
  exttia) TIA_CODE=0; TIA_RF=001; LOAD=1; EXTRA=+ext_tia; W="$HOME/agriasic_asic_top_exttia" ;;
  *)     echo "usage: $0 [a1|a2|a3|a1low|exttia]"; echo "TB_ASIC_TOP: FAIL (unknown setting '$SETTING')"; exit 2 ;;
esac
echo "=== TIA setting $SETTING: AFE_CTRL code $TIA_CODE, switches $TIA_RF, load x$LOAD, contacts $CONTACT ohm before scaling ==="
rm -rf "$W"; mkdir -p "$W"
cd "$W"
source "$SCRIPT_DIR/ibex_sources.sh"
cp "$BASE/tb/tb_agriasic_asic_top.sv" .
if [ "$TIA_CODE" -eq 0 ]; then
  cp "$BASE/fw/agriasic_fw.hex" .
else
  # Built in a copy of fw/: build.sh writes its outputs beside itself, and the
  # committed image must not be touched.
  mkdir fw_build
  cp "$BASE/fw/start.S" "$BASE/fw/fw.c" "$BASE/fw/link.ld" \
     "$BASE/fw/report_elf_memory.py" "$BASE/fw/build.sh" fw_build/
  if ! FW_EXTRA_CFLAGS="-DAGRIASIC_FW_TIA_CODE=$TIA_CODE" bash fw_build/build.sh > fw_build/build.log 2>&1; then
    tail -20 fw_build/build.log
    echo "TB_ASIC_TOP: FAIL (firmware build for $SETTING)"
    exit 1
  fi
  grep -E "^wrote agriasic_fw.hex" fw_build/build.log || true
  cp fw_build/agriasic_fw.hex .
fi
cp "$BASE/rtl/"*.sv .
cp "$BASE/rtl/ctrl/"*.sv .
cp "$BASE/rtl/analog/"*.sv .
cp "$BASE/rtl/rv32i/agriasic_imem.sv" "$BASE/rtl/rv32i/agriasic_dmem.sv" "$BASE/rtl/rv32i/agriasic_rv32i_mmio.sv" "$BASE/rtl/rv32i/agriasic_rv32i_bus.sv" "$BASE/rtl/rv32i/agriasic_spi_boot.sv" "$BASE/rtl/rv32i/agriasic_boot_rom.sv" "$BASE/rtl/rv32i/agriasic_spi_host.sv" .
stage_ibex
echo "=== building chip-top simulation ==="
verilator --binary --timing --assert -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-TIMESCALEMOD \
  -DAGRIASIC_AFE_BEHAVIORAL \
  --top-module tb_agriasic_asic_top \
  -o sim_asic_top \
  $IBEX_ARGS \
  agriasic_afe_pkg.sv agriasic_afe_top.sv sh_adc_behavioral.sv agriasic_asic_top.sv \
  tb_agriasic_asic_top.sv $AGRIASIC_RV32I_SOURCES \
  2>&1 | grep -E "^%(Error|Warning)|error:" | grep -vE "UNUSED(PARAM|SIGNAL)|DECLFILENAME|UNOPTFLAT" | head -20 || true
echo "=== running ==="
./obj_dir/sim_asic_top +tia_rf=$TIA_RF +load_scale=$LOAD +contact_ohm=$CONTACT $EXTRA 2>&1 | tail -60
