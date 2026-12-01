"""Build the rev 0.3 mount's 3D viewer page (slidepod-rev03-mount.html) for FreeCAD.

    freecadcmd build_viewer.py

Runs the generator (../slidepod_mount_rev03.py) without exporting, tessellates the mount
and the reference bodies, and embeds them as JSON in template.html. The page loads
three.js from jsDelivr and needs no server: open it in a browser, or publish it.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
GEN = os.path.join(HERE, '..', 'slidepod_mount_rev03.py')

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
meta['battery'] = '%g × %g × %g mm' % (ns['P']['BAT_T'], ns['P']['BAT_H'], ns['P']['BAT_L'])
models = json.dumps({'parts': parts, 'info': meta}, separators=(',', ':'))
assert '</' not in models

tpl = open(os.path.join(HERE, 'template.html'), encoding='utf-8').read()
out = os.path.join(HERE, 'slidepod-rev03-mount.html')
open(out, 'w', encoding='utf-8').write(tpl.replace('__MODELS__', models))
print('wrote %s (%d bytes)' % (out, os.path.getsize(out)))
