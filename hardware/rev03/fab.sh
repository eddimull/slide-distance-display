#!/bin/sh
# JLCPCB files for both rev 0.3 boards: <board>/fab/ gets Gerbers + drill (zipped), the
# position file, and the JLC BOM and CPL (tools/export_jlc.py). Run after a clean DRC.
set -e
HW="$(cd "$(dirname "$0")/.." && pwd)"
cd "$HW"
export MSYS_NO_PATHCONV=1
K=tools/kicad.sh
TECH=F.Paste,B.Paste,F.Silkscreen,B.Silkscreen,F.Mask,B.Mask,Edge.Cuts
for B in main fin; do
  export SLIDEPOD_BOARD=rev03/$B SLIDEPOD_NAME=slidepod-$B
  N=$SLIDEPOD_NAME
  if [ $B = main ]; then CU=F.Cu,In1.Cu,In2.Cu,B.Cu; EXTRA=""; else CU=F.Cu,B.Cu; EXTRA=,User.1,User.2; fi
  rm -rf rev03/$B/fab/gerbers && mkdir -p rev03/$B/fab/gerbers
  $K kicad-cli pcb export gerbers --layers $CU,$TECH$EXTRA --subtract-soldermask \
     -o fab/gerbers/ $N.kicad_pcb >/dev/null
  $K kicad-cli pcb export drill --format excellon --excellon-separate-th \
     -o fab/gerbers/ $N.kicad_pcb >/dev/null
  $K kicad-cli pcb export pos --format csv --units mm --side both --exclude-dnp \
     -o fab/$N-pos.csv $N.kicad_pcb >/dev/null
  $K python3 /work/tools/export_jlc.py
  (cd rev03/$B/fab/gerbers && rm -f ../$N-gerbers.zip && python -m zipfile -c ../$N-gerbers.zip *)
  echo "$B: $(ls rev03/$B/fab/gerbers | wc -l) Gerber/drill files"
done
