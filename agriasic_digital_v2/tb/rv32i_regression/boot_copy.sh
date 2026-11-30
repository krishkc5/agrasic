#!/bin/bash
# Unit test for the golden-ROM copy in agriasic_spi_boot: the real ROM table, a
# bus that refuses grants, every IMEM write checked (tb_spi_boot_rom_copy.sv).
# Built twice: against the gate table as it is on the die (ROM_READ_LATENCY 0),
# and against a registered copy of it, as a synchronous ROM macro would behave
# (ROM_READ_LATENCY 1).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="$(cd "$SCRIPT_DIR/../.." && pwd)"
W="$HOME/agriasic_boot_copy"
rm -rf "$W"; mkdir -p "$W"; cd "$W" || exit 1

cp "$BASE/tb/tb_spi_boot_rom_copy.sv" .
cp "$BASE/rtl/rv32i/agriasic_spi_boot.sv" "$BASE/rtl/rv32i/agriasic_boot_rom.sv" .
cp "$BASE/fw/golden/agriasic_fw_golden.hex" .

pass=0
for L in 0 1; do
  echo "=== ROM_READ_LATENCY=$L ==="
  verilator --binary --timing --assert -j 4 -Wno-fatal \
    -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-TIMESCALEMOD -Wno-INITIALDLY \
    --top-module tb_spi_boot_rom_copy -GDUT_LATENCY=$L -GROM_MODEL_LATENCY=$L \
    -Mdir "obj_l$L" -o sim \
    tb_spi_boot_rom_copy.sv agriasic_spi_boot.sv agriasic_boot_rom.sv > "build_l$L.log" 2>&1 \
    || { echo "BUILD FAILED"; grep -E "^%Error|^%Warning" "build_l$L.log" | head -10; continue; }
  "./obj_l$L/sim" > "run_l$L.log" 2>&1
  grep -E "^\[TB\]|^%Error" "run_l$L.log" | head -30
  grep -q "BOOT_COPY_PASS" "run_l$L.log" && pass=$((pass + 1))
done

if [ "$pass" -eq 2 ]; then
  echo "BOOT_COPY_ALL_PASS -- both ROM latencies"
else
  echo "BOOT_COPY_ALL_FAIL -- $pass of 2 builds passed"
  exit 1
fi
