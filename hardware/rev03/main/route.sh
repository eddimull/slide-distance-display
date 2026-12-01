#!/bin/sh
# rev 0.3 main board: placement -> fan-out -> Freerouting -> finish -> stitch -> DRC.
# Run from anywhere in Git Bash or a POSIX shell (needs docker). Regenerating discards routing.
set -e
HW="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HW"
export MSYS_NO_PATHCONV=1 SLIDEPOD_BOARD=rev03/main SLIDEPOD_NAME=slidepod-main
K=tools/kicad.sh
B=rev03/main
rm -f $B/$SLIDEPOD_NAME.kicad_pcb $B/$SLIDEPOD_NAME.ses
$K python3 gen_pcb.py
$K python3 /work/tools/stitch.py fanout
$K python3 /work/tools/route.py export || true      # pcbnew may segfault on exit after writing
test -f $B/$SLIDEPOD_NAME.dsn
# Freerouting 2.1 needs Java 21; the host has 8. Git Bash needs the Windows path for -v.
W="$( (pwd -W) 2>/dev/null || pwd)"
docker run --rm --name fr-main -v "$W":/work -w /work/$B eclipse-temurin:21-jre \
  java -jar /work/.tools/freerouting.jar --gui.enabled=false \
  -de $SLIDEPOD_NAME.dsn -do $SLIDEPOD_NAME.ses -inc GND -mp 40 > $B/freerouting.log 2>&1
grep -o "([0-9]* unrouted)" $B/freerouting.log | tail -1
$K python3 /work/tools/route.py import
$K python3 /work/tools/finish_route.py | tail -1
$K python3 /work/tools/stitch.py finish | tail -1
$K kicad-cli pcb drc --severity-all --schematic-parity -o drc.rpt $SLIDEPOD_NAME.kicad_pcb | tail -3
grep -E "^\[" $B/drc.rpt | sed 's/\].*/]/' | sort | uniq -c
