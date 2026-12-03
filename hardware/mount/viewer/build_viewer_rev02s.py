"""Build the rev 0.2 strap mount's 3D viewer page (slidepod-rev02s-mount.html) for FreeCAD.

    freecadcmd build_viewer_rev02s.py

Same page as the rev 0.3 viewer (template.html): runs ../slidepod_mount_rev02s.py without
exporting, tessellates the mount, cover and reference bodies, and swaps in rev 0.2 text;
one page per VARIANTS entry (slidepod-rev02s-1in-mount.html for the 1 inch tube strap).
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
GEN = os.path.join(HERE, '..', 'slidepod_mount_rev02s.py')

ns = {'NO_MAIN': True, '__file__': GEN}
exec(open(GEN, encoding='utf-8').read(), ns)


def mesh(shape, tol):
    v, f = shape.tessellate(tol)
    pos = []
    for p in v:
        pos += [round(p.x, 2), round(p.y, 2), round(p.z, 2)]
    return {'p': pos, 'i': [i for t in f for i in t]}


def page(suffix, changes):
    p = dict(ns['P'], **changes)
    body, refs, info = ns['build'](p)
    parts = {'mount': mesh(body, 0.05)}
    for k, s in refs.items():
        if k != 'usb plug':         # loose TPU bung (its own STL): left out, so the window shows
            parts[k] = mesh(s, 0.1)
    meta = {
        'L': round(info['sz1'], 2), 'x_out': round(info['ox0'], 2), 'x_top': round(info['ox1'], 2),
        'oy0': round(info['oy0'], 2), 'oy1': round(info['oy1'], 2),
        'saddle': [round(-p['BRACE_RAIL_D'], 1), round(info['sz1'], 1)],
        'sensor_face': round(info['sensor_face'], 2), 'gaps': list(p['GAPS']),
        'battery': '%g × %g × %g mm (502025 pouch)' % (p['BAT_W'], p['BAT_H'],
                                                       p['BAT_T']),
    }
    models = json.dumps({'parts': parts, 'info': meta}, separators=(',', ':'))
    assert '</' not in models

    tpl = open(os.path.join(HERE, 'template.html'), encoding='utf-8').read()
    SWAP = [
        ('<title>SlidePod Rev 0.3 Mount</title>', '<title>SlidePod Rev 0.2 Mount</title>'),
        ('SlidePod · rev 0.3 · long L-shape', 'SlidePod · rev 0.2 · strap mount'),
        ('<h1>SlidePod Rev 0.3 Mount</h1>', '<h1>SlidePod Rev 0.2 Mount</h1>'),
        ('The FreeCAD-generated mount with the board, battery and fin in place, on the inner tube '
         'and brace.',
         'The FreeCAD-generated strap mount for the rev 0.2 board: the board stands upright facing '
         'the crossbar, the cell behind it, the snap-on cover in front (turn it on with Cover).'),
        ('The saddle stops 10 mm short of the front face, clear of the slide lock. The cover is held '
         'by two M2 × 8 self-tapping screws, up through the bosses under its top edge into the saddle.',
         'The tube saddle runs forward past the cover to hold the strap tunnel, past the slide '
         'lock. On each horn, check that the outer slide closes over it at 1st.'),
        ('Board, module, fin', 'Board, module, parts'),
        # (no apostrophes: these labels sit inside single-quoted JS strings)
        ('Length, brace face to front face', 'Length, brace face to the front of the saddle'),
        ('Tray width across the slide (back wall to rim)', 'Body width across the slide'),
        ('const target = new THREE.Vector3(-2, -22, 18);', 'const target = new THREE.Vector3(4, -22, 14);'),
    ]
    if suffix == '_1in':
        SWAP += [
            ('<title>SlidePod Rev 0.2 Mount</title>', '<title>SlidePod Rev 0.2 Mount, 1 inch strap</title>'),
            ('SlidePod · rev 0.2 · strap mount', 'SlidePod · rev 0.2 · 1 inch tube strap'),
            ('<h1>SlidePod Rev 0.2 Mount</h1>', '<h1>SlidePod Rev 0.2 Mount, 1 inch strap</h1>'),
            ('On each horn, check that the outer slide closes over it at 1st.',
             'This variant takes a 1 inch elastic hook-and-loop tube strap. Its 26 mm tunnel runs '
             'over the board, just past the groove corner, so the body sits 7 mm lower and the '
             'saddle ends at z 35.5, clear of the crossbar on a 45 mm gap. The grooves are steeper '
             '(90 degrees) and the tube horns lower. The cover is held by four M2 × 8 self-tapping '
             'screws from the front: into ears at both bottom corners and the +X side, and one '
             'above the board at the -X top corner. The -X side is closed up: a rounded '
             'window just big enough for a USB-C plug (a TPU bung, _usbplug.stl, fills it), and '
             'a slot only as big as the power switch lever, with a shallow scoop for a '
             'fingernail; the cover closes the slot from above. On each horn, check that the outer slide '
             'closes over it at 1st.'),
        ]
    for a, b in SWAP:
        assert a in tpl, a[:50]
        tpl = tpl.replace(a, b)
    out = os.path.join(HERE, 'slidepod-rev02s%s-mount.html' % suffix.replace('_', '-'))
    open(out, 'w', encoding='utf-8').write(tpl.replace('__MODELS__', models))
    print('wrote %s (%d bytes)' % (out, os.path.getsize(out)))


for suffix, changes in ns['VARIANTS'].items():
    page(suffix, changes)
