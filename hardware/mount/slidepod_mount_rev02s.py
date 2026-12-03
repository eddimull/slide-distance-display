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
    USB=(127.8, 120.37), USB_HALF=5.5,         # J1, mouth out the -X wall
    SW=(130.2, 110.35), SW_HALF=6.0, SW_RELIEF_R=4.0,   # SW3, lever out the -X wall
    # SEAL_SIDE closes up the -X wall: the USB-C gets a rounded window just big enough for a
    # plug's overmold (USB_HALF wide, USB_WIN_H tall, centred on the shell), and the switch a
    # slot just big enough for its lever (both positions), with a shallow outside scoop so a
    # fingernail reaches the lever tip (0.8 mm into the wall). USB_PLUG writes a TPU bung.
    SEAL_SIDE=False, USB_SHELL_H=3.26, USB_WIN_H=7.0, USB_WIN_R=2.5,
    SW_LEVER=(1.4, 2.85, 1.45), SW_LEVER_Z=(0.2, 1.4),  # MSK12C02 lever: x from the switch
    SW_SLOT_CLR=0.35, SW_SCOOP_D=0.6, SW_SCOOP_HALF=3.5,  # centre (out), half-travel; z
    SENSOR=(4.9, 2.5), WINDOW_CLR=0.6,         # VL53L1X body, window margin
    LEDS=(118.4, 112.0, 117.4), LED_SLOT_W=2.0,  # LED1-3 and D3 in a column: x, y0, y1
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
    SCREW_CLEAR=2.4, SCREW_PILOT=1.6, SCREW_DEPTH=8.0, HEAD_D=4.0, HEAD_SINK=1.6,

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
    body = rbox(ox0, ox1, oy0, oy1, 0, z_top,
                [(R, 'z', {'x': ox0, 'y': oy0}), (R, 'z', {'x': ox1, 'y': oy0}),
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
    body = body.cut(box(ox0 - 6, ox1 + 6, oy0 - 6, y_ext0, z_top, lid_out))

    # brace rail: the tray's outline carried back over the brace
    body = body.fuse(rbox(ox0, ox1, oy0, ys0 + 0.01, sz0, 0.01,
                          [(R, 'z', {'x': ox0, 'y': oy0}), (R, 'z', {'x': ox1, 'y': oy0})]))
    # brace strap: a straight tunnel across the floor, in front of the brace V floor. The
    # body sits off-centre (-X wall 14 mm from the brace, +X 21.7), so a recess in the +X
    # back corner, the strap's height, brings that exit in to the same distance: the strap
    # pulls evenly on both sides of the brace.
    bt0 = brace_apex - flat_d + p['TUNNEL_ROOF']
    bty0 = oy0 + p['BRACE_STRAP_Y0']
    assert bt0 + st + 0.8 <= p['FLOOR'] + 0.01, 'floor too thin for the brace tunnel'
    ex = min(-ox0, ox1)                              # each exit this far from the brace
    m = p['BRACE_RECESS_MARGIN']
    brace_tunnel = box(-ex - 1, ex + 1, bty0, bty0 + sw, bt0, bt0 + st)
    if ox1 > ex + 0.01:
        recess = box(ex, ox1 + 1, bty0 - m, bty0 + sw + m, sz0 - 1, bt0 + st)
    else:
        recess = box(ox0 - 1, -ex, bty0 - m, bty0 + sw + m, sz0 - 1, bt0 + st)
    body = body.cut(brace_tunnel).cut(recess)

    # one groove: up the brace, round CORNER_R, along the tube
    Ra = p['CORNER_R']
    ya, za = tube_apex, brace_apex
    p0, p1 = V(0, oy0 - 5, za), V(0, ya - Ra, za)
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
        sh = p['SW_LEVER'][2] + p['SW_SLOT_CLR']
        sw_cut = side_cut(swy - sh, swy + sh, z_front - 0.01, lz1 + p['SW_SLOT_CLR'])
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

    # --- board retention: fixed top lip, flexing snaps in the bottom wall ----------------
    z_hook = z_front + 0.1
    lip_x = [(px0 + 1.0, ux - p['USB_HALF']), (ux + p['USB_HALF'], px1 - 1.0)]
    for lx0, lx1 in lip_x:
        if lx1 - lx0 > 2.0:
            body = body.fuse(box(lx0, lx1, py1 - p['TOP_LIP'], py1 + 0.01, z_hook, z_top))
    n = 2 ** -0.5
    hw, s = p['SNAP_W'] / 2, p['SNAP_SLIT']
    for c in p['SNAP_XS']:
        for sx in (c - hw - s, c + hw):
            body = body.cut(box(sx, sx + s, oy0 - 1, py0 + p['SNAP_GAP'], p['SNAP_ROOT'], z_top + 1))
        body = body.cut(box(c - hw - s, c + hw + s, py0 - 0.01, py0 + p['SNAP_GAP'],
                            p['SNAP_ROOT'], z_board + 0.01))
        body = body.fuse(box(c - hw, c + hw, py0 - 0.01, py0 + p['SNAP_HOOK'], z_hook, z_top))
        qy, qz = py0 + p['SNAP_HOOK'], z_hook + p['SNAP_FLAT']
        kk, h = 5.0, 6.0
        pts = [(c - hw - 0.01, qy + kk, qz - kk), (c - hw - 0.01, qy - kk, qz + kk),
               (c - hw - 0.01, qy - kk + h * n, qz + kk + h * n),
               (c - hw - 0.01, qy + kk + h * n, qz - kk + h * n)]
        body = body.cut(prism(pts, (p['SNAP_W'] + 0.02, 0, 0)))

    # --- cover ---------------------------------------------------------------------------
    lid = rbox(ox0, ox1, oy0, y_ext0, z_top, lid_out,
               [(R, 'z', {'x': ox0, 'y': oy0}), (R, 'z', {'x': ox1, 'y': oy0})])
    lid = lid.cut(box(px0, px1, py0, py1, z_top - 0.01, lid_in))              # over the parts
    lid = lid.cut(usb_cut).cut(sw_cut)
    ww = p['SENSOR'][0] / 2 + p['WINDOW_CLR']
    wh = p['SENSOR'][1] / 2 + p['WINDOW_CLR']
    sy = -drop
    lid = lid.cut(box(-ww, ww, sy - wh, sy + wh, z_top - 1, lid_out + 1))      # sensor window
    lx, ly0 = W(p['LEDS'][0], p['LEDS'][1])
    _, ly1 = W(p['LEDS'][0], p['LEDS'][2])
    lw = p['LED_SLOT_W'] / 2
    lid = lid.cut(box(lx - lw, lx + lw, min(ly0, ly1) - 1.0, max(ly0, ly1) + 1.0,
                      z_top - 1, lid_out + 1))                                  # LED slot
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
        lid = lid.cut(cyl((kx, ky, z_top - 1), (kx, ky, lid_out + 1), p['SCREW_CLEAR'] / 2))
        lid = lid.cut(cyl((kx, ky, lid_out - p['HEAD_SINK']), (kx, ky, lid_out + 1),
                          p['HEAD_D'] / 2))
        body = body.cut(cyl((kx, ky, z_top - p['SCREW_DEPTH']), (kx, ky, z_top + 0.5),
                            p['SCREW_PILOT'] / 2))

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
    if p['SEAL_SIDE']:      # TPU bung for the USB-C window, with a pull tab above the cover
        e, fl = 0.05, 1.0
        plug = rrect_x(ox0 - 0.01, px0 - 0.1, uy - uw + e, uy + uw - e, uzc - uh + e,
                       uzc + uh - e, p['USB_WIN_R'] - e)
        plug = plug.fuse(rrect_x(ox0 - fl, ox0, uy - uw - fl, uy + uw + fl, uzc - uh - fl,
                                 uzc + uh + fl, p['USB_WIN_R'] + fl))
        plug = plug.common(box(ox0 - 5, px0, uy - 20, uy + 20, 0, lid_out))
        plug = plug.fuse(box(ox0 - fl, ox0, uy - 2.5, uy + 2.5, lid_out - 0.01, lid_out + 3.0))
        refs['usb plug'] = plug.removeSplitter()
    cr = p['CROSSBAR_D'] / 2
    for g in p['GAPS']:
        refs['crossbar %g' % g] = cyl((0, oy0 - 15, g + cr), (0, -12, g + cr), cr)
    info = dict(z_top=z_top, lid_out=lid_out, sz1=sz1, oy0=oy0, oy1=oy1, ox0=ox0, ox1=ox1,
                y_ext0=y_ext0, sensor_face=z_front + 1.56, bty0=bty0, bt0=bt0, tz0=tz0,
                ex=ex, sz0=sz0, screws=screws, drop=drop, tube_floor=tube_floor, horn_top=horn_top,
                t_y0=t_y0, hx=hx)
    return body, refs, info


# Output variants: file suffix -> parameter changes. '_1in' takes a 1" (26 mm) elastic
# hook-and-loop tube strap in a tunnel over the board (the body drops to make room), with
# steeper 90 deg grooves and lower tube horns, so the saddle sits lower on the tube; its
# cover is screwed on (the snaps didn't hold well).
VARIANTS = {'': {}, '_1in': {'TUBE_STRAP_W': 26.0, 'TUNNEL_OVER_BOARD': True, 'V_ANGLE': 90.0,
                             'TUBE_HORN_TOP': -6.5, 'TUBE_FLOOR_GAP': 0.3,
                             'COVER_SCREWS': True, 'TOP_SCREW': True, 'SEAL_SIDE': True}}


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
    for name in ('board', 'battery', 'module', 'usb', 'switch', 'sensor', 'lid', 'tube', 'brace',
                 'crossbar 45', 'crossbar 60'):
        hit = body.common(refs[name]).Volume
        if hit > 0.01:
            print('  WARNING: %s overlaps the mount by %.2f mm3' % (name, hit))
        if name not in ('lid', 'crossbar 45', 'crossbar 60'):
            hit = lid.common(refs[name]).Volume
            if hit > 0.01:
                print('  WARNING: %s overlaps the cover by %.2f mm3' % (name, hit))
    # the cover goes on straight (-Z), from in front of the saddle extension
    worst, hits = 0.0, set()
    steps = int((info['sz1'] - info['z_top'] + 2) / 0.5) + 1
    for i in range(steps + 1):
        d = 0.5 * (steps - i)                     # from in front of the extension down to 0
        m = lid.copy()
        m.translate(V(0, 0, d))
        worst = max(worst, body.common(m).Volume)
        hits |= {k for k in ('module', 'usb', 'switch', 'sensor', 'board')
                 if m.common(refs[k]).Volume > 0.01}
    print('cover on straight: most snap interference %.1f mm3%s'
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
    if 'usb plug' in refs:
        plug = refs['usb plug']
        print('usb plug: mount %.2f, cover %.2f mm3 overlap' % (body.common(plug).Volume,
                                                               lid.common(plug).Volume))
        plug.exportStep(out + '_usbplug.step')
        MeshPart.meshFromShape(Shape=plug, LinearDeflection=0.02,
                               AngularDeflection=0.2).write(out + '_usbplug.stl')
    Part.makeCompound([r for k, r in refs.items() if k not in ('lid', 'usb plug')]).exportStep(
        out + '_refs.step')
    print('wrote %s.step/.stl, _cover.step/.stl, _refs.step' % out)
    return body, refs, info


if not globals().get('NO_MAIN'):
    main()
