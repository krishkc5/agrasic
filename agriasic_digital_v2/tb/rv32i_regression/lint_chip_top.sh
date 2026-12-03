#!/bin/bash
# Lint the PAD-LEVEL chip top: agriasic_chip_top = pad ring + agriasic_asic_top.
#
# This is the NON-behavioural build, the one P&R will see: AGRIASIC_AFE_BEHAVIORAL
# is not defined, rtl/analog/ is not read, and the analog boundary is wires.
# The TSMC pad cells, the inverter and the AFE blackbox come from
# tb/pad_stubs/agriasic_pad_stubs.sv, which are lint-only stand-ins written
# from the LEF pin names. This checks the wrapper's connectivity and port
# directions; it says nothing about the real cells' behaviour.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="$(cd "$SCRIPT_DIR/../.." && pwd)"
W="$HOME/agriasic_lint_chip"; rm -rf "$W"; mkdir -p "$W"; cd "$W"
source "$SCRIPT_DIR/ibex_sources.sh"
cp "$BASE/rtl/"*.sv .
cp "$BASE/rtl/ctrl/"*.sv .
cp "$BASE/rtl/rv32i/agriasic_imem.sv" "$BASE/rtl/rv32i/agriasic_dmem.sv" "$BASE/rtl/rv32i/agriasic_rv32i_mmio.sv" "$BASE/rtl/rv32i/agriasic_rv32i_bus.sv" "$BASE/rtl/rv32i/agriasic_spi_boot.sv" "$BASE/rtl/rv32i/agriasic_boot_rom.sv" "$BASE/rtl/rv32i/agriasic_spi_host.sv" .
cp "$BASE/tb/pad_stubs/agriasic_pad_stubs.sv" .
stage_ibex
echo "=== pad-level chip top (pad ring + digital + AFE blackbox) ==="
verilator --lint-only --timing -Wall -Wno-fatal -Wno-TIMESCALEMOD \
  --top-module agriasic_chip_top \
  $IBEX_ARGS agriasic_pad_stubs.sv agriasic_asic_top.sv agriasic_chip_top.sv $AGRIASIC_RV32I_SOURCES \
  > lint.log 2>&1
# Report only what concerns the two files this script exists for. The digital
# block's own warnings are lint_top.sh's and lint_asic_top.sh's business.
# The supply pads' pins are unconnected on purpose (Innovus globalNetConnect),
# so PINMISSING on a supply pin is expected; on any other pin it is reported.
grep -E "^%Error" lint.log | head -50
grep -E "^%Warning" lint.log | grep -E "agriasic_chip_top\.sv|agriasic_pad_stubs\.sv" \
  | grep -vE "^%Warning-(DECLFILENAME|MULTITOP)" \
  | grep -vE "^%Warning-PINMISSING: .*'(VDD|VSS|VDDPST|VSSPST)'$" | head -50
echo "supply pins left for globalNetConnect: $(grep -cE "^%Warning-PINMISSING: .*'(VDD|VSS|VDDPST|VSSPST)'$" lint.log) (expected 11)"
echo "errors: $(grep -c '^%Error' lint.log)"
echo "=== chip top lint done ==="
