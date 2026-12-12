"""Build the rev 0.1 strap mount's 3D viewer page (slidepod-rev01s-mount.html) for FreeCAD.

    freecadcmd build_viewer_rev01s.py

Same page as the rev 0.3 viewer (template.html): runs ../slidepod_mount_rev01s.py without
exporting, tessellates the mount and reference bodies, and swaps in rev 0.1 text.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
GEN = os.path.join(HERE, '..', 'slidepod_mount_rev01s.py')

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
        parts[k] = mesh(s, 0.1)
    meta = {
        'L': round(info['sz1'], 2), 'x_out': round(info['ox0'], 2), 'x_top': round(info['ox1'], 2),
        'oy0': round(info['oy0'], 2), 'oy1': round(info['oy1'], 2),
        'saddle': [round(-p['BRACE_RAIL_D'], 1), round(info['sz1'], 1)],
        'sensor_face': round(info['sensor_face'], 2), 'gaps': list(p['GAPS']),
        'battery': '%g × %g × %g mm LiPo' % (p['BAT_W'], p['BAT_H'],
                                                       p['BAT_T']),
    }
    models = json.dumps({'parts': parts, 'info': meta}, separators=(',', ':'))
    assert '</' not in models

    tpl = open(os.path.join(HERE, 'template.html'), encoding='utf-8').read()
    SWAP = [
        ('<title>SlidePod Rev 0.3 Mount</title>', '<title>SlidePod Rev 0.1 Mount</title>'),
        ('SlidePod · rev 0.3 · long L-shape', 'SlidePod · rev 0.1 · 1 inch tube strap'),
        ('<h1>SlidePod Rev 0.3 Mount</h1>', '<h1>SlidePod Rev 0.1 Mount</h1>'),
        ('The FreeCAD-generated mount with the board, battery and fin in place, on the inner tube '
         'and brace.',
         'The FreeCAD-generated strap mount for the rev 0.1 board (30 × 50 mm), with the saddle '
         'from the rev 0.2 1 inch mount. The board stands upright facing the crossbar, the cell '
         'behind it; the front stays open for the buttons and LEDs.'),
        ('The saddle stops 10 mm short of the front face, clear of the slide lock. The cover is held '
         'by two M2 × 8 self-tapping screws, up through the bosses under its top edge into the saddle.',
         'A 1 inch elastic tube strap runs through a 26 mm tunnel over the board, just past the '
         'groove corner, and a ½ inch brace strap through the floor. The grooves are 90 degrees, '
         'the tube horns low, and the board sits below the tunnel (sensor 35 mm under the tube). '
         'The saddle ends at z 35.5, clear of the crossbar on a 45 mm gap. On each horn, check '
         'that the outer slide closes over it at 1st.'),
        ('Board, module, fin', 'Board, module, parts'),
        ('Length, brace face to front face', 'Length, brace face to the front of the saddle'),
        ('Tray width across the slide (back wall to rim)', 'Body width across the slide'),
        ('const target = new THREE.Vector3(-2, -22, 18);', 'const target = new THREE.Vector3(0, -30, 14);'),
    ]
    for a, b in SWAP:
        assert a in tpl, a[:50]
        tpl = tpl.replace(a, b)
    out = os.path.join(HERE, 'slidepod-rev01s-mount.html')
    open(out, 'w', encoding='utf-8').write(tpl.replace('__MODELS__', models))
    print('wrote %s (%d bytes)' % (out, os.path.getsize(out)))


page('', {})
