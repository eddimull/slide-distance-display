"""SlidePod rev 0.3 (long L-shape) mount generator for FreeCAD.

Headless:  FreeCADCmd slidepod_mount_rev03.py
           writes slidepod_mount_rev03.step/.stl (the mount) and
           slidepod_mount_rev03_refs.step (tube, brace, board, battery, fin, crossbars)
           next to this file.
In the GUI: Macro > Macros... > this file (or exec it in the Python console). It also
           opens a document with the mount and the reference bodies.

The Fusion generator (slidepod_mount.py) still owns rev 0.1 / 0.2.

Coordinate frame (mm), same as slidepod_mount.py:
  Z = slide axis, +Z from the inner brace toward the outer slide crossbar (where the
      ToF looks). Brace front face is z = 0.
  Y = up, toward the upper (lead-pipe) tube. Tube centreline at x = 0, y = 0.
  X = across the slide plane. The sensor is centred at x = 0, in line with the crossbar.

Layout (see slidepod-l-shape.html, "Long L-shape"):
  The main board lies in the slide plane (a YZ plane), components facing +X. The
  battery sits behind it (-X), with the back-side parts between them. The tray is open
  on the +X side: battery in first, then the board, its J3 already holding the fin's flex
  tail. The fin drops into a slot in the front wall; the VL53L4CD looks through a window
  in that wall. The tail folds back from the fin's top tab at x = 2.7, through a notch in
  the front ledge, into the gap between board and battery (rev03/fin/gen_pcb.py).
  A cover over the open side is held by two M2 screws up into the saddle wing. Sized for the shortest measured brace-to-crossbar
  gap at 1st (45 mm, an alto): the pod is 42.5 mm long (2.6 mm of it for the brace
  strap tunnel), so it reads ~2 mm at 1st there and ~17 mm on a 60 mm gap.
"""
import math
import os

import FreeCAD as App
import Part

V = App.Vector

P = dict(
    TUBE_D=22.0,        # upper (lead-pipe) tube OD at the brace
    BRACE_D=13.0,       # inner slide brace (handle) OD
    SADDLE_CLR=0.2,     # clearance on both saddles
    V_ANGLE=120.0,      # V-groove included angle (self-centres a range of tube sizes)
    LINER_T=0.0,        # foam/silicone liner, so the nominal tube still sits centred

    # main board, lying in the slide plane
    BOARD_L=36.0,       # along Z
    BOARD_H=20.0,       # along Y
    BOARD_T=1.0,
    BOARD_TOP_Y=-16.5,  # top edge, 5.5 mm below the tube centre
    BOARD_FIT=0.25,
    BACK_PARTS=2.0,     # gap between battery and board for the back-side parts (<= 1.45 mm)
    LEDGE=1.2,          # board rests on ledges this wide around the cavity
    MODULE_INSET=1.2,   # ESP32-S3-MINI-1 top edge below the board's top edge, clear of the lip

    # battery: rectangular block, length set by the gap. BAT_T = 8.0 brings the tray floor
    # to x = -8.7, a mirror of the cover's face (+8.7), so the pod is symmetric about the
    # tube and sensor centreline (x = 0): a 17.4 mm body under the 27 mm tube saddle.
    # Fits one 8 mm pouch cell (801730, ~350-400 mAh; some sellers list 8.5 mm, which
    # still fits the 8.6 mm pocket). 12.8 takes two 6 mm cells (the tray floor then flush
    # with the saddle's -X face); 18 takes two 8 mm cells but sticks out 5.2 mm on -X.
    BAT_T=8.0,          # along X
    BAT_H=18.0,         # along Y
    BAT_L=35.0,         # along Z, including the protection PCB at the lead end
    BAT_TOP_Y=-17.0,
    BAT_X1=1.2,         # battery's +X face (toward the board); spans x -6.8 .. 1.2
    BAT_FIT=0.3,

    # fin + sensor (rev03/fin: flex on a 0.6 mm FR4 stiffener, ~0.75 mm)
    FIN_W=10.0,         # along X
    FIN_H=5.8,          # along Y, sensor area: 2.5 below the sensor centre, 3.3 above
    FIN_DOWN=2.5,       # sensor centre to the fin's bottom edge
    FIN_T=0.8,          # FR4 stiffener + flex
    TAB_X1=2.7,         # top tab spans x -FIN_W/2 .. TAB_X1 (the fold line)
    TAB_TOP=8.3,        # tab top above the sensor centre
    TAIL_W=4.5,         # flex tail: y SENSOR_Y + TAB_TOP - TAIL_W .. SENSOR_Y + TAB_TOP
    TAIL_X=2.7,         # tail lies at this x, in the back-parts gap
    TAIL_END_Z=29.45,   # tail end inside J3 (main board x 6.65 + 1.65 + 3.0 insertion)
    # caps beside the sensor on the fin's front (C1-C3, up to 0.8 tall): their own window
    CAPS=(-4.0, -3.0, -36.2, -30.0),   # x0, x1, y0, y1
    CAPS_T=0.8,
    FIN_FIT=0.1,
    SENSOR_Y=-34.5,     # sensor centre; on the crossbar like rev 0.2's -30.9
    SENSOR_W=4.4, SENSOR_HT=2.4, SENSOR_T=1.56,   # VL53L4CD
    WINDOW_CLR=0.6,     # window margin around the sensor
    RIB=0.8,            # wall between the battery's front end and the fin

    # tray
    WALL=1.6,           # outer walls (floor at -X, top, bottom)
    BACK_WALL=3.8,      # behind the pockets: holds the brace strap tunnel (0.5 roof from the
                        # brace groove, 2.5 tunnel, 0.8 to the pockets). Was 1.2 with strap
                        # ears; the z positions below are given for 1.2 and shifted with it.
    FRONT_WALL=1.2,     # in front of the fin slot
    LIP=1.5,            # rim height above the board's front face

    # board retention: fixed lip on the top wall, a flexing snap in the bottom wall
    TOP_LIP=0.8,
    SNAP_ZS=(30.5,),    # finger centres along Z (clear of the USB and switch cuts)
    SNAP_W=6.0, SNAP_HOOK=0.8, SNAP_FLAT=0.4, SNAP_SLIT=0.8, SNAP_GAP=0.6,
    SNAP_LEN=9.5,       # finger length from its root to the rim (~2 % strain at 1.6 mm)

    # bottom-edge cutout: USB-C mouth down (main board J1 at x 29.95)
    USB_Z=7.5, USB_HALF=5.5,
    # vertical power switch on the open face (main board SW3 at x 28.0, y 3.25); its lever
    # stands ~4 mm proud of the rim, reached through the open side. Reference body only.
    SW_Z=9.45, SW_Y=-19.75, SW_L=8.5, SW_W=3.6, SW_HT=5.5,

    # cover over the open (+X) side: sits on the rim, clears the tallest front part (the
    # USB-C, 3.2 mm). It goes on straight (-X): its top edge slides in under the saddle.
    # It carries the +X half of the saddle's sloped underside (GUSSET), so nothing on the
    # mount stands in its way. Openings for the switch lever, the LEDs and the plug.
    # Held by two M2 self-tapping screws (M2 x 8 pan head) that go up through bosses on
    # that sloped underside into the saddle wing, one at each end of the saddle. (The
    # first print's snaps, a top bead and latch arms under the bottom wall, didn't hold.)
    LID_T=1.0,          # cover plate
    LID_CLR=0.3,        # over the tallest front part
    USB_HT=3.2,         # USB-C receptacle height above the board (HRO TYPE-C-31-M-12)
    SCREW_INSET=2.6,    # screw centres this far inside each end of the saddle (z)
    SCREW_CLEAR=2.4,    # clearance hole in the cover boss
    SCREW_PILOT=1.6,    # pilot hole in the saddle wing, for an M2 self-tapper
    SCREW_DEPTH=6.5,    # pilot depth above the wing's underside
    BOSS_D=3.0,         # boss under the wing (y), flat for the screw head
    BOSS_L=4.8,         # boss length along z
    LEDS=(15.25, 12.25, 9.25, 3.85), LED_Y=-24.4, LED_HOLE=1.4,   # LED1-3, D3 (z)
    # rounded outer edges
    ROUND=1.2,          # tray, cover and saddle side edges
    ROUND_TOP=0.8,      # saddle top edges (the V-groove leaves a ~1 mm strip there)
    GUSSET=2.2,         # the saddle's underside slopes from the wing tips down this far
                        # onto the body's sides (~27 deg), instead of a flat overhang; on +X
                        # it is part of the cover and meets its face above the switch opening
    BACK_ROUND=8.0,     # the saddle's top-back edge, rounded about the groove's bend (the
                        # brace groove turning into the tube groove, CORNER_R) instead of a
                        # square corner over the brace. The back end otherwise mirrors the
                        # front: full-width wings, the same slopes, one continuous round.

    # tube saddle along Z: runs from the brace rail to SADDLE_FRONT_SETBACK behind the
    # front face (or is SADDLE_L long, from there, without the brace rail's round). The
    # first print ran it the full length and it hit the slide lock: ended 10 mm short.
    SADDLE_L=None,
    SADDLE_FRONT_SETBACK=10.0,
    # tube strap: its tunnel sits in the middle of the saddle, between the cover screws
    TUBE_HORN_T=2.3,
    TUBE_HORN_TOP=-4.0,

    # brace saddle rail on the back
    BRACE_RAIL_W=24.0,  # band peg spacing (ANCHOR='bands'); the rail itself follows the pod
    BRACE_RAIL_D=3.5,
    # radius of the groove's turn where the brace joins the tube (on the V's apex line);
    # bigger clears a bigger solder fillet or collar at the joint
    CORNER_R=4.0,

    # anchoring: 'velcro' (hook-and-loop straps) or 'bands' (rubber band pegs)
    ANCHOR='velcro',
    # velcro: each strap runs through a tunnel straight across the pod, just inside its
    # V-groove floor, and closes round the far side of its tube: the tube strap over the
    # top of the tube, the brace strap round the back of the brace. The brace tunnel also
    # passes through the cover, so the strap holds the cover on.
    STRAP_W=13.0,       # tunnel width, fits ~12 mm hook-and-loop straps
    STRAP_T=2.5,        # tunnel height (strap thickness + clearance)
    EAR_BAR=2.0,        # material in front of the tube tunnel
    TUNNEL_ROOF=0.5,    # material between a tunnel and its V-groove floor
    BRACE_STRAP_Y0=2.0, # brace tunnel starts this far above the pod's bottom face
    STRAP_EDGE_MARGIN=0.5,  # strap-exit rounding runs this far past the strap's width
    TUBE_EXIT_R=1.5,    # tube strap's exit edges (the brace strap's get a full half-round)
    # rubber band pegs (ANCHOR='bands'): over the tube and around the back of the brace
    PEG_R=2.5, PEG_L=4.0, PEG_HEAD_R=3.5, PEG_HEAD_L=1.0,
    BPEG_R=1.4, BPEG_L=3.0, BPEG_HEAD_R=2.4, BPEG_HEAD_L=0.8,

    # reference crossbars at 1st: shortest and longest gaps measured
    GAPS=(45.0, 60.0),
    CROSSBAR_D=13.0,
)

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()


# --- primitives ------------------------------------------------------------
def box(x0, x1, y0, y1, z0, z1):
    x0, x1 = sorted((x0, x1))
    y0, y1 = sorted((y0, y1))
    z0, z1 = sorted((z0, z1))
    return Part.makeBox(x1 - x0, y1 - y0, z1 - z0, V(x0, y0, z0))


def cyl(a, b, r):
    a, b = V(*a), V(*b)
    d = b - a
    return Part.makeCylinder(r, d.Length, a, d)


def _box_edges(b, axis, fixed):
    """Indices (1-based) of b's straight edges parallel to axis on the given planes."""
    k = 'xyz'.index(axis)
    out = []
    for i, e in enumerate(b.Edges):
        v = [(q.Point.x, q.Point.y, q.Point.z) for q in e.Vertexes]
        if len(v) != 2:
            continue
        d = [abs(v[0][j] - v[1][j]) for j in range(3)]
        if d[k] < 1e-6 or any(d[j] > 1e-6 for j in range(3) if j != k):
            continue
        if all(abs(v[0]['xyz'.index(c)] - val) < 1e-6 for c, val in fixed.items()):
            out.append(i + 1)
    return out


def rbox(x0, x1, y0, y1, z0, z1, rounds):
    """Box with some edges filleted. rounds: [(radius, axis, {coord: value, ...}), ...];
    picks the edges parallel to axis ('x'/'y'/'z') lying on the given planes. All radii go
    into one fillet (a Part::Fillet with per-edge radii), so rounds that meet at a corner
    blend there; if OCC can't, it falls back to one radius at a time."""
    b = box(x0, x1, y0, y1, z0, z1)
    edges = [(i, r) for r, axis, fixed in rounds for i in _box_edges(b, axis, fixed)]
    if not edges:
        return b
    doc = App.newDocument('rbox_tmp')
    try:
        base = doc.addObject('Part::Feature', 'Base')
        base.Shape = b
        fl = doc.addObject('Part::Fillet', 'Fillet')
        fl.Base = base
        fl.Edges = [(i, r, r) for i, r in edges]
        doc.recompute()
        out = fl.Shape.copy()
    finally:
        App.closeDocument(doc.Name)
    if not out.isNull() and out.isValid() and out.Volume > 0:
        return out
    print('rbox: one-shot fillet failed, rounding one radius at a time')
    for r in sorted({t[0] for t in rounds}, reverse=True):     # fallback
        idx = [i for r_, axis, fixed in rounds if r_ == r for i in _box_edges(b, axis, fixed)]
        if idx:
            b = b.makeFillet(r, [b.Edges[i - 1] for i in idx])
    return b


def fillet_edges(shape, edges):
    """One fillet with per-edge radii: edges = [(edge index from 1, radius), ...]. Returns
    None if OCC can't make it."""
    if not edges:
        return shape
    doc = App.newDocument('fillet_tmp')
    try:
        base = doc.addObject('Part::Feature', 'Base')
        base.Shape = shape
        fl = doc.addObject('Part::Fillet', 'Fillet')
        fl.Base = base
        fl.Edges = [(i, r, r) for i, r in edges]
        doc.recompute()
        out = fl.Shape.copy()
    finally:
        App.closeDocument(doc.Name)
    if out.isNull() or not out.isValid() or out.Volume <= 0:
        return None
    # OCC sometimes reports success with a wild shape (bounding box metres wide): reject one
    # that grew or lost much. (BoundBox is loose on fillet surfaces, so allow 1 mm.)
    a, b = shape.BoundBox, out.BoundBox
    if (b.XMin < a.XMin - 1 or b.YMin < a.YMin - 1 or b.ZMin < a.ZMin - 1 or
            b.XMax > a.XMax + 1 or b.YMax > a.YMax + 1 or b.ZMax > a.ZMax + 1 or
            abs(out.Volume - shape.Volume) > 0.03 * shape.Volume):
        return None
    return out


def round_front(shape, z, r, y_max, skip):
    """Round the outer outline of the face(s) at z (radius r) up to y_max: the bottom, the
    sides, the slopes and the wing sides, but not the groove or the narrow wing tops.
    skip(edge) leaves out edges that meet another part. Tries every edge in one fillet, so
    they blend; where OCC can't, rounds what it can one edge at a time and reports the rest."""
    def candidates(sh):
        out = []
        for f in sh.Faces:
            bb = f.BoundBox
            if bb.ZLength > 1e-6 or abs(bb.ZMin - z) > 1e-6:
                continue
            for e in f.OuterWire.Edges:
                if skip(e) or e.BoundBox.YMax > y_max + 1e-4:
                    continue
                # still square: its other face is a side wall (normal across the front)
                m = e.valueAt((e.FirstParameter + e.LastParameter) / 2)
                side = [g for g in sh.ancestorsOfType(e, Part.Face) if not g.isSame(f)]
                if not side:
                    continue
                uv = side[0].Surface.parameter(m)
                if abs(side[0].normalAt(*uv).z) > 1e-3:
                    continue
                for i, se in enumerate(sh.Edges):
                    if se.isSame(e):
                        out.append(i + 1)
        return out
    out = fillet_edges(shape, [(i, r) for i in candidates(shape)])
    if out is not None:
        return out
    # each side of the pod as its own set (rounds that run over both wing tops clash)
    for side in (-1, 1):
        cand = [i for i in candidates(shape)
                if side * shape.Edges[i - 1].BoundBox.Center.x > 0]
        nxt = fillet_edges(shape, [(i, r) for i in cand])
        if nxt is not None:
            shape = nxt
    left = 0
    while True:
        cand = candidates(shape)
        for i in cand:
            nxt = fillet_edges(shape, [(i, r)])
            if nxt is not None:
                shape = nxt
                break
        else:
            left = len(cand)
            break
    if left:
        print('round_front: %d front edge(s) left square' % left)
    return shape


def prism(pts, d):
    """Closed polygon (list of 3-tuples) extruded by vector d."""
    w = Part.makePolygon([V(*p) for p in pts] + [V(*pts[0])])
    return Part.Face(w).extrude(V(*d))


def build(p):
    p = dict(p)
    dz = p['BACK_WALL'] - 1.2      # z values in P are given for a 1.2 mm back wall
    for k in ('USB_Z', 'SW_Z', 'TAIL_END_Z'):
        p[k] += dz
    p['SNAP_ZS'] = tuple(z + dz for z in p['SNAP_ZS'])
    p['LEDS'] = tuple(z + dz for z in p['LEDS'])
    a = math.radians(p['V_ANGLE'] / 2)
    sa, ta = math.sin(a), math.tan(a)
    tube_r, brace_r = p['TUBE_D'] / 2, p['BRACE_D'] / 2
    lin, clr = p['LINER_T'], p['SADDLE_CLR']

    # --- key levels ------------------------------------------------------
    f = p['BOARD_FIT']
    bat_x1 = p['BAT_X1']
    bat_x0 = bat_x1 - p['BAT_T']
    x_board = bat_x1 + p['BACK_PARTS']        # board back face
    x_hook = x_board + p['BOARD_T'] + 0.1     # underside of lips / hooks
    x_top = x_board + p['BOARD_T'] + p['LIP']  # rim (open side)
    x_out = bat_x0 - p['BAT_FIT'] - p['WALL']  # outer floor

    pz0 = p['BACK_WALL']                      # board pocket
    pz1 = pz0 + p['BOARD_L'] + 2 * f
    py1 = p['BOARD_TOP_Y'] + f
    py0 = p['BOARD_TOP_Y'] - p['BOARD_H'] - f
    oy1 = py1 + p['WALL']
    oy0 = py0 - p['WALL']

    by1 = p['BAT_TOP_Y'] + p['BAT_FIT']       # battery pocket
    by0 = p['BAT_TOP_Y'] - p['BAT_H'] - p['BAT_FIT']
    bz0 = pz0
    bz1 = bz0 + p['BAT_L'] + 2 * p['BAT_FIT']
    assert bz1 + p['RIB'] <= pz1 + 0.01, 'battery runs into the fin slot'

    ff = p['FIN_FIT']
    fz0, fz1 = pz1, pz1 + p['FIN_T'] + 2 * ff  # fin slot
    fy0 = p['SENSOR_Y'] - p['FIN_DOWN'] - ff
    fy1 = p['SENSOR_Y'] + p['TAB_TOP'] + ff     # up to the top of the tab
    fx0 = -p['FIN_W'] / 2 - ff
    L = fz1 + p['FRONT_WALL']                 # front face of the pod
    assert fy0 - oy0 >= 0.8, 'fin slot breaks through the bottom wall'

    # --- tray --------------------------------------------------------------
    R, RT = p['ROUND'], p['ROUND_TOP']
    body = rbox(x_out, x_top, oy0, oy1, 0, L,
                [(R, 'z', {'x': x_out, 'y': oy0})])     # front end: round_front below
    body = body.cut(box(x_board, x_top + 1, py0, py1, pz0, pz1))               # board
    body = body.cut(box(bat_x0 - p['BAT_FIT'], x_board + 0.01, by0, by1, bz0, bz1))  # battery
    body = body.cut(box(bat_x1, x_board + 0.01, py0 + p['LEDGE'], py1 - p['LEDGE'],
                        pz0 + p['LEDGE'], pz1 - p['LEDGE']))                   # back parts
    # fin slot: sensor area and tab, open to +X so the fin drops in with the board
    body = body.cut(box(fx0, x_top + 1, fy0, fy1, fz0 - 0.01, fz1))
    wx = p['SENSOR_W'] / 2 + p['WINDOW_CLR']
    wy = p['SENSOR_HT'] / 2 + p['WINDOW_CLR']
    body = body.cut(box(-wx, wx, p['SENSOR_Y'] - wy, p['SENSOR_Y'] + wy, fz1 - 0.2, L + 1))
    c0, c1, cy0, cy1 = p['CAPS']                                               # caps window
    body = body.cut(box(c0 - 0.3, c1 + 0.3, cy0 - 0.3, cy1 + 0.3, fz1 - 0.2, L + 1))
    # tail notch through the front ledge, from the back-parts gap into the fin slot
    ty1 = p['SENSOR_Y'] + p['TAB_TOP'] + 0.2
    ty0 = ty1 - p['TAIL_W'] - 0.4
    assert ty0 >= py0 + p['LEDGE'] and ty1 <= py1 - p['LEDGE'], 'tail notch leaves the cavity'
    body = body.cut(box(bat_x1, x_board + 0.01, ty0, ty1, pz1 - p['LEDGE'] - 0.01, fz0 + 0.01))

    # bottom-edge cutout: USB-C plug. The power switch is vertical, on the open face.
    body = body.cut(box(x_board - 1.5, x_top + 1, oy0 - 1, py0 + 0.01,
                        p['USB_Z'] - p['USB_HALF'], p['USB_Z'] + p['USB_HALF']))

    # --- board retention -----------------------------------------------------
    body = body.fuse(box(x_hook, x_top, py1 - p['TOP_LIP'], py1 + 0.01, pz0 + 1.0, pz1 - 1.0))
    n = 2 ** -0.5
    hw, s = p['SNAP_W'] / 2, p['SNAP_SLIT']
    root = x_top - p['SNAP_LEN']
    for c in p['SNAP_ZS']:
        for sz in (c - hw - s, c + hw):                                        # side slits
            body = body.cut(box(root, x_top + 1, oy0 - 1, py0 + p['SNAP_GAP'], sz, sz + s))
        body = body.cut(box(root, x_board + 0.01, py0 - 0.01, py0 + p['SNAP_GAP'],
                            c - hw - s, c + hw + s))                           # free it
        body = body.fuse(box(x_hook, x_top, py0 - 0.01, py0 + p['SNAP_HOOK'], c - hw, c + hw))
        # 45 deg lead-in: remove everything past the plane (x - qx) + (y - qy) = 0
        qx, qy = x_hook + p['SNAP_FLAT'], py0 + p['SNAP_HOOK']
        k, h = 5.0, 6.0
        pts = [(qx - k, qy + k, c - hw - 0.01), (qx + k, qy - k, c - hw - 0.01),
               (qx + k + h * n, qy - k + h * n, c - hw - 0.01),
               (qx - k + h * n, qy + k + h * n, c - hw - 0.01)]
        body = body.cut(prism(pts, (0, 0, p['SNAP_W'] + 0.02)))

    # --- saddles: one block, one groove ------------------------------------------
    # The tube and the brace each sit in a V-groove. Where the brace joins the tube the
    # two grooves are one: the brace groove runs up the back, turns forward on a radius
    # (CORNER_R, on the groove's apex line) and carries on along the tube. The block
    # around it is solid from the brace rail to the front of the tube saddle.
    hx = tube_r + clr + p['TUBE_HORN_T']
    rw = p['BRACE_RAIL_W'] / 2
    tube_apex = -(tube_r + lin) / sa                       # y of the tube groove's apex
    brace_apex = -(brace_r + clr) + (brace_r + lin) / sa   # z of the brace groove's apex
    flat_d = min(-(tube_r + clr + lin) - tube_apex, brace_apex)   # floor relief, both
    tube_flat = tube_apex + flat_d
    horn_top = min(p['TUBE_HORN_TOP'], tube_apex + (hx - 1.0) / ta)
    sz1 = L - p['SADDLE_FRONT_SETBACK']
    full = p['SADDLE_L'] is None
    sz0 = -p['BRACE_RAIL_D'] if full else sz1 - p['SADDLE_L']
    ys0 = oy1 - 0.5                                      # saddle underside
    lid_in = x_board + p['BOARD_T'] + p['USB_HT'] + p['LID_CLR']
    lid_out = lid_in + p['LID_T']
    body = body.fuse(rbox(-hx, hx, ys0, horn_top, sz0, sz1,
                          [(RT, 'z', {'x': -hx, 'y': horn_top}),
                           (RT, 'z', {'x': hx, 'y': horn_top}),
                           ] + ([] if p['GUSSET'] > 0 else
                                [(R, 'z', {'x': hx, 'y': ys0}), (R, 'z', {'x': -hx, 'y': ys0})])
                          + ([(p['BACK_ROUND'], 'x', {'y': horn_top, 'z': sz0})]
                             if full else [])))
    # brace rail: the pod's own outline (tray floor to the cover's face) carried back over
    # the brace, so the sides run straight to the back with no step
    rd = -p['BRACE_RAIL_D']
    body = body.fuse(rbox(x_out, lid_out, oy0, ys0 + 0.01 if full else oy1, rd, 0.01,
                          [(R, 'z', {'x': x_out, 'y': oy0}), (R, 'z', {'x': lid_out, 'y': oy0})]))
    # (its back end is rounded with the rest of the back outline: round_front below)
    # gussets: slope the saddle's underside down onto the body instead of a flat overhang
    cv = p['GUSSET']
    if cv > 0 and full:
        for sg, xe in ((-1, x_out), (1, lid_out)):
            xt = sg * hx                           # out to the wing tip
            tri = [(xe, ys0, sz0), (xt, ys0, sz0), (xe, ys0 - cv, sz0)]   # flush: no sliver
            g = prism(tri, (0, 0, sz1 - sz0))
            if sg < 0:
                body = body.fuse(g)
            else:   # the cover carries this one; the mount keeps only the part behind it
                body = body.fuse(g.common(box(-30, 30, -60, 10, sz0 - 1, 0.02)))
                cover_gusset = g.common(box(-30, 30, -60, ys0, 0.02, sz1 + 1))

    Ra = p['CORNER_R']
    ya, za = tube_apex, brace_apex
    p0, p1 = V(0, oy0 - 5, za), V(0, ya - Ra, za)
    p2, p3 = V(0, ya, za + Ra), V(0, ya, L + 20)
    k = Ra * (1 - 2 ** -0.5)
    pm = V(0, ya - k, za + k)                              # arc midpoint
    path = Part.Wire([Part.LineSegment(p0, p1).toShape(), Part.Arc(p1, pm, p2).toShape(),
                      Part.LineSegment(p2, p3).toShape()])
    D = 40.0                                               # wedge depth from the apex
    prof = Part.makePolygon([V(-flat_d * ta, p0.y, za - flat_d), V(flat_d * ta, p0.y, za - flat_d),
                             V(D * ta, p0.y, za - D), V(-D * ta, p0.y, za - D),
                             V(-flat_d * ta, p0.y, za - flat_d)])
    groove = path.makePipeShell([prof], True, False)
    body = body.cut(groove)

    # --- anchoring -------------------------------------------------------------
    st, sw, eb = p['STRAP_T'], p['STRAP_W'], p['EAR_BAR']
    if p['ANCHOR'] == 'velcro':
        # tube strap tunnel across the saddle, just under the V floor
        ty1 = tube_flat - p['TUNNEL_ROOF']
        zc = (sz0 + sz1) / 2 + p['BRACE_RAIL_D'] / 2 if full else sz1 - eb - sw / 2
        assert zc - sw / 2 - eb >= sz0 - 0.01, 'saddle too short for the strap'
        assert ty1 - st > oy1 - 0.5, 'tunnel breaks into the tray'
        body = body.cut(box(-hx - 1, hx + 1, ty1 - st, ty1, zc - sw / 2, zc + sw / 2))
        # brace strap tunnel across the back wall, just in front of the brace V floor
        bt0 = za - flat_d + p['TUNNEL_ROOF']
        bty0 = oy0 + p['BRACE_STRAP_Y0']
        assert bt0 + st + 0.8 <= pz0 + 0.01, 'back wall too thin for the brace tunnel'
        assert bty0 + sw <= oy1 - 0.5, 'brace tunnel runs into the saddle'
        brace_tunnel = box(x_out - 1, 30.0, bty0, bty0 + sw, bt0, bt0 + st)
        body = body.cut(brace_tunnel)
    pz = sz1 - p['PEG_HEAD_R']
    py = (oy1 + horn_top) / 2
    for sg in ((1, -1) if p['ANCHOR'] == 'bands' else ()):
        x0 = sg * hx
        x1 = x0 + sg * p['PEG_L']
        body = body.fuse(cyl((x0 - sg * 0.5, py, pz), (x1, py, pz), p['PEG_R']))
        body = body.fuse(cyl((x1, py, pz), (x1 + sg * p['PEG_HEAD_L'], py, pz), p['PEG_HEAD_R']))
        # brace pegs: +X on the rail's end face (flush with the cover's face);
        # -X on the tray floor near the back, since the rail ends inside the floor's width
        byy = oy0 + p['BPEG_HEAD_R'] + 0.5
        if sg > 0:
            bz, x0 = -p['BRACE_RAIL_D'] / 2, lid_out
        else:
            bz, x0 = p['BPEG_HEAD_R'] + 0.3, x_out
        x1 = x0 + sg * p['BPEG_L']
        body = body.fuse(cyl((x0 - sg * 0.5, byy, bz), (x1, byy, bz), p['BPEG_R']))
        body = body.fuse(cyl((x1, byy, bz), (x1 + sg * p['BPEG_HEAD_L'], byy, bz), p['BPEG_HEAD_R']))

    # --- cover -------------------------------------------------------------------
    lid = rbox(x_top, lid_out, oy0, ys0, 0.02, L,      # the brace rail is fused to z 0.01
               [(R, 'z', {'x': lid_out, 'y': oy0})])
    lid = lid.cut(box(x_top - 0.01, lid_in, py0, py1, pz0, pz1))          # over the board
    lid = lid.cut(box(x_top - 1, lid_out + 1, oy0 - 2, py0 + 0.3,           # USB-C plug
                      p['USB_Z'] - p['USB_HALF'], p['USB_Z'] + p['USB_HALF']))
    lid = lid.cut(box(x_top - 1, lid_out + 1, p['SW_Y'] - p['SW_W'] / 2 - 0.4,  # switch lever
                      p['SW_Y'] + p['SW_W'] / 2 + 0.4, p['SW_Z'] - p['SW_L'] / 2 - 0.4,
                      p['SW_Z'] + p['SW_L'] / 2 + 0.4))
    for lz in p['LEDS']:
        lid = lid.cut(cyl((x_top - 1, p['LED_Y'], lz), (lid_out + 1, p['LED_Y'], lz),
                          p['LED_HOLE'] / 2))
    if cv > 0 and full:
        lid = lid.fuse(cover_gusset)               # the +X half of the saddle's slope
    # in front of the saddle the cover's top comes up level with the tray's
    if sz1 < L - 0.01:
        lid = lid.fuse(box(x_top, lid_out, ys0 - 0.01, oy1, sz1, L))
    # screws: bosses on the cover's sloped underside, pilot holes up into the saddle wing
    screw_pts = []
    if cv > 0 and full:
        xs = (lid_out + hx) / 2
        for zs in (0.02 + p['SCREW_INSET'], sz1 - p['SCREW_INSET']):
            bl = p['BOSS_L'] / 2
            lid = lid.fuse(box(lid_out - 0.01, hx, ys0 - p['BOSS_D'], ys0, zs - bl, zs + bl))
            lid = lid.cut(cyl((xs, ys0 - p['BOSS_D'] - 1, zs), (xs, ys0 + 1, zs),
                              p['SCREW_CLEAR'] / 2))
            body = body.cut(cyl((xs, ys0 - 1, zs), (xs, ys0 + p['SCREW_DEPTH'], zs),
                                p['SCREW_PILOT'] / 2))
            screw_pts.append((xs, zs))
    if p['ANCHOR'] == 'velcro':
        lid = lid.cut(brace_tunnel)                 # the brace strap passes through it
    lid = lid.removeSplitter()

    # front end: round the pod's whole outline (bottom, sides, up each slope, the wings and
    # the groove) as one edge, so no round tucks under the slope. The mount and the cover
    # each round their own part; the edges where they meet are left square.
    def on_cover_seam(e):                  # also leaves out the groove (above the wings'
        bb = e.BoundBox                    # underside and not a wing side)
        if bb.YMin > oy1 + 0.1 and bb.XLength > 1e-3:
            return True
        if bb.XLength < 1e-6 and abs(bb.XMin - x_top) < 1e-4:            # the rim plane
            return True
        return (bb.YLength < 1e-6 and abs(bb.YMin - ys0) < 1e-4            # cover top /
                and bb.XMin > x_top - 1e-4 and bb.XMax < hx + 1e-4)        # saddle underside

    if sz1 < L - 0.01:
        # ahead of the saddle: round the tray's and cover's top long edges, then the
        # tray's front outline like the cover's
        def edge_cut(xe, sg):
            c = box(xe - sg * R, xe + sg * 1, oy1 - R, oy1 + 1, sz1, L + 1)
            return c.cut(cyl((xe - sg * R, oy1 - R, sz1 - 1), (xe - sg * R, oy1 - R, L + 2), R))
        body = body.cut(edge_cut(x_out, -1))
        lid = lid.cut(edge_cut(lid_out, 1)).removeSplitter()
        lid = round_front(lid, L, R, oy1 + 0.01, on_cover_seam)
        body = round_front(body.removeSplitter(), L, R, oy1 + 0.01, on_cover_seam)
    else:
        lid = round_front(lid.removeSplitter(), L, R, horn_top - RT, on_cover_seam)
    body = round_front(body.removeSplitter(), sz1, R, horn_top - RT, on_cover_seam)
    if full:   # the back end the same way; the brace groove's edges stay square
        def in_brace_groove(e):
            bb = e.BoundBox
            return (bb.YMin > ys0 + 0.5 and bb.XLength > 1e-3) or                 (bb.XLength < 1e-6 and abs(bb.XMin) < min(-x_out, lid_out) - 0.1)
        body = round_front(body, sz0, R, horn_top - RT, in_brace_groove)

    # strap bends: round the edges each strap wraps round as it leaves its tunnel, over the
    # strap's width (+ margin) only, so no square edge bears on the strap.
    if p['ANCHOR'] == 'velcro':
        m = p['STRAP_EDGE_MARGIN']
        # brace strap: the wall between the tunnel and the back face becomes a half-round at
        # both exits. On +X that wall is the rail (mount) behind the cover's back edge, so
        # the cut goes through both parts.
        rb = (bt0 - sz0) / 2
        zcb = (bt0 + sz0) / 2
        by_a, by_b = bty0 - m, bty0 + sw + m
        for xe, sg in ((x_out, 1), (lid_out, -1)):
            xc = xe + sg * rb
            cut = box(xe - sg * 1.0, xc, by_a, by_b, sz0 - 1, bt0)
            cut = cut.cut(cyl((xc, by_a - 1, zcb), (xc, by_b + 1, zcb), rb))
            body = body.cut(cut)
            lid = lid.cut(cut)
        # tube strap: its top exit edges, where it turns up over the tube
        rt = p['TUBE_EXIT_R']
        tz_a, tz_b = zc - sw / 2 - m, zc + sw / 2 + m
        for sg in (-1, 1):
            xc, yc = sg * (hx - rt), ty1 + rt
            cut = box(xc, sg * (hx + 1), ty1, yc, tz_a, tz_b)
            body = body.cut(cut.cut(cyl((xc, yc, tz_a - 1), (xc, yc, tz_b + 1), rt)))

    # --- reference bodies ------------------------------------------------------
    bzc = -(brace_r + clr)
    board_z0 = pz0 + f
    sens_z0 = fz0 + ff + p['FIN_T']
    refs = {
        'tube': cyl((0, 0, -15), (0, 0, 70), tube_r),
        'brace': cyl((0, oy0 - 15, bzc), (0, 0, bzc), brace_r),
        'board': box(x_board, x_board + p['BOARD_T'], p['BOARD_TOP_Y'] - p['BOARD_H'],
                     p['BOARD_TOP_Y'], board_z0, board_z0 + p['BOARD_L']),
        'module': box(x_board + p['BOARD_T'], x_board + p['BOARD_T'] + 2.4,
                      p['BOARD_TOP_Y'] - p['MODULE_INSET'] - 15.4,
                      p['BOARD_TOP_Y'] - p['MODULE_INSET'],
                      board_z0 + p['BOARD_L'] - 20.5, board_z0 + p['BOARD_L']),
        'battery': box(bat_x0, bat_x1, p['BAT_TOP_Y'] - p['BAT_H'], p['BAT_TOP_Y'],
                       bz0 + p['BAT_FIT'], bz0 + p['BAT_FIT'] + p['BAT_L']),
        'fin': box(-p['FIN_W'] / 2, p['FIN_W'] / 2, p['SENSOR_Y'] - p['FIN_DOWN'],
                   p['SENSOR_Y'] - p['FIN_DOWN'] + p['FIN_H'], fz0 + ff, fz0 + ff + p['FIN_T'])
               .fuse(box(-p['FIN_W'] / 2, p['TAB_X1'], p['SENSOR_Y'] - p['FIN_DOWN'] + p['FIN_H'],
                         p['SENSOR_Y'] + p['TAB_TOP'], fz0 + ff, fz0 + ff + p['FIN_T'])),
        'tail': box(p['TAIL_X'] - 0.06, p['TAIL_X'] + 0.06,
                    p['SENSOR_Y'] + p['TAB_TOP'] - p['TAIL_W'], p['SENSOR_Y'] + p['TAB_TOP'],
                    p['TAIL_END_Z'], fz0 + ff + p['FIN_T']),
        'caps': box(p['CAPS'][0], p['CAPS'][1], p['CAPS'][2], p['CAPS'][3],
                    sens_z0, sens_z0 + p['CAPS_T']),
        'lid': lid,
        'usb': box(x_board + p['BOARD_T'], x_board + p['BOARD_T'] + p['USB_HT'], py0 - 0.4,
                   py0 - 0.4 + 7.3, p['USB_Z'] - 4.47, p['USB_Z'] + 4.47),
        'switch': box(x_board + p['BOARD_T'], x_board + p['BOARD_T'] + p['SW_HT'],
                      p['SW_Y'] - p['SW_W'] / 2, p['SW_Y'] + p['SW_W'] / 2,
                      p['SW_Z'] - p['SW_L'] / 2, p['SW_Z'] + p['SW_L'] / 2),
        'sensor': box(-p['SENSOR_W'] / 2, p['SENSOR_W'] / 2,
                      p['SENSOR_Y'] - p['SENSOR_HT'] / 2, p['SENSOR_Y'] + p['SENSOR_HT'] / 2,
                      sens_z0, sens_z0 + p['SENSOR_T']),
    }
    cr = p['CROSSBAR_D'] / 2
    for g in p['GAPS']:
        refs['crossbar %g' % g] = cyl((0, oy0 - 15, g + cr), (0, -12, g + cr), cr)

    info = dict(
        L=L, x_out=x_out, x_top=x_top, oy0=oy0, oy1=oy1, sensor_face=sens_z0 + p['SENSOR_T'],
        horn_top=horn_top, saddle=(sz0, sz1), screws=screw_pts, tube_apex=tube_apex, brace_apex=brace_apex,
        width=hx * 2 if hx * 2 > x_top - x_out else x_top - x_out,
    )
    return body, refs, info


def main():
    body, refs, info = build(P)
    bb = body.BoundBox
    print('mount bbox mm: (%.1f, %.1f, %.1f) - (%.1f, %.1f, %.1f), volume %.0f mm3, valid %s'
          % (bb.XMin, bb.YMin, bb.ZMin, bb.XMax, bb.YMax, bb.ZMax, body.Volume, body.isValid()))
    print('tray x %.1f..%.1f (%.1f wide), y %.1f..%.1f, length %.1f; sensor face z=%.2f'
          % (info['x_out'], info['x_top'], info['x_top'] - info['x_out'], info['oy0'],
             info['oy1'], info['L'], info['sensor_face']))
    print('tube saddle z %.1f..%.1f; cover screws (x, z): %s'
          % (info['saddle'] + (', '.join('(%.1f, %.1f)' % s for s in info['screws']),)))
    for g in P['GAPS']:
        print('  gap %.0f mm at 1st -> reads %.1f mm' % (g, g - info['sensor_face']))
    for name, r in refs.items():
        if name in ('board', 'battery', 'fin', 'tail', 'caps', 'switch', 'sensor', 'module',
                    'usb', 'lid', 'tube', 'brace'):
            hit = body.common(r).Volume
            if hit > 0.01:
                print('  WARNING: %s overlaps the mount by %.2f mm3' % (name, hit))
        if name in ('board', 'fin', 'caps', 'sensor', 'module', 'usb', 'switch', 'tube',
                    'brace'):
            hit = refs['lid'].common(r).Volume
            if hit > 0.01:
                print('  WARNING: %s overlaps the cover by %.2f mm3' % (name, hit))
    # the cover goes on straight (-X): slide it in from 14 mm out. It may not touch the
    # mount on the way, nor the parts inside.
    worst, part_hits = 0.0, set()
    for i in range(29):
        d = 14.0 - 0.5 * i
        m = refs['lid'].copy()
        m.translate(V(d, 0, 0))
        worst = max(worst, body.common(m).Volume)
        part_hits |= {k for k in ('switch', 'module', 'usb', 'board', 'fin', 'caps')
                      if m.common(refs[k]).Volume > 0.01}
    print('cover on straight: most interference %.2f mm3%s'
          % (worst, ('; WARNING: hits ' + ', '.join(sorted(part_hits))) if part_hits else ''))
    lb = refs['lid'].BoundBox
    print('cover x %.1f..%.1f, y %.1f..%.1f, valid %s'
          % (lb.XMin, lb.XMax, lb.YMin, lb.YMax, refs['lid'].isValid()))

    out = os.path.join(HERE, 'slidepod_mount_rev03')
    body.exportStep(out + '.step')
    mesh = __import__('MeshPart').meshFromShape(Shape=body, LinearDeflection=0.02,
                                               AngularDeflection=0.2)
    mesh.write(out + '.stl')
    lid = refs['lid']
    lid.exportStep(out + '_cover.step')
    __import__('MeshPart').meshFromShape(Shape=lid, LinearDeflection=0.02,
                                         AngularDeflection=0.2).write(out + '_cover.stl')
    Part.makeCompound([r for k, r in refs.items() if k != 'lid']).exportStep(out + '_refs.step')
    print('wrote %s.step, .stl, _cover.step, _cover.stl, _refs.step' % out)

    if App.GuiUp:
        doc = App.newDocument('SlidePod_rev03')
        Part.show(body, 'Mount')
        for name, r in refs.items():
            o = Part.show(r, 'REF_' + name.replace(' ', '_'))
            o.ViewObject.Transparency = 65
        doc.recompute()
    return body, refs, info


if not globals().get('NO_MAIN'):   # set NO_MAIN to import build() without exporting
    main()
