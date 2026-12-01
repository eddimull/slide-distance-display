"""Shared FreeCAD helpers for the SlidePod mount generators (rev 0.2 strap mount).

Import from a generator run with freecadcmd:
    sys.path.insert(0, HERE); from mountlib import box, cyl, prism, rbox, round_outline

slidepod_mount_rev03.py keeps its own copies of these (it predates this module).
"""
import FreeCAD as App
import Part

V = App.Vector


def box(x0, x1, y0, y1, z0, z1):
    x0, x1 = sorted((x0, x1))
    y0, y1 = sorted((y0, y1))
    z0, z1 = sorted((z0, z1))
    return Part.makeBox(x1 - x0, y1 - y0, z1 - z0, V(x0, y0, z0))


def cyl(a, b, r):
    a, b = V(*a), V(*b)
    d = b - a
    return Part.makeCylinder(r, d.Length, a, d)


def prism(pts, d):
    """Closed polygon (list of 3-tuples) extruded by vector d."""
    w = Part.makePolygon([V(*p) for p in pts] + [V(*pts[0])])
    return Part.Face(w).extrude(V(*d))


def _box_edges(b, axis, fixed):
    k = 'xyz'.index(axis)
    out = []
    for i, e in enumerate(b.Edges):
        v = [(q.Point.x, q.Point.y, q.Point.z) for q in e.Vertexes]
        if len(v) != 2:
            continue
        d = [abs(v[0][j] - v[1][j]) for j in range(3)]
        if d[k] < 1e-6 or any(d[j] > 1e-6 for j in range(3) if j != k):
            continue
        if all(abs(v[0]['xyz'.index(c)] - val) < 1e-6 for c, val in fixed.items()):
            out.append(i + 1)
    return out


def fillet_edges(shape, edges):
    """One fillet with per-edge radii: edges = [(edge index from 1, radius), ...].
    Returns None if OCC can't make it."""
    if not edges:
        return shape
    doc = App.newDocument('fillet_tmp')
    try:
        base = doc.addObject('Part::Feature', 'Base')
        base.Shape = shape
        fl = doc.addObject('Part::Fillet', 'Fillet')
        fl.Base = base
        fl.Edges = [(i, r, r) for i, r in edges]
        doc.recompute()
        out = fl.Shape.copy()
    finally:
        App.closeDocument(doc.Name)
    if out.isNull() or not out.isValid() or out.Volume <= 0:
        return None
    return out


def rbox(x0, x1, y0, y1, z0, z1, rounds):
    """Box with some edges filleted in one go (so rounds meeting at a corner blend).
    rounds: [(radius, axis, {coord: value, ...}), ...] picks edges parallel to axis on
    the given planes."""
    b = box(x0, x1, y0, y1, z0, z1)
    edges = [(i, r) for r, axis, fixed in rounds for i in _box_edges(b, axis, fixed)]
    out = fillet_edges(b, edges)
    if out is None:
        raise RuntimeError('rbox fillet failed')
    return out


def round_outline(shape, z, r, skip, label=''):
    """Round the outer outline of the face(s) lying in the plane at z, radius r, as one
    edge where OCC can; else side by side, then edge by edge. skip(edge) leaves out
    edges that meet another part or must stay sharp. Reports any edge left square."""
    def candidates(sh):
        out = []
        for f in sh.Faces:
            bb = f.BoundBox
            if bb.ZLength > 1e-6 or abs(bb.ZMin - z) > 1e-6:
                continue
            for e in f.OuterWire.Edges:
                if skip(e):
                    continue
                m = e.valueAt((e.FirstParameter + e.LastParameter) / 2)
                side = [g for g in sh.ancestorsOfType(e, Part.Face) if not g.isSame(f)]
                if not side:
                    continue
                uv = side[0].Surface.parameter(m)
                if abs(side[0].normalAt(*uv).z) > 1e-3:      # already rounded
                    continue
                for i, se in enumerate(sh.Edges):
                    if se.isSame(e):
                        out.append(i + 1)
        return out
    out = fillet_edges(shape, [(i, r) for i in candidates(shape)])
    if out is not None:
        return out
    for side in (-1, 1):
        cand = [i for i in candidates(shape) if side * shape.Edges[i - 1].BoundBox.Center.x > 0]
        nxt = fillet_edges(shape, [(i, r) for i in cand])
        if nxt is not None:
            shape = nxt
    while True:
        cand = candidates(shape)
        for i in cand:
            nxt = fillet_edges(shape, [(i, r)])
            if nxt is not None:
                shape = nxt
                break
        else:
            if cand:
                print('round_outline %s: %d edge(s) left square' % (label, len(cand)))
            return shape
