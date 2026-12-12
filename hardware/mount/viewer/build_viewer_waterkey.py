"""Build the water-key collar's 3D viewer page (waterkey-collar.html).

    freecadcmd build_viewer_waterkey.py
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
GEN = os.path.join(HERE, '..', 'waterkey_collar.py')
ns = {'NO_MAIN': True, '__file__': GEN}
exec(open(GEN, encoding='utf-8').read(), ns)

COLORS = {'collar': '#e0773a', 'crook tube': '#c9a64a', 'spout': '#b8923a',
          'key cork': '#9b7b55', 'key cup': '#c9a64a', 'membrane': '#f4f4f4',
          'capillary': '#7fb0d8'}
OPACITY = {'crook tube': 0.35, 'key cup': 0.35, 'key cork': 0.6}


def mesh(shape, tol):
    v, f = shape.tessellate(tol)
    pos = []
    for p in v:
        pos += [round(p.x, 3), round(p.y, 3), round(p.z, 3)]
    return {'p': pos, 'i': [i for t in f for i in t]}


body, refs, info = ns['build'](ns['P'])
parts = {'collar': mesh(body, 0.01)}
for k, s in refs.items():
    parts[k] = mesh(s, 0.02)
data = json.dumps({'parts': parts, 'colors': COLORS, 'opacity': OPACITY},
                  separators=(',', ':'))
assert '</' not in data

P = ns['P']
html = r'''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Water-key pressure collar</title>
<style>
:root{color-scheme:light dark;--bg:#f6f5f2;--fg:#1d1d1b;--mute:#6b6a66;--card:#fff;--line:#dedcd6}
@media(prefers-color-scheme:dark){:root{--bg:#191917;--fg:#ecebe7;--mute:#a19f99;--card:#232320;--line:#3a3935}}
*{box-sizing:border-box}body{margin:0;font:15px/1.5 system-ui,sans-serif;background:var(--bg);color:var(--fg)}
main{max-width:1100px;margin:0 auto;padding:24px 20px 40px}
h1{font-size:22px;margin:0 0 4px}p.lead{margin:0 0 16px;color:var(--mute);max-width:70ch}
.wrap{display:grid;grid-template-columns:1fr 300px;gap:16px}
@media(max-width:820px){.wrap{grid-template-columns:1fr}}
#view{height:520px;border:1px solid var(--line);border-radius:10px;background:var(--card);position:relative;overflow:hidden}
.ctl{position:absolute;left:10px;top:10px;display:flex;gap:6px;flex-wrap:wrap}
.ctl button{font:inherit;font-size:13px;padding:4px 10px;border-radius:6px;border:1px solid var(--line);background:var(--card);color:var(--fg);cursor:pointer}
.ctl button[aria-pressed=true]{background:#e0773a;color:#fff;border-color:#e0773a}
aside{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:14px 16px}
aside h2{font-size:15px;margin:0 0 8px}aside ul{margin:0;padding-left:18px}aside li{margin:4px 0}
.sw{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:6px;vertical-align:-1px}
table{border-collapse:collapse;width:100%;font-size:14px;margin-top:10px}td{padding:3px 0;border-bottom:1px solid var(--line)}td:last-child{text-align:right;font-variant-numeric:tabular-nums}
</style></head><body><main>
<h1>Water-key pressure collar</h1>
<p class="lead">A flexible boot that pushes over the slide crook's water-key spout. The key's cork seals on its top instead of the spout tip, so the key still opens to dump water. A groove under the cap, floored by the spout tip, carries the steady air pressure in the bore to a side port, through an ePTFE membrane (passes air, blocks water) into a PTFE capillary that runs to the sensor body. Turn on <b>Section</b> to see the air path.</p>
<div class="wrap">
<div id="view"><div class="ctl">
<button id="sec" aria-pressed="false">Section</button>
<button id="key" aria-pressed="true">Water key</button>
<button id="tube" aria-pressed="true">Crook tube</button>
</div></div>
<aside><h2>Parts</h2><ul id="legend"></ul>
<table>
<tr><td>Spout (measured)</td><td>__SPOUT__</td></tr>
<tr><td>Skirt bore (press fit)</td><td>__SKIRT__</td></tr>
<tr><td>Collar outside diameter</td><td>__OD__</td></tr>
<tr><td>Seat raised by</td><td>__RAISE__</td></tr>
<tr><td>Air channel</td><td>1.0 mm</td></tr>
<tr><td>Membrane / capillary</td><td>Ø3.2 disc / 1.6 mm OD</td></tr>
<tr><td>Collar mass</td><td>__MASS__</td></tr>
</table>
<p style="color:var(--mute);font-size:13px;margin:10px 0 0">The crook tube (Ø16) and key are placeholders. Print in Formlabs Elastic 50A (Flexible 80A also works).</p>
</aside></div></main>
<script type="application/json" id="models">__MODELS__</script>
<script src="https://cdn.jsdelivr.net/npm/three@0.128.0/build/three.min.js"></script>
<script src="https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/controls/OrbitControls.js"></script>
<script>
const M = JSON.parse(document.getElementById('models').textContent);
const el = document.getElementById('view');
const dark = matchMedia('(prefers-color-scheme: dark)').matches;
const renderer = new THREE.WebGLRenderer({antialias:true});
renderer.setPixelRatio(devicePixelRatio);
renderer.localClippingEnabled = true;
el.appendChild(renderer.domElement);
const scene = new THREE.Scene();
scene.background = new THREE.Color(dark ? 0x232320 : 0xffffff);
const cam = new THREE.PerspectiveCamera(35, 1, 0.1, 500);
cam.up.set(0,0,1);
cam.position.set(22,-38,26);
const ctl = new THREE.OrbitControls(cam, renderer.domElement);
ctl.target.set(4,0,3);
scene.add(new THREE.HemisphereLight(0xffffff, 0x666666, 0.7));
const dl = new THREE.DirectionalLight(0xffffff, 0.6); dl.position.set(20,-30,40); scene.add(dl);
const clip = new THREE.Plane(new THREE.Vector3(0,1,0), 0.0001);
const groups = {}, legend = document.getElementById('legend');
for (const [name, m] of Object.entries(M.parts)) {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(m.p, 3));
  g.setIndex(m.i); g.computeVertexNormals();
  const op = M.opacity[name] || 1;
  const mat = new THREE.MeshStandardMaterial({color:M.colors[name], roughness:0.6, metalness:name.includes('tube')||name.includes('spout')||name.includes('cup')?0.3:0,
    transparent:op<1, opacity:op, side:THREE.DoubleSide, clippingPlanes:[]});
  const mesh = new THREE.Mesh(g, mat); scene.add(mesh); groups[name] = mesh;
  legend.insertAdjacentHTML('beforeend', `<li><span class="sw" style="background:${M.colors[name]}"></span>${name}</li>`);
}
function toggle(id, fn){const b=document.getElementById(id);b.onclick=()=>{const on=b.getAttribute('aria-pressed')!=='true';b.setAttribute('aria-pressed',on);fn(on);};}
toggle('sec', on => { for (const m of Object.values(groups)) m.material.clippingPlanes = on ? [clip] : []; });
toggle('key', on => { groups['key cork'].visible = groups['key cup'].visible = on; });
toggle('tube', on => { groups['crook tube'].visible = on; });
function size(){const w=el.clientWidth,h=el.clientHeight;renderer.setSize(w,h);cam.aspect=w/h;cam.updateProjectionMatrix();}
addEventListener('resize', size); size();
(function loop(){requestAnimationFrame(loop);ctl.update();renderer.render(scene,cam);})();
</script></body></html>'''
html = (html.replace('__MODELS__', data)
        .replace('__SPOUT__', 'Ø%g / Ø%g × %g mm' % (P['SPOUT_ID'], P['SPOUT_OD'], P['SPOUT_H']))
        .replace('__SKIRT__', 'Ø%.1f mm' % (2 * info['r_in']))
        .replace('__OD__', 'Ø%.1f mm' % (2 * info['r_out']))
        .replace('__RAISE__', '%g mm' % P['CAP_T'])
        .replace('__MASS__', '≈ %.2f g' % (info['vol'] * 1.1e-3)))
out = os.path.join(HERE, 'waterkey-collar.html')
open(out, 'w', encoding='utf-8').write(html)
print('wrote %s (%d bytes)' % (out, os.path.getsize(out)))
