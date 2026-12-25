#!/bin/bash -l
# Post-route simulation of the padded chip with SDF (Xcelium).
# usage: run_gate.sh <digital build> <integration dir> <sdf> <min|max> <ext|std|exttia|rom> <out dir>
# COMP_NS: comparator delay of the AFE model in ns (default 23.5, slow corner)
# Expects in this script's folder: tb_chip_gate.sv adc_model.sv tb_spi_flash_model.sv flash_ext.hex flash_std.hex
# Site paths come from site.env in this script's folder (not in git; see site.env.example)
# or from the environment.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
N=$1; I=$2; SDF=$3; C=$4; FW=$5; O=$6
[ -f "$HERE/site.env" ] && . "$HERE/site.env"
for v in STDCELL_V PAD_V CAD_ROOT CAD_BIND; do
  [ -n "${!v:-}" ] || { echo "run_gate.sh: $v is not set (see site.env.example)" >&2; exit 2; }
done
mkdir -p "$O/.cad-home" && cd "$O" || exit 2
case $FW in ext) cp "$HERE/flash_ext.hex" flash.hex;; *) cp "$HERE/flash_std.hex" flash.hex;; esac
case $C in max) K=MAXIMUM;; min) K=MINIMUM;; esac
cat > sdf.cmd <<X
COMPILED_SDF_FILE = "dig.sdf.X",
SCOPE = tb_chip_gate.dut.u_core.u_digital,
LOG_FILE = "sdf.log",
MTM_CONTROL = "$K";
X
module load apptainer/1.4.1
apptainer exec --home "$O/.cad-home" --bind "$CAD_BIND:$CAD_BIND" --pwd "$O" \
  "$CAD_ROOT"/cad-container-image-ood-latest.sif bash -c "
  source $CAD_ROOT/etc/cad-container-shell-init.sh
  module use $CAD_ROOT/etc/modulefiles; module load xcelium
  xmsdfc -output dig.sdf.X '$SDF' > sdfc.log 2>&1
  xrun -64bit -sv -timescale 1ns/1ps -override_precision -define NTC -define RECREM -define COMP_NS=${COMP_NS:-23.5} \
    -access +r -sdf_cmd_file sdf.cmd -neg_tchk -negdelay -xminitialize 0 -top tb_chip_gate \
    $STDCELL_V $PAD_V \
    $N/build/pnr/agriasic_digital_rv32i_top.pnr.v $I/build/chip/agriasic_chip_top.pnr.v \
    $HERE/adc_model.sv $HERE/tb_spi_flash_model.sv $HERE/tb_chip_gate.sv \
    +$FW -l xrun.log > /dev/null 2>&1"
echo "XRUN_EXIT $?"
rm -rf xcelium.d
grep -E '^\[TB\]' xrun.log
echo "timing violations: $(grep -c 'Timing violation' xrun.log)"
grep -E '\*E|\*F' xrun.log | head -20
tail -5 sdf.log 2>/dev/null
