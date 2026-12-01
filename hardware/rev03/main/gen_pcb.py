"""Generate slidepod-main.kicad_pcb (rev 0.3 main board) from circuit.py: outline, 4-layer
stackup, placed footprints, nets, net classes and ground pours. Routing is left to
Freerouting (tools/route.py) and the clean-up tools.

  SLIDEPOD_BOARD=rev03/main SLIDEPOD_NAME=slidepod-main tools/kicad.sh python3 gen_pcb.py

Board frame (KiCad, front view = the open face of the tray, y grows downward), 36 x 20 mm:
  x = 0   front edge, toward the sensor / outer crossbar (mount z = 37.45)
  x = 36  back edge, against the brace (mount z = 1.45);  x_board = 37.45 - z_mount
  y = 0   top edge, toward the lead-pipe tube (mount y = -16.5); y_board = -16.5 - y_mount
F.Cu faces the tray's open side (+X in the mount); B.Cu faces the battery, 2 mm away.

Front: the module with its antenna on the front edge, the USB-C (mouth down, out of the
bottom wall), the side-push button on the top edge and the LEDs (seen through the open
side). Back: everything else, inside the mount's ledge (the board rests on a 1.2 mm ledge
round its back face) and behind the antenna keep-out, plus J3 for the fin's flex tail
(mouth forward, toward the fin) and the battery pads at the back edge.

Placement: ANCHORS / BACK_ANCHORS are fixed; every other part is packed on the back by a
spiral search from a target point (explicit, or the centroid of the placed pads it shares a
signal net with) to the nearest spot where its courtyard collides with nothing.
"""
import math
import os
import sys
import uuid

import pcbnew

sys.path.insert(0, "/work/tools")
import board as brd  # noqa: E402
import circuit  # noqa: E402
from stackup import IN2_PLANE  # noqa: E402

NS = uuid.UUID("6b1d6a52-6f0c-4f4e-9d1a-5e1c0d7a51de")
FPLIB = "/usr/share/kicad/footprints"
LOCAL = {"SlidePod": os.path.normpath(os.path.join(brd.DIR, "..", "slidepod.pretty"))}
W, H = 36.0, 20.0
OX, OY = 100.0, 100.0
EDGE = 0.4                 # courtyard-to-edge margin, front
GAP = 0.15                 # extra courtyard spacing between packed parts
ANT_X = 4.7                # antenna keep-out: x < ANT_X on every layer (module rule area ends at 4.6)
# Back parts stay inside the mount's ledge (cavity = board inset 0.95 mm) with some margin.
BACK_BOX = (ANT_X, 1.2, W - 1.2, H - 1.2)

MOD_X, MOD_Y = 9.85, 8.95  # module centre: antenna flush with the front edge, top edge 1.2 below the board's
ANCHORS = {
    "U1": (MOD_X, MOD_Y, 90),     # rotated 90: antenna toward -x (front edge)
    "J1": (29.95, 15.8, 0),       # USB-C, mouth down; mount USB_Z = 7.5 -> x = 29.95
    # side-push button: stem tip on the top edge (the flat mount's bell side), pressed through
    # a pin in the mount's side wall at z = 40.05 - 32.0 = 8.05; pegs clear of BT1 on the back
    "SW1": (32.0, 2.1, 0),
    "LED1": (22.2, 7.9, 0),       # status LEDs in a row under the switch, seen through the open side
    "LED2": (25.2, 7.9, 0),       # (3 mm pitch: the 0603 courtyard is 2.9 mm long)
    "LED3": (28.2, 7.9, 0),
    "D3": (33.6, 7.9, 0),         # charge LED, by the USB-C
}
# Back anchors: ref -> (x, y, rotation or mouth direction)
BACK_ANCHORS = {
    # Fin connector: mouth toward the front edge, its front face on the antenna keep-out line;
    # the flex runs forward from it in the 2 mm gap, over the antenna corner, to the fin.
    # y = 10 (the board's centre line) puts the tail level with the fin's sensor, so the
    # sensor sits on the board's centre line too (rev03/fin/gen_pcb.py), and the flat mount
    # centres the pod under the tube.
    "J3": (ANT_X + 1.95, 10.0, "-x"),
    # Battery pads at the back edge, long side along y; the cell's leads leave its back end.
    "BT1": (W - 2.35, 4.0, 0),
    "BT2": (W - 2.35, 8.4, 0),
}
FLEX = (0.0, BACK_ANCHORS["J3"][1] - 2.6, ANT_X, BACK_ANCHORS["J3"][1] + 2.6)  # flex path, back

TARGETS = {
    # power, behind the switch and the USB-C
    "U3": (29.0, 6.5), "U4": (22.5, 4.0), "Q1": (25.0, 9.5), "D2": (29.0, 10.0),
    "C1": ("pad", "U3", "4"), "C2": ("pad", "U3", "3"),
    "C3": ("pad", "U4", "1"), "C4": ("pad", "U4", "5"),
    "R5": ("pad", "Q1", "1"),
    # USB ESD between the USB-C and the module's USB pins (back column, y 8-9)
    "U6": (23.0, 11.0),
    # module decoupling at its 3V3 pin (bottom row, x 8.15)
    "C6": ("pad", "U1", "3"), "C7": ("pad", "U1", "3"), "C8": ("pad", "U1", "3"),
    # IMU under the module's bottom row, by its pins (IO6-8, x 14-16)
    "U7": (15.5, 14.0),
    "C17": ("pad", "U7", "8"), "C18": ("pad", "U7", "5"),
    # ToF pull-ups between J3 and the module's ToF pins (IO1-5, x 10-13)
    "R15": (11.0, 13.5), "R16": (11.0, 12.5), "R17": (12.0, 13.5), "R18": (12.0, 12.5),
    "C10": ("pad", "J3", "4"),
    # LED resistors by the module's LED pins (back column, x 19.4, y 7-11)
    "R12": (21.0, 7.0), "R13": (21.0, 9.0), "R14": (21.0, 10.5),
    # battery-sense divider at IO2 (bottom row, x 10.7)
    "R6": ("pad", "R7", "1"),
    # test pads by the top row: EN, BOOT recovery pads and UART
    "TP8": (7.0, 3.5), "TP4": (7.0, 6.0), "TP9": (9.5, 6.0),
    "TP6": (11.5, 6.0), "TP7": (13.5, 6.0),
    "TP1": (15.5, 4.0), "TP2": (17.5, 4.0), "TP3": (19.5, 3.0),
}
ORDER_FIRST = ["U3", "U4", "U6", "U7", "Q1", "D2", "R7", "TP4", "TP8", "TP9", "TP6", "TP7"]
GLOBAL_NETS = {"GND", "+3V3"}
POWER_NETS = ["VBUS", "VBAT", "VSYS", "+3V3"]

# NPTH tooling holes for JLC assembly, clear of parts on both faces.
TOOLING = [(20.9, 1.4), (35.2, 11.0), (22.2, 18.6)]   # none in the antenna keep-out
RESERVED = [(0, 0, W, 0.9)]                     # front: the tray's top lip
RESERVED_BACK = [FLEX] + [(x - 1.0, y - 1.0, x + 1.0, y + 1.0) for x, y in TOOLING]
THROUGH = ["J1", "SW1"]    # front parts with holes: their holes block the back


def mm(v):
    return pcbnew.FromMM(v)


def pt(x, y):
    return pcbnew.VECTOR2I(mm(OX + x), mm(OY + y))


def to_board(v):
    return pcbnew.ToMM(v.x) - OX, pcbnew.ToMM(v.y) - OY


def courtyard(fp):
    cy = fp.GetCourtyard(pcbnew.B_CrtYd if fp.IsFlipped() else pcbnew.F_CrtYd)
    if cy.OutlineCount() == 0:
        bb = fp.GetBoundingBox(False)
        cy = pcbnew.SHAPE_POLY_SET()
        cy.NewOutline()
        for x, y in ((bb.GetLeft(), bb.GetTop()), (bb.GetRight(), bb.GetTop()),
                     (bb.GetRight(), bb.GetBottom()), (bb.GetLeft(), bb.GetBottom())):
            cy.Append(x, y)
    return cy


def bbox_mm(poly):
    b = poly.BBox()
    return (pcbnew.ToMM(b.GetLeft()) - OX, pcbnew.ToMM(b.GetTop()) - OY,
            pcbnew.ToMM(b.GetRight()) - OX, pcbnew.ToMM(b.GetBottom()) - OY)


def rect_overlap(a, b, gap=0.0):
    return not (a[2] + gap <= b[0] or b[2] + gap <= a[0] or a[3] + gap <= b[1] or b[3] + gap <= a[1])


def load_fp(spec):
    lib, name = spec.split(":")
    path = LOCAL.get(lib, f"{FPLIB}/{lib}.pretty")
    fp = pcbnew.FootprintLoad(path, name)
    if fp is None:
        raise SystemExit(f"footprint not found: {spec} in {path}")
    fp.SetFPID(pcbnew.LIB_ID(lib, name))
    return fp


def main():
    board = pcbnew.NewBoard(brd.f("kicad_pcb"))
    board.SetCopperLayerCount(4)
    ds = board.GetDesignSettings()
    ds.m_TrackMinWidth = mm(0.127)
    ds.m_MinClearance = mm(0.127)
    ds.m_ViasMinSize = mm(0.45)
    ds.m_MinThroughDrill = mm(0.2)
    ds.m_CopperEdgeClearance = mm(0.3)
    ds.SetBoardThickness(mm(1.0))

    nc = ds.m_NetSettings
    default = nc.GetDefaultNetclass()
    default.SetTrackWidth(mm(0.15))
    default.SetClearance(mm(0.15))
    default.SetViaDiameter(mm(0.45))
    default.SetViaDrill(mm(0.2))
    for name, width, pattern in (("Power", 0.25, POWER_NETS), ("GND", 0.4, ["GND"]),
                                 ("USB", 0.2, ["USB_D*"])):
        c = pcbnew.NETCLASS(name)
        c.SetTrackWidth(mm(width))
        c.SetClearance(mm(0.15))
        c.SetViaDiameter(mm(0.45))
        c.SetViaDrill(mm(0.2))
        nc.SetNetclass(name, c)
        for n in pattern:
            nc.SetNetclassPatternAssignment(n, name)

    rect = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_RECT)
    rect.SetStart(pt(0, 0))
    rect.SetEnd(pt(W, H))
    rect.SetLayer(pcbnew.Edge_Cuts)
    rect.SetWidth(mm(0.1))
    board.Add(rect)

    for th_i, (tx, ty) in enumerate(TOOLING, 1):
        th = pcbnew.FOOTPRINT(board)
        th.SetReference(f"TH{th_i}")
        th.SetPosition(pt(tx, ty))
        th.SetExcludedFromBOM(True)
        th.SetExcludedFromPosFiles(True)
        pad = pcbnew.PAD(th)
        pad.SetShape(pcbnew.PAD_SHAPE_CIRCLE)
        pad.SetAttribute(pcbnew.PAD_ATTRIB_NPTH)
        pad.SetDrillShape(pcbnew.PAD_DRILL_SHAPE_CIRCLE)
        pad.SetDrillSize(pcbnew.VECTOR2I(mm(1.0), mm(1.0)))
        pad.SetSize(pcbnew.VECTOR2I(mm(1.0), mm(1.0)))
        pad.SetPosition(pt(tx, ty))
        pad.SetNumber("")
        th.Add(pad)
        th.Reference().SetLayer(pcbnew.F_Fab)       # no silk on the hole
        board.Add(th)

    nets = {}

    def net(name):
        if name not in nets:
            ni = pcbnew.NETINFO_ITEM(board, name)
            board.Add(ni)
            nets[name] = ni
        return nets[name]

    from sexp import parse, find, find_all
    netlist = parse(open(brd.f("net")).read())
    sch_net = {}
    for n in find_all(find(netlist, "nets"), "net"):
        for node in find_all(n, "node"):
            sch_net[(find(node, "ref")[1], find(node, "pin")[1])] = find(n, "name")[1]

    fps, parts = {}, {p.ref: p for p in circuit.PARTS}
    for p in circuit.PARTS:
        fp = load_fp(p.footprint)
        fp.SetReference(p.ref)
        fp.SetValue(p.value)
        fp.SetPath(pcbnew.KIID_PATH("/" + str(uuid.uuid5(NS, f"sym/{p.ref}"))))
        fp.SetSheetfile(f"{brd.NAME}.kicad_sch")
        fp.SetSheetname("")
        for fname, ftext in (("LCSC", p.lcsc), ("Note", p.note)):
            if ftext:
                f = pcbnew.PCB_FIELD(fp, pcbnew.FIELD_T_USER, fname)
                f.SetText(ftext)
                f.SetVisible(False)
                f.SetLayer(pcbnew.F_Fab)
                fp.Add(f)
        if p.dnp:
            fp.SetDNP(True)
        if p.lib_id == "Connector:TestPoint":   # match the symbol: not in the BOM or the CPL
            fp.SetExcludedFromBOM(True)
            fp.SetExcludedFromPosFiles(True)
        ref = fp.Reference()
        ref.SetLayer(pcbnew.F_Fab)
        ref.SetTextSize(pcbnew.VECTOR2I(mm(0.5), mm(0.5)))
        ref.SetTextThickness(mm(0.08))
        fp.Value().SetLayer(pcbnew.F_Fab)
        fp.Value().SetVisible(False)
        for pad in fp.Pads():
            n = sch_net.get((p.ref, pad.GetNumber()))
            if n:
                pad.SetNet(net(n))
            if n == "GND" and pad.GetAttribute() == pcbnew.PAD_ATTRIB_PTH:
                # plated GND holes (USB-C shield): solid to the pours, not thermal spokes that
                # the routing can cut down to a stranded island
                pad.SetLocalZoneConnection(pcbnew.ZONE_CONNECTION_FULL)
        board.Add(fp)
        fps[p.ref] = fp

    placed, placed_back = [], []

    def collides(ref, poly, bb, back=False):
        if back:
            x0, y0, x1, y1 = BACK_BOX
            if bb[0] < x0 or bb[1] < y0 or bb[2] > x1 or bb[3] > y1:
                return True
        elif bb[0] < EDGE or bb[1] < EDGE or bb[2] > W - EDGE or bb[3] > H - EDGE:
            return True
        for r in (RESERVED_BACK if back else RESERVED):
            if rect_overlap(bb, r):
                return True
        for oref, obb, opoly in (placed_back if back else placed):
            if rect_overlap(bb, obb, GAP):
                return True
        return False

    def commit(ref):
        fp = fps[ref]
        poly = courtyard(fp)
        (placed_back if fp.IsFlipped() else placed).append((ref, bbox_mm(poly), poly))

    for ref, (x, y, r) in ANCHORS.items():
        fps[ref].SetPosition(pt(x, y))
        fps[ref].SetOrientationDegrees(r)
        commit(ref)
        if ref in THROUGH:   # only the holes block the back
            for pad in fps[ref].Pads():
                if pad.HasHole():
                    cx, cy = to_board(pad.GetPosition())
                    s = max(pcbnew.ToMM(pad.GetSize().x), pcbnew.ToMM(pad.GetSize().y)) / 2 + 0.3
                    RESERVED_BACK.append((cx - s, cy - s, cx + s, cy + s))

    def mouth_dir(fp):
        sig = [p.GetPosition() for p in fp.Pads() if p.GetNumber() not in ("MP", "")]
        mp = [p.GetPosition() for p in fp.Pads() if p.GetNumber() == "MP"]
        sx = sum(p.x for p in sig) / len(sig); sy = sum(p.y for p in sig) / len(sig)
        mx = sum(p.x for p in mp) / len(mp); my = sum(p.y for p in mp) / len(mp)
        return mx - sx, my - sy

    want = {"-x": (-1, 0), "+x": (1, 0), "-y": (0, -1), "+y": (0, 1)}
    for ref, (x, y, d) in BACK_ANCHORS.items():
        fp = fps[ref]
        fp.SetLayerAndFlip(pcbnew.B_Cu)
        fp.SetPosition(pt(x, y))
        if isinstance(d, str):
            best = None
            for rot in (0, 90, 180, 270):
                fp.SetOrientationDegrees(rot)
                dx, dy = mouth_dir(fp)
                score = dx * want[d][0] + dy * want[d][1]
                if best is None or score > best[0]:
                    best = (score, rot)
            fp.SetOrientationDegrees(best[1])
        else:
            fp.SetOrientationDegrees(d)
        commit(ref)

    def target_of(ref):
        t = TARGETS.get(ref)
        if isinstance(t, tuple) and t and t[0] == "pad":
            return to_board(fps[t[1]].FindPadByNumber(t[2]).GetPosition())
        if t:
            return t
        mynets = {n for n in parts[ref].pins.values() if n not in GLOBAL_NETS}
        pts = []
        for oref in {p[0] for p in placed + placed_back}:
            for pad in fps[oref].Pads():
                if pad.GetNetname() in mynets:
                    pts.append(to_board(pad.GetPosition()))
        if not pts:
            return W / 2, H / 2
        return sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts)

    rest = [p.ref for p in circuit.PARTS if p.ref not in ANCHORS and p.ref not in BACK_ANCHORS]
    rest = [r for r in ORDER_FIRST if r in rest] + [r for r in rest if r not in ORDER_FIRST]
    failed = []
    for ref in rest:
        fp = fps[ref]
        fp.SetLayerAndFlip(pcbnew.B_Cu)
        tx, ty = target_of(ref)
        done = False
        step = 0.25
        for ring in range(0, 160):
            rad = ring * step
            n = max(1, int(2 * math.pi * rad / step))
            for k in range(n):
                a = 2 * math.pi * k / n
                x, y = tx + rad * math.cos(a), ty + rad * math.sin(a)
                for rot in (0, 90):
                    fp.SetPosition(pt(x, y))
                    fp.SetOrientationDegrees(rot)
                    poly = courtyard(fp)
                    if not collides(ref, poly, bbox_mm(poly), back=True):
                        commit(ref)
                        done = True
                        break
                if done:
                    break
            if done:
                break
        if not done:
            failed.append(ref)
            fp.SetPosition(pt(W + 5, 5 + 3 * len(failed)))

    for fp in fps.values():
        fp.Reference().SetPosition(fp.GetPosition())
        fp.Reference().SetTextAngleDegrees(0)

    board.SetLayerType(pcbnew.In1_Cu, pcbnew.LT_POWER)
    board.SetLayerType(pcbnew.In2_Cu, pcbnew.LT_POWER if IN2_PLANE else pcbnew.LT_MIXED)
    for layer, zone_net in ((pcbnew.In1_Cu, "GND"), (pcbnew.In2_Cu, "+3V3"),
                            (pcbnew.F_Cu, "GND"), (pcbnew.B_Cu, "GND")):
        z = pcbnew.ZONE(board)
        z.SetLayer(layer)
        z.SetNet(net(zone_net))
        z.SetLocalClearance(mm(0.25))
        z.SetMinThickness(mm(0.2))
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
        z.SetThermalReliefGap(mm(0.2))
        z.SetThermalReliefSpokeWidth(mm(0.25))
        ol = z.Outline()
        ol.NewOutline()
        for x, y in ((0, 0), (W, 0), (W, H), (0, H)):
            ol.Append(mm(OX + x), mm(OY + y))
        board.Add(z)

    # Full-height antenna keep-out on every layer (the module's own rule area covers it too).
    ka = pcbnew.ZONE(board)
    ka.SetIsRuleArea(True)
    ka.SetLayerSet(pcbnew.LSET.AllCuMask())
    ka.SetDoNotAllowTracks(True)
    ka.SetDoNotAllowVias(True)
    ka.SetDoNotAllowZoneFills(True)
    ka.SetDoNotAllowPads(False)
    ka.SetDoNotAllowFootprints(False)
    ka.SetZoneName("antenna keep-out")
    ol = ka.Outline()
    ol.NewOutline()
    for x, y in ((0, 0), (ANT_X - 0.1, 0), (ANT_X - 0.1, H), (0, H)):
        ol.Append(mm(OX + x), mm(OY + y))
    board.Add(ka)

    out = brd.f("kicad_pcb")
    board.BuildConnectivity()
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.BuildConnectivity()
    board.Save(out)
    board = pcbnew.LoadBoard(out)
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.Save(out)
    print(f"wrote {brd.NAME}.kicad_pcb ({W}x{H} mm): {len(fps)} footprints, {len(nets)} nets; "
          f"could not place: {failed}")


if __name__ == "__main__":
    main()
