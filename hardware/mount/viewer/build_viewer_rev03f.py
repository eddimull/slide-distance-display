"""Build the flat-board rev 0.3 mount's 3D viewer page (slidepod-rev03f-mount.html).

    freecadcmd build_viewer_rev03f.py

Same page as the rev 0.3 viewer (template.html): runs ../slidepod_mount_rev03f.py without
exporting, tessellates the mount, cover and reference bodies, and swaps in its own text.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
GEN = os.path.join(HERE, '..', 'slidepod_mount_rev03f.py')

ns = {'NO_MAIN': True, '__file__': GEN}
exec(open(GEN, encoding='utf-8').read(), ns)
body, refs, info = ns['build'](ns['P'])


def mesh(shape, tol):
    v, f = shape.tessellate(tol)
    pos = []
    for p in v:
        pos += [round(p.x, 2), round(p.y, 2), round(p.z, 2)]
    return {'p': pos, 'i': [i for t in f for i in t]}


parts = {'mount': mesh(body, 0.05)}
for k, s in refs.items():
    parts[k] = mesh(s, 0.1)
meta = {k: (round(v, 2) if isinstance(v, float) else v) for k, v in info.items()}
meta['saddle'] = [round(x, 1) for x in info['saddle']]
meta['gaps'] = list(ns['P']['GAPS'])
meta['battery'] = '%g × %g × %g mm, flat' % (ns['P']['BAT_T'], ns['P']['BAT_H'], ns['P']['BAT_L'])
models = json.dumps({'parts': parts, 'info': meta}, separators=(',', ':'))
assert '</' not in models

tpl = open(os.path.join(HERE, 'template.html'), encoding='utf-8').read()
SWAP = [
    ('<title>SlidePod Rev 0.3 Mount</title>', '<title>SlidePod Rev 0.3 Flat Mount</title>'),
    ('SlidePod · rev 0.3 · long L-shape', 'SlidePod · rev 0.3 · flat board'),
    ('<h1>SlidePod Rev 0.3 Mount</h1>', '<h1>SlidePod Rev 0.3 Flat Mount</h1>'),
    ('The saddle stops 10 mm short of the front face, clear of the slide lock. The cover is held '
     'by two M2 × 8 self-tapping screws, up through the bosses under its top edge into the saddle.',
     'The battery lies flat under the saddle, the board flat below it with its parts facing down, '
     'and the cover is the underside, printed in clear resin so the LEDs show through it (no holes). '
     'The board drops in under a lip on its top edge; two posts under the cover hold its bottom edge '
     'down (no snap). The push button is on the bell side, pressed through a '
     'printed pin (orange) in the side wall. USB-C on the -X side, away from the '
     'bell. The second fin holds the sensor level with the board centre, so the pod sits centred '
     'under the tube. It drops in with the board: the sensor and cap windows in the front wall run on down to the cover seam as one notch, so they clear the wall on the way in, and the cover closes the notch; fin slot 0.3 a side. A finger on the cover reaches down the slot onto the fin top edge, beside its flex tail, so the fin cannot ride up. The cover also fills the notch back in: down to the sensor window, and as a skin in front of the caps, level with the sensor face. The cover takes four M2 × 8 machine screws from below, into printed M2 threads, two into each '
     'side block, so it fastens only to the pod. The back wall runs down to the underside, so the brace strap tunnel has a solid floor and the brace rail is tied in top and bottom. '
     'After a design review: wider side blocks (pod 32 mm wide) so the threaded screw holes have 1.15 mm of wall, 1.0 deep head recesses, 0.25 behind the cover, a 1.3 mm slot under the board lip with a lead-in, two ribs on the -X wall to hold the board for the button, and a wider pin flange. Fits from the rev 0.2 prints: board 0.4 a side, threaded screw holes with a countersink, 1.5 mm cover, button channel 0.6 a side in the body and 0.45 in the cover, with a 7 × 6 mm head outside the wall for the thumb. The pin shaft is 1 mm taller on its body side and the pin sits that much further out, so it cannot drop in its channel and catch its flange on the board. '
     'The tube strap tunnel is 26 mm wide, for a 1 inch elastic hook-and-loop strap. The brace strap is 1 inch too: the pod is too short for its 26 mm tunnel, so the back wall carries on down the brace as a tab about 11 mm below the underside.'),
    # (no apostrophes: these labels sit inside single-quoted JS strings)
    ('Tray width across the slide (back wall to rim)', 'Pod width across the slide'),
    ('Bottom edge below the tube centre', 'Underside below the tube centre'),
    ('Top of tray below the tube centre', 'Top of the pod below the tube centre'),
    ('const target = new THREE.Vector3(-2, -22, 18);', 'const target = new THREE.Vector3(0, -22, 18);'),
    ("caps: 'elec', switch: 'elec',", "caps: 'elec', button: 'elec', pin: 'mount',"),
    ("caps: 0x8a6d3b, switch: 0x2b2b2b,", "caps: 0x8a6d3b, button: 0x2b2b2b, pin: 0xe0a040,"),
]
for a, b in SWAP:
    assert a in tpl, a[:50]
    tpl = tpl.replace(a, b)
out = os.path.join(HERE, 'slidepod-rev03f-mount.html')
open(out, 'w', encoding='utf-8').write(tpl.replace('__MODELS__', models))
print('wrote %s (%d bytes)' % (out, os.path.getsize(out)))
