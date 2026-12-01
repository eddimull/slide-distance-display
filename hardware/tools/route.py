"""Freerouting round trip.

  python3 tools/route.py export   -> slidepod.dsn (In1.Cu GND plane kept, and In2.Cu +3V3 plane if
                                     stackup.IN2_PLANE; the routing layers' pours removed; vias kept EDGE_VIA mm off the board edge)
  java -jar freerouting.jar -de slidepod.dsn -do slidepod.ses ...
  python3 tools/route.py import   -> imports slidepod.ses into slidepod.kicad_pcb, refills all pours
"""
import re
import sys

import pcbnew
import sys
sys.path.insert(0, "/work/tools")
import board  # noqa: E402

from stackup import IN2_PLANE

PCB = board.f("kicad_pcb")
SES = board.f("ses")
EDGE_VIA = 0.55   # board-edge clearance 0.3 + via radius 0.225
EDGE_TRACK = 0.45  # board-edge clearance 0.3 + half the widest routed track (0.3)


def export():
    b = pcbnew.LoadBoard(PCB)
    edges = [d.GetBoundingBox() for d in b.GetDrawings() if d.GetLayer() == pcbnew.Edge_Cuts]
    b.SetLayerType(pcbnew.In1_Cu, pcbnew.LT_POWER)
    b.SetLayerType(pcbnew.In2_Cu, pcbnew.LT_POWER if IN2_PLANE else pcbnew.LT_SIGNAL)
    planes = (pcbnew.In1_Cu, pcbnew.In2_Cu) if IN2_PLANE else (pcbnew.In1_Cu,)
    for z in list(b.Zones()):
        if not z.GetIsRuleArea() and z.GetLayer() not in planes:
            b.Remove(z)
    # Freerouting ignores the board-edge clearance for vias: add a via-only keep-out frame.
    x0, y0 = min(r.GetLeft() for r in edges), min(r.GetTop() for r in edges)
    x1, y1 = max(r.GetRight() for r in edges), max(r.GetBottom() for r in edges)
    # It can also run a track under the 0.3 mm edge clearance (it did along the rev 0.3 main
    # board's top edge, where no pads sit near the edge): a track-only strip there.
    frames = [(x0, y0, x1, y0 + pcbnew.FromMM(EDGE_VIA), False)]
    for x0_, y0_, x1_, y1_ in ((x0, y1 - pcbnew.FromMM(EDGE_VIA), x1, y1),
                               (x0, y0, x0 + pcbnew.FromMM(EDGE_VIA), y1),
                               (x1 - pcbnew.FromMM(EDGE_VIA), y0, x1, y1)):
        frames.append((x0_, y0_, x1_, y1_, False))
    frames.append((x0, y0, x1, y0 + pcbnew.FromMM(EDGE_TRACK), True))
    for rx0, ry0, rx1, ry1, tracks in frames:
        k = pcbnew.ZONE(b)
        k.SetIsRuleArea(True)
        k.SetLayerSet(pcbnew.LSET.AllCuMask())
        k.SetDoNotAllowVias(not tracks)
        k.SetDoNotAllowTracks(tracks)
        k.SetDoNotAllowZoneFills(False)
        k.SetDoNotAllowPads(False)
        k.SetDoNotAllowFootprints(False)
        for x, y in ((rx0, ry0), (rx1, ry0), (rx1, ry1), (rx0, ry1)):
            k.AppendCorner(pcbnew.VECTOR2I(x, y), -1)
        b.Add(k)
    pcbnew.ZONE_FILLER(b).Fill(b.Zones())
    ok = pcbnew.ExportSpecctraDSN(b, board.f("dsn"))
    print(f"exported {board.NAME}.dsn" if ok else "DSN export FAILED")


def import_(lock=False):
    b = pcbnew.LoadBoard(PCB)
    b.SetLayerType(pcbnew.In1_Cu, pcbnew.LT_POWER)
    b.SetLayerType(pcbnew.In2_Cu, pcbnew.LT_POWER if IN2_PLANE else pcbnew.LT_MIXED)
    # Freerouting lists footprints without a library id (the NPTH tooling holes) under
    # "(component " with an empty name, which KiCad's SES parser rejects: drop that block.
    ses = open(SES).read()
    ses = re.sub(r"\(component \n(\s*\(place [^\n]*\n)+\s*\)\n\s*", "", ses)
    # cleaned copy in /tmp: the Freerouting container may have written SES as root
    open("/tmp/slidepod.ses", "w").write(ses)
    ok = pcbnew.ImportSpecctraSES(b, "/tmp/slidepod.ses")
    if not ok:
        raise SystemExit("SES import FAILED")
    if lock:
        for t in b.GetTracks():
            t.SetLocked(True)
    pcbnew.ZONE_FILLER(b).Fill(b.Zones())
    b.Save(PCB)
    print(f"imported: {len(b.GetTracks())} tracks/vias" + (" (all locked)" if lock else ""))


if __name__ == "__main__":
    {"export": export, "import": import_, "import-lock": lambda: import_(lock=True)}[sys.argv[1]]()
