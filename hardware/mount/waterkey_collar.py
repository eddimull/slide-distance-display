"""Water-key spout collar: a pressure tap that pushes over the slide crook's water-key spout.

    freecadcmd waterkey_collar.py

Frame: spout axis is +Z (pointing out of the crook), crook tube surface at z=0, spout tip at
z=SPOUT_H. The collar's skirt grips the spout OD; its cap becomes the new seat for the key's
cork (raised by CAP_T). A groove in the cap's underside (floored by the spout tip) leads from
the bore to a side boss, back toward the tube (so water drains into the bore when the spout
points down), then out through a membrane pocket (ePTFE disc) to a socket for a PTFE capillary.

Print in Formlabs Elastic 50A (or Flexible 80A) so the skirt grips and seals like a boot.
Writes waterkey_collar.step/.stl and waterkey_collar_refs.step.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
sys.path.insert(0, HERE)
from mountlib import box, cyl  # noqa: E402

import Part  # noqa: E402

P = dict(
    SPOUT_ID=3.8, SPOUT_OD=7.8, SPOUT_H=5.0,   # measured
    GRIP=0.4,           # skirt bore undersize (diametral); Elastic 50A is soft, so grip harder
    WALL=1.4,           # skirt wall
    SKIRT_Z0=1.5,       # skirt stops short of the tube's curve
    CAP_T=1.4,          # seat raised by this much
    CHAMFER=0.3,
    GROOVE_W=1.0, GROOVE_D=0.8,   # >= 1 mm so viscous Elastic resin washes out
    CH_D=1.0,
    BOSS_X=(4.2, 10.0), BOSS_HALF_Y=2.3,
    PORT_Z=3.0,         # radial port height
    MEMB_D=3.2, MEMB_T=0.3,
    CAP_SOCK_D=1.7,     # 1/16" (1.6 mm) PTFE capillary
    TUBE_D=16.0,        # crook tube, assumed (reference only)
)


def build(p):
    r_in = p['SPOUT_OD'] / 2 - p['GRIP'] / 2
    r_out = p['SPOUT_OD'] / 2 + p['WALL']
    r_bore = p['SPOUT_ID'] / 2
    zt = p['SPOUT_H']
    zc = zt + p['CAP_T']

    body = cyl((0, 0, p['SKIRT_Z0']), (0, 0, zc), r_out)
    top = [ed for ed in body.Edges if abs(ed.BoundBox.ZMin - zc) < 1e-6
           and abs(ed.BoundBox.ZMax - zc) < 1e-6]
    body = body.makeChamfer(p['CHAMFER'], top)                       # seat's outer edge
    bx0, bx1 = p['BOSS_X']
    hy = p['BOSS_HALF_Y']
    body = body.fuse(box(bx0, bx1, -hy, hy, p['SKIRT_Z0'], zc - 0.6)).removeSplitter()

    cuts = [
        cyl((0, 0, p['SKIRT_Z0'] - 1), (0, 0, zt), r_in),            # spout socket
        cyl((0, 0, zt - 1), (0, 0, zc + 1), r_bore),                 # through bore
    ]
    xc = p['SPOUT_OD'] / 2 + 0.9          # vertical channel, inside the skirt wall/boss
    w, d = p['GROOVE_W'], p['GROOVE_D']
    cuts.append(box(r_bore - 0.3, xc + 0.3, -w / 2, w / 2, zt, zt + d))     # cap groove
    cuts.append(cyl((xc, 0, p['PORT_Z']), (xc, 0, zt + d / 2), p['CH_D'] / 2))  # down the boss
    cuts.append(cyl((xc, 0, p['PORT_Z']), (xc + 1.5, 0, p['PORT_Z']), p['CH_D'] / 2))
    xm = xc + 1.5
    cuts.append(cyl((xm, 0, p['PORT_Z']), (xm + p['MEMB_T'], 0, p['PORT_Z']), p['MEMB_D'] / 2))
    cuts.append(cyl((xm + p['MEMB_T'], 0, p['PORT_Z']), (bx1 + 1, 0, p['PORT_Z']),
                    p['CAP_SOCK_D'] / 2))
    for c in cuts:
        body = body.cut(c)
    body = body.removeSplitter()

    # references
    R = p['TUBE_D'] / 2
    refs = {
        'crook tube': cyl((-14, 0, -R), (24, 0, -R), R).cut(cyl((-15, 0, -R), (25, 0, -R), R - 0.5)),
        'spout': cyl((0, 0, -1), (0, 0, zt), p['SPOUT_OD'] / 2).cut(
            cyl((0, 0, -2), (0, 0, zt + 1), r_bore)),
        'key cork': cyl((0, 0, zc), (0, 0, zc + 2.0), 4.6),
        'key cup': cyl((0, 0, zc + 0.5), (0, 0, zc + 3.0), 5.4).cut(
            cyl((0, 0, zc), (0, 0, zc + 2.0), 4.6)),
        'membrane': cyl((xm, 0, p['PORT_Z']), (xm + p['MEMB_T'], 0, p['PORT_Z']),
                        p['MEMB_D'] / 2 - 0.05),
        'capillary': cyl((xm + p['MEMB_T'], 0, p['PORT_Z']), (bx1 + 14, 0, p['PORT_Z']), 0.8).cut(
            cyl((xm, 0, p['PORT_Z']), (bx1 + 15, 0, p['PORT_Z']), 0.4)),
    }
    info = dict(r_in=r_in, r_out=r_out, zc=zc, vol=body.Volume)
    return body, refs, info


def export(p):
    body, refs, info = build(p)
    assert body.isValid(), 'collar invalid'
    print('collar valid, volume %.1f mm3 (~%.2f g in flexible resin), OD %.1f, seat raised %.1f'
          % (info['vol'], info['vol'] * 1.1e-3, 2 * info['r_out'], p['CAP_T']))
    body.exportStep(os.path.join(HERE, 'waterkey_collar.step'))
    body.exportStl(os.path.join(HERE, 'waterkey_collar.stl'))
    Part.makeCompound(list(refs.values())).exportStep(os.path.join(HERE, 'waterkey_collar_refs.step'))


if not globals().get('NO_MAIN'):
    export(P)
