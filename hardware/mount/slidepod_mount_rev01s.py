"""SlidePod rev 0.1 strap mount for FreeCAD, with the rev 0.2 1-inch saddle.

Headless:  freecadcmd slidepod_mount_rev01s.py
           writes slidepod_mount_rev01s.step/.stl (mount) and slidepod_mount_rev01s_refs.step
           (tube, brace, board, parts).

Replaces the Fusion mounts (slidepod_mount.py, BOARD 'rev01') with the saddle from
slidepod_mount_rev02s.py VARIANTS['_1in']: no screws or bands. 90 deg V-grooves for the
tube and the brace (one swept groove round CORNER_R), low tube horns, the tube groove's
floor raised to just under the tube, a 1" (26 mm) elastic tube strap through a tunnel
over the board, and a 1/2" brace strap through a tunnel in the floor. The front stays
open, as the Fusion rev 0.1 mounts (the buttons, LEDs and sensor are on the front).

Frame (mm), as the other generators:
  Z = slide axis, +Z from the inner brace toward the outer slide crossbar. Brace front
      face z = 0. Y = up, toward the upper (lead-pipe) tube; tube centre x = 0, y = 0.
  X = across the slide plane; the ToF sensor is at x = 0, in line with the crossbar.

Layout (rev 0.1, 30 x 50 mm single-sided board): the board stands upright, parts facing +Z,
antenna edge (pcb y = 100) down, the 25 x 35 cell centred behind it. USB-C out the +X wall,
the slide switch and the JST-PH plug out the -X wall. The body drops until the board's top
edge clears the tube strap tunnel, so the sensor sits further below the tube than on the
Fusion mounts (printed at the end of a run).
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
    TUBE_D=22.0, BRACE_D=13.0, SADDLE_CLR=0.2, V_ANGLE=90.0, LINER_T=0.0,
    TUBE_HORN_T=2.3, TUBE_HORN_TOP=-6.5, CORNER_R=4.0,
    TUBE_FLOOR_GAP=0.3,     # tube groove floor this far under the tube (steep Vs sink it)

    # rev 0.1 board (KiCad coords) and its parts (git 7a8eb90:hardware/slidepod.kicad_pcb)
    BOARD_W=30.0, BOARD_H=50.0, BOARD_T=1.6, PCB_ORIGIN=(100.0, 100.0),
    PCB_SENSOR=(115.0, 130.5), SENSOR_DROP=32.0,    # grows: see TUNNEL_FLOOR / BOARD_ROOF
    BAT_W=25.0, BAT_H=35.0, BAT_T=5.15, BAT_FIT=0.3,
    BAT_WIRE=0.4,           # extra pocket length at the lead (top) end
    BAT_GAP=0.35,           # single-sided board: nothing between the board and the cell
    WIRE_CH_W=2.0, WIRE_CH_L=8.0,   # battery lead channel to the JST side wall
    USB=(104.2, 134.6), USB_HALF=5.5,           # J1, mouth out the +X wall
    SW=(128.2, 145.3), SW_LEVER=(1.4, 2.85, 1.45), SW_LEVER_Z=(0.2, 1.4),  # SW3 (MSK12C02)
    SW_SLOT_CLR=0.35, SW_SCOOP_D=0.6, SW_SCOOP_HALF=3.5,
    JST=(125.0, 136.0), JST_HALF=4.5,           # J2 PH, plug out the -X wall
    J3=(113.2, 148.4),      # piezo solder wires at the top edge: kept clear of the top lip
    MODULE=(107.3, 100.7, 122.7, 121.2), MODULE_HT=2.4,   # ESP32-S2-MINI-1
    SENSOR=(4.9, 2.5),

    BOARD_FIT=0.25, WALL=1.6, LIP=1.5,
    FLOOR=3.8,              # behind the cell: holds the brace strap tunnel (0.5 + 2.5 + 0.8)
    TOP_LIP=0.8,
    SNAP_XS=(-11.5, 11.5),  # bottom snap fingers, clear of the module (+/-7.7)
    SNAP_W=6.0, SNAP_HOOK=0.8, SNAP_FLAT=0.4, SNAP_SLIT=0.8, SNAP_GAP=0.6, SNAP_ROOT=1.0,

    BRACE_RAIL_D=3.5,
    STRAP_W=13.0, STRAP_T=2.5, EAR_BAR=2.0, TUNNEL_ROOF=0.5, TUNNEL_FLOOR=1.0,
    TUBE_STRAP_W=26.0,      # 1" elastic tube strap
    TUNNEL_CORNER_CLR=1.0,  # tube tunnel starts this far past the groove's corner
    BRACE_STRAP_Y0=3.1,     # brace tunnel starts 1.5 mm above the bottom wall (clear of the snaps)
    BRACE_RECESS_MARGIN=0.5,
    TUBE_EXIT_R=1.5,

    ROUND=1.2, ROUND_TOP=0.8,
    GAPS=(45.0, 60.0), CROSSBAR_D=13.0,
)


def build(p):
    a = math.radians(p['V_ANGLE'] / 2)
    sa, ta = math.sin(a), math.tan(a)
    tube_r, brace_r = p['TUBE_D'] / 2, p['BRACE_D'] / 2
    lin, clr = p['LINER_T'], p['SADDLE_CLR']
    R, RT = p['ROUND'], p['ROUND_TOP']
    sx_, sy_ = p['PCB_SENSOR']
    pox, poy = p['PCB_ORIGIN']

    # groove levels
    hx = tube_r + clr + p['TUBE_HORN_T']
    tube_apex = -(tube_r + lin) / sa
    brace_apex = -(brace_r + clr) + (brace_r + lin) / sa
    flat_d = min(-(tube_r + clr + lin) - tube_apex, brace_apex)
    tube_flat = tube_apex + flat_d
    tube_floor = max(tube_flat, -(tube_r + clr + lin) - p['TUBE_FLOOR_GAP'])
    horn_top = min(p['TUBE_HORN_TOP'], tube_apex + (hx - 1.0) / ta)
    st, sw, eb = p['STRAP_T'], p['STRAP_W'], p['EAR_BAR']
    t_y1 = tube_floor - p['TUNNEL_ROOF']                 # tube strap tunnel, under the V floor
    t_y0 = t_y1 - st
    y_ext0 = t_y0 - p['TUNNEL_FLOOR']                    # underside of the saddle extension
    # the board's pocket stays under the extension, so the front is open below it
    drop = p['SENSOR_DROP']
    top = -drop + (poy + p['BOARD_H'] - sy_) + p['BOARD_FIT']
    drop += max(0.0, top - y_ext0)

    def W(px, py):      # KiCad -> world XY, seen from the parts side, antenna down
        return sx_ - px, -drop + (py - sy_)

    def wrect(r):
        (xa, ya), (xb, yb) = W(r[0], r[1]), W(r[2], r[3])
        return min(xa, xb), max(xa, xb), min(ya, yb), max(ya, yb)

    bx0, bx1, by0, by1 = wrect((pox, poy, pox + p['BOARD_W'], poy + p['BOARD_H']))
    f = p['BOARD_FIT']
    px0, px1, py0, py1 = bx0 - f, bx1 + f, by0 - f, by1 + f          # board pocket
    ox0, ox1, oy0, oy1 = px0 - p['WALL'], px1 + p['WALL'], py0 - p['WALL'], py1 + p['WALL']
    z_board = p['FLOOR'] + p['BAT_T'] + p['BAT_GAP']
    z_front = z_board + p['BOARD_T']
    z_top = z_front + p['LIP']
    ys0 = oy1 - 0.5
    sz0 = -p['BRACE_RAIL_D']
    tw = p['TUBE_STRAP_W']
    tz0 = brace_apex + p['CORNER_R'] + p['TUNNEL_CORNER_CLR']
    sz1 = max(tz0 + tw + eb, z_top + eb)

    # --- tray --------------------------------------------------------------------------
    body = rbox(ox0, ox1, oy0, oy1, 0, z_top,
                [(R, 'z', {'x': ox0, 'y': oy0}), (R, 'z', {'x': ox1, 'y': oy0})])
    body = body.cut(box(px0, px1, py0, py1, z_board, z_top + 1))                # board
    bf = p['BAT_FIT']
    bcx, bcy = (bx0 + bx1) / 2, (by0 + by1) / 2
    bat = (bcx - p['BAT_W'] / 2 - bf, bcx + p['BAT_W'] / 2 + bf,
           bcy - p['BAT_H'] / 2 - bf, bcy + p['BAT_H'] / 2 + bf + p['BAT_WIRE'])
    body = body.cut(box(bat[0], bat[1], bat[2], bat[3], p['FLOOR'], z_board + 0.01))

    # --- saddle along the top, carried forward over the board's top edge -----------------
    body = body.fuse(rbox(-hx, hx, ys0, horn_top, sz0, z_top,
                          [(RT, 'z', {'x': -hx, 'y': horn_top}), (RT, 'z', {'x': hx, 'y': horn_top})]))
    ext = rbox(-hx, hx, y_ext0, horn_top, z_top - 0.01, sz1,
               [(RT, 'z', {'x': -hx, 'y': horn_top}), (RT, 'z', {'x': hx, 'y': horn_top}),
                (R, 'z', {'x': -hx, 'y': y_ext0}), (R, 'z', {'x': hx, 'y': y_ext0})])
    body = body.fuse(ext)

    # brace rail: the tray's outline carried back over the brace
    body = body.fuse(rbox(ox0, ox1, oy0, ys0 + 0.01, sz0, 0.01,
                          [(R, 'z', {'x': ox0, 'y': oy0}), (R, 'z', {'x': ox1, 'y': oy0})]))
    # brace strap: a straight tunnel across the floor, in front of the brace V floor
    bt0 = brace_apex - flat_d + p['TUNNEL_ROOF']
    bty0 = oy0 + p['BRACE_STRAP_Y0']
    assert bt0 + st + 0.8 <= p['FLOOR'] + 0.01, 'floor too thin for the brace tunnel'
    ex = min(-ox0, ox1)
    m = p['BRACE_RECESS_MARGIN']
    body = body.cut(box(-ex - 1, ex + 1, bty0, bty0 + sw, bt0, bt0 + st))
    if abs(ox1 + ox0) > 0.01:       # off-centre body: bring the far exit in to the same distance
        if ox1 > ex:
            body = body.cut(box(ex, ox1 + 1, bty0 - m, bty0 + sw + m, sz0 - 1, bt0 + st))
        else:
            body = body.cut(box(ox0 - 1, -ex, bty0 - m, bty0 + sw + m, sz0 - 1, bt0 + st))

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
    # tube strap tunnel, just under the V floor, over the board and out both sides
    assert t_y0 - p['TUNNEL_FLOOR'] >= py1 - 0.01, 'tunnel on the board'
    body = body.cut(box(ox0 - 1, ox1 + 1, t_y0, t_y1, tz0, tz0 + tw))

    # --- side-wall cutouts (the board goes in from the front, so they're open to it) -----
    ux, uy = W(*p['USB'])
    swx, swy = W(*p['SW'])
    jx, jy = W(*p['JST'])
    assert ux > 0 and swx < 0 and jx < 0

    def side_cut(x_part, y0, y1, z0, z1):
        if x_part > 0:
            return box(px1 - 0.01, ox1 + 1, y0, y1, z0, z1)
        return box(ox0 - 1, px0 + 0.01, y0, y1, z0, z1)
    body = body.cut(side_cut(ux, uy - p['USB_HALF'], uy + p['USB_HALF'], z_board - 1.5, z_top + 1))
    lz0, lz1 = z_front + p['SW_LEVER_Z'][0], z_front + p['SW_LEVER_Z'][1]
    sh = p['SW_LEVER'][2] + p['SW_SLOT_CLR']
    assert swx - p['SW_LEVER'][1] > ox0 + p['SW_SCOOP_D'], 'switch lever out past the scoop'
    body = body.cut(side_cut(swx, swy - sh, swy + sh, z_front - 0.01, z_top + 1))
    body = body.cut(box(ox0 - 1, ox0 + p['SW_SCOOP_D'], swy - p['SW_SCOOP_HALF'],
                        swy + p['SW_SCOOP_HALF'], lz0 - 1.5, z_top + 1))      # fingernail scoop
    body = body.cut(side_cut(jx, jy - p['JST_HALF'], jy + p['JST_HALF'], z_board - 1.5, z_top + 1))
    # battery lead channel: from the top of the cell's pocket under the board, out the JST
    # side wall; the leads loop round to the plug
    ch_y0, ch_y1 = bat[3] - 0.01, bat[3] + p['WIRE_CH_W']
    body = body.cut(box(px0 - 0.01, bat[0] + p['WIRE_CH_L'], ch_y0, ch_y1, p['FLOOR'], z_board + 0.01))
    body = body.cut(side_cut(jx, ch_y0, ch_y1, p['FLOOR'], z_board + 0.01))

    # --- board retention: fixed top lip, flexing snaps in the bottom wall ----------------
    z_hook = z_front + 0.1
    j3x, _ = W(*p['J3'])
    keep = sorted([(j3x - 3.5, j3x + 3.5), (swx - 3.0, swx + 3.0)])
    edges = [px0 + 1.0] + [v for ko in keep for v in ko] + [px1 - 1.0]
    for lx0, lx1 in zip(edges[0::2], edges[1::2]):
        lx0, lx1 = max(lx0, px0 + 1.0), min(lx1, px1 - 1.0)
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

    # --- rounded outlines: back face, extension front -----------------------------------
    body = body.removeSplitter()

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
        return False
    body = round_outline(body, sz0, R, groove_or_seam, 'back')

    # strap bends: the brace strap's exits become a half-round; the tube strap's top exit
    # edges, where it turns up toward the tube, are rounded over its width
    rb = (bt0 - sz0) / 2
    zc = (bt0 + sz0) / 2
    by_a, by_b = bty0 - m, bty0 + sw + m
    for xe, sg in ((-ex, 1), (ex, -1)):
        xc = xe + sg * rb
        cut = box(xe - sg * 1.0, xc, by_a, by_b, sz0 - 1, bt0)
        body = body.cut(cut.cut(cyl((xc, by_a - 1, zc), (xc, by_b + 1, zc), rb)))
    rt = p['TUBE_EXIT_R']
    tz_a, tz_b = tz0 - m, tz0 + tw + m
    for sg in (-1, 1):
        xc, yc = sg * (hx - rt), t_y1 + rt
        cut = box(xc, sg * (hx + 1), t_y1, yc, tz_a, tz_b)
        body = body.cut(cut.cut(cyl((xc, yc, tz_a - 1), (xc, yc, tz_b + 1), rt)))
    body = round_outline(body, sz1, R, groove_or_seam, 'extension front')

    # --- reference bodies ------------------------------------------------------------------
    def part(rect, ht):
        x0, x1, y0, y1 = wrect(rect)
        return box(x0, x1, y0, y1, z_front, z_front + ht)
    sy = -drop
    refs = {
        'tube': cyl((0, 0, -15), (0, 0, sz1 + 15), tube_r),
        'brace': cyl((0, oy0 - 15, -(brace_r + clr)), (0, 0, -(brace_r + clr)), brace_r),
        'board': box(bx0, bx1, by0, by1, z_board, z_front),
        'battery': box(bcx - p['BAT_W'] / 2, bcx + p['BAT_W'] / 2, bcy - p['BAT_H'] / 2,
                       bcy + p['BAT_H'] / 2, p['FLOOR'] + 0.1, p['FLOOR'] + 0.1 + p['BAT_T']),
        'module': part(p['MODULE'], p['MODULE_HT']),
        # J1 rotated -90: mouth toward pcb x = 100 (world +X), 0.55 inside the board edge
        'usb': box(ux - 5.3, ux + 3.65, uy - 4.47, uy + 4.47, z_front, z_front + 3.26),
        'switch': box(swx - 1.4, swx + 1.4, swy - 3.35, swy + 3.35, z_front, z_front + 1.4).fuse(
            box(swx - p['SW_LEVER'][1], swx - p['SW_LEVER'][0], swy - p['SW_LEVER'][2],
                swy + p['SW_LEVER'][2], lz0, lz1)),
        'sensor': box(-p['SENSOR'][0] / 2, p['SENSOR'][0] / 2, sy - p['SENSOR'][1] / 2,
                      sy + p['SENSOR'][1] / 2, z_front, z_front + 1.56),
    }
    cr = p['CROSSBAR_D'] / 2
    for g in p['GAPS']:
        refs['crossbar %g' % g] = cyl((0, oy0 - 15, g + cr), (0, -12, g + cr), cr)
    info = dict(z_top=z_top, sz1=sz1, oy0=oy0, oy1=oy1, ox0=ox0, ox1=ox1, y_ext0=y_ext0,
                sensor_face=z_front + 1.56, bty0=bty0, bt0=bt0, tz0=tz0, t_y0=t_y0, ex=ex,
                sz0=sz0, drop=drop, tube_floor=tube_floor, horn_top=horn_top)
    return body, refs, info


def main():
    export(P, '')


def export(P, suffix):
    body, refs, info = build(P)
    bb = body.BoundBox
    print('mount bbox mm: (%.1f, %.1f, %.1f) - (%.1f, %.1f, %.1f), volume %.0f mm3, valid %s'
          % (bb.XMin, bb.YMin, bb.ZMin, bb.XMax, bb.YMax, bb.ZMax, body.Volume, body.isValid()))
    print('body x %.1f..%.1f, y %.1f..%.1f (sensor %.1f below the tube); groove floor y %.2f, horns to y %.1f'
          % (info['ox0'], info['ox1'], info['oy0'], info['oy1'], info['drop'], info['tube_floor'],
             info['horn_top']))
    print('tray rim z=%.1f; tube strap tunnel z %.1f..%.1f; saddle to z=%.1f; sensor face z=%.2f'
          % (info['z_top'], info['tz0'], info['tz0'] + P['TUBE_STRAP_W'], info['sz1'],
             info['sensor_face']))
    for g in P['GAPS']:
        print('  gap %.0f mm at 1st -> reads %.1f mm' % (g, g - info['sensor_face']))
    for name in ('board', 'battery', 'module', 'usb', 'switch', 'sensor', 'tube', 'brace',
                 'crossbar 45', 'crossbar 60'):
        hit = body.common(refs[name]).Volume
        if hit > 0.01:
            print('  WARNING: %s overlaps the mount by %.2f mm3' % (name, hit))
    for name, z0 in (('brace', info['bt0']), ('tube', info['tz0'])):
        if name == 'brace':
            bar = box(-40, 40, info['bty0'] + 0.2, info['bty0'] + P['STRAP_W'] - 0.2,
                      z0 + 0.2, z0 + P['STRAP_T'] - 0.2)
        else:
            bar = box(-40, 40, info['t_y0'] + 0.2, info['t_y0'] + P['STRAP_T'] - 0.2,
                      z0 + 0.2, z0 + P['TUBE_STRAP_W'] - 0.2)
        print('%s strap path: mount %.2f mm3' % (name, body.common(bar).Volume))

    out = os.path.join(HERE, 'slidepod_mount_rev01s' + suffix)
    body.exportStep(out + '.step')
    MeshPart = __import__('MeshPart')
    MeshPart.meshFromShape(Shape=body, LinearDeflection=0.02, AngularDeflection=0.2).write(out + '.stl')
    Part.makeCompound(list(refs.values())).exportStep(out + '_refs.step')
    print('wrote %s.step/.stl, _refs.step' % out)
    return body, refs, info


if not globals().get('NO_MAIN'):
    main()
