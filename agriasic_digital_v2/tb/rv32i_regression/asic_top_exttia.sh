#!/bin/bash
# Chip-top simulation with the on-die TIA dead and an external one on VIN_T.
# verify_all.sh's stage() runs a script with no arguments, hence this wrapper;
# everything else is asic_top.sh.
exec bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/asic_top.sh" exttia
