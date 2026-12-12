"""Pressure taps in a trombone mouthpiece: where to drill and tap the cup and shank holes.

    freecadcmd mouthpiece_taps.py

A large-shank tenor trombone mouthpiece shaped like the maker's tenor pieces outside (rim band,
tall cup body, four rings on the neck), with placeholder cup and backbore dimensions, and two
radial taps. Each is a spot-faced flat for a sealing washer, a tapped hole for a barbed fitting
(1/16" ID tubing) that stops short of the bore, and a 1 mm hole for the rest of the way in. A
flush set screw plugs each hole when the mouthpiece is played without the sensor.
  cup tap   - M5 in the lower cup, below where the lips reach and above the throat (cup pressure)
  shank tap - M3 on the plain shank just below the rings, past the throat (backbore pressure)
Both point the same way (+Y here) so the two lines run together. Threads are drawn at the tap
drill size (no helix).

Frame: mouthpiece axis is +Z, rim face at z=0, shank tip at z=L. Writes mouthpiece_taps.step
(mouthpiece with holes) and mouthpiece_taps_refs.step (fittings, washers, receiver, lip zone).
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
sys.path.insert(0, HERE)
from mountlib import V, cyl, prism  # noqa: E402

import Part  # noqa: E402

P = dict(
    L=92.0,                 # overall length
    RIM_ID=26.0, RIM_CROWN=1.2,
    CUP_D=14.0,             # rim face to throat
    THROAT_D=7.0, THROAT_L=4.0,
    BB_END_D=9.5,           # backbore at the shank tip
    # outside, in the style of the maker's tenor pieces: a rim band, a tall straight cup body with
    # a rounded bottom, a short neck, four rings, then the shank
    RIM_OD=38.5, RIM_BAND=5.5,
    BODY_R=(18.7, 17.9), BODY_Z=(6.0, 22.0), BOTTOM_Z=34.0, NECK_R=8.3,
    RINGS_Z=38.0, RING_PITCH=4.0, RINGS=4, RING_R=(7.8, 9.1),
    SHANK_Z0=56.0, SHANK_TIP_OD=12.7, SHANK_TAPER=0.05,   # large shank, diameter per mm
    RECEIVER_Z=66.0,        # receiver face when pushed in (assumed)
    LIP_Z=5.0,              # lips can reach this deep into the cup
    HOLE_D=1.0,             # #60 drill, the last stretch into the bore
    MIN_LAND=0.8,           # wall left between the bottom of the thread and the bore
    # per tap: z from the rim face, thread, tap drill, thread depth below the flat, flat (spot
    # face) diameter, fitting hex across flats / height, barb OD / length
    TAPS=(
        dict(name='cup tap', z=10.5, thread='M5 × 0.8', drill=4.2, depth=5.0, flat=9.0,
             hex=8.0, hex_h=3.0, barb=2.4, barb_l=6.0),
        dict(name='shank tap', z=59.5, thread='M3 × 0.5', drill=2.5, depth=1.5, flat=6.0,
             hex=5.5, hex_h=2.5, barb=2.0, barb_l=5.0),
    ),
    WASHER_T=0.8,           # sealing washer / O-ring under the hex
)


def r_in(p, z):
    rc, rt = p['RIM_ID'] / 2, p['THROAT_D'] / 2
    D, TL = p['CUP_D'], p['THROAT_L']
    if z <= D:
        return rt + (rc - rt) * math.cos(math.pi / 2 * z / D)
    if z <= D + TL:
        return rt
    re = p['BB_END_D'] / 2
    return rt + (re - rt) * (z - D - TL) / (p['L'] - D - TL)


def r_shank(p, z):
    return p['SHANK_TIP_OD'] / 2 + p['SHANK_TAPER'] / 2 * (p['L'] - z)


def r_out(p, z):
    if z <= p['RIM_BAND']:
        return p['RIM_OD'] / 2
    (ra, rb), (za, zb) = p['BODY_R'], p['BODY_Z']
    if z <= za:                                 # step under the rim band
        return ra
    if z <= zb:
        return ra + (rb - ra) * (z - za) / (zb - za)
    zc, rn = p['BOTTOM_Z'], p['NECK_R']
    if z <= zc:                                 # rounded bottom of the cup body
        return rn + (rb - rn) * math.sqrt(max(0.0, 1 - ((z - zb) / (zc - zb)) ** 2))
    z0 = p['RINGS_Z']
    if z <= z0:
        return rn + (p['RING_R'][0] - rn) * (z - zc) / (z0 - zc)
    z1 = z0 + p['RINGS'] * p['RING_PITCH']
    v, pk = p['RING_R']
    if z <= z1:
        return v + (pk - v) * abs(math.sin(math.pi * (z - z0) / p['RING_PITCH']))
    zs = p['SHANK_Z0']
    if z <= zs:
        return v + (r_shank(p, zs) - v) * (z - z1) / (zs - z1)
    return r_shank(p, z)


def revolve(pts):
    w = Part.makePolygon([V(r, 0, z) for r, z in pts] + [V(*(pts[0][0], 0, pts[0][1]))])
    return Part.Face(w).revolve(V(0, 0, 0), V(0, 0, 1), 360)


def build(p):
    rc = p['RIM_ID'] / 2
    ro = p['RIM_OD'] / 2
    L = p['L']
    # outer: rim crown, then the profile sampled down to the tip
    out = []
    n = 16
    for i in range(n + 1):                      # crown, rim ID to rim OD
        t = i / n
        out.append((rc + (ro - rc) * t, -p['RIM_CROWN'] * math.sin(math.pi * t) ** 0.6))
    out += [(ro, p['RIM_BAND']), (p['BODY_R'][0], p['BODY_Z'][0])]
    z = p['BODY_Z'][0] + 0.25
    while z < p['SHANK_Z0']:
        out.append((r_out(p, z), z))
        z += 0.25
    out += [(r_shank(p, p['SHANK_Z0']), p['SHANK_Z0']), (r_shank(p, L), L)]
    # inner: tip back up the backbore, throat, cup
    inn = [(p['BB_END_D'] / 2, L), (p['THROAT_D'] / 2, p['CUP_D'] + p['THROAT_L'])]
    m = 40
    for i in range(m + 1):
        z = p['CUP_D'] * (1 - i / m)
        inn.append((r_in(p, z), z))
    body = revolve(out + inn[:-1])

    taps = {}
    fittings, washers = [], []
    for t in p['TAPS']:
        z = t['z']
        ri, ro_ = r_in(p, z), r_out(p, z)
        hf = t['flat'] / 2
        yf = math.sqrt(ro_ ** 2 - hf ** 2) if ro_ > hf else ro_   # flat, just touching the round
        yt = yf - t['depth']                                      # bottom of the thread
        land = yt - ri
        assert land >= p['MIN_LAND'], '%s: thread ends %.2f mm from the bore' % (t['name'], land)
        body = body.cut(cyl((0, yf, z), (0, ro_ + 3, z), hf))                # spot face
        body = body.cut(cyl((0, yt, z), (0, yf + 1, z), t['drill'] / 2))     # tapped hole
        body = body.cut(cyl((0, 0, z), (0, yt + 0.5, z), p['HOLE_D'] / 2))   # into the bore
        taps[t['name']] = dict(t, wall=ro_ - ri, r_in=ri, r_out=ro_, y_flat=yf, land=land,
                               zmin=z - hf, zmax=z + hf)
        yw = yf + p['WASHER_T']
        washers.append(cyl((0, yf, z), (0, yw, z), t['hex'] / 2 + 0.3).cut(
            cyl((0, yf - 1, z), (0, yw + 1, z), t['drill'] / 2 + 0.3)))
        a_ = t['hex'] / math.sqrt(3)                                         # hex corner radius
        hexa = prism([(a_ * math.cos(math.pi / 3 * k), yw, z + a_ * math.sin(math.pi / 3 * k))
                      for k in range(6)], (0, t['hex_h'], 0))
        yb = yw + t['hex_h']
        stud = cyl((0, yt, z), (0, yw, z), t['drill'] / 2 - 0.05)
        barb = cyl((0, yb, z), (0, yb + t['barb_l'], z), t['barb'] / 2 * 0.8)
        for k in range(2):                                                   # two barb ridges
            y0 = yb + t['barb_l'] * (0.35 + 0.4 * k)
            barb = barb.fuse(Part.makeCone(t['barb'] / 2, t['barb'] / 2 * 0.8, 1.2,
                                           V(0, y0, z), V(0, 1, 0)))
        f = hexa.fuse(stud).fuse(barb).cut(cyl((0, yt - 1, z), (0, yb + t['barb_l'] + 1, z), 0.5))
        fittings.append(f.removeSplitter())
    body = body.removeSplitter()

    refs = {'fittings': fittings[0].fuse(fittings[1]), 'washers': washers[0].fuse(washers[1])}
    zr = p['RECEIVER_Z']
    refs['receiver'] = revolve([(r_shank(p, zr), zr), (8.2, zr), (9.5, zr + 3), (9.5, L + 25),
                                (r_shank(p, L + 25) - 0.4, L + 25), (r_shank(p, L) - 0.4, L + 0.5),
                                (r_shank(p, L), L)])
    lz = [p['LIP_Z'] * i / 10 for i in range(11)]
    refs['lip zone'] = revolve([(r_in(p, z) - 0.05, z) for z in lz] +
                               [(r_in(p, z) - 0.6, z) for z in reversed(lz)])
    info = dict(taps=taps, vol=body.Volume)
    return body, refs, info


def export(p):
    body, refs, info = build(p)
    assert body.isValid(), 'mouthpiece invalid'
    for k, t in info['taps'].items():
        print('%s: %s at %.1f mm from the rim face, wall %.1f, flat Ø%g, thread %.1f deep, '
              '%.1f mm of 1 mm hole to the bore, flat spans z %.1f..%.1f'
              % (k, t['thread'], t['z'], t['wall'], t['flat'], t['depth'], t['land'],
                 t['zmin'], t['zmax']))
    zr = p['RECEIVER_Z']
    print('receiver face z %.1f; shank flat ends %.1f before it'
          % (zr, zr - info['taps']['shank tap']['zmax']))
    body.exportStep(os.path.join(HERE, 'mouthpiece_taps.step'))
    Part.makeCompound(list(refs.values())).exportStep(os.path.join(HERE, 'mouthpiece_taps_refs.step'))


if not globals().get('NO_MAIN'):
    try:
        export(P)
    except Exception:
        import traceback
        traceback.print_exc()
        raise
