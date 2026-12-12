"""Build the mouthpiece pressure-tap viewer page (mouthpiece-taps.html).

    freecadcmd build_viewer_waterkey.py
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
GEN = os.path.join(HERE, '..', 'mouthpiece_taps.py')
ns = {'NO_MAIN': True, '__file__': GEN}
exec(open(GEN, encoding='utf-8').read(), ns)

COLORS = {'mouthpiece': '#c9c7c0', 'fittings': '#e0773a', 'washers': '#2b2b2b', 'receiver': '#c9a64a',
          'lip zone': '#d9453b'}
OPACITY = {'receiver': 0.3, 'lip zone': 0.45}


def mesh(shape, tol):
    v, f = shape.tessellate(tol)
    pos = []
    for p in v:
        pos += [round(p.x, 3), round(p.y, 3), round(p.z, 3)]
    return {'p': pos, 'i': [i for t in f for i in t]}


body, refs, info = ns['build'](ns['P'])
parts = {'mouthpiece': mesh(body, 0.02)}
for k, s in refs.items():
    parts[k] = mesh(s, 0.03)
data = json.dumps({'parts': parts, 'colors': COLORS, 'opacity': OPACITY},
                  separators=(',', ':'))
assert '</' not in data

P = ns['P']
html = r'''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Mouthpiece pressure taps</title>
<style>
:root{color-scheme:light dark;--bg:#f6f5f2;--fg:#1d1d1b;--mute:#6b6a66;--card:#fff;--line:#dedcd6}
@media(prefers-color-scheme:dark){:root{--bg:#191917;--fg:#ecebe7;--mute:#a19f99;--card:#232320;--line:#3a3935}}
*{box-sizing:border-box}body{margin:0;font:15px/1.5 system-ui,sans-serif;background:var(--bg);color:var(--fg)}
main{max-width:1100px;margin:0 auto;padding:24px 20px 40px}
h1{font-size:22px;margin:0 0 4px}p.lead{margin:0 0 16px;color:var(--mute);max-width:75ch}
h2{font-size:16px;margin:22px 0 6px}
.wrap{display:grid;grid-template-columns:1fr 320px;gap:16px}
@media(max-width:820px){.wrap{grid-template-columns:1fr}}
#view{height:520px;border:1px solid var(--line);border-radius:10px;background:var(--card);position:relative;overflow:hidden}
.ctl{position:absolute;left:10px;top:10px;display:flex;gap:6px;flex-wrap:wrap}
.ctl button{font:inherit;font-size:13px;padding:4px 10px;border-radius:6px;border:1px solid var(--line);background:var(--card);color:var(--fg);cursor:pointer}
.ctl button[aria-pressed=true]{background:#e0773a;color:#fff;border-color:#e0773a}
aside{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:14px 16px}
aside h2{font-size:15px;margin:0 0 8px}aside ul{margin:0;padding-left:18px}aside li{margin:4px 0}
.sw{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:6px;vertical-align:-1px}
table{border-collapse:collapse;width:100%;font-size:14px;margin-top:10px}td{padding:3px 0;border-bottom:1px solid var(--line);vertical-align:top}td:last-child{text-align:right;font-variant-numeric:tabular-nums}
.notes{max-width:75ch}.notes li{margin:5px 0}
</style></head><body><main>
<h1>Mouthpiece pressure taps</h1>
<p class="lead">Two tapped holes, one in the cup and one in the shank, each taking a small barbed fitting that a soft line slips over to run to a pressure sensor. A flush set screw plugs each hole when the mouthpiece is played without the sensor. The cup tap reads the pressure the player puts into the cup. The shank tap reads it past the throat, so the difference between the two shows the flow through the throat. Turn on <b>Section</b> to see both holes through the wall.</p>
<div class="wrap">
<div id="view"><div class="ctl">
<button id="sec" aria-pressed="true">Section</button>
<button id="rcv" aria-pressed="true">Receiver</button>
<button id="lip" aria-pressed="true">Lip zone</button>
</div></div>
<aside><h2>Parts</h2><ul id="legend"></ul>
<table>
<tr><td>Cup tap, from the rim face</td><td>__CUPZ__</td></tr>
<tr><td>Shank tap, from the rim face</td><td>__SHZ__</td></tr>
<tr><td>Cup thread</td><td>__CUPT__</td></tr>
<tr><td>Shank thread</td><td>__SHT__</td></tr>
<tr><td>Spot-face flat, cup / shank</td><td>__FLATS__</td></tr>
<tr><td>Last stretch into the bore</td><td>__HOLE__</td></tr>
<tr><td>Wall at the cup tap (model)</td><td>__CUPW__</td></tr>
<tr><td>Wall at the shank tap (model)</td><td>__SHW__</td></tr>
<tr><td>Receiver face (assumed)</td><td>__RCV__</td></tr>
</table>
<p style="color:var(--mute);font-size:13px;margin:10px 0 0">The outside follows the look of a Griego tenor piece; the cup, throat and backbore inside are placeholders. Positions are meant to be moved onto the real cup and backbore.</p>
</aside></div>
<h2>Notes for drilling</h2>
<ul class="notes">
<li><b>Cup tap (M5):</b> in the lower part of the cup, about three-quarters of the way from the rim to the throat, with its flat just below the rim band. That keeps it below where the lips reach (red band) and above the throat, where a hole would disturb the flow.</li>
<li><b>Shank tap (M3):</b> on the plain shank just below the rings, past the throat. Its flat ends about 3.5 mm before the receiver. The wall is only about 3 mm here, so the thread is 1.5 mm deep and leaves 0.8 mm of wall above the bore. The fitting and plug threads must be cut to 1.5 mm so neither reaches the bore.</li>
<li>For each hole, spot-face a flat square to the axis for the sealing washer or O-ring, tap the thread to a set depth, then drill the last stretch into the bore at 1 mm (#60). The cup tap is a 5 mm deep thread with about 6 mm of 1 mm hole. Deburr the inside so it is flush and smooth, with no burr or step in the cup or bore.</li>
<li>Fittings: barbed fittings for 1/16 inch (1.6 mm) inside-diameter tubing, M5 and M3, each sealing on a washer or O-ring under the hex. Plugs: a short set screw in each thread, with its own seal, finished flush with the outside.</li>
<li>Put both fittings on the same side so the two lines run together. The mouthpiece turns in the receiver, so the player can set them away from the left hand.</li>
<li>If the mouthpiece is two-piece, keep each hole off the thread and its shoulder. Each tap then belongs to its own piece.</li>
</ul>
</main>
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
const cam = new THREE.PerspectiveCamera(35, 1, 0.1, 1000);
cam.position.set(44, 34, 175);
const ctl = new THREE.OrbitControls(cam, renderer.domElement);
ctl.target.set(52, 0, 0);
scene.add(new THREE.HemisphereLight(0xffffff, 0x666666, 0.75));
const dl = new THREE.DirectionalLight(0xffffff, 0.6); dl.position.set(30,60,80); scene.add(dl);
const clip = new THREE.Plane(new THREE.Vector3(0,0,-1), 0);   // keep the back half
const root = new THREE.Group(); root.rotation.y = Math.PI/2; scene.add(root);   // mouthpiece axis along +x
const groups = {}, legend = document.getElementById('legend');
for (const [name, m] of Object.entries(M.parts)) {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(m.p, 3));
  g.setIndex(m.i); g.computeVertexNormals();
  const op = M.opacity[name] || 1;
  const metal = name === 'mouthpiece' || name === 'receiver';
  const mat = new THREE.MeshStandardMaterial({color:M.colors[name], roughness:metal?0.35:0.6, metalness:metal?0.45:0,
    transparent:op<1, opacity:op, depthWrite:op===1, side:THREE.DoubleSide, clippingPlanes:[]});
  const mesh = new THREE.Mesh(g, mat); root.add(mesh); groups[name] = mesh;
  legend.insertAdjacentHTML('beforeend', `<li><span class="sw" style="background:${M.colors[name]}"></span>${name}</li>`);
}
function setSec(on){ for (const [n,m] of Object.entries(groups)) if (n !== 'fittings' && n !== 'washers') m.material.clippingPlanes = on ? [clip] : []; }
setSec(true);
function toggle(id, fn){const b=document.getElementById(id);b.onclick=()=>{const on=b.getAttribute('aria-pressed')!=='true';b.setAttribute('aria-pressed',on);fn(on);};}
toggle('sec', setSec);
toggle('rcv', on => { groups['receiver'].visible = on; });
toggle('lip', on => { groups['lip zone'].visible = on; });
function size(){const w=el.clientWidth,h=el.clientHeight;renderer.setSize(w,h);cam.aspect=w/h;cam.updateProjectionMatrix();}
addEventListener('resize', size); size();
(function loop(){requestAnimationFrame(loop);ctl.update();renderer.render(scene,cam);})();
</script></body></html>'''
T = info['taps']
html = (html.replace('__MODELS__', data)
        .replace('__CUPZ__', '%g mm' % T['cup tap']['z'])
        .replace('__SHZ__', '%g mm' % T['shank tap']['z'])
        .replace('__HOLE__', 'Ø%g mm (#60 drill)' % P['HOLE_D'])
        .replace('__CUPT__', '%s, %g mm deep' % (T['cup tap']['thread'], T['cup tap']['depth']))
        .replace('__SHT__', '%s, %g mm deep' % (T['shank tap']['thread'], T['shank tap']['depth']))
        .replace('__FLATS__', 'Ø%g / Ø%g mm' % (T['cup tap']['flat'], T['shank tap']['flat']))
                        .replace('__CUPW__', '%.1f mm' % T['cup tap']['wall'])
        .replace('__SHW__', '%.1f mm' % T['shank tap']['wall'])
        .replace('__RCV__', '%g mm' % P['RECEIVER_Z']))
out = os.path.join(HERE, 'mouthpiece-taps.html')
open(out, 'w', encoding='utf-8').write(html)
print('wrote %s (%d bytes)' % (out, os.path.getsize(out)))
