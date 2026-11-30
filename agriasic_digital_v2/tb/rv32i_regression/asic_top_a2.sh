#!/bin/bash
# Chip-top simulation at TIA setting a2 (code 1, switches 010).
# verify_all.sh's stage() runs a script with no arguments, hence this wrapper;
# everything else is asic_top.sh.
exec bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/asic_top.sh" a2
