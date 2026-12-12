"""SlidePod rev 0.2 strap mount for FreeCAD, in the rev 0.3 style.

Headless:  freecadcmd slidepod_mount_rev02s.py
           writes slidepod_mount_rev02s.step/.stl (mount), slidepod_mount_rev02s_cover.step/.stl
           (snap-on cover) and slidepod_mount_rev02s_refs.step (tube, brace, board, parts).

Replaces the Fusion clamp mount (slidepod_mount.py, MODE 'clamp') for rev 0.2 boards: no
screws. V-grooves for the tube and the brace, a Velcro strap through a tunnel for each,
a snap-on cover over the board, and rounded outlines.

Frame (mm), as the other generators:
  Z = slide axis, +Z from the inner brace toward the outer slide crossbar. Brace front
      face z = 0. Y = up, toward the upper (lead-pipe) tube; tube centre x = 0, y = 0.
  X = across the slide plane; the ToF sensor is at x = 0, in line with the crossbar.

Layout (rev 0.2, 32 x 26 mm board): the board stands upright, parts facing +Z (the
crossbar), antenna edge down. Behind it, the 502025 cell (25 x 20 x 5), then the floor
with the brace strap tunnel, then the brace rail. In front, the cover with the sensor
window. The board fills the space under the tube, so the tube strap tunnel sits in a
saddle extension in front of the cover; a fixed hood under the extension covers the top
3 mm of the front, and the cover slides in under it (-Z) and clicks: a bead on its top
edge into a groove in the hood, latch arms under the bottom wall. The sensor is 3.8 mm
off the board's centre, so the body sits off-centre under the tube saddle.
"""
import math
import os
import sys

import FreeCAD as App
import Part

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
sys.path.insert(0, HERE)
from mountlib import V, box, cyl, fillet_edges, prism, rbox, round_outline  # noqa: E402

P = dict(
    TUBE_D=22.0, BRACE_D=13.0, SADDLE_CLR=0.2, V_ANGLE=120.0, LINER_T=0.0,
    TUBE_HORN_T=2.3, TUBE_HORN_TOP=-4.0, CORNER_R=4.0,

    # rev 0.2 board (KiCad coords) and its parts
    BOARD_W=32.0, BOARD_H=26.0, BOARD_T=1.0, PCB_ORIGIN=(100.0, 100.0),
    PCB_SENSOR=(119.8, 107.6), SENSOR_DROP=30.9,
    BAT_W=25.0, BAT_H=20.0, BAT_T=5.0, BAT_RECT=(107.0, 106.0, 132.0, 126.0),
    BAT_FIT=0.3,
    BAT_GAP=1.7,        # back-side parts (<= 1.45 mm) between board and cell
    CAVITY=(101.2, 106.0, 130.8, 124.8),       # back-side parts (PCB coords)
    JST_POCKET=(100.4, 106.0, 107.0, 117.6),   # J2 + plug and lead bend (PCB coords)
    JST=(103.73, 113.85), JST_HT=2.95, JST_PLUG_L=3.0,   # J2 (SM02B-SRSS-TB), back side
    BAT_PCM_L=3.0, BAT_PCM_T=3.2, BAT_WIRE_D=0.6,   # cell's protection board (taped), leads
    USB=(127.8, 120.37), USB_HALF=5.5,         # J1, mouth out the -X wall
    SW=(130.2, 110.35), SW_HALF=6.0, SW_RELIEF_R=4.0,   # SW3, lever out the -X wall
    # SEAL_SIDE closes up the -X wall: the USB-C gets a rounded window just big enough for a
    # plug's overmold (USB_HALF wide, USB_WIN_H tall, centred on the shell), and the switch a
    # slot just big enough for its lever (both positions), with a shallow outside scoop so a
    # fingernail reaches the lever tip (0.8 mm into the wall). USB_PLUG writes a TPU bung.
    SEAL_SIDE=False, USB_SHELL_H=3.26, USB_WIN_H=7.0, USB_WIN_R=2.5,
    SW_LEVER=(1.4, 2.85, 1.45), SW_LEVER_Z=(0.2, 1.4),  # MSK12C02 lever: x from the switch
    SW_SLOT_CLR=0.35, SW_SCOOP_D=0.6, SW_SCOOP_HALF=3.5, SW_SCOOP_R=0.0, SW_SCOOP_DY=0.0,  # centre (out), half-travel; z
    # SW_CAP: a printed cap pushed onto the lever from outside, through a slot sized for it,
    # with a ribbed thumb tab outside the wall (the bare lever is too small for a fingertip).
    # The lever is SW_LEVER_W wide; the cap grips it with SW_CAP_FIT a side. SW_KNOB: tab
    # proud of the wall, its reach away from the USB (-Y) and towards it, half-height (Z)
    SW_CAP=False, SW_LEVER_W=1.3, SW_CAP_FIT=0.05, SW_CAP_WALL=0.6, SW_CAP_CLR=0.3,
    SW_KNOB=(2.0, 2.8, 1.3, 2.4),
    SENSOR=(4.9, 2.5), WINDOW_CLR=0.6,         # VL53L1X body, window margin
    LEDS=(118.4, 112.0, 117.4), LED_SLOT_W=2.0,  # LED1-3 and D3 in a column: x, y0, y1
    LED_SLOT=True,          # False: a clear-resin cover diffuses the LEDs, no slot
    FRONT_HT=3.2,       # tallest front part (the USB-C)
    MODULE=(100.5, 100.7, 115.9, 121.2), MODULE_HT=2.4,  # ESP32-S3-MINI-1 (PCB coords)

    BOARD_FIT=0.25, WALL=1.6, LIP=1.5,
    FLOOR=3.8,          # behind the cell: holds the brace strap tunnel (0.5 + 2.5 + 0.8)
    TOP_LIP=0.8,
    SNAP_XS=(0.5, -8.5), SNAP_W=6.0, SNAP_HOOK=0.8, SNAP_FLAT=0.4, SNAP_SLIT=0.8,
    SNAP_GAP=0.6, SNAP_ROOT=1.0,

    BRACE_RAIL_D=3.5,
    STRAP_W=13.0, STRAP_T=2.5, EAR_BAR=2.0, TUNNEL_ROOF=0.5, TUNNEL_FLOOR=1.0,
    TUBE_STRAP_W=13.0,      # tube strap tunnel width (26 for 1" elastic straps: VARIANTS)
    # tube groove floor: None leaves it where the swept V's flat puts it (shared with the
    # brace groove); a number raises it to this far under the tube (steep V angles sink it)
    TUBE_FLOOR_GAP=None,
    # tube strap tunnel over the board instead of in an extension in front of the cover:
    # starts TUNNEL_CORNER_CLR past the groove's corner, and the body drops (SENSOR_DROP
    # grows) until BOARD_ROOF of material is left between the tunnel and the board pocket
    TUNNEL_OVER_BOARD=False, TUNNEL_CORNER_CLR=1.0, BOARD_ROOF=0.8,
    BRACE_STRAP_Y0=3.1,     # tunnel starts 1.5 mm above the bottom wall (clear of the snaps)
    BRACE_RECESS_MARGIN=0.5,  # recess beyond the strap's width, top and bottom
    TUBE_EXIT_R=1.5,    # tube strap's exit edges (the brace strap's get a full half-round)

    # cover
    LID_T=1.0, LID_CLR=0.3,
    BEAD_H=0.35, BEAD_W=0.8,
    LATCHES=((8.5, 5.0), (17.0, 5.0)),       # (x centre, width), clear of the board snaps
    ARM_L=7.0, ARM_T=1.0, NUB=0.5,
    # or screws: COVER_SCREWS replaces the bead and latch arms with three M2 x 8 pan-head
    # self-tappers from the front (as rev 0.3), into ears outside the walls
    COVER_SCREWS=False, EAR_R=2.5, EAR_OUT=0.9, EAR_TOP=2.8,
    # a fourth screw at the -X top corner, inside the outline above the board (the USB-C plug
    # and the tube strap leave no room for an ear there): needs the body dropped further
    TOP_SCREW=False, TOP_SCREW_X_IN=4.0, TOP_SCREW_MARGIN=0.3,
    SCREW_CLEAR=2.4, SCREW_PILOT=1.6, PILOT_CSK=0.0, SCREW_DEPTH=8.0, HEAD_D=4.0, HEAD_SINK=1.6,
    # lap joint instead of a flat seam: the walls' inner LAP_W stands LAP_H proud of the rim
    # (a ring round the board pocket), and the cover drops a skirt round it, onto the walls'
    # outer part. Locates the cover, stiffens its edges, keeps the walls from splaying (it
    # locks the board snaps), and the seam faces down and in. The ridge breaks for the switch
    # slot (the lever passes through it as the board goes in) and a tab on the cover fills it.
    COVER_LAP=False, LAP_W=0.7, LAP_H=0.9, LAP_CLR=0.1, LAP_ZCLR=None,   # Z: over the ridge's top
    # tongue and groove instead: a tongue up the middle of the wall's top, into a groove in the
    # cover's underside with TONGUE_CLR each side and TONGUE_ZCLR over its top
    TONGUE=False, TONGUE_W=0.8, TONGUE_H=0.9, TONGUE_CLR=0.3, TONGUE_ZCLR=0.3,
    # ribs on the cover's outside face (inside, the parts leave only LID_CLR): a rim RIB_INSET
    # in from the outline, two cross ribs (below the sensor window, above the LED slot) and
    # ribs down the cover at RIB_XS (world x). Kept out of the ToF's cone, the LED slot and
    # round the screw heads (driver access).
    COVER_RIBS=False, RIB_W=1.2, RIB_H=1.5, RIB_INSET=1.2, RIB_XS=(-6.5, 12.0),
    RIB_FOV=15.0, RIB_SCREW_CLR=0.8,
    # molded look: no ears. BOTTOM_BAND grows the outline down so the bottom screws sit
    # inside it, at the centres of OUT_R corners (the board snaps get a relief gap behind
    # them so they still flex); SCREWS_INSIDE puts a second top screw at +X, under the saddle.
    # CROWN barrels the cover's face (higher in the middle across X, flush at the sides, so
    # the side openings don't change); LID_RIBS hangs ribs inside over the module (the only
    # part with room over it); REVEAL is a shadow line round the body's top edge at the seam;
    # WINDOW_DRAFT bevels the sensor window out at the ToF's half-angle; CBORE_CHAMFER
    # breaks the counterbores' top edges.
    BOTTOM_BAND=0.0, OUT_R=None, SCREWS_INSIDE=False, CROWN=0.0, LID_RIBS=False,
    LID_RIB_W=1.0, LID_RIB_CLR=0.3, REVEAL=0.0, WINDOW_DRAFT=0.0, CBORE_CHAMFER=0.0,
    # BOARD_SNAPS False drops the flexing snaps in the bottom wall: COVER_POSTS hang from the
    # cover onto the board's bare bottom strip (where the snaps hooked) and clamp it on its
    # ledge. TOP_HOOK (with no top screws): a lip on the saddle overhangs the cover's top edge
    # (HOOK_L into it, HOOK_T thick), the cover tucks its top under it and swings down onto
    # the two bottom screws.
    BOARD_SNAPS=True, COVER_POSTS=False, POST_W=5.0, POST_Y=(0.4, 2.4),
    # EXT_FLOOR_EXTRA thickens the saddle extension's floor (under the tube strap) downward,
    # in front of the cover only, so the body doesn't drop
    EXT_FLOOR_EXTRA=0.0,
    TOP_HOOK=False, HOOK_L=1.5, HOOK_T=0.9, HOOK_CLR=0.1, HOOK_GAP=0.25,  # gap over the
    # cover's tongue, so it can tip in under the lip; HOOK_BACK: the tongue's back face off the
    # saddle (None: HOOK_GAP); HOOK_LEAD: a chamfer on the tongue's top back edge, a lead-in
    HOOK_BACK=None, HOOK_LEAD=0.0,

    ROUND=1.2, ROUND_TOP=0.8,
    GAPS=(45.0, 60.0), CROSSBAR_D=13.0,
)


def rrect_x(x0, x1, y0, y1, z0, z1, r):
    """Box along X with its four X-direction edges rounded to r."""
    s = box(x0, x1, y0 + r, y1 - r, z0, z1).fuse(box(x0, x1, y0, y1, z0 + r, z1 - r))
    for yy in (y0 + r, y1 - r):
        for zz in (z0 + r, z1 - r):
            s = s.fuse(cyl((x0, yy, zz), (x1, yy, zz), r))
    return s.removeSplitter()


def build(p):
    a = math.radians(p['V_ANGLE'] / 2)
    sa, ta = math.sin(a), math.tan(a)
    tube_r, brace_r = p['TUBE_D'] / 2, p['BRACE_D'] / 2
    lin, clr = p['LINER_T'], p['SADDLE_CLR']
    R, RT = p['ROUND'], p['ROUND_TOP']

    sx_, sy_ = p['PCB_SENSOR']

    # groove levels (they don't depend on the body's height)
    hx = tube_r + clr + p['TUBE_HORN_T']
    tube_apex = -(tube_r + lin) / sa
    brace_apex = -(brace_r + clr) + (brace_r + lin) / sa
    flat_d = min(-(tube_r + clr + lin) - tube_apex, brace_apex)
    tube_flat = tube_apex + flat_d
    tube_floor = tube_flat
    if p['TUBE_FLOOR_GAP'] is not None:
        tube_floor = max(tube_flat, -(tube_r + clr + lin) - p['TUBE_FLOOR_GAP'])
    horn_top = min(p['TUBE_HORN_TOP'], tube_apex + (hx - 1.0) / ta)
    st, sw, eb = p['STRAP_T'], p['STRAP_W'], p['EAR_BAR']
    t_y1 = tube_floor - p['TUNNEL_ROOF']                # tube strap tunnel, under the V floor
    t_y0 = t_y1 - st
    drop = p['SENSOR_DROP']
    if p['TUNNEL_OVER_BOARD']:      # board pocket's top BOARD_ROOF under the tunnel
        poy_ = p['PCB_ORIGIN'][1]
        top = -drop + max(poy_ - sy_, poy_ + p['BOARD_H'] - sy_) + p['BOARD_FIT']
        drop += max(0.0, top - (t_y0 - p['BOARD_ROOF']))
        if p['COVER_SCREWS'] and p['TOP_SCREW']:
            # the -X top screw goes in above the board, its head under the cover's top edge
            # (the tunnel's floor): the board drops until the pilot clears its pocket
            top_y = t_y0 - p['TUNNEL_FLOOR'] - p['HEAD_D'] / 2 - p['TOP_SCREW_MARGIN']
            top = -drop + max(poy_ - sy_, poy_ + p['BOARD_H'] - sy_) + p['BOARD_FIT']
            drop += max(0.0, top - (top_y - p['SCREW_PILOT'] / 2 - p['BOARD_ROOF']))

    def W(px, py):      # KiCad -> world XY, seen from the parts side, antenna down
        return sx_ - px, -drop + (py - sy_)

    def wrect(r):
        (xa, ya), (xb, yb) = W(r[0], r[1]), W(r[2], r[3])
        return min(xa, xb), max(xa, xb), min(ya, yb), max(ya, yb)

    # --- levels ----------------------------------------------------------------------
    pox, poy = p['PCB_ORIGIN']
    bx0, bx1, by0, by1 = wrect((pox, poy, pox + p['BOARD_W'], poy + p['BOARD_H']))
    f = p['BOARD_FIT']
    px0, px1, py0, py1 = bx0 - f, bx1 + f, by0 - f, by1 + f          # board pocket
    ox0, ox1, oy0, oy1 = px0 - p['WALL'], px1 + p['WALL'], py0 - p['WALL'], py1 + p['WALL']
    oy0b = oy0 - p['BOTTOM_BAND']                     # outline's bottom (oy0: the wall's)
    Ro = p['OUT_R'] or R                              # outline's bottom corners
    z_board = p['FLOOR'] + p['BAT_T'] + p['BAT_GAP']
    z_front = z_board + p['BOARD_T']
    z_top = z_front + p['LIP']                                         # tray rim
    lid_in = z_front + p['FRONT_HT'] + p['LID_CLR']
    lid_out = lid_in + p['LID_T']

    ys0 = oy1 - 0.5
    y_ext0 = t_y0 - p['TUNNEL_FLOOR']                    # underside of hood + extension
    # the hood must reach down over the board pocket, unless the board sits wholly under the
    # cover (dropped for the top screw)
    assert y_ext0 < py1 or y_ext0 >= py1 + p['WALL'] - 0.01, 'hood must reach down over the board pocket'
    sz0 = -p['BRACE_RAIL_D']
    tw = p['TUBE_STRAP_W']
    if p['TUNNEL_OVER_BOARD']:
        tz0 = brace_apex + p['CORNER_R'] + p['TUNNEL_CORNER_CLR']
        sz1 = max(tz0 + tw + eb, lid_out + eb)
    else:
        tz0 = lid_out + eb
        sz1 = tz0 + tw + eb                              # saddle runs to the tunnel's far side

    # --- tray --------------------------------------------------------------------------
    body = rbox(ox0, ox1, oy0b, oy1, 0, z_top,
                [(Ro, 'z', {'x': ox0, 'y': oy0b}), (Ro, 'z', {'x': ox1, 'y': oy0b}),
                 (R, 'z', {'x': ox1, 'y': oy1})])
    body = body.cut(box(px0, px1, py0, py1, z_board, z_top + 1))                # board
    bf = p['BAT_FIT']
    rx0, rx1, ry0, ry1 = wrect(p['BAT_RECT'])
    bcx, bcy = (rx0 + rx1) / 2, (ry0 + ry1) / 2
    bat = (bcx - p['BAT_W'] / 2 - bf, bcx + p['BAT_W'] / 2 + bf,
           bcy - p['BAT_H'] / 2 - bf, bcy + p['BAT_H'] / 2 + bf)
    body = body.cut(box(bat[0], bat[1], bat[2], bat[3], p['FLOOR'], z_board + 0.01))
    cx0, cx1, cy0, cy1 = wrect(p['CAVITY'])
    body = body.cut(box(cx0, cx1, cy0, cy1, p['FLOOR'], z_board + 0.01))
    jx0, jx1, jy0, jy1 = wrect(p['JST_POCKET'])
    body = body.cut(box(jx0, jx1, jy0, jy1, p['FLOOR'], z_board + 0.01))

    # --- saddle: tube saddle along the top, extension forward, hood over the front ---------
    body = body.fuse(rbox(-hx, hx, ys0, horn_top, sz0, lid_out,
                          [(RT, 'z', {'x': -hx, 'y': horn_top}), (RT, 'z', {'x': hx, 'y': horn_top})]))
    ext = rbox(-hx, hx, y_ext0, horn_top, lid_out - 0.01, sz1,
               [(RT, 'z', {'x': -hx, 'y': horn_top}), (RT, 'z', {'x': hx, 'y': horn_top}),
                (R, 'z', {'x': -hx, 'y': y_ext0}), (R, 'z', {'x': hx, 'y': y_ext0})])
    body = body.fuse(ext)
    if oy1 > y_ext0:
        body = body.fuse(box(ox0, ox1, y_ext0, oy1, z_top - 0.01, lid_out))     # hood
    if py1 > y_ext0 - 1:
        body = body.cut(box(px0, px1, y_ext0 - 1, py1, z_top - 0.02, lid_in))  # over the parts
    # the cover's space (the saddle reaches below the cover's top edge when the body drops)
    body = body.cut(box(ox0 - 6, ox1 + 6, oy0b - 6, y_ext0, z_top, lid_out))

    # brace rail: the tray's outline carried back over the brace
    body = body.fuse(rbox(ox0, ox1, oy0b, ys0 + 0.01, sz0, 0.01,
                          [(Ro, 'z', {'x': ox0, 'y': oy0b}), (Ro, 'z', {'x': ox1, 'y': oy0b})]))
    # brace strap: a straight tunnel across the floor, in front of the brace V floor. The
    # body sits off-centre (-X wall 14 mm from the brace, +X 21.7), so a recess in the +X
    # back corner, the strap's height, brings that exit in to the same distance: the strap
    # pulls evenly on both sides of the brace.
    bt0 = brace_apex - flat_d + p['TUNNEL_ROOF']
    bty0 = oy0 + p['BRACE_STRAP_Y0']
    assert bt0 + st + 0.8 <= p['FLOOR'] + 0.01, 'floor too thin for the brace tunnel'
    assert bty0 + sw <= tube_apex - p['CORNER_R'] + 1.0, 'brace tunnel runs into the groove corner'
    assert bty0 - p['BRACE_RECESS_MARGIN'] >= oy0b + 0.5, 'brace tunnel off the bottom'
    ex = min(-ox0, ox1)                              # each exit this far from the brace
    m = p['BRACE_RECESS_MARGIN']
    brace_tunnel = box(-ex - 1, ex + 1, bty0, bty0 + sw, bt0, bt0 + st)
    # a recess that would leave a sliver under it, in the outline's bottom corner, runs out
    # through the bottom instead
    ry0 = bty0 - m if bty0 - m - oy0b >= Ro + 0.5 else oy0b - 1
    if ox1 > ex + 0.01:
        recess = box(ex, ox1 + 1, ry0, bty0 + sw + m, sz0 - 1, bt0 + st)
    else:
        recess = box(ox0 - 1, -ex, ry0, bty0 + sw + m, sz0 - 1, bt0 + st)
    body = body.cut(brace_tunnel).cut(recess)

    # one groove: up the brace, round CORNER_R, along the tube
    Ra = p['CORNER_R']
    ya, za = tube_apex, brace_apex
    p0, p1 = V(0, oy0b - 5, za), V(0, ya - Ra, za)
    p2, p3 = V(0, ya, za + Ra), V(0, ya, sz1 + 20)
    k = Ra * (1 - 2 ** -0.5)
    pm = V(0, ya - k, za + k)
    path = Part.Wire([Part.LineSegment(p0, p1).toShape(), Part.Arc(p1, pm, p2).toShape(),
                      Part.LineSegment(p2, p3).toShape()])
    D = 40.0
    prof = Part.makePolygon([V(-flat_d * ta, p0.y, za - flat_d), V(flat_d * ta, p0.y, za - flat_d),
                             V(D * ta, p0.y, za - D), V(-D * ta, p0.y, za - D),
                             V(-flat_d * ta, p0.y, za - flat_d)])
    body = body.cut(path.makePipeShell([prof], True, False))
    if tube_floor > tube_flat:      # raise the tube groove's floor (past the corner)
        body = body.fuse(box(-hx, hx, tube_flat - 0.01, tube_floor, za + Ra, sz1))
    # tube strap tunnel, just under the V floor: across the extension, or over the board and
    # out through the tray's top on both sides
    tx0, tx1 = (ox0 - 1, ox1 + 1) if p['TUNNEL_OVER_BOARD'] else (-hx - 1, hx + 1)
    assert t_y0 - p['BOARD_ROOF'] >= py1 - 0.01 or not p['TUNNEL_OVER_BOARD'], 'tunnel on the board'
    body = body.cut(box(tx0, tx1, t_y0, t_y1, tz0, tz0 + tw))

    # --- side-wall cutouts: USB-C plug and switch lever (both on the -X wall) -------------
    ux, uy = W(*p['USB'])
    swx, swy = W(*p['SW'])
    assert ux < 0 and swx < 0

    def side_cut(y0, y1, z0, z1):
        return box(ox0 - 1, px0 + 0.01, y0, y1, z0, z1)
    lz0, lz1 = z_front + p['SW_LEVER_Z'][0], z_front + p['SW_LEVER_Z'][1]
    if p['SEAL_SIDE']:
        uzc, uh, uw = z_front + p['USB_SHELL_H'] / 2, p['USB_WIN_H'] / 2, p['USB_HALF']
        usb_cut = rrect_x(ox0 - 1, px0 + 0.01, uy - uw, uy + uw, uzc - uh, uzc + uh,
                          p['USB_WIN_R'])
        # the lever slides down this slot as the board goes in; the cover closes it above
        sw_sh = p['SW_LEVER'][2] + p['SW_SLOT_CLR']
        sw_cut = side_cut(swy - sw_sh, swy + sw_sh, z_front - 0.01, lz1 + p['SW_SLOT_CLR'])
        if p['SW_CAP']:
            # the slot takes the cap at both ends of its travel; the cover's edge closes it
            cap_lw = p['SW_LEVER_W'] / 2
            cap_trav = p['SW_LEVER'][2] - cap_lw             # lever centre, either way
            cap_w = cap_lw + p['SW_CAP_FIT'] + p['SW_CAP_WALL']
            cap_z1 = lz1 + p['SW_CAP_FIT'] + p['SW_CAP_WALL']
            sw_sh = cap_w + cap_trav + p['SW_CAP_CLR']
            sw_cut = side_cut(swy - sw_sh, swy + sw_sh, z_front - 0.01, cap_z1 + p['SW_CAP_CLR'])
            web = (uy - uw) - (swy + sw_sh)
            assert web >= 0.8, 'switch cap slot runs into the USB window (%.2f)' % web
        elif p['SW_SCOOP_R'] > 0:
            # a finger scoop: a round cut, axis along Z, down to the board pocket's wall at
            # the lever, from the board's front face up through the cover's edge, so the
            # lever stands proud and a fingertip can push it
            rs, sc = p['SW_SCOOP_R'], swy + p['SW_SCOOP_DY']
            sw_cut = sw_cut.fuse(cyl((px0 - rs, sc, z_front), (px0 - rs, sc, lid_out + 5), rs))
            d = px0 - ox0                          # the scoop's edge on the outside face
            web = (uy - uw) - (sc + math.sqrt(rs ** 2 - (rs - d) ** 2))
            assert web >= 0.8, 'switch scoop runs into the USB window (%.2f)' % web
            info_scoop = web
        else:
            assert swx - p['SW_LEVER'][1] > ox0 + p['SW_SCOOP_D'], 'switch lever out past the scoop'
            sw_cut = sw_cut.fuse(box(ox0 - 1, ox0 + p['SW_SCOOP_D'], swy - p['SW_SCOOP_HALF'],
                                     swy + p['SW_SCOOP_HALF'], lz0 - 1.5, lz1 + 1.5))
        body = body.cut(usb_cut).cut(sw_cut)
    else:
        usb_cut = side_cut(uy - p['USB_HALF'], uy + p['USB_HALF'], z_board - 1.5, lid_out + 1)
        sw_cut = side_cut(swy - p['SW_HALF'], swy + p['SW_HALF'], z_board, lid_out + 1)
        body = body.cut(usb_cut).cut(sw_cut)
        swz = z_front + 1.2
        body = body.cut(cyl((ox0 - 0.5, swy - p['SW_HALF'], swz),
                            (ox0 - 0.5, swy + p['SW_HALF'], swz), p['SW_RELIEF_R']))

    # --- lap ridge round the board pocket (COVER_LAP) ---------------------------------------
    rw, rh, lc = p['LAP_W'], p['LAP_H'], p['LAP_CLR']
    lap_ring = y_ext0 >= py1 + rw + lc + 0.3      # top wall under the cover: close the ring
    lap_y1 = py1 + rw if lap_ring else y_ext0
    sw_notch = None
    if p['SEAL_SIDE']:
        sh = sw_sh
        sw_notch = box(ox0 - 1, px0 + 0.01, swy - sh, swy + sh, z_top - 0.02, z_top + rh + 1)
    if p['COVER_LAP']:
        ridge = box(px0 - rw, px1 + rw, py0 - rw, lap_y1, z_top - 0.01, z_top + rh).cut(
            box(px0, px1, py0, py1 if lap_ring else y_ext0 + 1, z_top - 1, z_top + rh + 1))
        ridge = ridge.cut(usb_cut).cut(sw_cut)
        if sw_notch is not None:
            ridge = ridge.cut(sw_notch)
        body = body.fuse(ridge)
    tg_ring = False
    if p['TONGUE']:     # tongue up the middle of the wall top, round the board pocket
        wc, tw, th, tc = p['WALL'] / 2, p['TONGUE_W'] / 2, p['TONGUE_H'], p['TONGUE_CLR']
        tg_ring = y_ext0 >= py1 + wc + tw + tc + 0.3       # top wall under the cover
        tg_y1 = py1 + wc + tw if tg_ring else y_ext0
        tongue = box(px0 - wc - tw, px1 + wc + tw, py0 - wc - tw, tg_y1, z_top - 0.01,
                     z_top + th).cut(
            box(px0 - wc + tw, px1 + wc - tw, py0 - wc + tw,
                py1 + wc - tw if tg_ring else y_ext0 + 1, z_top - 1, z_top + th + 1))
        tongue = tongue.cut(usb_cut).cut(sw_cut)
        if sw_notch is not None:
            tongue = tongue.cut(sw_notch)
        body = body.fuse(tongue)

    # --- board retention: fixed top lip, flexing snaps in the bottom wall ----------------
    z_hook = z_front + 0.1
    lip_x = [(px0 + 1.0, ux - p['USB_HALF']), (ux + p['USB_HALF'], px1 - 1.0)]
    for lx0, lx1 in lip_x:
        if lx1 - lx0 > 2.0:
            body = body.fuse(box(lx0, lx1, py1 - p['TOP_LIP'], py1 + 0.01, z_hook, z_top))
    n = 2 ** -0.5
    hw, s = p['SNAP_W'] / 2, p['SNAP_SLIT']
    for c in (p['SNAP_XS'] if p['BOARD_SNAPS'] else ()):
        for sx in (c - hw - s, c + hw):
            body = body.cut(box(sx, sx + s, oy0 - 1, py0 + p['SNAP_GAP'], p['SNAP_ROOT'],
                                z_top + rh + 1))
        body = body.cut(box(c - hw - s, c + hw + s, py0 - 0.01, py0 + p['SNAP_GAP'],
                            p['SNAP_ROOT'], z_board + 0.01))
        if p['BOTTOM_BAND'] > 0:    # the band would stiffen the arm: a gap behind it
            body = body.cut(box(c - hw - s, c + hw + s, oy0 - 1.0, oy0 + 0.01,
                                p['SNAP_ROOT'], z_top + rh + 1))
        body = body.fuse(box(c - hw, c + hw, py0 - 0.01, py0 + p['SNAP_HOOK'], z_hook, z_top))
        qy, qz = py0 + p['SNAP_HOOK'], z_hook + p['SNAP_FLAT']
        kk, h = 5.0, 6.0
        pts = [(c - hw - 0.01, qy + kk, qz - kk), (c - hw - 0.01, qy - kk, qz + kk),
               (c - hw - 0.01, qy - kk + h * n, qz + kk + h * n),
               (c - hw - 0.01, qy + kk + h * n, qz - kk + h * n)]
        body = body.cut(prism(pts, (p['SNAP_W'] + 0.02, 0, 0)))

    # --- cover ---------------------------------------------------------------------------
    crown = p['CROWN']
    zf = lid_out + crown + 1                           # above the face, for through cuts
    lid = rbox(ox0, ox1, oy0b, y_ext0, z_top, lid_out + crown,
               [(Ro, 'z', {'x': ox0, 'y': oy0b}), (Ro, 'z', {'x': ox1, 'y': oy0b})])
    face_z = lambda x: lid_out                         # the face's height at x
    if crown > 0:       # barrel the face across X: flush at both sides, crown in the middle
        cxm, half = (ox0 + ox1) / 2, (ox1 - ox0) / 2
        Rc = (half ** 2 + crown ** 2) / (2 * crown)
        zcc = lid_out + crown - Rc
        crown_cyl = cyl((cxm, oy0b - 5, zcc), (cxm, y_ext0 + 5, zcc), Rc)
        lid = lid.common(crown_cyl).removeSplitter()
        face_z = lambda x: zcc + math.sqrt(Rc ** 2 - (x - cxm) ** 2)
        def crown_edges(sh):
            out = []
            for f in sh.Faces:
                if f.Surface.__class__.__name__ != 'Cylinder' or abs(f.Surface.Radius - Rc) > 1e-3:
                    continue
                for e in f.OuterWire.Edges:
                    bb = e.BoundBox
                    if bb.YLength < 1e-6 and abs(bb.YMin - y_ext0) < 1e-4:
                        continue                       # against the saddle: stays sharp
                    out += [i + 1 for i, se in enumerate(sh.Edges) if se.isSame(e)]
            return out
        nxt = fillet_edges(lid, [(i, R) for i in crown_edges(lid)])
        if nxt is None:
            left = 0
            for _ in range(12):
                for i in crown_edges(lid):
                    nxt = fillet_edges(lid, [(i, R)])
                    if nxt is not None:
                        lid = nxt
                        break
                else:
                    break
            print('cover crown: edge-by-edge rounding')
        else:
            lid = nxt
    lid = lid.cut(box(px0, px1, py0, py1, z_top - 0.01, lid_in))              # over the parts
    lid = lid.cut(usb_cut).cut(sw_cut)
    ww = p['SENSOR'][0] / 2 + p['WINDOW_CLR']
    wh = p['SENSOR'][1] / 2 + p['WINDOW_CLR']
    sy = -drop
    lid = lid.cut(box(-ww, ww, sy - wh, sy + wh, z_top - 1, zf))                # sensor window
    if p['WINDOW_DRAFT'] > 0:       # bevel it out at the ToF's half-angle, lid_in to the face
        def rect_w(z, g):
            return Part.makePolygon([V(-ww - g, sy - wh - g, z), V(ww + g, sy - wh - g, z),
                                     V(ww + g, sy + wh + g, z), V(-ww - g, sy + wh + g, z),
                                     V(-ww - g, sy - wh - g, z)])
        g1 = (zf - lid_in) * math.tan(math.radians(p['WINDOW_DRAFT']))
        lid = lid.cut(Part.makeLoft([rect_w(lid_in, 0), rect_w(zf, g1)], True))
    lx, ly0 = W(p['LEDS'][0], p['LEDS'][1])
    _, ly1 = W(p['LEDS'][0], p['LEDS'][2])
    lw = p['LED_SLOT_W'] / 2
    if p['LED_SLOT']:
        lid = lid.cut(box(lx - lw, lx + lw, min(ly0, ly1) - 1.0, max(ly0, ly1) + 1.0,
                          z_top - 1, zf))                                       # LED slot
    if p['LID_RIBS']:       # under the skin, over the module: a cross, tied into the walls
        mx0, mx1, my0, my1 = wrect(p['MODULE'])
        rz0 = z_front + p['MODULE_HT'] + p['LID_RIB_CLR']
        hwr = p['LID_RIB_W'] / 2
        mxc, myc = (mx0 + mx1) / 2, (my0 + my1) / 2
        assert rz0 < lid_in - 0.3, 'no room for ribs over the module'
        lid = lid.fuse(box(mx0 + 0.5, px1 + 0.01, myc - hwr, myc + hwr, rz0, lid_in + 0.01))
        lid = lid.fuse(box(mxc - hwr, mxc + hwr, py0 - 0.01, my1 - 0.5, rz0, lid_in + 0.01))
    xf = p['EXT_FLOOR_EXTRA']
    if xf > 0:              # thicker extension floor, in front of the cover's face
        ye = y_ext0 - xf
        assert p['TUNNEL_FLOOR'] > 0.9
        # with the top hook it runs back into the lip (one underside with it); else it starts
        # clear of the cover's face
        ze0 = lid_out - p['HOOK_T'] if p['TOP_HOOK'] else lid_out + crown + 0.2
        floor = rbox(-hx, hx, ye, y_ext0 + 0.9, ze0, sz1,
                              [(R, 'z', {'x': -hx, 'y': ye}), (R, 'z', {'x': hx, 'y': ye})])
        body = body.fuse(floor.cut(usb_cut))
        body = body.removeSplitter()
    if p['TOP_HOOK']:       # lip on the saddle over the cover's top edge; the cover's rebate
        hl, ht, hc = p['HOOK_L'], p['HOOK_T'], p['HOOK_CLR']
        lip = box(ox0, ox1, y_ext0 - hl, y_ext0 + 0.01, lid_out - ht, lid_out + crown + 0.01)
        if crown > 0:
            lip = lip.common(crown_cyl)
        body = body.fuse(lip.cut(usb_cut)).removeSplitter()
        lid = lid.cut(box(ox0 - 1, ox1 + 1, y_ext0 - hl - hc, y_ext0 + 1,
                          lid_out - ht - p['HOOK_GAP'], zf))
        # and its back face, hidden under the lip, stands off the saddle so it can tip in
        hb = p['HOOK_GAP'] if p['HOOK_BACK'] is None else p['HOOK_BACK']
        lid = lid.cut(box(ox0 - 1, ox1 + 1, y_ext0 - hb, y_ext0 + 1, z_top - 1, zf))
        if p['HOOK_LEAD'] > 0:  # lead-in: chamfer the tongue's top back edge
            c, zt = p['HOOK_LEAD'], lid_out - ht - p['HOOK_GAP']
            lid = lid.cut(prism([(ox0 - 1, y_ext0 - hb + 0.01, zt + 0.01),
                                 (ox0 - 1, y_ext0 - hb - c, zt + 0.01),
                                 (ox0 - 1, y_ext0 - hb + 0.01, zt - c)], (ox1 - ox0 + 2, 0, 0)))
        hook_tongue = lid_out - ht - p['HOOK_GAP'] - z_top
    else:
        hook_tongue = None
    screws = []
    if not p['COVER_SCREWS']:
        # bead along the cover's top edge (across X), into a groove in the hood's underside
        bz = (lid_in + lid_out) / 2
        bw, bh = p['BEAD_W'], p['BEAD_H']
        bx_a = px0 + 0.5                                    # past the USB-C / switch notches
        lid = lid.fuse(prism([(bx_a, y_ext0 - 0.01, bz - bw / 2), (bx_a, y_ext0 - 0.01, bz + bw / 2),
                              (bx_a, y_ext0 + bh, bz)], (ox1 - 1 - bx_a, 0, 0)))
        body = body.cut(prism([(bx_a - 0.2, y_ext0 - 0.01, bz - bw / 2 - 0.15),
                               (bx_a - 0.2, y_ext0 - 0.01, bz + bw / 2 + 0.15),
                               (bx_a - 0.2, y_ext0 + bh + 0.12, bz)], (ox1 - 0.6 - bx_a, 0, 0)))
        # latch arms under the bottom wall; the nub's ramp leads as the cover goes on (-Z)
        za_ = z_top - p['ARM_L']
        for lxc, lwid in p['LATCHES']:
            xa, xb = lxc - lwid / 2, lxc + lwid / 2
            lid = lid.fuse(box(xa, xb, oy0 - p['ARM_T'], oy0 + 0.01, z_top - 0.01, lid_out - R - 0.5))
            lid = lid.fuse(box(xa, xb, oy0 - p['ARM_T'], oy0, za_, z_top + 0.01))
            nub = [(xa, oy0 - 0.01, za_), (xa, oy0 - 0.01, za_ + 1.2), (xa, oy0 + p['NUB'], za_ + 1.2),
                   (xa, oy0 + p['NUB'], za_ + 0.7)]
            lid = lid.fuse(prism(nub, (lwid, 0, 0)))
            body = body.cut(box(xa - 0.2, xb + 0.2, oy0 - 0.01, oy0 + p['NUB'] + 0.1,
                                za_ - 0.2, za_ + 1.4))
    elif p['SCREWS_INSIDE']:
        # all four inside the outline: the bottom two in the band, at the corners' centres;
        # the top two above the board, the +X one under the saddle (no body past it)
        yb = oy0b + Ro
        assert yb + p['SCREW_PILOT'] / 2 <= py0 - 0.6, 'bottom screw pilot into the pocket'
        if p['BOARD_SNAPS']:
            assert yb + p['SCREW_PILOT'] / 2 + 0.5 <= oy0 - 1.0, 'bottom screw in the snap gap'
        screws = [(ox0 + Ro, yb), (ox1 - Ro, yb)]
        if p['TOP_SCREW']:
            tsy = y_ext0 - p['HEAD_D'] / 2 - p['TOP_SCREW_MARGIN']
            assert tsy - p['SCREW_PILOT'] / 2 - p['BOARD_ROOF'] >= py1 - 0.01, 'top screw on the board'
            screws += [(ox0 + p['TOP_SCREW_X_IN'], tsy),
                       (min(ox1 - p['TOP_SCREW_X_IN'], hx - p['HEAD_D'] / 2 - 0.6), tsy)]
        else:
            assert p['TOP_HOOK'], 'two screws need the top hook'
    else:
        # screwed cover: an ear on the body and one on the cover at each screw, outside the
        # walls (the walls are too thin to take a screw): both bottom corners, and the +X
        # side near the top (the -X side has the USB-C and switch cutouts up to the hood)
        er, eo = p['EAR_R'], p['EAR_OUT']
        screws = [(ox0 - eo, oy0 - eo), (ox1 + eo, oy0 - eo), (ox1 + eo, y_ext0 - p['EAR_TOP'])]
        if p['TOP_SCREW']:
            tsy = y_ext0 - p['HEAD_D'] / 2 - p['TOP_SCREW_MARGIN']
            assert tsy - p['SCREW_PILOT'] / 2 - p['BOARD_ROOF'] >= py1 - 0.01, 'top screw on the board'
            screws.append((ox0 + p['TOP_SCREW_X_IN'], tsy))
        ez0 = bt0 + st + 0.5                    # above the brace strap where it leaves the sides
        keep_out = box(px0, px1, py0, py1, -1, lid_in)        # the board pocket stays clear
        for kx, ky in screws[:3]:               # the top screw is inside the outline: no ear
            body = body.fuse(cyl((kx, ky, ez0), (kx, ky, z_top), er).cut(keep_out))
            lid = lid.fuse(cyl((kx, ky, z_top), (kx, ky, lid_out), er).cut(keep_out))
    if p['COVER_LAP']:      # the cover's rebate over the ridge, with a tab into the switch notch
        reb = box(px0 - rw - lc, px1 + rw + lc, py0 - rw - lc,
                  py1 + rw + lc if lap_ring else y_ext0 + 1, z_top - 0.01,
                  z_top + rh + (lc if p['LAP_ZCLR'] is None else p['LAP_ZCLR']))
        if sw_notch is not None:
            reb = reb.cut(box(ox0 - 2, px0 + 0.01, swy - sh + lc, swy + sh - lc,
                              z_top - 1, z_top + rh + 2))
        lid = lid.cut(reb)
    if p['TONGUE']:         # the groove in the cover's underside, over the tongue
        g = tw + tc
        zg = z_top + th + p['TONGUE_ZCLR']
        groove = box(px0 - wc - g, px1 + wc + g, py0 - wc - g,
                     py1 + wc + g if tg_ring else y_ext0 + 1, z_top - 0.01, zg).cut(
            box(px0 - wc + g, px1 + wc - g, py0 - wc + g,
                py1 + wc - g if tg_ring else y_ext0 + 2, z_top - 1, zg + 1))
        lid = lid.cut(groove)
    if p['COVER_POSTS']:    # clamp the board's bare bottom strip on its ledge
        for c in p['SNAP_XS']:
            lid = lid.fuse(box(c - p['POST_W'] / 2, c + p['POST_W'] / 2, by0 + p['POST_Y'][0],
                               by0 + p['POST_Y'][1], z_front, lid_in + 0.01))

    # --- rounded outlines: back face, extension front, cover front ----------------------
    body = body.removeSplitter()
    lid = lid.removeSplitter()

    def groove_or_seam(e):
        bb = e.BoundBox
        if bb.YMin > ys0 + 0.5 and bb.XLength > 1e-3 and bb.YMax > horn_top - RT - 1e-3 \
                and abs(bb.XMax) < hx - 0.5 and abs(bb.XMin) < hx - 0.5:
            return True                              # tube groove edges
        if bb.YMin > y_ext0 + 0.5 and bb.XLength > 1e-3 and bb.YMax < horn_top - RT and \
                bb.XMin > -hx + 0.5 and bb.XMax < hx - 0.5:
            return True                              # groove floor
        if bb.YMax > horn_top - RT + 1e-3:
            return True                              # narrow horn tops
        if bb.XLength < 1e-6 and abs(bb.XMin) < hx - 0.5 and bb.YMin < ys0:
            return True                              # brace groove sides (back face)
        if bb.YLength < 1e-6 and abs(bb.YMin - y_ext0) < 1e-4:
            return True                              # cover / hood seam
        return False
    body = round_outline(body, sz0, R, groove_or_seam, 'back')
    # the strap recess's edges on the side face it opens through
    xs = ox1 if ox1 > ex + 0.01 else ox0
    ry = (bty0 - m, bty0 + sw + m)
    rz = bt0 + st
    def rec_edges(sh):
        out = []
        for i, e in enumerate(sh.Edges):
            b = e.BoundBox
            if b.XLength > 1e-6 or abs(b.XMin - xs) > 1e-4 or e.Curve.__class__.__name__ != 'Line':
                continue
            on_top_bot = b.YLength < 1e-6 and any(abs(b.YMin - y) < 1e-4 for y in ry)
            on_front = b.ZLength < 1e-6 and abs(b.ZMin - rz) < 1e-4 and ry[0] - 1e-4 < b.YMin
            if on_top_bot or on_front:
                out.append(i + 1)
        return out
    rounded = fillet_edges(body, [(i, R) for i in rec_edges(body)])
    if rounded is not None:
        body = rounded
    else:                                   # one edge at a time
        left = 0
        while True:
            cand = rec_edges(body)
            for i in cand:
                nxt = fillet_edges(body, [(i, R)])
                if nxt is not None:
                    body = nxt
                    break
            else:
                left = len(cand)
                break
        if left:
            print('strap recess: %d side edge(s) left square' % left)

    # strap bends: round the edges each strap wraps round as it leaves its tunnel, over the
    # strap's width only (a shallow rounded channel), so no square edge bears on the strap.
    # Brace strap: the wall between the tunnel and the back face becomes a half-round.
    rb = (bt0 - sz0) / 2
    zc = (bt0 + sz0) / 2
    by_a, by_b = bty0 - m, bty0 + sw + m
    for xe, sg in ((-ex, 1), (ex, -1)):             # exit face, direction into the body
        xc = xe + sg * rb
        cut = box(xe - sg * 1.0, xc, by_a, by_b, sz0 - 1, bt0)
        body = body.cut(cut.cut(cyl((xc, by_a - 1, zc), (xc, by_b + 1, zc), rb)))
    # tube strap: its top exit edges, where it turns up toward the tube
    rt = p['TUBE_EXIT_R']
    tz_a, tz_b = tz0 - m, tz0 + tw + m
    for sg in (-1, 1):
        xc, yc = sg * (hx - rt), t_y1 + rt
        cut = box(xc, sg * (hx + 1), t_y1, yc, tz_a, tz_b)
        body = body.cut(cut.cut(cyl((xc, yc, tz_a - 1), (xc, yc, tz_b + 1), rt)))
    body = round_outline(body, sz1, R, groove_or_seam, 'extension front')
    lid = round_outline(lid, lid_out, R, groove_or_seam, 'cover front')
    for kx, ky in screws:     # M2 x 8 self-tappers from the front, heads counterbored
        lid = lid.cut(cyl((kx, ky, z_top - 1), (kx, ky, zf), p['SCREW_CLEAR'] / 2))
        lid = lid.cut(cyl((kx, ky, lid_out - p['HEAD_SINK']), (kx, ky, zf), p['HEAD_D'] / 2))
        ch = p['CBORE_CHAMFER']
        if ch > 0:
            zs = face_z(kx)
            lid = lid.cut(Part.makeCone(p['HEAD_D'] / 2, p['HEAD_D'] / 2 + ch + 1.0, ch + 1.0,
                                        V(kx, ky, zs - ch), V(0, 0, 1)))
        body = body.cut(cyl((kx, ky, z_top - p['SCREW_DEPTH']), (kx, ky, z_top + 0.5),
                            p['SCREW_PILOT'] / 2))
        if p['PILOT_CSK'] > 0:  # a countersink at the pilot's mouth: the thread starts below the edge
            c = p['PILOT_CSK']
            body = body.cut(Part.makeCone(p['SCREW_PILOT'] / 2, p['SCREW_PILOT'] / 2 + c + 0.5,
                                          c + 0.5, V(kx, ky, z_top - c), V(0, 0, 1)))
    if p['COVER_RIBS']:
        rbw, rbh, ins = p['RIB_W'], p['RIB_H'], p['RIB_INSET']
        z0r, z1r = lid_out - 0.01, lid_out + rbh
        fx0, fx1, fy0, fy1 = ox0 + ins, ox1 - ins, oy0 + ins, y_ext0 - ins
        ribs = box(fx0, fx1, fy0, fy1, z0r, z1r).cut(
            box(fx0 + rbw, fx1 - rbw, fy0 + rbw, fy1 - rbw, z0r - 1, z1r + 1))
        led_top = max(ly0, ly1) + 1.0
        for yy in ((fy0 + rbw + sy - wh) / 2, (led_top + fy1 - rbw) / 2):
            ribs = ribs.fuse(box(fx0, fx1, yy - rbw / 2, yy + rbw / 2, z0r, z1r))
        for xx in p['RIB_XS']:
            ribs = ribs.fuse(box(xx - rbw / 2, xx + rbw / 2, fy0, fy1, z0r, z1r))
        # the ToF looks out through the window: the cone from the sensor face to the rib tops
        sp = (z1r - (z_front + 1.56)) * math.tan(math.radians(p['RIB_FOV'])) + 0.3
        ribs = ribs.cut(box(-ww - sp, ww + sp, sy - wh - sp, sy + wh + sp, z0r - 1, z1r + 1))
        ribs = ribs.cut(box(lx - lw - 0.5, lx + lw + 0.5, min(ly0, ly1) - 1.5, led_top + 0.5,
                            z0r - 1, z1r + 1))
        for kx, ky in screws:
            ribs = ribs.cut(cyl((kx, ky, z0r - 1), (kx, ky, z1r + 1),
                                p['HEAD_D'] / 2 + p['RIB_SCREW_CLR']))
        lid = lid.fuse(ribs).removeSplitter()
    rv = p['REVEAL']
    if rv > 0:      # shadow line: the body's outer top edge stepped in, under the cover's edge
        inner = rbox(ox0 + rv, ox1 - rv, oy0b + rv, y_ext0 + 1, z_top - rv - 1, z_top + 1,
                     [(Ro - rv, 'z', {'x': ox0 + rv, 'y': oy0b + rv}),
                      (Ro - rv, 'z', {'x': ox1 - rv, 'y': oy0b + rv})])
        body = body.cut(box(ox0 - 5, ox1 + 5, oy0b - 5, y_ext0, z_top - rv, z_top + 0.01).cut(inner))

    # --- reference bodies ------------------------------------------------------------------
    def part(rect, ht):
        x0, x1, y0, y1 = wrect(rect)
        return box(x0, x1, y0, y1, z_front, z_front + ht)
    usb_ref = box(ux - 4.0, ux + 5.3, uy - 4.47, uy + 4.47, z_front, z_front + p['FRONT_HT'])
    refs = {
        'tube': cyl((0, 0, -15), (0, 0, sz1 + 15), tube_r),
        'brace': cyl((0, oy0 - 15, -(brace_r + clr)), (0, 0, -(brace_r + clr)), brace_r),
        'board': box(bx0, bx1, by0, by1, z_board, z_front),
        'battery': box(bcx - p['BAT_W'] / 2, bcx + p['BAT_W'] / 2, bcy - p['BAT_H'] / 2,
                       bcy + p['BAT_H'] / 2, p['FLOOR'] + 0.1, p['FLOOR'] + 0.1 + p['BAT_T']),
        'module': part(p['MODULE'], p['MODULE_HT']),
        'usb': usb_ref,
        'switch': box(swx - 1.4, swx + 1.4, swy - 3.35, swy + 3.35, z_front, z_front + 1.4).fuse(
            box(swx - p['SW_LEVER'][1], swx - p['SW_LEVER'][0], swy - p['SW_LEVER'][2],
                swy + p['SW_LEVER'][2], lz0, lz1)),     # body, lever (both positions)
        'sensor': box(-p['SENSOR'][0] / 2, p['SENSOR'][0] / 2, sy - p['SENSOR'][1] / 2,
                      sy + p['SENSOR'][1] / 2, z_front, z_front + 1.56),
        'lid': lid,
    }
    # J2, the battery connector (JST SH, horizontal) on the board's back, and the cell's plug
    # in it: the plug goes in towards -Y (PCB), its leads come out of its back
    jx, jy = p['JST']
    jz = z_board - p['JST_HT']
    x0, x1, y0, y1 = wrect((jx - 2.0, jy - 2.575, jx + 2.0, jy + 1.675))
    refs['jst'] = box(x0, x1, y0, y1, jz, z_board)
    x0, x1, y0, y1 = wrect((jx - 2.0, jy - 2.575 - p['JST_PLUG_L'], jx + 2.0, jy - 2.575 + 0.01))
    refs['jst'] = refs['jst'].fuse(box(x0, x1, y0, y1, jz + 0.1, z_board - 0.1))
    # the cell as it is: a silver pouch with rounded edges, its sealed flange at the tab end
    # (+X, towards J2), the protection board folded over the tabs under orange tape, and two
    # leads (red, black) round into the J2 plug's back
    bz0, bz1 = p['FLOOR'] + 0.1, p['FLOOR'] + 0.1 + p['BAT_T']
    bxa, bxb = bcx - p['BAT_W'] / 2, bcx + p['BAT_W'] / 2
    bya, byb = bcy - p['BAT_H'] / 2, bcy + p['BAT_H'] / 2
    pcm, seal = p['BAT_PCM_L'], 0.8
    xp = bxb - pcm                                       # pouch body ends here
    pouch = box(bxa, xp - seal, bya, byb, bz0, bz1)
    rr = min(1.0, p['BAT_T'] / 2 - 0.05)
    pouch = pouch.makeFillet(rr, [e for e in pouch.Edges if e.BoundBox.ZLength < 1e-3])  # faces' rims
    zm = (bz0 + bz1) / 2
    pouch = pouch.fuse(box(xp - seal - 0.5, xp, bya + 0.3, byb - 0.3, zm - 0.25, zm + 0.25))   # seal
    refs['battery'] = pouch.removeSplitter()
    th = p['BAT_PCM_T']
    refs['battery tape'] = box(xp, bxb, bya + 0.6, byb - 0.6, zm - th / 2, zm + th / 2)
    jxw = W(jx, jy)[0]
    yb = W(jx, jy - 2.575 - p['JST_PLUG_L'])[1]           # plug's back face
    zp = z_board - p['JST_HT'] / 2
    wr = p['BAT_WIRE_D'] / 2
    jy0 = wrect(p['JST_POCKET'])[2]
    ye = max(bya + 2.0, jy0 + 0.5 + wr)                  # leads leave the board near the bottom
    for k, (name, dx) in enumerate((('wire red', -0.5), ('wire black', 0.5))):
        xw = jxw + dx
        yl = jy0 + 0.6 + wr + 0.9 * k                     # the loop's low point, in the pocket
        pts = [V(bxb - 0.2, ye + 1.0 * k, zm), V(bxb + 1.0, ye + 1.0 * k, zm),
               V(xw, yl, zm + 0.6), V(xw, yb - 0.8, zp), V(xw, yb + 0.3, zp)]
        w = None
        for a_, b_ in zip(pts, pts[1:]):
            seg = Part.makeCylinder(wr, (b_ - a_).Length, a_, b_ - a_)
            w = seg if w is None else w.fuse(seg)
        for q in pts[1:-1]:
            w = w.fuse(Part.makeSphere(wr, q))
        refs[name] = w.removeSplitter()
    if p['SEAL_SIDE']:      # TPU bung for the USB-C window, with a pull tab above the cover
        e, fl = 0.05, 1.0
        plug = rrect_x(ox0 - 0.01, px0 - 0.1, uy - uw + e, uy + uw - e, uzc - uh + e,
                       uzc + uh - e, p['USB_WIN_R'] - e)
        plug = plug.fuse(rrect_x(ox0 - fl, ox0, uy - uw - fl, uy + uw + fl, uzc - uh - fl,
                                 uzc + uh + fl, p['USB_WIN_R'] + fl))
        plug = plug.common(box(ox0 - 5, px0, uy - 20, uy + 20, 0, lid_out))
        plug = plug.fuse(box(ox0 - fl, ox0, uy - 2.5, uy + 2.5, lid_out - 0.01, lid_out + 3.0))
        refs['usb plug'] = plug.removeSplitter()
    if p['SEAL_SIDE'] and p['SW_CAP']:
        # the switch cap, on the lever at its -Y end (the other end is checked in export):
        # a sleeve over the lever (open on the board side) out through the slot to a ribbed tab
        f, (kp, kd, ku, kz) = p['SW_CAP_FIT'], p['SW_KNOB']
        xin = swx - p['SW_LEVER'][0] - 0.15            # short of the switch body
        xk = ox0 - p['SW_CAP_CLR']                     # the tab's inner face, off the wall
        cz0 = z_front + 0.1

        def switch_cap(yc):
            cap = box(xk - 0.01, xin, yc - cap_w, yc + cap_w, cz0, cap_z1)
            cap = cap.cut(box(swx - p['SW_LEVER'][1] - 0.1, xin + 1, yc - cap_lw - f,
                              yc + cap_lw + f, cz0 - 1, lz1 + f))
            zc = (cz0 + cap_z1) / 2
            tab = rrect_x(xk - kp, xk, yc - kd, yc + ku, zc - kz, zc + kz, 0.8)
            for k in range(-2, 3):                     # ribs across the push direction
                zr = zc + 0.9 * k
                tab = tab.fuse(box(xk - kp - 0.35, xk - kp + 0.01, yc - kd + 0.5, yc + ku - 0.5,
                                   zr - 0.2, zr + 0.2))
            return cap.fuse(tab).removeSplitter()
        refs['switch cap'] = switch_cap(swy - cap_trav)
        cap_info = dict(switch_cap_alt=switch_cap(swy + cap_trav), sw_slot_web=web)
    cr = p['CROSSBAR_D'] / 2
    for g in p['GAPS']:
        refs['crossbar %g' % g] = cyl((0, oy0 - 15, g + cr), (0, -12, g + cr), cr)
    info = dict(hook_tongue=hook_tongue, z_top=z_top, lid_out=lid_out, sz1=sz1, oy0=oy0, oy1=oy1, ox0=ox0, ox1=ox1,
                y_ext0=y_ext0, sensor_face=z_front + 1.56, bty0=bty0, bt0=bt0, tz0=tz0,
                ex=ex, sz0=sz0, screws=screws, drop=drop, tube_floor=tube_floor, horn_top=horn_top,
                t_y0=t_y0, hx=hx)
    if 'switch cap' in refs:
        info.update(cap_info)
    return body, refs, info


# Output variants: file suffix -> parameter changes. '_1in' takes a 1" (26 mm) elastic
# hook-and-loop tube strap in a tunnel over the board (the body drops to make room), with
# steeper 90 deg grooves and lower tube horns, so the saddle sits lower on the tube; its
# cover is screwed on (the snaps didn't hold well), seats in a lap joint, and has a 1.5 mm skin
# (the 1.0 mm flat one was very flimsy), and is styled like a molded part: crowned cover with
# ribs inside, no screw ears, a shadow line at the seam, a bevelled sensor window. (Outside
# ribs, COVER_RIBS, were tried and dropped for looks.) The cover tucks its top edge under a lip
# on the saddle and takes two recessed screws at the bottom; it clamps the board (no snaps).
# Dropping the top screws lets the body sit ~4 mm higher (sensor 34 mm below the tube).
VARIANTS = {'': {}, '_1in': {'TUBE_STRAP_W': 26.0, 'TUNNEL_OVER_BOARD': True, 'V_ANGLE': 90.0,
                             'TUBE_HORN_TOP': -6.5, 'TUBE_FLOOR_GAP': 0.3,
                             'COVER_SCREWS': True, 'TOP_SCREW': False, 'SEAL_SIDE': True,
                             # tongue and groove: the printed lap joint wouldn't go together
                             # at 0.1 or 0.25 a side (the skirt had to be cut off). 2.4 mm
                             # walls make room for a 0.8 tongue in a 1.4 groove (0.3 a side)
                             'COVER_LAP': False, 'TONGUE': True, 'WALL': 2.4,
                             'LID_T': 1.5,
                             'BOARD_SNAPS': False, 'COVER_POSTS': True,
                             'STRAP_W': 26.0, 'BRACE_STRAP_Y0': -1.2,  # 1" brace strap too,
                             # dropped into the room the snaps left
                             'TOP_HOOK': True, 'HOOK_T': 0.7, 'HOOK_CLR': 0.6, 'HOOK_GAP': 0.6,
                             'HOOK_BACK': 0.6, 'HOOK_LEAD': 0.4,   # 0.35 printed too tight
                             'EXT_FLOOR_EXTRA': 1.5,
                             # 502525 cell: the pocket runs down over the old bottom ledge;
                             # the board's bottom edge keeps a 0.7 mm ledge, its J2 side two pads
                             # J2's pocket runs down to the same ledge, so the plug and its
                             # leads have room to flex
                             'BAT_H': 25.0, 'BAT_RECT': (107.0, 101.0, 132.0, 126.0),
                             'JST_POCKET': (100.4, 100.7, 107.0, 117.6),
                             # printed: the board was too tight at 0.25, the M2 screws split
                             # the corners at a 1.6 pilot, and the switch lever sat 1.6 mm
                             # inside the wall, out of reach of a fingertip
                             'BOARD_FIT': 0.4, 'SCREW_PILOT': 1.85, 'PILOT_CSK': 0.4,
                             # the scoop still wasn't enough: a push-on cap with a thumb tab
                             'SW_CAP': True,
                             # USB-C window for bulky shielded overmolds: 12.8 x 7.4
                             'USB_HALF': 6.4, 'USB_WIN_H': 7.4, 'USB_WIN_R': 2.0,
                             'LED_SLOT': False,     # printed in clear resin: LEDs show through
                             'BOTTOM_BAND': 2.7, 'OUT_R': 2.5, 'SCREWS_INSIDE': True,
                             'CROWN': 1.0, 'LID_RIBS': True,
                             'WINDOW_DRAFT': 15.0, 'CBORE_CHAMFER': 0.4}}


def main():
    for suffix, changes in VARIANTS.items():
        print('--- slidepod_mount_rev02s%s' % suffix)
        export(dict(P, **changes), suffix)


def export(P, suffix):
    body, refs, info = build(P)
    bb = body.BoundBox
    print('mount bbox mm: (%.1f, %.1f, %.1f) - (%.1f, %.1f, %.1f), volume %.0f mm3, valid %s'
          % (bb.XMin, bb.YMin, bb.ZMin, bb.XMax, bb.YMax, bb.ZMax, body.Volume, body.isValid()))
    print('body x %.1f..%.1f, y %.1f..%.1f (sensor %.1f below the tube); groove floor y %.2f, horns to y %.1f'
          % (info['ox0'], info['ox1'], info['oy0'], info['oy1'], info['drop'], info['tube_floor'], info['horn_top']))
    print('cover face z=%.1f; tube strap tunnel z %.1f..%.1f; saddle to z=%.1f; sensor face z=%.2f'
          % (info['lid_out'], info['tz0'], info['tz0'] + P['TUBE_STRAP_W'], info['sz1'],
             info['sensor_face']))
    for g in P['GAPS']:
        print('  gap %.0f mm at 1st -> reads %.1f mm' % (g, g - info['sensor_face']))
    lid = refs['lid']
    for name in ('board', 'battery', 'battery tape', 'wire red', 'wire black', 'jst', 'module', 'usb', 'switch', 'sensor', 'lid', 'tube', 'brace',
                 'crossbar 45', 'crossbar 60'):
        hit = body.common(refs[name]).Volume
        if hit > 0.01:
            print('  WARNING: %s overlaps the mount by %.2f mm3' % (name, hit))
        if name not in ('lid', 'crossbar 45', 'crossbar 60'):
            hit = lid.common(refs[name]).Volume
            if hit > 0.01:
                print('  WARNING: %s overlaps the cover by %.2f mm3' % (name, hit))
    if P['TOP_HOOK']:
        # top edge tucked under the lip, the cover swings down about its tongue's back corner,
        # sliding out (-Y) as it goes if it has to: the least slide that clears, per angle
        piv = V(0, info['y_ext0'] - (P['HOOK_GAP'] if P['HOOK_BACK'] is None else P['HOOK_BACK']), info['z_top'])
        need = []
        for a in range(0, 13, 2):
            for k in range(0, 13):
                m = lid.copy()
                m.rotate(piv, V(1, 0, 0), -a)
                m.translate(V(0, -0.1 * k, 0))
                if body.common(m).Volume < 0.01:
                    need.append('%d deg: %.1f' % (a, 0.1 * k))
                    break
            else:
                need.append('%d deg: BLOCKED' % a)
        print('cover tongue under the top lip: %.2f thick' % info['hook_tongue'])
        print('cover swing-in under the top lip (slide out needed, mm): ' + ', '.join(need))
    # the cover goes on straight (-Z), from in front of the saddle extension; with the top hook
    # it comes in tipped 12 deg, its tongue 2 mm short of the lip, then slides up under it
    def placed(d, dy=0.0, tip=0):
        m = lid.copy()
        if tip:
            m.rotate(V(0, info['y_ext0'] - (P['HOOK_GAP'] if P['HOOK_BACK'] is None else P['HOOK_BACK']), info['z_top']), V(1, 0, 0), -tip)
        m.translate(V(0, dy, d))
        return m
    moves = []
    steps = int((info['sz1'] - info['z_top'] + 2) / 0.5) + 1
    if P['TOP_HOOK']:
        moves = [(0.5 * (steps - i), -2.0, 12) for i in range(steps + 1)]
        moves += [(0.0, -2.0 + 0.1 * k, 12) for k in range(14)]   # to 0.7 short
    else:
        moves = [(0.5 * (steps - i), 0.0, 0) for i in range(steps + 1)]
    worst, hits = 0.0, set()
    for d, dy, tip in moves:
        m = placed(d, dy, tip)
        worst = max(worst, body.common(m).Volume)
        hits |= {k for k in ('module', 'usb', 'switch', 'sensor', 'board')
                 if m.common(refs[k]).Volume > 0.01}
    print('cover on (straight, or tipped in under the hook): most interference %.1f mm3%s'
          % (worst, ('; WARNING: hits ' + ', '.join(sorted(hits))) if hits else ''))
    for name, z0 in (('brace', info['bt0']), ('tube', info['tz0'])):
        if name == 'brace':   # straight through, out to the exits
            bar = box(-40, 40, info['bty0'] + 0.2, info['bty0'] + P['STRAP_W'] - 0.2,
                      z0 + 0.2, z0 + P['STRAP_T'] - 0.2)
        else:
            bar = box(-40, 40, info['t_y0'] + 0.2, info['t_y0'] + P['STRAP_T'] - 0.2,
                      z0 + 0.2, z0 + P['TUBE_STRAP_W'] - 0.2)
        print('%s strap path: mount %.2f, cover %.2f mm3' % (name, body.common(bar).Volume,
                                                             lid.common(bar).Volume))

    out = os.path.join(HERE, 'slidepod_mount_rev02s' + suffix)
    body.exportStep(out + '.step')
    MeshPart = __import__('MeshPart')
    MeshPart.meshFromShape(Shape=body, LinearDeflection=0.02, AngularDeflection=0.2).write(out + '.stl')
    lid.exportStep(out + '_cover.step')
    MeshPart.meshFromShape(Shape=lid, LinearDeflection=0.02, AngularDeflection=0.2).write(out + '_cover.stl')
    if 'switch cap' in refs:
        cap = refs['switch cap']
        for nm, c in (('-Y', cap), ('+Y', info['switch_cap_alt'])):
            hits = ['%s %.2f' % (k, c.common(refs[k]).Volume) for k in
                    ('switch', 'board', 'usb', 'usb plug', 'lid') if k in refs]
            print('switch cap at %s: mount %.2f mm3; %s' % (nm, body.common(c).Volume, ', '.join(hits)))
        print('switch cap slot: %.2f web to the USB window' % info['sw_slot_web'])
        cap.exportStep(out + '_switchcap.step')
        MeshPart.meshFromShape(Shape=cap, LinearDeflection=0.02,
                               AngularDeflection=0.2).write(out + '_switchcap.stl')
    if 'usb plug' in refs:
        plug = refs['usb plug']
        print('usb plug: mount %.2f, cover %.2f mm3 overlap' % (body.common(plug).Volume,
                                                               lid.common(plug).Volume))
        plug.exportStep(out + '_usbplug.step')
        MeshPart.meshFromShape(Shape=plug, LinearDeflection=0.02,
                               AngularDeflection=0.2).write(out + '_usbplug.stl')
    Part.makeCompound([r for k, r in refs.items() if k not in ('lid', 'usb plug', 'switch cap')]).exportStep(
        out + '_refs.step')
    print('wrote %s.step/.stl, _cover.step/.stl, _refs.step' % out)
    return body, refs, info


if not globals().get('NO_MAIN'):
    main()
