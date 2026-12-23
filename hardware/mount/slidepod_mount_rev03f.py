"""SlidePod rev 0.3 mount, flat-board layout, for FreeCAD.

Headless:  freecadcmd slidepod_mount_rev03f.py
           writes slidepod_mount_rev03f.step/.stl, _cover.step/.stl and _refs.step

The same parts as slidepod_mount_rev03.py (main board, battery, fin on its flex tail),
turned a quarter turn about the slide axis: the battery lies flat on top, under the
saddle; the board lies flat below it, parts facing down; the cover is the pod's
underside, with the LEDs; the push button is pressed from the +X (bell) side
through a printed pin. The fin stays at the front, facing the
crossbar.

Coordinate frame (mm), as slidepod_mount_rev03.py: Z along the slide (+Z from the inner
brace toward the outer slide's crossbar, brace face z = 0), Y up toward the upper tube
(tube centre at x = 0, y = 0), X across the slide plane. In playing position +X is the
player's left, toward the bell; -X the player's right.

How it's built: the tray's inside (board, battery and fin pockets, the board's lip and
snap (off here: cover posts hold the board), the sensor window, the USB-C cutout) is built
exactly as in slidepod_mount_rev03.py
and turned -90 deg about Z (its x becomes our -y, its y our x). That fixes the layout:
 - the USB-C faces -X (it can only face the side the board's bottom edge turns to);
 - the fin (rev03/fin, second layout) holds the sensor level with J3, which sits on the
   board's centre line, so with the sensor on the crossbar line (x = 0) the board spans
   x -10..10 and the pod is centred under the tube.
Side blocks (SIDE_W) on both sides take the cover's four screws, two each side, so the
cover is fastened only to the pod (nothing to the brace rail or the straps: a later
revision splits the saddle, which keeps the straps, from a detachable pod); the saddle is widened to sit flush with them. The saddle, brace rail, straps and
rounding are built here, as in rev03.
"""
import math
import os

import FreeCAD as App
import Part

V = App.Vector
HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()

_ns = {'NO_MAIN': True, '__file__': os.path.join(HERE, 'slidepod_mount_rev03.py')}
exec(open(_ns['__file__'], encoding='utf-8').read(), _ns)
box, cyl, prism, rbox, round_front = (_ns[k] for k in ('box', 'cyl', 'prism', 'rbox',
                                                        'round_front'))

P = dict(_ns['P'])
P.update(
    TRAY_TOP_Y=-15.0,   # top of the pod (over the battery), just under the tube strap tunnel
    SIDE_W=2.6,         # side blocks on both sides, beyond the tray's walls: the cover screws
    USB_NOTCH=(15.0, -24.0),   # -X side block cut away for the plug: z length, up to this y
    SNAP_GAP_X=1.1,     # room behind the board's snap finger, cut into the side block
    # cover screws: M2 x 8 pan-head (machine screws into printed threads, SCREW_THREAD; was self-tappers) (head <= 4.0 dia, <= 1.5 tall; 6.6 mm in
    # the block, tip 1.4 mm short of the pilot's end), up through the cover into the side
    # blocks, (side, z): -X just ahead of the plug notch (z 2.6-17.6) and at the front,
    # clear of the snap finger; +X behind the button pin and at the front. The brace
    # strap's tunnel fills the back wall (z 0.5-3.0), so nothing can go nearer the back.
    SCREWS=((-1, 20.0), (-1, 39.9), (1, 13.5), (1, 39.9)),
    SCREW_X_IN=2.4,     # screw centre in from the pod's side face
    SCREW_CLEAR=2.4, SCREW_PILOT=1.6, SCREW_DEPTH=8.0,
    HEAD_D=4.0, HEAD_SINK=1.6,                      # counterbore for the head
    SADDLE_FRONT_SETBACK=10.0,
    TUBE_STRAP_W=26.0,  # tube strap tunnel: 1" elastic hook-and-loop (13 for 1/2" straps);
                        # STRAP_T (2.5) still sets its height, the most the pod top allows
    # second fin (rev03/fin): sensor level with J3 on the board's centre line (board y 10),
    # turned so its long side runs along y; stiffened area x -4.4..2.4, y SENSOR_Y -3.0..+5.5
    SENSOR_Y=-26.5, SENSOR_X=-1.0, SENSOR_W=2.4, SENSOR_HT=4.4,
    FIN_X0=-4.4, FIN_X1=2.4, FIN_DOWN=3.0, FIN_UP=5.5,
    CAPS=(-4.0, 0.3, -23.9, -21.1),   # C1-C3 above the sensor: x0, x1, y0, y1
    # side-push button SW1 (XKB TS-1186E, board x 32.0, y 2.1, stem toward the board's top
    # edge = +X): body 3.9 along z x 2.9, 1.5 mm off the board; stem 1.68 wide, 0.5-1.28 mm
    # off the board, its tip on the board edge. Pressed through a printed pin (third part)
    # in a channel through the +X wall, open at the seam and closed by the cover; a flange
    # inside keeps it from falling out. Old x is the depth below the board's back face.
    BTN_Z=8.05, BTN_Y=-18.6, BTN_BODY=(3.9, 2.9, 1.5), BTN_STEM=(1.68, 0.5, 1.28, 0.65),
    PIN_GAP=0.15,       # pin's inner end to the stem tip, at rest (switch travel 0.2)
    PIN_W=3.0, PIN_X=(4.45, 6.75),   # shaft width along z; depth (old x): board face 4.2
    PIN_FLANGE=(4.4, 0.8), PIN_PROUD=0.8, PIN_CLR=0.15, PIN_FLOAT=0.35,
)
# What the rev 0.2 strap mount's SLA prints taught (slidepod_mount_rev02s.py, _1in), for the
# first rev 0.3 print. Fits on this printer: about 0.3 a side for a part that goes straight in
# or slides; the board was too tight at 0.25.
P.update(
    BOARD_FIT=0.4,
    # M2 self-tappers split the body at a 1.6 pilot: 1.85, with a countersink at its mouth
    SCREW_PILOT=1.85, PILOT_CSK=0.0,   # 0.4 before the printed threads (review: thinned the web)
    # a 1.0 mm cover was very flimsy; 1.5 printed solid. It's printed in clear resin, so the
    # LEDs show through it: no LED holes
    LID_T=1.5, LED_HOLES=False,
    # the button pin slides in its channel: 0.3 a side, not 0.15 (rev 0.2); rev 0.3 prints at
    # 0.3 still needed the body sanded every time, so 0.45; and the bare switch lever
    # on rev 0.2 was too small to work with a fingertip, so the pin stands further out
    PIN_CLR=0.45, PIN_PROUD=1.5,
    PIN_CLR_BODY=0.6,   # the body's half of the channel (the part that kept needing sanding)
    # a wide head on the pin, outside the wall, so a player finds and presses it without
    # looking: z width, y height, thickness, gap to the wall at rest (more than the pin's
    # 0.35 of travel to the switch), corner radius. None: a plain pin end, PIN_PROUD out
    PIN_HEAD=(7.0, 6.0, 1.5, 0.8, 1.5),
    # flexing snaps didn't hold on rev 0.2 (and resin is brittle): no board snap; two posts
    # under the cover press the board's bare strip below the module (board y 16.7-20, x 0-20)
    SNAP_ZS=(),
    COVER_POSTS=((3.0, 7.0), (13.0, 17.0)),   # board x ranges (KiCad, from the left edge)
    POST_Y=(17.2, 19.5),                      # board y range (KiCad, down from the top edge)
    # 1" (26 mm) elastic hook-and-loop brace strap too, as on rev 0.2. The pod is only ~19 mm
    # tall, so its tunnel runs from just under the top (WALL) down past the underside: the back
    # wall and brace rail carry on down the brace as a tab, BRACE_TAB_FLOOR under the tunnel
    STRAP_W=26.0, BRACE_STRAP_Y0=None, BRACE_TAB_FLOOR=1.2,
    # the fin goes in with the board, dropped in from the cover side: its sensor and caps stand
    # 1.56 / 0.8 proud of it into the front wall, so their windows run on up to the rim as a
    # notch the cover closes (the first print had no way past the wall). Fin slot 0.3 a side
    FIN_FIT=0.3, FIN_DROP_IN=True,
    # a finger on the cover reaches down the fin slot onto the fin's top edge, beside the flex
    # tail, so the fin can't ride up out of its slot: (gap to the fin's edge, clearance to the
    # slot walls a side, clearance to the tail). None: no finger
    FIN_HOLD=(0.15, 0.25, 0.4),
    # the cover fills the front notch back in once the fin is home: a block down to the sensor
    # window and the caps, and a skin in front of the caps (they sit 0.76 behind the sensor's
    # face, so the skin comes out level with it). Clearance to the notch a side; None: open
    NOTCH_PLUG=0.3,
    # 2026-12-17 design review (SLA fits and strength):
    # - the cover's head recesses broke through (1.6 deep in a 1.5 plate, 4.0 wide = an M2 pan
    #   head's max) and the threads sat 0.5-0.66 from the board pocket: wider side blocks, screws
    #   further in, a shallower roomier recess, no countersink on the threads
    SIDE_W=4.0, SCREW_X_IN=3.3, HEAD_D=4.4, HEAD_SINK=1.0,   # thread 1.15 off the pocket
    LID_BACK_CLR=0.25,      # cover's back face to the body's back wall (was 0.02: it bound)
    BOARD_HOOK_GAP=0.3,     # board face to the underside of the top lip (was 0.1), and a
    HOOK_LEAD=0.4,          # lead-in chamfer on the lip for the board's tipped-in edge
    # ribs (three) on the -X pocket wall so the board sits 0.1 off it: a button press can't shove the
    # board 0.4 sideways before the switch moves: (rib proud of the wall, rib z width)
    BOARD_RIBS=(0.3, 1.5),
    PIN_FLANGE=(5.2, 0.8),  # 4.4 left a 0.1 catch in the 0.6-clearance body channel
    FRONT_WALL=1.3,         # nothing (sensor, cap skin) stands proud of the front face
    # printed M2 x 0.4 threads in the cover-screw holes (M2 x 8 machine screws, not self-
    # tappers, which wedge the resin apart): (pitch, major dia, radial clearance), None = plain
    # pilot. The tool's crests are cut 0.1 flat and the hole's crests stay at the 1.6 tap drill
    SCREW_THREAD=(0.4, 2.0, 0.1),
    # the printed channel measured 3.4 tall against the 2.3 shaft: 1.1 of rattle, so the pin
    # dropped onto the body floor and its flange caught the board. The shaft (outside the
    # flange) grows this much on its body side only; flange unchanged
    PIN_SHAFT_GROW=1.0,
    # optional button variant (_button_nub): the flange's inner face is cut back and a nub stands
    # out of it on the switch stem's centre: (z width, height, flange cut back = nub length).
    # Printed 2026-12: it didn't press as well as the flat face, so it's off
    PIN_NUB=None,
    # round ribbed pin variant (exported as *_round*: its body, cover and button go together):
    # (core dia, ribs, rib width, rib height, bore clearance to the rib tips, key rib width,
    # key groove depth past the bore, key clearance a side). None: the rectangular shaft
    PIN_ROUND=None,
)
# the cover had to be sanded to line up with the screw holes: the notch plug, the fin finger
# and the back face were locating it more tightly than the 0.2 the screws have in their holes.
# Now they all clear by more than the screws do, so the screws alone place the cover
P.update(
    NOTCH_PLUG=0.5,                 # was 0.3 a side
    FIN_HOLD=(0.15, 0.45, 0.4),     # finger to the fin slot walls 0.45 a side (was 0.25)
    LID_BACK_CLR=0.45,              # was 0.25
    SCREW_CLEAR=2.6,                # M2 clearance hole, 0.3 a side (was 2.4)
    ANT_OVER=0.8,       # the ESP32 module's antenna end stands 0.5-0.8 past the board's front edge
    LID_CROWN=1.0,      # the cover's outer face arches 1 mm proud at the centre, for stiffness
)
# round keyed pin, every feature 1 mm or more (the first round print's 0.5 ribs and 0.05-0.1
# fits didn't survive the resin): core dia, axis (old x; the seam is 5.7), key width, side keys
# and top key standing out of the core, clearance a side in the body and the cover, flange's
# top and bottom edges (old x; the board's face is 4.2, the cover's underside 9.2). Flange 1.0
# thick; it stops the pin on a ring of wall round the bore, the keys start past it
# neck: the pin's core runs on 0.5 past the flange before the ribs start (the body and cover
# are unchanged), for 0.85 of press to the rib stops; the head stands 1.3 off the wall. 1.0
# worked but poked out too far (2026-12-22). top_key_grow: the pin's top key (and the head's top
# edge) 0.4 taller in the same groove, for the up-and-down play the 12-23 print showed
ROUND_VARIANT = dict(
    PIN_FLANGE=(5.2, 1.0),
    PIN_ROUND=dict(core=3.0, axis=5.85, key_w=1.2, side_key=1.0, top_key=1.5,
                   clr_body=0.5, clr_cover=0.45, flange_top=4.8, flange_bot=7.6, neck=0.5,
                   top_key_grow=0.4),
)


def thread_tool(pitch, major, clr, length):
    """Solid that cuts an internal thread: a core at the tap drill plus a 60 deg ridge swept
    along a helix, axis +Y from the origin, `length` long."""
    h = 0.866 * pitch
    r_min = major / 2 - 5 / 8 * h + clr          # the hole's crest (about 1.6 dia for M2)
    r_max = major / 2 + h / 8 + clr              # the tool's flat crest, past the major dia
    core = Part.makeCylinder(r_min + 0.01, length, V(0, 0, 0), V(0, 0, 1))
    half = pitch / 2 - 0.02                      # ridge half-width at the core
    tip = max(0.03, half - (r_max - r_min) * math.tan(math.radians(30)))
    prof = Part.makePolygon([V(r_min - 0.05, 0, -half), V(r_max, 0, -tip), V(r_max, 0, tip),
                             V(r_min - 0.05, 0, half), V(r_min - 0.05, 0, -half)])
    helix = Part.makeHelix(pitch, length + pitch, r_min)
    ridge = Part.Wire(helix).makePipeShell([prof], True, True)
    tool = core.fuse(ridge).common(Part.makeCylinder(r_max + 0.1, length, V(0, 0, 0),
                                                     V(0, 0, 1)))
    tool.rotate(V(0, 0, 0), V(1, 0, 0), -90)     # +Z -> +Y
    return tool


def build(p):
    p = dict(p)
    dz = p['BACK_WALL'] - 1.2
    for k in ('USB_Z', 'SW_Z', 'TAIL_END_Z'):
        p[k] += dz
    p['SNAP_ZS'] = tuple(z + dz for z in p['SNAP_ZS'])
    p['LEDS'] = tuple(z + dz for z in p['LEDS'])
    a = math.radians(p['V_ANGLE'] / 2)
    sa, ta = math.sin(a), math.tan(a)
    tube_r, brace_r = p['TUBE_D'] / 2, p['BRACE_D'] / 2
    lin, clr = p['LINER_T'], p['SADDLE_CLR']
    R, RT = p['ROUND'], p['ROUND_TOP']

    # --- the tray's inside, in rev03's frame ("old": board in a YZ plane, parts to +X) ---
    f = p['BOARD_FIT']
    bat_x1 = p['BAT_X1']
    bat_x0 = bat_x1 - p['BAT_T']
    x_board = bat_x1 + p['BACK_PARTS']
    x_hook = x_board + p['BOARD_T'] + p.get('BOARD_HOOK_GAP', 0.1)
    x_top = x_board + p['BOARD_T'] + p['LIP']
    x_out = bat_x0 - p['BAT_FIT'] - p['WALL']
    pz0 = p['BACK_WALL']
    pz1 = pz0 + p['BOARD_L'] + 2 * f
    py1 = p['BOARD_TOP_Y'] + f
    py0 = p['BOARD_TOP_Y'] - p['BOARD_H'] - f
    oy1, oy0 = py1 + p['WALL'], py0 - p['WALL']
    by1 = p['BAT_TOP_Y'] + p['BAT_FIT']
    by0 = p['BAT_TOP_Y'] - p['BAT_H'] - p['BAT_FIT']
    bz0, bz1 = pz0, pz0 + p['BAT_L'] + 2 * p['BAT_FIT']
    ff = p['FIN_FIT']
    fz0, fz1 = pz1, pz1 + p['FIN_T'] + 2 * ff
    fy0 = p['SENSOR_Y'] - p['FIN_DOWN'] - ff
    fy1 = p['SENSOR_Y'] + p['FIN_UP'] + ff
    fx0 = p['FIN_X0'] - ff
    sen_x = p['SENSOR_X']
    L = fz1 + p['FRONT_WALL']
    lid_in = x_board + p['BOARD_T'] + p['USB_HT'] + p['LID_CLR']
    lid_out = lid_in + p['LID_T']

    # old -> new: turn -90 deg about Z, then move the sensor onto x = 0 and the tray's
    # floor (old x_out) up to TRAY_TOP_Y
    TX, TY = -p['SENSOR_Y'], p['TRAY_TOP_Y'] + x_out

    def rot(s):
        s = s.copy()
        s.rotate(V(0, 0, 0), V(0, 0, 1), -90)
        s.translate(V(TX, TY, 0))
        return s

    def nx(y_old):              # old y -> new x
        return y_old + TX

    def ny(x_old):              # old x -> new y
        return -x_old + TY

    inner = box(x_out, x_top, oy0, oy1, 0, L)
    inner = inner.cut(box(x_board, x_top + 1, py0, py1, pz0, pz1))
    # BAT_ROOF: stop the battery pocket this far above the cell (None: up to the board), so a
    # cell as wide as the board leaves the ledges the board rests on
    bat_top = x_board + 0.01 if p.get('BAT_ROOF') is None else bat_x1 + p['BAT_ROOF']
    inner = inner.cut(box(bat_x0 - p['BAT_FIT'], bat_top, by0, by1, bz0, bz1))
    inner = inner.cut(box(bat_x1, x_board + 0.01, py0 + p['LEDGE'], py1 - p['LEDGE'],
                          pz0 + p['LEDGE'], pz1 - p['LEDGE']))
    inner = inner.cut(box(fx0, x_top + 1, fy0, fy1, fz0 - 0.01, fz1))
    wx = p['SENSOR_W'] / 2 + p['WINDOW_CLR']
    wy = p['SENSOR_HT'] / 2 + p['WINDOW_CLR']
    c0, c1, cy0, cy1 = p['CAPS']
    drop = p.get('FIN_DROP_IN')
    inner = inner.cut(box(sen_x - wx, x_top + 1 if drop else sen_x + wx,
                          p['SENSOR_Y'] - wy, p['SENSOR_Y'] + wy, fz1 - 0.2, L + 1))
    inner = inner.cut(box(c0 - 0.3, x_top + 1 if drop else c1 + 0.3, cy0 - 0.3, cy1 + 0.3,
                          fz1 - 0.2, L + 1))
    ty1 = p['SENSOR_Y'] + p['TAIL_W'] / 2 + 0.2      # the tail, level with the sensor
    ty0 = p['SENSOR_Y'] - p['TAIL_W'] / 2 - 0.2
    inner = inner.cut(box(bat_x1, x_board + 0.01, ty0, ty1, pz1 - p['LEDGE'] - 0.01, fz0 + 0.01))
    inner = inner.cut(box(x_board - 1.5, x_top + 1, oy0 - 1, py0 + 0.01,
                          p['USB_Z'] - p['USB_HALF'], p['USB_Z'] + p['USB_HALF']))
    # the lip starts at the button pin's pocket if it would leave a stub under 1 mm before it
    pk0 = p['BTN_Z'] - p['PIN_FLANGE'][0] / 2 - (p.get('PIN_CLR_BODY') or p['PIN_CLR'])
    lip_z0 = pz0 + 1.0 if pk0 - (pz0 + 1.0) >= 1.0 else max(pk0, pz0 + 1.0)
    lip = box(x_hook, x_top, py1 - p['TOP_LIP'], py1 + 0.01, lip_z0, pz1 - 1.0)
    hl = p.get('HOOK_LEAD') or 0
    if hl:
        yl = py1 - p['TOP_LIP']
        lip = lip.cut(prism([(x_hook - 0.01, yl - 0.01, lip_z0 - 1), (x_hook + hl, yl - 0.01, lip_z0 - 1),
                             (x_hook - 0.01, yl + hl, lip_z0 - 1)], (0, 0, pz1 - lip_z0 + 2)))
    inner = inner.fuse(lip)
    br = p.get('BOARD_RIBS')
    if br:
        rh, rw = br
        uz1 = p['USB_Z'] + p['USB_HALF']
        # a third rib 1 mm past the USB cutout's edge (2026-12-22)
        for rz in (uz1 + 1.0 + rw / 2, (uz1 + pz1) / 2, pz1 - 3.0):
            inner = inner.fuse(box(x_board - 0.01, x_board + p['BOARD_T'] + 0.2, py0 - 0.01,
                                   py0 + rh, rz - rw / 2, rz + rw / 2))
    n = 2 ** -0.5
    hw, s = p['SNAP_W'] / 2, p['SNAP_SLIT']
    root = x_top - p['SNAP_LEN']
    for c in p['SNAP_ZS']:
        for sz in (c - hw - s, c + hw):
            inner = inner.cut(box(root, x_top + 1, oy0 - 1, py0 + p['SNAP_GAP'], sz, sz + s))
        inner = inner.cut(box(root, x_board + 0.01, py0 - 0.01, py0 + p['SNAP_GAP'],
                              c - hw - s, c + hw + s))
        inner = inner.fuse(box(x_hook, x_top, py0 - 0.01, py0 + p['SNAP_HOOK'], c - hw, c + hw))
        qx, qy = x_hook + p['SNAP_FLAT'], py0 + p['SNAP_HOOK']
        k, h = 5.0, 6.0
        pts = [(qx - k, qy + k, c - hw - 0.01), (qx + k, qy - k, c - hw - 0.01),
               (qx + k + h * n, qy - k + h * n, c - hw - 0.01),
               (qx - k + h * n, qy + k + h * n, c - hw - 0.01)]
        inner = inner.cut(prism(pts, (0, 0, p['SNAP_W'] + 0.02)))
    tray = rot(inner)

    # --- new-frame levels ----------------------------------------------------------------
    yT = p['TRAY_TOP_Y']                 # pod top
    y_rim = ny(x_top)                    # tray rim = cover's top face
    y_bot = ny(lid_out)                  # pod bottom (cover's underside)
    x_r = nx(oy1)                        # +X face (old top wall)
    x_w = nx(oy0)                        # tray's -X face (old bottom wall)
    x_l = x_w - p['SIDE_W']              # -X side block's outer face: the pod's -X face
    x_r0 = x_r                           # +X tray wall
    x_r = x_r0 + p['SIDE_W']             # +X side block's outer face
    ys0 = yT - 0.5                       # saddle underside (fused 0.5 into the top)
    # brace strap tunnel (y), and how far the back wall / brace rail reach down for it
    if p['BRACE_STRAP_Y0'] is None:      # under the top wall, down past the underside
        bty0 = yT - p['WALL'] - p['STRAP_W']
    else:
        bty0 = y_bot + p['BRACE_STRAP_Y0']
    y_tab = min(y_bot, bty0 - p['BRACE_TAB_FLOOR'])

    # side block on -X: screws; cut away under the plug, and behind the board's snap
    side = box(x_l, x_w + 0.01, y_rim, yT, 0, L)
    uz, uy = p['USB_NOTCH']
    side = side.cut(box(x_l - 1, x_w + 0.02, y_rim - 1, uy, p['USB_Z'] - uz / 2,
                        p['USB_Z'] + uz / 2))
    for c in p['SNAP_ZS']:
        side = side.cut(box(x_w - p['SNAP_GAP_X'], x_w + 0.02, y_rim - 1, ny(root) + 0.01,
                            c - hw - s, c + hw + s))
    body = tray.fuse(side).fuse(box(x_r0 - 0.01, x_r, y_rim, yT, 0, L))

    # --- saddles --------------------------------------------------------------------------
    hx = max(tube_r + clr + p['TUBE_HORN_T'], x_r, -x_l)   # flush with the pod's sides
    tube_apex = -(tube_r + lin) / sa
    brace_apex = -(brace_r + clr) + (brace_r + lin) / sa
    flat_d = min(-(tube_r + clr + lin) - tube_apex, brace_apex)
    tube_flat = tube_apex + flat_d
    horn_top = min(p['TUBE_HORN_TOP'], tube_apex + (hx - 1.0) / ta)
    sz1 = L - p['SADDLE_FRONT_SETBACK']
    sz0 = -p['BRACE_RAIL_D']
    body = body.fuse(rbox(-hx, hx, ys0, horn_top, sz0, sz1,
                          [(RT, 'z', {'x': -hx, 'y': horn_top}),
                           (RT, 'z', {'x': hx, 'y': horn_top}),
                           (p['BACK_ROUND'], 'x', {'y': horn_top, 'z': sz0})]))
    # brace rail: the pod's outline (cover's underside to the top) carried back over the brace
    body = body.fuse(box(x_l, x_r, y_tab, yT, sz0, 0.01))
    # back wall down to the pod's underside (the cover starts in front of it), so the brace
    # strap's tunnel has a floor of the body: the rail, floor, back wall and top close a ring
    # round the strap instead of the rail's lower half hanging off a 0.5 mm skin
    body = body.fuse(box(x_l, x_r, y_tab, y_rim + 0.01, 0, pz0))
    body = body.cut(box(x_l - 1, x_w + 0.02, y_bot - 1, uy, p['USB_Z'] - uz / 2,
                        p['USB_Z'] + uz / 2))
    Ra = p['CORNER_R']
    ya, za = tube_apex, brace_apex
    p0, p1 = V(0, y_tab - 5, za), V(0, ya - Ra, za)
    p2, p3 = V(0, ya, za + Ra), V(0, ya, L + 20)
    kk = Ra * (1 - 2 ** -0.5)
    pm = V(0, ya - kk, za + kk)
    path = Part.Wire([Part.LineSegment(p0, p1).toShape(), Part.Arc(p1, pm, p2).toShape(),
                      Part.LineSegment(p2, p3).toShape()])
    D = 40.0
    prof = Part.makePolygon([V(-flat_d * ta, p0.y, za - flat_d), V(flat_d * ta, p0.y, za - flat_d),
                             V(D * ta, p0.y, za - D), V(-D * ta, p0.y, za - D),
                             V(-flat_d * ta, p0.y, za - flat_d)])
    body = body.cut(path.makePipeShell([prof], True, False))

    # --- cover: the pod's underside ---------------------------------------------------------
    lid_old = box(x_top, lid_out, x_l - TX, x_r - TX, pz0 + p.get('LID_BACK_CLR', 0.02), L)
    lid_old = lid_old.cut(box(x_top - 0.01, lid_in, py0, py1, pz0, pz1))
    npl = p.get('NOTCH_PLUG')
    if npl and p.get('FIN_DROP_IN'):
        # one block filling the merged sensor + caps notch (clearance npl only on its outer
        # sides, none where the two notches meet), down to the sensor window over the sensor
        # and to the caps over the caps, then a skin in front of the caps out to the front face
        np_face = fz0 + ff + p['FIN_T']                 # fin's front face: the parts sit on it
        np_z0, np_z1 = fz1 + 0.05, L
        np_y0 = p['SENSOR_Y'] - wy + npl                 # sensor side of the notch
        np_y1 = cy1 + 0.3 - npl                          # caps side
        y_mid = p['SENSOR_Y'] + wy                       # sensor window's edge toward the caps
        np_plug = box(sen_x + wx, x_top + 0.01, np_y0, y_mid + 0.01, np_z0, np_z1)
        np_plug = np_plug.fuse(box(c1 + 0.6, x_top + 0.01, y_mid - 0.01, np_y1, np_z0, np_z1))
        np_skin0 = np_face + p['CAPS_T'] + 0.2
        assert np_z1 - np_skin0 >= 0.5, 'skin over the caps too thin'
        # the skin's sensor-side edge: where the caps notch runs into the sensor window there is
        # no wall to clear, only the sensor
        merged = cy0 - 0.3 <= p['SENSOR_Y'] + wy
        sk_y0 = max(cy0 - 0.3 + (0 if merged else npl), p['SENSOR_Y'] + p['SENSOR_HT'] / 2 + 0.3)
        np_plug = np_plug.fuse(box(c0 - 0.3 + npl, c1 + 0.61, sk_y0, np_y1, np_skin0, np_z1))
        lid_old = lid_old.fuse(np_plug)
    fh = p.get('FIN_HOLD')
    if fh:
        hg, hc, ht = fh
        hy0 = p['SENSOR_Y'] + p['TAIL_W'] / 2 + ht
        hy1 = p['SENSOR_Y'] + p['FIN_UP'] + ff - hc     # hc short of the slot's end too
        assert hy1 - hy0 >= 2.0, 'fin hold-down finger too narrow beside the tail'
        lid_old = lid_old.fuse(box(p['FIN_X1'] + hg, x_top + 0.01, hy0, hy1,
                                   fz0 + hc, fz1 - hc))
        if npl and p.get('FIN_DROP_IN'):
            # one piece: the notch plug carried back over the fin's top edge to meet the
            # finger (no hairline gap between them); the flex tail lies further back, at z <=
            # fz0 + 0.42
            lid_old = lid_old.fuse(box(p['FIN_X1'] + hg, x_top + 0.01,
                                       p['SENSOR_Y'] - wy + npl, np_y1, fz1 - hc - 0.01,
                                       fz1 + 0.06))
    # the plug's cutout; run it out the cover's back if it would leave a sliver behind it (a
    # 0.35 finger there kept snapping off the prints)
    lid_z0 = pz0 + p.get('LID_BACK_CLR', 0.02)
    uz0 = p['USB_Z'] - p['USB_HALF']
    if uz0 - lid_z0 < 2.0:
        uz0 = lid_z0 - 1
    lid_old = lid_old.cut(box(x_top - 1, lid_out + 1, x_l - TX - 1, py0 + 0.3,
                              uz0, p['USB_Z'] + p['USB_HALF']))
    for lz in (p['LEDS'] if p['LED_HOLES'] else ()):
        lid_old = lid_old.cut(cyl((x_top - 1, p['LED_Y'], lz), (lid_out + 1, p['LED_Y'], lz),
                                  p['LED_HOLE'] / 2))
    # posts from the cover down onto the board's front face (the board's x runs from the
    # front of the pod back: KiCad x 0 is at z board_z0 + BOARD_L)
    bz_end = pz0 + f + p['BOARD_L']
    for k0, k1 in p['COVER_POSTS']:
        lid_old = lid_old.fuse(box(x_board + p['BOARD_T'], lid_in + 0.01,
                                   p['BOARD_TOP_Y'] - p['POST_Y'][1],
                                   p['BOARD_TOP_Y'] - p['POST_Y'][0], bz_end - k1, bz_end - k0))
    lid = rot(lid_old)
    # the cover's outer face arches across the pod, LID_CROWN proud at the centre line and
    # running out flat where the long edges' rounds start: the 1.5 plate over the board was
    # flimsy, and the arch stiffens it (outward only: the board's parts sit right inside)
    cr = p.get('LID_CROWN')
    if cr:
        a = (x_r - x_l) / 2 - R                     # half span, to the edge rounds
        xm = (x_r + x_l) / 2
        rho = (a * a + cr * cr) / (2 * cr)
        z_l0 = pz0 + p.get('LID_BACK_CLR', 0.02)
        crown = cyl((xm, y_bot - cr + rho, z_l0), (xm, y_bot - cr + rho, L), rho).common(
            box(xm - a, xm + a, y_bot - cr - 0.1, y_bot + 0.01, z_l0, L))
        lid = lid.fuse(crown).removeSplitter()
    # the plug notch through the cover too (the side block's notch, under it)
    lid = lid.cut(box(x_l - 1, x_w + 0.02, y_bot - 1, y_rim + 0.01, p['USB_Z'] - uz / 2,
                      p['USB_Z'] + uz / 2))
    screws = []
    th = p.get('SCREW_THREAD')
    if th:
        th_tool = thread_tool(th[0], th[1], th[2], p['SCREW_DEPTH'] + 0.5)
        th_r = th[1] / 2 - 5 / 8 * 0.866 * th[0] + th[2]
    for side_, zs in p['SCREWS']:
        xs = x_l + p['SCREW_X_IN'] if side_ < 0 else x_r - p['SCREW_X_IN']
        lid = lid.cut(cyl((xs, y_bot - 1, zs), (xs, y_rim + 1, zs), p['SCREW_CLEAR'] / 2))
        lid = lid.cut(cyl((xs, y_bot - 1, zs), (xs, y_bot + p['HEAD_SINK'], zs), p['HEAD_D'] / 2))
        body = body.cut(cyl((xs, y_rim - 0.5, zs), (xs, y_rim + p['SCREW_DEPTH'], zs),
                            p['SCREW_PILOT'] / 2 if not th else th_r))
        if th:
            t = th_tool.copy()
            t.translate(V(xs, y_rim - 0.5, zs))
            body = body.cut(t)
        cs = p['PILOT_CSK']
        if cs > 0:
            body = body.cut(Part.makeCone(p['SCREW_PILOT'] / 2 + cs + 0.5, p['SCREW_PILOT'] / 2,
                                          cs + 0.5, V(xs, y_rim - 0.5, zs), V(0, 1, 0)))
        screws.append((xs, zs))

    # --- side button: pin channel through the +X wall (body above the seam, cover below) ---
    xe = nx(p['BOARD_TOP_Y'])            # board's +X edge = the stem tip
    bz, c = p['BTN_Z'], p['PIN_CLR']
    pd0, pd1 = p['PIN_X']
    ya, yb = ny(pd1 + c), ny(pd0 - c)    # channel, bottom to top (new y)
    fw, ft = p['PIN_FLANGE']
    xp0 = xe + p['PIN_GAP']              # pin's inner end
    xf1 = xp0 + ft                       # flange's outer face
    pocket = box(xe - 0.5, xf1 + p['PIN_FLOAT'], ya, yb, bz - fw / 2 - c, bz + fw / 2 + c)
    shaft = box(xf1, x_r + 1, ya, yb, bz - p['PIN_W'] / 2 - c, bz + p['PIN_W'] / 2 + c)
    # the board's top lip is notched round the switch
    notch = box(xe - 4.5, nx(py1) + 0.01, y_rim - 0.01, ny(x_hook) + 0.01,
                bz - p['BTN_BODY'][0] / 2 - 0.4, bz + p['BTN_BODY'][0] / 2 + 0.4)
    cb = p.get('PIN_CLR_BODY') or c                 # roomier channel in the body than the cover
    ya_b, yb_b = ny(pd1 + cb), ny(pd0 - cb)
    pocket_b = box(xe - 0.5, xf1 + p['PIN_FLOAT'], ya_b, yb_b, bz - fw / 2 - cb, bz + fw / 2 + cb)
    shaft_b = box(xf1, x_r + 1, ya_b, yb_b, bz - p['PIN_W'] / 2 - cb, bz + p['PIN_W'] / 2 + cb)
    hd = p['PIN_HEAD']
    x_end = x_r + (hd[3] if hd else p['PIN_PROUD'])      # the shaft's outer end
    g = p.get('PIN_SHAFT_GROW', 0.0)
    ch0, ch1 = pd0 - cb, pd1 + c                     # channel (old x): body floor, cover roof
    # the shaft grows on its body side only (toward the board), and the whole pin sits that
    # much further out so the taller shaft is centred in the channel: it can no longer drop
    # onto the body floor and let the flange catch the board's edge
    sd0, sd1 = pd0 - g, pd1
    dsh = (ch0 + ch1) / 2 - (sd0 + sd1) / 2
    assert sd1 - sd0 < ch1 - ch0, 'pin shaft taller than its channel'
    fd0, fd1 = pd0 + dsh, pd1 + dsh                  # flange, old x (unchanged size)
    sd0, sd1 = sd0 + dsh, sd1 + dsh
    pr = p.get('PIN_ROUND')
    if pr:
        # round shaft in a round bore, keyed by three ribs, each in its own groove so the pin
        # can't turn: one up into the body and one out to each side, across the seam. No rib
        # down: the cover under the bore is too thin for its groove. The first print (0.5 ribs,
        # 0.8 keys, 0.05-0.1 fits) showed this resin's limits: a 1.0 groove printed 0.6 and a
        # 0.8 key 0.9, so every rib, key and wall is 1 mm or more and the fits are the square
        # pin's (0.45-0.5 a side, about 0.2 once printed)
        r0, ax_o = pr['core'] / 2, pr['axis']
        kw, ko, tko = pr['key_w'], pr['side_key'], pr['top_key']
        yc_s = ny(ax_o)
        fd0 = pr['flange_top']                           # flange, old x: top (board side) ..
        fd1 = pr['flange_bot']                           # .. bottom (cover side)
        assert fd0 - pr['clr_body'] >= x_board + p['BOARD_T'] + 0.05, \
            'flange can ride up onto the board'
        assert lid_out - (fd1 + pr['clr_cover']) >= 1.0, 'cover under the flange under 1 mm'
        # the keys (and their grooves) start well out past the flange's pocket, so the pocket's
        # outer wall is a whole ring round the bore for the flange to stop on, 1 mm thick before
        # the grooves open, and the grooves stay 1 mm or more off the board pocket
        x_wall = nx(py1)                                 # board pocket's +X wall
        tk0 = max(xf1 + p['PIN_FLOAT'] + 1.0 + 0.5, x_wall + 1.0 + 0.5)   # keys start here
        x_b0 = xf1 - 0.5                                 # bore from here: 0.15 past the press

        def channel(cl):
            ch = cyl((x_b0, yc_s, bz), (x_r + 1, yc_s, bz), r0 + cl)
            ch = ch.fuse(box(tk0 - p["PIN_FLOAT"], x_r + 1, yc_s - kw / 2 - cl, yc_s + kw / 2 + cl,
                             bz - r0 - ko - cl, bz + r0 + ko + cl))
            ch = ch.fuse(box(tk0 - p["PIN_FLOAT"], x_r + 1, yc_s, yc_s + r0 + tko + cl,
                             bz - kw / 2 - cl, bz + kw / 2 + cl))
            pk = box(xe - 0.5, xf1 + p['PIN_FLOAT'], ny(fd1 + cl),
                     ny(min(fd0, ax_o - r0) - cl), bz - fw / 2 - cl, bz + fw / 2 + cl)
            return ch, pk
        shaft_b, pocket_b = channel(pr['clr_body'])
        shaft, pocket = channel(pr['clr_cover'])
        # the pin only: a plain stretch of core between the flange and the ribs, 'neck' long.
        # The ribs (same section, same length) and the head move out by it, the body and cover
        # don't, so the rib ends sit 'neck' further from the groove ends: that much more press
        # (the second print: 0.35 of press wasn't enough to work the switch)
        nk = pr.get('neck', 0.0)
        tk0, x_end = tk0 + nk, x_end + nk
        sh = cyl((xf1 - 0.01, yc_s, bz), (x_end + 0.01, yc_s, bz), r0)
        sh = sh.fuse(box(tk0, x_end + 0.01, yc_s - kw / 2, yc_s + kw / 2,
                         bz - r0 - ko, bz + r0 + ko))
        # the top key only, taller by top_key_grow (its groove unchanged): the print rattled
        # about 0.4 up and down. The head's top edge grows with it so the key stays flush
        kg = pr.get('top_key_grow', 0.0)
        sh = sh.fuse(box(tk0, x_end + 0.01, yc_s, yc_s + r0 + tko + kg, bz - kw / 2, bz + kw / 2))
        assert lid_out - (ax_o + r0 + pr['clr_cover']) >= 1.0, 'cover under the bore under 1 mm'
        sd0 = sd1 = ax_o                                 # the head centres on the axis
        head_up = kg                                     # .. and reaches this much higher
        pin = box(xp0, xf1, ny(fd1), ny(fd0), bz - fw / 2, bz + fw / 2).fuse(sh)
    else:
        pin = box(xp0, xf1, ny(fd1), ny(fd0), bz - fw / 2, bz + fw / 2).fuse(
            box(xf1 - 0.01, x_end + 0.01, ny(sd1), ny(sd0), bz - p['PIN_W'] / 2,
                bz + p['PIN_W'] / 2))
    body = body.cut(pocket_b).cut(shaft_b).cut(notch)
    lid = lid.cut(pocket).cut(shaft)
    if hd:
        hw, hh, ht, _, hr = hd
        # centred on the shaft. It stands off the wall (PIN_HEAD gap), so it may hang over the
        # pod's rounded bottom edge; it just mustn't reach below the pod's underside
        yc = (ny(sd0) + ny(sd1)) / 2
        hu = head_up if pr else 0.0
        assert y_bot + 0.3 <= yc - hh / 2 and yc + hh / 2 + hu <= yT - 0.5, \
            'button head runs off the pod side (y %.1f..%.1f)' % (yc - hh / 2, yc + hh / 2)
        head = box(x_end, x_end + ht, yc - hh / 2, yc + hh / 2 + hu, bz - hw / 2, bz + hw / 2)
        head = head.makeFillet(hr, [e for e in head.Edges if e.BoundBox.XLength > 1e-3])
        face = [e for e in head.Edges if e.BoundBox.XMin > x_end + ht - 0.01]
        head = head.makeFillet(0.6, face)                 # a soft rim on the finger face
        pin = pin.fuse(head)
        pin_out = x_end + ht
    else:
        pin_out = x_end
    pin = pin.removeSplitter()
    pin_nub = None
    if p.get('PIN_NUB'):
        nw, nh, nl = p['PIN_NUB']
        sc = x_board + p['BOARD_T'] + (p['BTN_STEM'][1] + p['BTN_STEM'][2]) / 2   # stem centre
        assert nl < ft - 0.3, 'nub cut leaves the flange too thin'
        pin_nub = pin.cut(box(xp0 - 0.01, xp0 + nl, ny(fd1) - 0.01, ny(fd0) + 0.01,
                              bz - fw / 2 - 0.01, bz + fw / 2 + 0.01))
        pin_nub = pin_nub.fuse(box(xp0, xp0 + nl + 0.01, ny(sc + nh / 2), ny(sc - nh / 2),
                                   bz - nw / 2, bz + nw / 2)).removeSplitter()
    if not hd:
        ends = [e for e in pin.Edges if e.BoundBox.XMin > x_end - 0.01]
        pin = pin.makeFillet(0.4, ends)  # soften the finger end
    for _, zs in p['SCREWS']:
        assert abs(zs - bz) > p['PIN_W'] / 2 + c + p['HEAD_D'] / 2 + 0.8, 'pin channel by a screw'

    # --- straps -------------------------------------------------------------------------------
    st, sw, eb = p['STRAP_T'], p['STRAP_W'], p['EAR_BAR']
    t1 = tube_flat - p['TUNNEL_ROOF']
    tw = p['TUBE_STRAP_W']
    zc = sz1 - eb - tw / 2
    assert zc - tw / 2 >= sz0 + 0.8, 'saddle too short for the tube strap'
    assert t1 - st >= yT, 'tube tunnel runs into the pod top'
    body = body.cut(box(-hx - 1, hx + 1, t1 - st, t1, zc - tw / 2, zc + tw / 2))
    bt0 = za - flat_d + p['TUNNEL_ROOF']
    assert bt0 + st + 0.8 <= pz0 + 0.01, 'back wall too thin for the brace tunnel'
    assert bty0 + sw <= yT - p['WALL'], 'brace tunnel runs into the top'
    brace_tunnel = box(x_l - 1, x_r + 1, bty0, bty0 + sw, bt0, bt0 + st)
    body = body.cut(brace_tunnel)
    lid = lid.cut(brace_tunnel)          # the brace strap passes through the cover too
    for _, zs in p['SCREWS']:
        assert not (bt0 - 3 < zs < bt0 + st + 3), 'screw in the brace strap'

    # --- rounding -------------------------------------------------------------------------------
    def edge_cut(xe, ye, sx, sy, z0, z1):
        """Round the long (Z) edge at (xe, ye); sx, sy point out of the solid."""
        c = box(xe - sx * R, xe + sx * 1, ye - sy * R, ye + sy * 1, z0, z1)
        return c.cut(cyl((xe - sx * R, ye - sy * R, z0 - 1), (xe - sx * R, ye - sy * R, z1 + 1), R))

    body = body.cut(edge_cut(x_r, yT, 1, 1, sz1, L + 1))             # +X top, ahead of saddle
    body = body.cut(edge_cut(x_l, yT, -1, 1, sz1, L + 1))            # -X top, ahead of saddle
    for xe, sx in ((x_l, -1), (x_r, 1)):                             # bottom: rail, cover
        body = body.cut(edge_cut(xe, y_tab, sx, -1, sz0 - 1, pz0 + 0.02))
        lid = lid.cut(edge_cut(xe, y_bot, sx, -1, 0, L + 1))
    body, lid = body.removeSplitter(), lid.removeSplitter()

    def seam(e):                                     # body/cover seam plane, and the groove
        bb = e.BoundBox
        if bb.YLength < 1e-6 and abs(bb.YMin - y_rim) < 1e-4:
            return True
        return bb.YMin > yT + 0.1 and bb.XLength > 1e-3

    lid = round_front(lid, L, R, y_rim + 0.01, seam)
    body = round_front(body, L, R, yT + 0.01, seam)
    body = round_front(body, sz1, R, horn_top - RT, seam)

    def back_skip(e):
        bb = e.BoundBox
        return ((bb.YMin > yT + 0.1 and bb.XLength > 1e-3) or
                (bb.XLength < 1e-6 and abs(bb.XMin) < -x_l - 0.1))

    body = round_front(body, sz0, R, horn_top - RT, back_skip)

    # strap bends, as in rev03: the brace strap's exits a half-round, the tube strap's top
    # exit edges rounded
    m = p['STRAP_EDGE_MARGIN']
    rb = (bt0 - sz0) / 2
    zcb = (bt0 + sz0) / 2
    by_a, by_b = bty0 - m, bty0 + sw + m
    for xe, sg in ((x_l, 1), (x_r, -1)):
        xc = xe + sg * rb
        cut = box(xe - sg * 1.0, xc, by_a, by_b, sz0 - 1, bt0)
        cut = cut.cut(cyl((xc, by_a - 1, zcb), (xc, by_b + 1, zcb), rb))
        body = body.cut(cut)
        lid = lid.cut(cut)
    rt = p['TUBE_EXIT_R']
    tz_a, tz_b = zc - tw / 2 - m, zc + tw / 2 + m
    for sg in (-1, 1):
        xc, yc = sg * (hx - rt), t1 + rt
        cut = box(xc, sg * (hx + 1), t1, yc, tz_a, tz_b)
        body = body.cut(cut.cut(cyl((xc, yc, tz_a - 1), (xc, yc, tz_b + 1), rt)))
    # ESP32 module's antenna end stands past the board's front edge (ANT_OVER); the board can
    # also slide forward its fit. Relief across the module's width in the body and the cover
    ao = p.get('ANT_OVER')
    if ao:
        mz = pz1 + ao + 0.3                          # board pushed forward + overhang + clearance
        assert L - mz >= 1.2, 'antenna relief leaves the front wall too thin'
        m_y1 = p['BOARD_TOP_Y'] - p['MODULE_INSET']
        rel = rot(box(x_board + p['BOARD_T'] - 0.3, x_board + p['BOARD_T'] + 2.4 + 0.3,
                      m_y1 - 15.4 - 0.3, m_y1 + 0.3, pz1 - 0.01, mz))
        body = body.cut(rel)
        lid = lid.cut(rel)
    lid = lid.removeSplitter()

    # --- reference bodies ------------------------------------------------------------------
    bzc = -(brace_r + clr)
    board_z0 = pz0 + f
    sens_z0 = fz0 + ff + p['FIN_T']
    old = {
        'board': box(x_board, x_board + p['BOARD_T'], p['BOARD_TOP_Y'] - p['BOARD_H'],
                     p['BOARD_TOP_Y'], board_z0, board_z0 + p['BOARD_L']),
        'module': box(x_board + p['BOARD_T'], x_board + p['BOARD_T'] + 2.4,
                      p['BOARD_TOP_Y'] - p['MODULE_INSET'] - 15.4,
                      p['BOARD_TOP_Y'] - p['MODULE_INSET'],
                      board_z0 + p['BOARD_L'] - 20.5, board_z0 + p['BOARD_L'] + (ao or 0)),
        'battery': box(bat_x0, bat_x1, p['BAT_TOP_Y'] - p['BAT_H'], p['BAT_TOP_Y'],
                       bz0 + p['BAT_FIT'], bz0 + p['BAT_FIT'] + p['BAT_L']),
        'fin': box(p['FIN_X0'], p['FIN_X1'], p['SENSOR_Y'] - p['FIN_DOWN'],
                   p['SENSOR_Y'] + p['FIN_UP'], fz0 + ff, fz0 + ff + p['FIN_T'])
               .fuse(box(p['FIN_X1'] - 0.01, p['TAIL_X'] + 0.06, p['SENSOR_Y'] - p['TAIL_W'] / 2,
                         p['SENSOR_Y'] + p['TAIL_W'] / 2, fz0 + ff, fz0 + ff + 0.12)),
        'tail': box(p['TAIL_X'] - 0.06, p['TAIL_X'] + 0.06,
                    p['SENSOR_Y'] - p['TAIL_W'] / 2, p['SENSOR_Y'] + p['TAIL_W'] / 2,
                    p['TAIL_END_Z'], fz0 + ff + 0.12),
        'caps': box(p['CAPS'][0], p['CAPS'][1], p['CAPS'][2], p['CAPS'][3],
                    sens_z0, sens_z0 + p['CAPS_T']),
        'usb': box(x_board + p['BOARD_T'], x_board + p['BOARD_T'] + p['USB_HT'], py0 - 0.4,
                   py0 - 0.4 + 7.3, p['USB_Z'] - 4.47, p['USB_Z'] + 4.47),
        'button': box(x_board + p['BOARD_T'], x_board + p['BOARD_T'] + p['BTN_BODY'][2],
                      p['BTN_Y'] - p['BTN_BODY'][1] / 2, p['BTN_Y'] + p['BTN_BODY'][1] / 2,
                      p['BTN_Z'] - p['BTN_BODY'][0] / 2, p['BTN_Z'] + p['BTN_BODY'][0] / 2)
                  .fuse(box(x_board + p['BOARD_T'] + p['BTN_STEM'][1],
                            x_board + p['BOARD_T'] + p['BTN_STEM'][2],
                            p['BTN_Y'] + p['BTN_BODY'][1] / 2 - 0.01,
                            p['BTN_Y'] + p['BTN_BODY'][1] / 2 + p['BTN_STEM'][3],
                            p['BTN_Z'] - p['BTN_STEM'][0] / 2, p['BTN_Z'] + p['BTN_STEM'][0] / 2)),
        'sensor': box(sen_x - p['SENSOR_W'] / 2, sen_x + p['SENSOR_W'] / 2,
                      p['SENSOR_Y'] - p['SENSOR_HT'] / 2, p['SENSOR_Y'] + p['SENSOR_HT'] / 2,
                      sens_z0, sens_z0 + p['SENSOR_T']),
    }
    refs = {k: rot(v) for k, v in old.items()}
    refs['lid'] = lid
    refs['pin'] = pin
    if pin_nub is not None:
        refs['pin_nub'] = pin_nub
    refs['tube'] = cyl((0, 0, -15), (0, 0, 70), tube_r)
    refs['brace'] = cyl((0, y_tab - 15, bzc), (0, 0, bzc), brace_r)
    cr = p['CROSSBAR_D'] / 2
    for g in p['GAPS']:
        refs['crossbar %g' % g] = cyl((0, y_bot - 15, g + cr), (0, -12, g + cr), cr)

    info = dict(L=L, x_out=x_l, x_top=x_r, oy0=y_bot, oy1=yT, y_rim=y_rim,
                sensor_face=sens_z0 + p['SENSOR_T'], horn_top=horn_top, saddle=(sz0, sz1),
                screws=screws, y_tab=y_tab, brace_tunnel=(bty0, bty0 + sw), sensor_x=0.0, sensor_y=ny(sen_x), usb_z=p['USB_Z'],
                button=(pin_out, p['BTN_Z']), pin_y=(ny(fd1), ny(fd0)),
                stem_tip=nx(p['BTN_Y'] + p['BTN_BODY'][1] / 2 + p['BTN_STEM'][3]))
    return body, refs, info


def main():
    body, refs, info = build(P)
    bb = body.BoundBox
    print('mount bbox mm: (%.1f, %.1f, %.1f) - (%.1f, %.1f, %.1f), volume %.0f mm3, valid %s'
          % (bb.XMin, bb.YMin, bb.ZMin, bb.XMax, bb.YMax, bb.ZMax, body.Volume, body.isValid()))
    print('pod x %.1f..%.1f (%.1f wide), y %.1f..%.1f (%.1f tall), length %.1f; sensor at '
          'y %.1f, face z=%.2f'
          % (info['x_out'], info['x_top'], info['x_top'] - info['x_out'], info['oy0'],
             info['oy1'], info['oy1'] - info['oy0'], info['L'], info['sensor_y'],
             info['sensor_face']))
    print('tube saddle z %.1f..%.1f; cover screws (x, z): %s; button pin end (x, z) (%.1f, %.1f)'
          % (info['saddle'] + (', '.join('(%.1f, %.1f)' % s for s in info['screws']),)
             + info['button']))
    for g in P['GAPS']:
        print('  gap %.0f mm at 1st -> reads %.1f mm' % (g, g - info['sensor_face']))
    print('brace strap tunnel y %.1f..%.1f (%.0f wide); back tab down to y %.1f, %.1f below the '
          'underside' % (info['brace_tunnel'] + (P['STRAP_W'], info['y_tab'],
                                                 info['oy0'] - info['y_tab'])))
    lid = refs['lid']
    for name, r in refs.items():
        if name in ('board', 'battery', 'fin', 'tail', 'caps', 'button', 'sensor', 'module',
                    'usb', 'lid', 'tube', 'brace', 'pin'):
            hit = body.common(r).Volume
            if hit > 0.01:
                print('  WARNING: %s overlaps the mount by %.2f mm3' % (name, hit))
        if name in ('board', 'battery', 'fin', 'caps', 'sensor', 'module', 'usb', 'button',
                    'tube', 'brace', 'pin'):
            hit = lid.common(r).Volume
            if hit > 0.01:
                print('  WARNING: %s overlaps the cover by %.2f mm3' % (name, hit))
    # the cover goes on straight up (+Y) from 14 mm below
    worst, part_hits = 0.0, set()
    for i in range(29):
        d = 14.0 - 0.5 * i
        m = lid.copy()
        m.translate(V(0, -d, 0))
        worst = max(worst, body.common(m).Volume)
        part_hits |= {k for k in ('button', 'module', 'usb', 'board', 'fin', 'caps')
                      if m.common(refs[k]).Volume > 0.01}
    print('cover on straight up: most interference %.2f mm3%s'
          % (worst, ('; WARNING: hits ' + ', '.join(sorted(part_hits))) if part_hits else ''))
    lb = lid.BoundBox
    print('cover x %.1f..%.1f, y %.1f..%.1f, valid %s' % (lb.XMin, lb.XMax, lb.YMin, lb.YMax,
                                                          lid.isValid()))

    out = os.path.join(HERE, 'slidepod_mount_rev03f')
    body.exportStep(out + '.step')
    mp = __import__('MeshPart')
    # angular deflection 0.5: finer settings leave self-intersecting facets on the threads
    mp.meshFromShape(Shape=body, LinearDeflection=0.02, AngularDeflection=0.5).write(out + '.stl')
    lid.exportStep(out + '_cover.step')
    mp.meshFromShape(Shape=lid, LinearDeflection=0.02, AngularDeflection=0.2).write(out + '_cover.stl')
    pin = refs['pin']
    pin.exportStep(out + '_button.step')
    mp.meshFromShape(Shape=pin, LinearDeflection=0.02, AngularDeflection=0.2).write(
        out + '_button.stl')
    pb = pin.BoundBox
    print('button pin %.1f x %.1f x %.1f mm, valid %s; gap to the stem %.2f mm; overlaps the '
          'switch by %.2f mm3' % (pb.XLength, pb.YLength, pb.ZLength, pin.isValid(),
                                 pb.XMin - info['stem_tip'], pin.common(refs['button']).Volume))
    pn = refs.get('pin_nub')
    if pn is not None:
        pn.exportStep(out + '_button_nub.step')
        mp.meshFromShape(Shape=pn, LinearDeflection=0.02, AngularDeflection=0.2).write(
            out + '_button_nub.stl')
        print('nub button pin valid %s, %d solid; gap to the stem %.2f mm; overlaps the switch '
              '%.2f, the mount %.2f, the cover %.2f mm3'
              % (pn.isValid(), len(pn.Solids), pn.BoundBox.XMin - info['stem_tip'],
                 pn.common(refs['button']).Volume, body.common(pn).Volume,
                 lid.common(pn).Volume))
    Part.makeCompound([r for k, r in refs.items() if k not in ('lid', 'pin', 'pin_nub')]).exportStep(
        out + '_refs.step')
    print('wrote %s.step, .stl, _cover.step, _cover.stl, _button.step, _button.stl, _refs.step'
          % out)

    # round ribbed button variant: its own body, cover and pin (the bore differs)
    rb, rr, ri = build(dict(P, **ROUND_VARIANT))
    rl, rp = rr['lid'], rr['pin']
    o2 = out + '_round'
    mp.meshFromShape(Shape=rb, LinearDeflection=0.02, AngularDeflection=0.5).write(o2 + '.stl')
    mp.meshFromShape(Shape=rl, LinearDeflection=0.02, AngularDeflection=0.2).write(o2 + '_cover.stl')
    mp.meshFromShape(Shape=rp, LinearDeflection=0.02, AngularDeflection=0.2).write(o2 + '_button.stl')
    rp.exportStep(o2 + '_button.step')
    print('round variant: body valid %s, cover valid %s, pin valid %s %d solid; pin overlaps body '
          '%.3f cover %.3f switch %.3f mm3; gap to the stem %.2f'
          % (rb.isValid(), rl.isValid(), rp.isValid(), len(rp.Solids), rb.common(rp).Volume,
             rl.common(rp).Volume, rp.common(rr['button']).Volume,
             rp.BoundBox.XMin - ri['stem_tip']))
    print('wrote %s.stl, _cover.stl, _button.stl, _button.step' % o2)
    return body, refs, info


if not globals().get('NO_MAIN'):
    main()
