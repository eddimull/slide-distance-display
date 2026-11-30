#!/bin/sh
# rev 0.3 fin flex: schematic -> netlist -> ERC -> net check -> PCB (placed and routed) -> DRC.
# Run from anywhere in Git Bash or a POSIX shell (needs docker).
set -e
HW="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HW"
export MSYS_NO_PATHCONV=1 SLIDEPOD_BOARD=rev03/fin SLIDEPOD_NAME=slidepod-fin
K=tools/kicad.sh
$K python3 /work/tools/gen_sch.py
$K kicad-cli sch export netlist -o $SLIDEPOD_NAME.net $SLIDEPOD_NAME.kicad_sch
$K kicad-cli sch erc --severity-all -o erc.rpt $SLIDEPOD_NAME.kicad_sch | tail -1
$K python3 /work/tools/check_net.py | tail -1
$K python3 gen_pcb.py
$K kicad-cli pcb drc --severity-all --schematic-parity -o drc.rpt $SLIDEPOD_NAME.kicad_pcb | tail -3
