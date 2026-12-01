"""Generate slidepod-fin.kicad_pcb (rev 0.3 ToF fin): a 2-layer flex with an FR4-stiffened
sensor area and a straight tail that folds once and plugs into J3 on the main board.
Placement and routing are fixed here (8 nets; no autorouter).

  SLIDEPOD_BOARD=rev03/fin SLIDEPOD_NAME=slidepod-fin tools/kicad.sh python3 gen_pcb.py

Frame: the flat flex seen from the sensor side (from the crossbar), origin at the sensor
centre line. u = the main board's normal (toward its parts face; rev03 upright mount: x_mount,
the sensor at u = SU = -1.0, the fold at 2.7),
v = along the board's height, down (toward its bottom edge, the USB-C side).

  Stiffened area (FR4 on the back): u -4.4..2.4 x v -5.5..3.0: the sensor (turned so its
  long side runs along v), its three capacitors above it, and the tail's vias.
  Tail: v -2.25..2.25 (4.5 mm, centred on the sensor), straight out of the stiffened
  area's +u side to its end at u = 11.8, with 0.25 mm radii at the inside corners.

Assembled: the tail folds 90 degrees back (toward the brace) along u = 2.7, so it lies in
the 2 mm gap between the main board and the battery, and runs 9.1 mm straight into J3
(main board x 6.65, y 10.0, the board's centre line). The fold axis is parallel to v, so
each contact keeps its height: pin k sits at v = -1.75 + 0.5(k-1), level with J3's pin k,
and the sensor sits on the board's centre line. Seen from the sensor side that order needs
the contacts on the back (B.Cu); the FH34SRJ has contacts top and bottom, so either face
works in the connector. The tail's traces run on B.Cu with its contacts, square to the
fold; SCL, INT and SDA carry on under the sensor to vias on its far side.

First fin (ordered 2026-11-30, not built): the tail left a tab 6 mm above the sensor, so the
sensor sat 2 mm from the board's bottom edge; in the flat mount that pushed the pod 8 mm off
the tube's centre.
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
STIFF_U = 2.4                   # FR4 stiffener edge, just short of the fold
TAIL_V = (-2.25, 2.25)          # tail edges: centred on the sensor
CORNER_R = 0.25                 # inside corners where the tail leaves the stiffened area
TAIL_END = 11.8                 # 9.1 mm from the fold: 3.0 mm into J3's mouth
PI_FROM = TAIL_END - 4.0        # PI stiffener behind the contacts, ~1 mm out of the mouth
ROW = [-1.75 + 0.5 * k for k in range(8)]   # contact k+1 centre line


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


# part -> (u, v, rotation, back). The sensor is turned 270 deg (long axis along v) and sits
# 1 mm toward -u, leaving a 2.2 mm strip before the fold for the tail's vias.
SU = -1.0
PLACE = {
    "U1": (SU, 0.0, 270, False),
    "C1": (-0.2, -3.68, 90, False),   # 3V3 pad below (v -3.2), on the line from pin 1
    "C3": (-1.8, -3.68, 90, False),   # 3V3 pad below (v -3.2), on the line from pin 11
    "C2": (-3.4, -3.975, 90, False),  # 3V3 pad below (v -3.2)
}
# U1 pads (turned 270, centre SU): right column u -0.2: 1 3V3 (v -1.6), 2-4 GND (-0.8, 0,
# 0.8), 5 XSHUT (1.6); left column u -1.8: 11 3V3 (-1.6), 10 SCL (-0.8), 9 SDA (0),
# 8 DNC (0.8), 7 INT (1.6); 12 GND (SU, -1.6), 6 GND (SU, 1.6).

# Tracks: (net, layer, width, [(u, v), ...]). Tail rows start at their contact.
C = TAIL_END - 0.95
F, B = "F", "B"
TRACKS = [
    # tail rows (B.Cu) to their vias; SCL, INT and SDA run on under the sensor
    ("GND", B, 0.15, [(C, ROW[0]), (2.0, ROW[0])]),
    ("TOF_SCL", B, 0.15, [(C, ROW[1]), (-3.0, ROW[1])]),
    ("TOF_XSHUT", B, 0.15, [(C, ROW[2]), (1.9, ROW[2])]),
    ("+3V3", B, 0.15, [(C, ROW[3]), (1.6, ROW[3])]),
    ("+3V3", B, 0.15, [(C, ROW[4]), (1.6, ROW[4])]),
    ("+3V3", B, 0.2, [(1.6, ROW[3]), (1.6, ROW[4])]),
    ("+3V3", B, 0.2, [(1.6, 0.0), (1.2, 0.0)]),
    ("TOF_INT", B, 0.15, [(C, ROW[5]), (-2.6, ROW[5])]),
    ("TOF_SDA", B, 0.15, [(C, ROW[6]), (-3.6, ROW[6])]),
    ("GND", B, 0.15, [(C, ROW[7]), (1.3, ROW[7])]),
    # sensor side
    ("TOF_XSHUT", F, 0.15, [(1.9, ROW[2]), (1.9, 2.4), (-0.2, 2.4), (-0.2, 1.6)]),
    ("+3V3", F, 0.25, [(1.2, 0.0), (1.2, -1.6), (-0.2, -1.6)]),
    ("+3V3", F, 0.25, [(-0.2, -1.6), (-0.2, -3.2), (-3.4, -3.2)]),
    ("+3V3", F, 0.25, [(-1.8, -3.2), (-1.8, -1.6)]),
    ("TOF_SCL", F, 0.15, [(-3.0, ROW[1]), (-3.0, -0.8), (-1.8, -0.8)]),
    ("TOF_SDA", F, 0.15, [(-3.6, ROW[6]), (-3.6, 0.0), (-1.8, 0.0)]),
    ("TOF_INT", F, 0.15, [(-2.6, ROW[5]), (-2.6, 1.6), (-1.8, 1.6)]),
    ("GND", F, 0.2, [(-0.2, -0.8), (-0.2, 0.8)]),
    ("GND", F, 0.2, [(-0.2, 0.0), (SU, 0.0)]),
    ("GND", F, 0.2, [(SU, -1.6), (SU, 1.6)]),
    ("GND", F, 0.2, [(-0.2, -4.16), (-1.8, -4.16), (-2.6, -4.16), (-2.6, -4.75), (-3.4, -4.75)]),
]
VIAS = [
    ("TOF_XSHUT", 1.9, ROW[2]), ("+3V3", 1.2, 0.0),
    ("TOF_SCL", -3.0, ROW[1]), ("TOF_SDA", -3.6, ROW[6]), ("TOF_INT", -2.6, ROW[5]),
    ("GND", 2.0, ROW[0]), ("GND", 1.3, ROW[7]), ("GND", SU, 0.0), ("GND", -1.0, -4.16),
    ("GND", 0.6, -4.4), ("GND", -3.9, 2.4),
]

# stiffened area (FR4 on the back): the sensor, its caps and the tail's vias
U0, V0, V1 = -4.4, -5.5, 3.0
RIGID = [(U0, V1), (U0, V0), (STIFF_U, V0), (STIFF_U, V1)]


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

    # outline: the stiffened area, and the tail straight out of its +u side
    r = CORNER_R
    outline = [(STIFF_U, V0), (U0, V0), (U0, V1), (STIFF_U, V1), (STIFF_U, TAIL_V[1] + r)]
    for a, b in zip(outline, outline[1:]):
        seg(pcbnew.Edge_Cuts, a, b)
    k = r * (1 - 2 ** -0.5)

    def corner(a, mid, b):
        arc = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_ARC)
        arc.SetArcGeometry(pt(*a), pt(*mid), pt(*b))
        arc.SetLayer(pcbnew.Edge_Cuts)
        arc.SetWidth(mm(0.1))
        board.Add(arc)

    corner((STIFF_U, TAIL_V[1] + r), (STIFF_U + k, TAIL_V[1] + k), (STIFF_U + r, TAIL_V[1]))
    tail = [(STIFF_U + r, TAIL_V[1]), (TAIL_END, TAIL_V[1]), (TAIL_END, TAIL_V[0]),
            (STIFF_U + r, TAIL_V[0])]
    for a, b in zip(tail, tail[1:]):
        seg(pcbnew.Edge_Cuts, a, b)
    corner((STIFF_U + r, TAIL_V[0]), (STIFF_U + k, TAIL_V[0] - k), (STIFF_U, TAIL_V[0] - r))
    seg(pcbnew.Edge_Cuts, (STIFF_U, TAIL_V[0] - r), (STIFF_U, V0))

    # stiffeners and the fold, on user layers (described in the order notes)
    poly_lines(pcbnew.User_1, RIGID)
    text(pcbnew.User_1, "FR4 0.6 mm, back (B)", -1.0, V0 - 0.6, 0.4)
    poly_lines(pcbnew.User_2, [(PI_FROM, TAIL_V[0]), (TAIL_END, TAIL_V[0]),
                               (TAIL_END, TAIL_V[1]), (PI_FROM, TAIL_V[1])])
    text(pcbnew.User_2, "PI stiffener, front (F) side: 0.30 mm total", PI_FROM + 2.0,
         TAIL_V[0] - 0.6, 0.35)
    seg(pcbnew.F_Fab, (FOLD_U, TAIL_V[0] - 0.8), (FOLD_U, TAIL_V[1] + 0.3), 0.05)
    text(pcbnew.F_Fab, "fold 90 deg, tail away from the sensor", FOLD_U + 3.2, TAIL_V[0] - 1.2,
         0.35)
    text(pcbnew.F_Fab, "SlidePod fin r0.3b", -1.0, V1 + 0.6, 0.5)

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

    want = {"2": (-0.2, -0.8), "5": (-0.2, 1.6), "11": (-1.8, -1.6), "10": (-1.8, -0.8),
            "9": (-1.8, 0.0), "7": (-1.8, 1.6), "12": (SU, -1.6), "6": (SU, 1.6)}
    for num, (u0, v0) in want.items():   # U1's pads where the routing expects them
        u, v = pad_uv(fps["U1"].FindPadByNumber(num))
        assert abs(u - u0) < 0.01 and abs(v - v0) < 0.01, ("U1", num, u, v)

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
