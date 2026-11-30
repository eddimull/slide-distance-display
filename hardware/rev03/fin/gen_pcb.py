"""Generate slidepod-fin.kicad_pcb (rev 0.3 ToF fin): a 2-layer flex with an FR4-stiffened
sensor area and a straight tail that folds once and plugs into J3 on the main board.
Placement and routing are fixed here (8 nets; no autorouter).

  SLIDEPOD_BOARD=rev03/fin SLIDEPOD_NAME=slidepod-fin tools/kicad.sh python3 gen_pcb.py

Frame: the flat flex seen from the sensor side (from the crossbar), origin at the sensor
centre. u = x_mount (across the slide), v = -(y_mount + 34.5) (down is +v).

  Stiffened area (FR4 on the back): u -5..5 x v -3.3..2.5 (the pocket's 10 x 5 mm fin plus
  a strip above it), and a tab u -5..2.4 x v -8.3..-3.3 that carries the tail's traces in.
  Tail: v -8.3..-3.8 (4.5 mm), from the tab's right edge to its end at u = 11.8, cut free of
  the sensor area by a 0.5 mm slit.

Assembled: the tail folds 90 degrees back (toward the brace) along u = 2.7, so it lies in
the 2 mm gap between the main board and the battery, at mount x = 2.7, and runs 9.1 mm
straight into J3 (main board x 6.65, y 11.95; its mouth is at mount z 32.45). The fold
axis is parallel to y, so each contact keeps its height: pin k sits at v = -7.8 + 0.5(k-1),
level with J3's pin k. Seen from the sensor side that order needs the contacts on the back
(B.Cu); the FH34SRJ has contacts top and bottom, so either face works in the connector.
The tail's traces run on B.Cu with its contacts, and cross the fold square to it.
"""
import os
import sys
import uuid

import pcbnew

sys.path.insert(0, "/work/tools")
import board as brd  # noqa: E402
import circuit  # noqa: E402

NS = uuid.UUID("6b1d6a52-6f0c-4f4e-9d1a-5e1c0d7a51de")
FPLIB = "/usr/share/kicad/footprints"
LOCAL = {"SlidePod": os.path.normpath(os.path.join(brd.DIR, "..", "slidepod.pretty"))}
OX, OY = 100.0, 100.0

FOLD_U = 2.7                    # fold line (mount x of the tail in the gap)
STIFF_U = 2.4                   # FR4 stiffener edge at the tab, just short of the fold
TAIL_V = (-8.3, -3.8)           # tail edges
PAD_TOP = -3.3                  # top of the sensor area right of the fold (0.5 mm slit)
TAIL_END = 11.8                 # 9.1 mm from the fold: 3.0 mm into J3's mouth
PI_FROM = TAIL_END - 4.0        # PI stiffener behind the contacts, ~1 mm out of the mouth
ROW = [-7.8 + 0.5 * k for k in range(8)]   # contact k+1 centre line


def mm(v):
    return pcbnew.FromMM(v)


def pt(u, v):
    return pcbnew.VECTOR2I(mm(OX + u), mm(OY + v))


def load_fp(spec):
    lib, name = spec.split(":")
    fp = pcbnew.FootprintLoad(LOCAL.get(lib, f"{FPLIB}/{lib}.pretty"), name)
    if fp is None:
        raise SystemExit(f"footprint not found: {spec}")
    fp.SetFPID(pcbnew.LIB_ID(lib, name))
    return fp


# part -> (u, v, rotation, back)
PLACE = {
    "U1": (0.0, 0.0, 0, False),
    "C1": (-3.5, -1.0, 90, False),    # 3V3 pad below (v -0.52), by pin 1
    "C3": (-3.5, 0.9, 270, False),    # 3V3 pad above (v 0.42), by pin 11
    "C2": (-3.5, -3.5, 90, False),    # 3V3 pad below (v -2.725)
}

# Tracks: (net, layer, width, [(u, v), ...]). Tail rows start at their contact (u 10.85).
C = TAIL_END - 0.95
F, B = "F", "B"
TRACKS = [
    # tail rows (B.Cu), each to its turn or via in the tab
    ("GND", B, 0.15, [(C, ROW[0]), (1.5, ROW[0])]),
    ("TOF_SCL", B, 0.15, [(C, ROW[1]), (-4.6, ROW[1]), (-4.6, 2.0), (-0.8, 2.0)]),
    ("TOF_XSHUT", B, 0.15, [(C, ROW[2]), (0.4, ROW[2])]),
    ("+3V3", B, 0.15, [(C, ROW[3]), (-0.5, ROW[3])]),
    ("+3V3", B, 0.15, [(C, ROW[4]), (-0.5, ROW[4])]),
    ("TOF_INT", B, 0.15, [(C, ROW[5]), (0.9, ROW[5]), (0.9, -2.35), (3.0, -2.35), (3.0, 0.8)]),
    ("TOF_SDA", B, 0.15, [(C, ROW[6]), (1.4, ROW[6]), (1.4, -2.95), (3.6, -2.95), (3.6, 2.0),
                          (0.0, 2.0)]),
    ("GND", B, 0.15, [(C, ROW[7]), (2.0, ROW[7])]),
    # sensor side
    ("TOF_XSHUT", F, 0.15, [(0.4, ROW[2]), (0.4, -2.65), (1.6, -1.45), (1.6, -0.8)]),
    ("+3V3", F, 0.25, [(-0.5, -6.05), (-2.6, -6.05), (-2.6, 0.8), (-1.6, 0.8)]),
    ("+3V3", F, 0.2, [(-1.6, -0.8), (-2.6, -0.8)]),
    ("+3V3", F, 0.2, [(-3.5, -0.52), (-2.6, -0.52)]),
    ("+3V3", F, 0.2, [(-3.5, 0.42), (-2.6, 0.42)]),
    ("+3V3", F, 0.2, [(-3.5, -2.725), (-2.6, -2.725)]),
    ("TOF_INT", F, 0.15, [(3.0, 0.8), (1.6, 0.8)]),
    ("TOF_SDA", F, 0.15, [(0.0, 2.0), (0.0, 0.8)]),
    ("TOF_SCL", F, 0.15, [(-0.8, 2.0), (-0.8, 0.8)]),
    ("GND", F, 0.2, [(-0.8, -0.8), (0.8, -0.8)]),
    ("GND", F, 0.2, [(0.0, -0.8), (0.0, 0.0)]),
    ("GND", F, 0.2, [(-1.6, 0.0), (1.6, 0.0)]),
    ("GND", F, 0.2, [(-3.5, -1.48), (-4.1, -1.48)]),
    ("GND", F, 0.2, [(-3.5, 1.38), (-4.1, 1.38)]),
    ("GND", F, 0.2, [(-3.5, -4.275), (-4.1, -4.275)]),
]
VIAS = [
    ("TOF_XSHUT", 0.4, ROW[2]), ("+3V3", -0.5, -6.05),
    ("TOF_INT", 3.0, 0.8), ("TOF_SDA", 0.0, 2.0), ("TOF_SCL", -0.8, 2.0),
    ("GND", 1.5, -7.78), ("GND", 2.0, ROW[7]), ("GND", 0.0, 0.0),
    ("GND", -4.1, -1.48), ("GND", -4.1, 1.38), ("GND", -4.1, -4.275),
    ("GND", 4.3, -2.6), ("GND", 4.3, 1.9), ("GND", -3.2, -6.7), ("GND", -1.0, -3.5),
]

RIGID = [(-5, 2.5), (-5, -8.3), (STIFF_U, -8.3), (STIFF_U, PAD_TOP), (5, PAD_TOP), (5, 2.5)]


def main():
    board = pcbnew.NewBoard(brd.f("kicad_pcb"))
    board.SetCopperLayerCount(2)
    ds = board.GetDesignSettings()
    ds.m_TrackMinWidth = mm(0.1)
    ds.m_MinClearance = mm(0.15)
    ds.m_ViasMinSize = mm(0.45)
    ds.m_MinThroughDrill = mm(0.2)
    ds.m_CopperEdgeClearance = mm(0.25)
    ds.SetBoardThickness(mm(0.12))
    default = ds.m_NetSettings.GetDefaultNetclass()
    default.SetTrackWidth(mm(0.15))
    default.SetClearance(mm(0.15))
    default.SetViaDiameter(mm(0.45))
    default.SetViaDrill(mm(0.2))
    board.SetLayerName(pcbnew.User_1, "User.1")
    board.SetLayerName(pcbnew.User_2, "User.2")

    def seg(layer, a, b, width=0.1):
        s = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_SEGMENT)
        s.SetStart(pt(*a))
        s.SetEnd(pt(*b))
        s.SetLayer(layer)
        s.SetWidth(mm(width))
        board.Add(s)

    def text(layer, s, u, v, size=0.5):
        t = pcbnew.PCB_TEXT(board)
        t.SetText(s)
        t.SetLayer(layer)
        t.SetPosition(pt(u, v))
        t.SetTextSize(pcbnew.VECTOR2I(mm(size), mm(size)))
        t.SetTextThickness(mm(size * 0.15))
        board.Add(t)

    def poly_lines(layer, pts, width=0.1):
        for a, b in zip(pts, pts[1:] + pts[:1]):
            seg(layer, a, b, width)

    # outline: sensor area + tab + tail, the slit ending in a 0.25 mm radius at the fold
    r = (PAD_TOP - TAIL_V[1]) / 2
    cu, cv = FOLD_U + r, (PAD_TOP + TAIL_V[1]) / 2
    outline = [(5, PAD_TOP), (5, 2.5), (-5, 2.5), (-5, TAIL_V[0]), (TAIL_END, TAIL_V[0]),
               (TAIL_END, TAIL_V[1]), (cu, TAIL_V[1])]
    for a, b in zip(outline, outline[1:]):
        seg(pcbnew.Edge_Cuts, a, b)
    arc = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_ARC)
    arc.SetArcGeometry(pt(cu, TAIL_V[1]), pt(FOLD_U, cv), pt(cu, PAD_TOP))
    arc.SetLayer(pcbnew.Edge_Cuts)
    arc.SetWidth(mm(0.1))
    board.Add(arc)
    seg(pcbnew.Edge_Cuts, (cu, PAD_TOP), (5, PAD_TOP))

    # stiffeners and the fold, on user layers (described in the order notes)
    poly_lines(pcbnew.User_1, RIGID)
    text(pcbnew.User_1, "FR4 stiffener 0.6 mm, back (B) side", -1.0, -7.3, 0.4)
    poly_lines(pcbnew.User_2, [(PI_FROM, TAIL_V[0]), (TAIL_END, TAIL_V[0]),
                               (TAIL_END, TAIL_V[1]), (PI_FROM, TAIL_V[1])])
    text(pcbnew.User_2, "PI stiffener, front (F) side: 0.30 mm total", PI_FROM + 2.0,
         TAIL_V[0] - 0.6, 0.35)
    seg(pcbnew.F_Fab, (FOLD_U, TAIL_V[0] - 0.8), (FOLD_U, TAIL_V[1] + 0.3), 0.05)
    text(pcbnew.F_Fab, "fold 90 deg, tail away from the sensor", FOLD_U + 3.2, TAIL_V[0] - 1.2,
         0.35)
    text(pcbnew.F_Fab, "SlidePod fin r0.3", -1.6, -4.6, 0.5)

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

    fps = {}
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
        for pad in fp.Pads():
            n = sch_net.get((p.ref, pad.GetNumber()))
            if n:
                pad.SetNet(net(n))
        board.Add(fp)
        fps[p.ref] = fp

    for ref, (u, v, rot, back) in PLACE.items():
        fp = fps[ref]
        if back:
            fp.SetLayerAndFlip(pcbnew.B_Cu)
        fp.SetPosition(pt(u, v))
        fp.SetOrientationDegrees(rot)

    def pad_uv(pad):
        q = pad.GetPosition()
        return round(pcbnew.ToMM(q.x) - OX, 3), round(pcbnew.ToMM(q.y) - OY, 3)

    # tail contacts on the back, pin k on ROW[k-1]: flip, then pick the rotation that fits
    j1 = fps["J1"]
    j1.SetLayerAndFlip(pcbnew.B_Cu)
    j1.SetAllowSolderMaskBridges(True)   # one coverlay window over all the contacts
    for rot in (0, 90, 180, 270):
        j1.SetOrientationDegrees(rot)
        j1.SetPosition(pt(0, 0))
        p1, p8 = pad_uv(j1.FindPadByNumber("1")), pad_uv(j1.FindPadByNumber("8"))
        if abs(p1[0] - p8[0]) < 0.01 and p8[1] - p1[1] > 3:
            j1.SetPosition(pt(C - p1[0], ROW[0] - p1[1]))
            break
    else:
        raise SystemExit("no J1 rotation puts pin 1 above pin 8")
    for k in range(1, 9):
        u, v = pad_uv(j1.FindPadByNumber(str(k)))
        assert abs(u - C) < 0.01 and abs(v - ROW[k - 1]) < 0.01, (k, u, v)

    for ref in ("C1", "C2", "C3"):   # the 3V3 pad must be where the routing expects it
        u, v = pad_uv(fps[ref].FindPadByNumber("1"))
        assert any(abs(u - a) < 0.01 and abs(v - b) < 0.01 for _, _, _, pts in TRACKS
                   for a, b in pts), (ref, u, v)

    for fp in fps.values():
        ref = fp.Reference()
        ref.SetLayer(pcbnew.B_Fab if fp.IsFlipped() else pcbnew.F_Fab)
        ref.SetTextSize(pcbnew.VECTOR2I(mm(0.4), mm(0.4)))
        ref.SetTextThickness(mm(0.06))
        ref.SetPosition(fp.GetPosition())
        fp.Value().SetLayer(pcbnew.B_Fab if fp.IsFlipped() else pcbnew.F_Fab)
        fp.Value().SetVisible(False)

    for name, layer, width, pts in TRACKS:
        for a, b in zip(pts, pts[1:]):
            t = pcbnew.PCB_TRACK(board)
            t.SetStart(pt(*a))
            t.SetEnd(pt(*b))
            t.SetWidth(mm(width))
            t.SetLayer(pcbnew.F_Cu if layer == F else pcbnew.B_Cu)
            t.SetNet(net(name))
            board.Add(t)
    for name, u, v in VIAS:
        via = pcbnew.PCB_VIA(board)
        via.SetPosition(pt(u, v))
        via.SetWidth(mm(0.45))
        via.SetDrill(mm(0.2))
        via.SetNet(net(name))
        board.Add(via)

    # ground on both faces of the stiffened area only; the tail stays bare to bend
    for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
        z = pcbnew.ZONE(board)
        z.SetLayer(layer)
        z.SetNet(net("GND"))
        z.SetLocalClearance(mm(0.2))
        z.SetMinThickness(mm(0.15))
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
        z.SetThermalReliefGap(mm(0.2))
        z.SetThermalReliefSpokeWidth(mm(0.2))
        z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
        ol = z.Outline()
        ol.NewOutline()
        for u, v in RIGID:
            ol.Append(mm(OX + u), mm(OY + v))
        board.Add(z)

    out = brd.f("kicad_pcb")
    board.BuildConnectivity()
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.Save(out)
    board = pcbnew.LoadBoard(out)
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.Save(out)
    print(f"wrote {brd.NAME}.kicad_pcb: {len(fps)} footprints, {len(nets)} nets")


if __name__ == "__main__":
    main()
