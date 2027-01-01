"""Draws the clothes on the rail: cuts two panels, sews them, hangs them, renders a turn.

    pip install bpy pillow scipy scikit-image
    python garments.py tee hoodie --out /tmp/clothes        (all when none is named)

Each piece is rendered in light grey, so the app can dye it any color. What
keeps its own color (hanger, buttons, zips) is a second set of pictures.
"""
import argparse, math, os, sys, random
import bpy, bmesh
import numpy as np
from mathutils import Vector, noise
from mathutils.geometry import delaunay_2d_cdt
from mathutils.bvhtree import BVHTree

H = 0.0125  # cloth grid, metres
SEAM, OPEN = 0, 1


# ─── Patterns ────────────────────────────────────────────────────────────────

def curve(a, c, b, n=10):
    a, b, c = map(np.array, (a, b, c))
    return [tuple((1 - t) ** 2 * a + 2 * t * (1 - t) * c + t * t * b) for t in np.linspace(0, 1, n + 1)[1:]]


def half(start, *steps):
    """Right half of a panel from the middle of the neck to the middle of the hem."""
    pts, tags = [start], []
    for tag, *path in steps:
        for p in path:
            pts.append(p)
            tags.append(tag)
    return pts, tags


def mirror(pts, tags):
    left = [(-x, y) for x, y in reversed(pts)]
    out, t = list(pts), list(tags)
    first = 1 if abs(pts[-1][0]) < 1e-6 else 0
    if not first:
        t.append(OPEN)
    out += left[first:-1] if abs(pts[0][0]) < 1e-6 else left[first:]
    t += list(reversed(tags))
    if abs(pts[0][0]) >= 1e-6:
        t.append(OPEN)
    return out, t


def top(chest, length, shoulder, sleeve, cuff, neck=0.085, drop=0.075, slope=0.045, hem=None, arm=0.24, angle=38):
    """Anything with a neck and sleeves, laid flat. Y is up, 0 at the neck point."""
    hem = hem or chest
    a = math.radians(angle)
    sx, sy = shoulder, -slope
    ex, ey = sx + sleeve * math.cos(a), sy - sleeve * math.sin(a)       # outer end of the cuff
    ix, iy = ex - math.sin(a) * cuff, ey - math.cos(a) * cuff           # inner end
    ax, ay = chest, -arm - slope                                        # armpit
    d1 = np.array([ax - ix, ay - iy]) / math.hypot(ax - ix, ay - iy)
    r1, r2 = np.array([ax, ay]) - d1 * .035, (ax, ay - .035)
    mx = min(chest, hem) - (.012 if hem <= chest else 0)

    def panel(drop):
        return mirror(*half(
            (0, -drop),
            (OPEN, *curve((0, -drop), (neck * 0.98, -drop), (neck, 0), 12)),
            (SEAM, (sx - .03, sy * (sx - .03 - neck) / (sx - neck)),
             *curve((sx - .03, sy * (sx - .03 - neck) / (sx - neck)), (sx, sy), (sx + .035 * math.cos(a), sy - .035 * math.sin(a)), 5), (ex, ey)),
            (OPEN, (ix, iy)),
            (SEAM, tuple(r1), *curve(tuple(r1), (ax, ay), r2, 6), *curve(r2, (mx, -length * .55), (hem, -length), 12)),
            (OPEN, *curve((hem, -length), (hem * 0.5, -length - 0.008), (0, -length - 0.008), 6)),
        ))
    return panel(drop), panel(min(drop, .02))


def legs(waist, hip, length, leg, crotch=0.27, gap=0.01, flare=0.0):
    pts, tags = half(
        (0, 0),
        (OPEN, (waist, 0)),
        (SEAM, *curve((waist, 0), (hip, -0.08), (hip, -0.2), 6), (leg + gap + flare + .03, -length)),
        (OPEN, (gap, -length)),
        (SEAM, (0.004, -crotch)),
    )
    left = [(-x, y) for x, y in reversed(pts)]
    p = pts + left[:-1], tags + [SEAM] + list(reversed(tags))
    return p, p


def flared(waist, hem, length):
    p = half((0, 0), (OPEN, (waist, 0)), (SEAM, *curve((waist, 0), (waist + (hem - waist) * .42, -length * .30), (hem, -length), 12)),
             (OPEN, *curve((hem, -length), (hem * .5, -length - .012), (0, -length - .012), 8)))
    return mirror(*p), mirror(*p)


# `size` is the picture in metres; `sleeve` is how the sleeves are measured above.
def body(size, *a, bend=0, **k):
    return dict(p=top(*a, **k), size=size, bend=bend, sleeve=dict(x=a[2], y=-k.get('slope', .045), long=a[3], angle=k.get('angle', 38), chest=a[0], arm=k.get('arm', .24)))


PIECES = {
    'tee': dict(body((.86, .90), .25, .70, .215, .215, .165, drop=.085, angle=44, bend=12), trim=.0055),
    'polo': dict(body((.86, .90), .245, .70, .21, .215, .155, drop=.06, angle=44, bend=12), collar=True, buttons=3),
    'shirt': dict(body((.92, .96), .25, .76, .205, .56, .105, drop=.06, bend=33), collar=True, buttons=7, cuffs=.055),
    'sweater': dict(body((.94, .88), .265, .66, .215, .56, .095, drop=.075, bend=31), trim=.010, rib=.06, knit=True, stiff=2),
    'hoodie': dict(body((.98, .94), .28, .68, .225, .56, .10, drop=.07, bend=30, arm=.26), hood=True, pouch=True, rib=.06, stiff=2.5, puff=1.5),
    'jacket': dict(body((1.04, .90), .285, .65, .225, .57, .125, drop=.045, bend=26, arm=.26), stand=.06, zip=True, quilt=.085, stiff=3, puff=1.6, cinch=.03),
    'zipup': dict(body((.98, .90), .27, .66, .22, .565, .11, drop=.05, bend=30, arm=.25), stand=.045, zip=True, rib=.05, stiff=3, puff=.7),
    'denim': dict(body((.94, .84), .262, .60, .215, .56, .112, drop=.055, bend=32, arm=.25), collar=True, buttons=6, cuffs=.05, chest=True, stiff=4),
    'blazer': dict(body((.92, .96), .255, .74, .212, .59, .125, drop=.05, hem=.26, bend=36), lapel=True, buttons=2, stiff=4),
    'coat': dict(body((.94, 1.24), .265, 1.02, .215, .60, .135, drop=.05, hem=.30, bend=36), lapel=True, buttons=3, stiff=4),
    'dress': dict(body((.92, 1.34), .205, 1.08, .165, .012, .165, neck=.095, drop=.14, hem=.34, arm=.20, angle=8), waist=-.42, trim=.004, pleat=.014, width=.32, stiff=1.6),
    'kurta': dict(body((.92, 1.24), .25, 1.04, .205, .56, .11, drop=.07, hem=.29, bend=35), stand=.028, buttons=5, pleat=.006),
    'trousers': dict(p=legs(.19, .245, .98, .15), size=(.66, 1.24), band=.042, bottoms=True, stiff=2),
    'saree': dict(drape=(.33, .98, .86), size=(.56, 1.24), border=.055, folds=8),
    'scarf': dict(drape=(.15, .62, .50), size=(.50, .84), knit=True, folds=3),
    'sneaker': dict(shoe=True, size=(.46, .30)),
    'loafer': dict(shoe=True, size=(.46, .30)),
    'sandal': dict(shoe=True, size=(.46, .30)),
    'flat': dict(shoe=True, size=(.46, .30)),
    'pump': dict(shoe=True, size=(.46, .30)),
    'boot': dict(shoe=True, size=(.46, .34)),
    'tallboot': dict(shoe=True, size=(.46, .58)),
    'cap': dict(cap=True, size=(.40, .30)),
    'shorts': dict(p=legs(.20, .26, .50, .235), size=(.70, .78), band=.042, bottoms=True),
    'skirt': dict(p=flared(.175, .285, .54), size=(.70, .82), band=.036, bottoms=True, plain=True, pleat=.026, waist=-.03, stiff=1.4),
}


# ─── Cutting and sewing ──────────────────────────────────────────────────────

def densify(pts, tags, step=H):
    P, T = [], []
    n = len(pts)
    for i in range(n):
        a, b = np.array(pts[i]), np.array(pts[(i + 1) % n])
        k = max(1, int(round(np.linalg.norm(b - a) / step)))
        for j in range(k):
            P.append(a + (b - a) * j / k)
            T.append(tags[i])
    return np.array(P), T


def seg_dist(p, a, b):
    ab = b - a
    t = np.clip(((p[:, None] - a) * ab).sum(-1) / np.maximum((ab * ab).sum(-1), 1e-12), 0, 1)
    return np.linalg.norm(p[:, None] - (a + ab * t[..., None]), axis=-1)


def inside(p, poly):
    x, y = p[:, 0], p[:, 1]
    c = np.zeros(len(p), bool)
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]; xj, yj = poly[j]
        hit = ((yi > y) != (yj > y)) & (x < (xj - xi) * (y - yi) / (yj - yi + 1e-15) + xi)
        c ^= hit
        j = i
    return c


def cut(pattern):
    P, T = densify(*pattern)
    lo, hi = P.min(0), P.max(0)
    rows = np.arange(lo[1], hi[1], H * .866)
    G = np.array([(x + (H / 2 if r % 2 else 0), y) for r, y in enumerate(rows) for x in np.arange(lo[0], hi[0], H)])
    a, b = P, np.roll(P, -1, 0)
    G = G[inside(G, P)]
    G = G[seg_dist(G, a, b).min(1) > H * .62]
    n = len(P)
    V = np.vstack([P, G])
    verts, _, faces, *_ = delaunay_2d_cdt([Vector(v) for v in V], [(i, (i + 1) % n) for i in range(n)], [], 1, 1e-7)
    V = np.array([tuple(v) for v in verts])
    seams = np.array([t == SEAM for t in T])
    d = seg_dist(V, a[seams], b[seams]).min(1)
    return V, [tuple(f) for f in faces], d


def sew(front_pattern, back_pattern, depth=.055, reach=.13):
    """Two panels joined where they share a seam. Also returns where each point was on the pattern."""
    co, flat, faces, at, off = [], [], [], {}, []
    for pattern, side in ((front_pattern, -1), (back_pattern, 1)):
        V, F, d = cut(pattern)
        t = np.clip(d / reach, 0, 1)
        z = depth * np.sqrt(1 - (1 - t) ** 2)
        ids = []
        for (x, y), zz, dd in zip(V, z, d):
            key = (round(x, 5), round(y, 5)) if dd < 1e-6 else None
            if key in at and key is not None:
                ids.append(at[key]); continue
            ids.append(len(co)); co.append((x, side * zz, y)); flat.append((x, y)); off.append(dd)
            if key: at[key] = ids[-1]
        for f in F:
            a, b, c = f[:3]
            area = (V[b][0] - V[a][0]) * (V[c][1] - V[a][1]) - (V[c][0] - V[a][0]) * (V[b][1] - V[a][1])
            g = f if (area > 0) == (side < 0) else f[::-1]
            faces.append(tuple(ids[i] for i in g))
    return co, faces, np.array(flat), np.array(off)


def new_mesh(name, co, faces):
    me = bpy.data.meshes.new(name)
    me.from_pydata(co, [], faces)
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


def bend(co, flat, piece):
    """Lets the sleeves down from flat to hanging, and folds a skirt into pleats."""
    co = np.array(co, float)
    if sl := piece.get('sleeve'):
        a, turn = math.radians(sl['angle']), math.radians(piece['bend'])
        for i, (x, y) in enumerate(flat):
            t = np.clip((sleeve_at(sl, x, y) + .05) / .16, 0, 1)
            if t <= 0: continue
            g = turn * t * t * (3 - 2 * t) * (-1 if x > 0 else 1)
            px, pz = math.copysign(sl['x'] - .01, x), sl['y'] - .045
            dx, dz = co[i, 0] - px, co[i, 2] - pz
            co[i, 0], co[i, 2] = px + dx * math.cos(g) - dz * math.sin(g), pz + dx * math.sin(g) + dz * math.cos(g)
    if amp := piece.get('pleat'):
        w = piece.get('waist', -.45)
        t = np.clip((w - co[:, 2]) / .5, 0, 1)
        co[:, 1] += amp * t * (np.sin(flat[:, 0] * 46) + .4 * np.sin(flat[:, 0] * 23 + 1)) * np.where(co[:, 1] < 0, 1, -1)
    return co


def sleeve_at(sl, x, y):
    """How far past the armhole, along the sleeve."""
    a = math.radians(sl['angle'])
    top_, pit = np.array([sl['x'], sl['y']]), np.array([sl['chest'], -sl['arm'] + sl['y']])
    n = np.array([-(pit - top_)[1], (pit - top_)[0]]); n = n / np.linalg.norm(n)
    n = n if n[0] > 0 else -n
    return float((np.array([abs(x), y]) - top_) @ n)


# ─── Hanging ─────────────────────────────────────────────────────────────────

def hang(ob, piece, frames=40):
    s = bpy.context.scene
    co = np.array([v.co for v in ob.data.vertices])
    pins = ob.vertex_groups.new(name='pin')
    if piece.get('bottoms'):
        held = np.flatnonzero(co[:, 2] > -.028)
    else:
        neck = min(abs(x) for x, y in piece['p'][0][0] if abs(y) < 1e-6)
        sh = piece['sleeve']['x']
        line = lambda x: -.045 * (abs(x) - neck) / (sh - neck)
        held = [i for i, (x, y, z) in enumerate(co) if neck * .9 < abs(x) < sh * .95 and z > line(x) - .02]
    pins.add([int(i) for i in held], 1.0, 'REPLACE')
    m = ob.modifiers.new('cloth', 'CLOTH')
    c, k = m.settings, piece.get('stiff', 1)
    s.gravity = (0, 0, piece.get('pull', -2.4))
    c.quality = 7
    c.mass = .25
    c.tension_stiffness = c.compression_stiffness = 22 * k
    c.shear_stiffness = 5 * k
    c.bending_stiffness = 1.6 * k * k
    c.tension_damping = c.compression_damping = 6
    c.air_damping = 1.6
    c.vertex_group_mass = 'pin'
    c.use_pressure = True
    c.uniform_pressure_force = .55 * piece.get('puff', 1)
    c.shrink_min = -piece.get('loose', .004)
    m.collision_settings.use_collision = False
    m.collision_settings.use_self_collision = False
    m.point_cache.frame_end = frames
    s.frame_start, s.frame_end = 1, frames
    for f in range(1, frames + 1):
        s.frame_set(f)
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    pos = [v.co.copy() for v in ev.data.vertices]
    ob.modifiers.clear()
    for v, p in zip(ob.data.vertices, pos):
        v.co = p
    s.frame_set(1)


# ─── Cloth and trims ─────────────────────────────────────────────────────────

def material(name, rgb, rough=.85, bump=None, sheen=.25):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    b = n['Principled BSDF']
    b.inputs['Base Color'].default_value = (*rgb, 1)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Sheen Weight'].default_value = sheen
    if bump:
        tc = n.new('ShaderNodeTexCoord')
        if bump == 'rib' or bump == 'knit':
            w = n.new('ShaderNodeTexWave')
            w.bands_direction = 'X'
            w.inputs['Scale'].default_value = 62 if bump == 'rib' else 48
            w.inputs['Distortion'].default_value = 0 if bump == 'rib' else 1.2
            w.inputs['Detail Scale'].default_value = 6
            src, strength, dist = w, .55 if bump == 'rib' else .35, .002
        else:
            w = n.new('ShaderNodeTexNoise')
            w.inputs['Scale'].default_value = 190 if bump == 'weave' else 26
            w.inputs['Detail'].default_value = 3
            src, strength, dist = w, .5, .003
        l.new(tc.outputs['Object'], src.inputs['Vector'])
        if bump != 'rib':                                      # yarns are never all one shade
            v = n.new('ShaderNodeTexNoise'); v.inputs['Scale'].default_value = 150; v.inputs['Detail'].default_value = 4
            mix = n.new('ShaderNodeMix'); mix.data_type = 'RGBA'
            mix.inputs[6].default_value = (*(c * .80 for c in rgb), 1); mix.inputs[7].default_value = (*(min(1, c * 1.16) for c in rgb), 1)
            l.new(tc.outputs['Object'], v.inputs['Vector']); l.new(v.outputs[0], mix.inputs[0]); l.new(mix.outputs[2], b.inputs['Base Color'])
        bp = n.new('ShaderNodeBump')
        bp.inputs['Strength'].default_value = strength
        bp.inputs['Distance'].default_value = dist
        l.new(src.outputs[0], bp.inputs['Height'])
        l.new(bp.outputs['Normal'], b.inputs['Normal'])
    return m


def mask(ob, name, values):
    at = ob.data.attributes.new(name, 'FLOAT', 'POINT')
    at.data.foreach_set('value', np.asarray(values, np.float32))


def ribbed(mat):
    """Turns ribbing on wherever the piece's `rib` mask says so."""
    n, l = mat.node_tree.nodes, mat.node_tree.links
    b = n['Principled BSDF']
    under = b.inputs['Normal'].links[0].from_node if b.inputs['Normal'].links else None
    at = n.new('ShaderNodeAttribute'); at.attribute_name = 'rib'
    tc = n.new('ShaderNodeAttribute'); tc.attribute_name = 'across'
    w = n.new('ShaderNodeMath'); w.operation = 'SINE'
    mul = n.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; mul.inputs[1].default_value = 900
    l.new(tc.outputs['Fac'], mul.inputs[0]); l.new(mul.outputs[0], w.inputs[0])
    bp = n.new('ShaderNodeBump'); bp.inputs['Distance'].default_value = .004
    l.new(at.outputs['Fac'], bp.inputs['Strength']); l.new(w.outputs[0], bp.inputs['Height'])
    if under: l.new(under.outputs['Normal'], bp.inputs['Normal'])
    l.new(bp.outputs['Normal'], b.inputs['Normal'])


def smooth(ob):
    for p in ob.data.polygons:
        p.use_smooth = True


def finish(ob, mat, thick=.0022, level=2):
    ob.data.materials.append(mat)
    smooth(ob)
    s = ob.modifiers.new('sub', 'SUBSURF')
    s.levels = s.render_levels = level
    t = ob.modifiers.new('thick', 'SOLIDIFY')
    t.thickness = thick
    t.offset = 0


def open_loops(ob):
    """Edges with one face, as ordered loops: neck, cuffs, hem."""
    bm = bmesh.new(); bm.from_mesh(ob.data)
    nxt = {}
    for e in bm.edges:
        if e.is_boundary:
            a, b = e.verts[0].index, e.verts[1].index
            nxt.setdefault(a, []).append(b); nxt.setdefault(b, []).append(a)
    loops, seen = [], set()
    for s in nxt:
        if s in seen: continue
        loop, cur, prev = [], s, None
        while cur is not None and cur not in seen:
            seen.add(cur); loop.append(cur)
            cur, prev = next((v for v in nxt[cur] if v not in seen), None), cur
        loops.append(loop)
    pts = [np.array([ob.data.vertices[i].co for i in l]) for l in loops if len(l) > 6]
    bm.free()
    return pts


def relax(p, times=6):
    for _ in range(times):
        p = (np.roll(p, 1, 0) + p * 2 + np.roll(p, -1, 0)) / 4
    return p


def cord(name, pts, radius, mat, closed=True, squash=1.0):
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '3D'
    cu.bevel_depth = radius
    cu.bevel_resolution = 4
    sp = cu.splines.new('POLY')
    sp.points.add(len(pts) - 1)
    for q, p in zip(sp.points, pts):
        q.co = (*p, 1)
    sp.use_cyclic_u = closed
    ob = bpy.data.objects.new(name, cu)
    bpy.context.collection.objects.link(ob)
    cu.materials.append(mat)
    sp.use_smooth = True
    return ob


def ring_surface(name, rows, closed=True):
    n = len(rows[0])
    co = [tuple(p) for r in rows for p in r]
    faces = []
    for j in range(len(rows) - 1):
        for i in range(n if closed else n - 1):
            k = (i + 1) % n
            faces.append((j * n + i, j * n + k, (j + 1) * n + k, (j + 1) * n + i))
    return new_mesh(name, co, faces)


def sheet(name, bvh, edge, across=12, lift=.005):
    """Cloth laid on the front: `edge` gives left x, right x and height for each row."""
    rows = []
    for x0, x1, z in edge:
        row = []
        for u in np.linspace(0, 1, across):
            q = front(bvh, x0 + (x1 - x0) * u, z, lift)
            row.append(q if q else (row[-1] if row else Vector((x0, 0, z))))
        rows.append([tuple(q) for q in row])
    return ring_surface(name, rows, closed=False)


def tree(ob):
    return BVHTree.FromPolygons([v.co for v in ob.data.vertices], [tuple(p.vertices) for p in ob.data.polygons])


def front(bvh, x, z, lift=.004):
    hit = bvh.ray_cast(Vector((x, -1, z)), Vector((0, 1, 0)))
    return None if hit[0] is None else hit[0] + Vector((0, -lift, 0))


def in_order(loop):
    """Start at the middle of the front and go round towards +X."""
    c = loop.mean(0)
    a = np.arctan2(loop[:, 0] - c[0], -(loop[:, 1] - c[1]))
    order = np.argsort(a)
    return loop[order], a[order], c


def resample(loop, n=96):
    p, a, c = in_order(loop)
    at = np.linspace(-math.pi, math.pi, n, endpoint=False) + math.pi / n
    A = np.concatenate([a - 2 * math.pi, a, a + 2 * math.pi]); Q = np.concatenate([p, p, p])
    return np.stack([np.interp(at, A, Q[:, k]) for k in range(3)], 1), at, c


def hanger(wood, metal, neck_y=0.0, width=.40, bar=False):
    pts = []
    for t in np.linspace(-1, 1, 41):
        x = t * width / 2
        pts.append((x, 0, -.004 - .052 * abs(t) ** 1.25 - .012 * max(0, abs(t) - .85) / .15))
    co, faces = [], []
    ring = 14
    for i, p in enumerate(pts):
        t = abs(i / 20 - 1)
        w, h = (.0085 + .010 * t), (.016 - .003 * t)
        for k in range(ring):
            a = 2 * math.pi * k / ring
            co.append((p[0], w * math.cos(a), p[2] + h * math.sin(a)))
    for i in range(len(pts) - 1):
        for k in range(ring):
            faces.append((i * ring + k, i * ring + (k + 1) % ring, (i + 1) * ring + (k + 1) % ring, (i + 1) * ring + k))
    faces += [tuple(range(ring)), tuple((len(pts) - 1) * ring + k for k in range(ring))]
    body = new_mesh('hanger', co, faces); body.data.materials.append(wood); smooth(body)
    s = body.modifiers.new('s', 'SUBSURF'); s.levels = s.render_levels = 1
    hook = [(0, 0, -.01), (0, 0, .035), (0, 0, .055)] + [
        (.022 * math.sin(a) - 0.0, 0, .083 - .024 * math.cos(a)) for a in np.linspace(.15, 4.2, 22)]
    out = [body, cord('hook', hook, .0021, metal, closed=False)]
    if bar:
        for sx in (-1, 1):
            x = sx * width * .36
            clip = new_mesh('clip', [(x + dx, dy, dz) for dx in (-.013, .013) for dy in (-.017, .017) for dz in (-.095, -.045)],
                            [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
            clip.data.materials.append(metal)
            b = clip.modifiers.new('b', 'BEVEL'); b.width = .004; b.segments = 3
            out.append(clip)
    return out


def drape(piece, fabric, shade):
    """A long cloth folded over the hanger's bar."""
    w, down, behind = piece['drape']
    n, folds = 90, piece['folds']
    rows = []
    path = [(-1, t) for t in np.linspace(1, 0, 60)] + [(1, t) for t in np.linspace(0, 1, 60)[1:]]
    for side, t in path:
        l = (down if side < 0 else behind) * t
        u = np.linspace(-1, 1, n)
        open_ = .25 + .75 * min(1, l / .35)
        x = u * w / 2 * (1 - .10 * math.sin(min(1, l / .5) * math.pi)) + .006 * np.sin(l * 7 + u * 3)
        y = side * (.017 + .013 * min(1, l / .2)) + .015 * open_ * np.sin(u * folds * math.pi + .5 * np.sin(l * 4) + side) + .005 * np.sin(u * folds * 2.3 * math.pi + 1)
        z = np.full(n, -.018 - l) if t > 0 else np.full(n, .004)
        z = z - .016 * np.abs(u) * (1 if l < .2 else 1) + (.008 * np.cos(u * folds * math.pi) if t == 1 else 0)
        rows.append(np.stack([x, y, z], 1))
    ob = ring_surface('drape', rows, closed=False); finish(ob, fabric, .003, 1)
    out = [ob]
    if b := piece.get('border'):
        for edge in ([r[:7] for r in rows], [r[-7:] for r in rows], rows[:6], rows[-6:]):
            e = [np.asarray(r) for r in edge]
            for lift in (-.0032, .0032):
                m = [r + np.array([0, lift, 0]) for r in e]
                p = ring_surface('border', m, closed=False); finish(p, shade, .001, 1); out.append(p)
    else:
        for r in (rows[0], rows[-1]):
            for q in r[::3]:
                out.append(cord('fringe', [q + np.array([.002 * math.sin(k * 1.7 + q[0] * 90), 0, -.012 * k]) for k in range(5)], .0021, fabric, closed=False))
    return out


def loft(sections):
    rows = [np.array(s) for s in sections]
    return ring_surface('loft', rows)


def sneakers(fabric, shade, sole_m):
    dye, keep = [], []
    L = .285
    def width(s): return .5 * np.interp(s, [0, .06, .2, .45, .72, .9, .97, 1], [.030, .056, .070, .072, .098, .080, .050, .018])
    def bend_(s): return .008 * math.sin(s * math.pi * 1.1) - .004
    def height(s): return np.interp(s, [0, .05, .16, .30, .42, .55, .72, .88, .97, 1], [.075, .092, .094, .082, .088, .072, .050, .042, .030, .012])
    for foot, (dx, dy) in enumerate(((-.012, .062), (.016, -.062))):
        m = 1 if foot else -1
        secs = []
        for s in np.linspace(0, 1, 46):
            w, h = width(s) * .97, height(s)
            ring = []
            for a in np.linspace(0, math.pi, 25):
                c, q = math.cos(a), math.sin(a)
                full = .58 if s < .45 else .74
                ring.append(((s - .5) * L + dx, m * bend_(s) + w * math.copysign(abs(c) ** full, c) * (1 - .22 * (q ** 2) * (1 if s < .5 else .5)) + dy, .020 + h * q ** .72))
            secs.append(ring)
        # Closed at the heel and the toe.
        shut = lambda ring, k, out: [(x + out, m * bend_(s) + dy + (y - m * bend_(s) - dy) * k, z) for x, y, z in ring]
        s = 0; secs[:0] = [shut(secs[0], k, -.001 * (1 - k)) for k in (0, .5)]
        s = 1; secs += [shut(secs[-1], k, 0) for k in (0,)]
        up = ring_surface('upper', secs, closed=False)
        # The foot goes in here.
        bm = bmesh.new(); bm.from_mesh(up.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5); bm.faces.ensure_lookup_table()
        hole = [f for f in bm.faces if (lambda c: ((c.x - dx + L * .285) / .058) ** 2 + ((c.y - dy) / .027) ** 2 < 1 and c.z > .075)(f.calc_center_median())]
        bmesh.ops.delete(bm, geom=hole, context='FACES'); bm.to_mesh(up.data); bm.free()
        finish(up, fabric, .005, 2); dye.append(up)
        for l in open_loops(up):
            if l[:, 2].min() > .06: dye.append(cord('mouth', relax(l, 14), .0062, shade))
        rows = []
        for z, g in ((0, .93), (.004, 1.02), (.012, 1.06), (.024, 1.05), (.028, 1.0), (.028, .6)):
            r = []
            for t in np.linspace(0, 2 * math.pi, 100, endpoint=False):
                s = .5 - .5 * math.cos(t); sd = 1 if t < math.pi else -1
                r.append(((s - .5) * L * (1 + .03 * g) + dx, m * bend_(s) + sd * max(width(s), .006) * 1.10 * g + dy, z + .010 * max(0, s - .82) / .18))
            rows.append(r)
        so = ring_surface('sole', rows); so.data.materials.append(sole_m); smooth(so)
        x = so.modifiers.new('s', 'SUBSURF'); x.levels = x.render_levels = 1
        keep.append(so)
        b = tree(up)
        for i, s in enumerate(np.linspace(.455, .70, 6)):
            pts = []
            for u in np.linspace(-1, 1, 14):
                hit = b.ray_cast(Vector(((s - .5) * L + dx + .006 * u * m * (1 if i % 2 else -1), dy + u * .024 + m * bend_(s), .3)), Vector((0, 0, -1)))[0]
                if hit: pts.append(hit + Vector((0, 0, .0045)))
            if len(pts) > 3: keep.append(cord('lace', pts, .0030, sole_m, closed=False))
    return dye, keep


def off_the_foot(kind):
    """The shoes the model wears, taken off and stood side by side."""
    import worn                                                        # only here: it builds the whole model first
    dye, keep = worn.shelf_shoes(kind)
    if kind in worn.BOOTS or kind in ('loafer', 'flat', 'pump'):       # you look into them
        for o in dye:
            if o.modifiers:
                o.data.materials.append(material('lining', (.42, .42, .42), rough=.8)); o.modifiers['thick'].material_offset = 1
    low = min(v.co.z for o in dye + keep for v in o.data.vertices); at = (worn.ANKLE[1] - .050, worn.ANKLE[0])
    turned = math.pi / 6                                               # bands seen from the very side are only strips
    for o in dye + keep:
        for v in o.data.vertices:
            side = math.copysign(1, v.co.x)
            x, y = at[0] - v.co.y + side * .014, side * (abs(v.co.x) - at[1] + .056)
            if kind == 'sandal': x, y = x * math.cos(turned) + y * math.sin(turned), y * math.cos(turned) - x * math.sin(turned)
            v.co = (x, y, v.co.z - low)
        o.data.update()
    return dye, keep


def baseball_cap(fabric, shade):
    dye = []
    rows = []
    for t in np.linspace(0, 1, 16):
        a = t * math.pi / 2
        r = math.cos(a) ** .8 if t < 1 else .012
        rows.append([(.092 * r * math.cos(k), .108 * r * math.sin(k) + .004, .035 + .118 * math.sin(a) ** .92) for k in np.linspace(0, 2 * math.pi, 72, endpoint=False)])
    crown = ring_surface('crown', rows); finish(crown, fabric, .003, 2); dye.append(crown)
    for k in range(6):
        g = k * math.pi / 3 + math.pi / 6
        dye.append(cord('seam', [(.0935 * math.cos(a) ** .8 * math.cos(g), .1095 * math.cos(a) ** .8 * math.sin(g) + .004, .0355 + .1185 * math.sin(a) ** .92) for a in np.linspace(0, 1.52, 30)], .0011, shade, closed=False))
    brim = []
    for v in np.linspace(0, 1, 12):
        row = []
        for u in np.linspace(-1, 1, 40):
            g = -math.pi / 2 + u * 1.12
            bx, by = .092 * math.cos(g), .108 * math.sin(g) + .004
            ox, oy = .086 * u * (1 - .12 * u * u), -.108 - .088 * math.sqrt(max(0, 1 - (abs(u) ** 2.6))) + .03 * abs(u)
            row.append((bx + (ox - bx) * v, by + (oy - by) * v, .037 - .010 * v - .030 * u * u * v))
        brim.append(row)
    b = ring_surface('brim', brim, closed=False); finish(b, fabric, .005, 2); dye.append(b)
    for q in (.35, .6, .85):
        i = int(q * 11); dye.append(cord('stitch', [(x, y, z + .0036) for x, y, z in brim[i]], .0007, shade, closed=False))
    bpy.ops.mesh.primitive_uv_sphere_add(radius=.007, location=(0, .004, .154)); o = bpy.context.object; o.scale[2] = .5
    o.data.materials.append(shade); smooth(o); dye.append(o)
    return dye


def build(kind):
    piece = PIECES[kind]
    cloth_c = (.80, .80, .80)
    fabric = material('fabric', cloth_c, bump='knit' if piece.get('knit') else 'weave')
    rib = material('rib', tuple(c * .96 for c in cloth_c), bump='rib')
    shade = material('inner', tuple(c * .8 for c in cloth_c))
    wood = material('wood', (.50, .30, .15), rough=.38, sheen=0)
    metal = material('metal', (.62, .62, .64), rough=.22, sheen=0); metal.node_tree.nodes['Principled BSDF'].inputs['Metallic'].default_value = 1
    dark = material('dark', (.10, .095, .09), rough=.35, sheen=0)
    pearl = material('pearl', (.82, .80, .76), rough=.25, sheen=0)

    if piece.get('drape'):
        return drape(piece, fabric, material('border', (.52, .52, .52), rough=.45)), hanger(wood, metal)
    if piece.get('shoe') and kind != 'sneaker':
        return off_the_foot(kind)
    if piece.get('shoe'):
        return sneakers(material('canvas', cloth_c, bump='weave'), shade, material('sole', (.86, .85, .82), rough=.5, sheen=0))
    if piece.get('cap'):
        return baseball_cap(fabric, shade), []

    co, faces, flat, off = sew(*piece['p'], depth=.05 if piece.get('bottoms') else .058)
    ob = new_mesh(kind, bend(co, flat, piece), faces)
    hang(ob, piece)
    ob.data.update()
    # The cloth's own weight leaves long soft folds; seams pull straight.
    pos = np.array([v.co for v in ob.data.vertices])
    on = off < 1e-6
    ends = np.zeros(len(pos), bool)
    bm = bmesh.new(); bm.from_mesh(ob.data)
    for v in bm.verts: ends[v.index] = v.is_boundary
    bm.free()
    pairs = np.array([tuple(e.vertices) for e in ob.data.edges])
    along_seam = pairs[on[pairs].all(1) & (np.linalg.norm(flat[pairs[:, 0]] - flat[pairs[:, 1]], axis=1) < H * 1.6)]

    def ease(links, moves, times):
        nonlocal pos
        n = np.bincount(links.ravel(), minlength=len(pos)); moves = moves & (n > 1)
        for k in range(times * 2):                     # in, then back out, so nothing shrinks
            total = np.zeros_like(pos)
            np.add.at(total, links[:, 0], pos[links[:, 1]]); np.add.at(total, links[:, 1], pos[links[:, 0]])
            step = total[moves] / n[moves][:, None] - pos[moves]
            pos[moves] += step * (.5 if k % 2 == 0 else -.52)
    ease(along_seam, on & ~ends, 60)
    ease(pairs, (off < .05) & ~on & ~ends, 12)
    for v, p in zip(ob.data.vertices, pos): v.co = p
    ob.data.update()
    dye, keep = [ob], []
    low = min(v.co.z for v, f in zip(ob.data.vertices, flat) if abs(f[0]) < .2)
    sl = piece.get('sleeve')
    along = np.array([sleeve_at(sl, x, y) for x, y in flat]) if sl else np.full(len(flat), -1.0)
    reach = along.max()
    hem = flat[:, 1].min()

    def push(amount):
        """Moves the cloth out along its own surface by `amount` for each point."""
        base = [v.co.copy() for v in ob.data.vertices]; nor = [v.normal.copy() for v in ob.data.vertices]
        for v, b, n, a in zip(ob.data.vertices, base, nor, amount): v.co = b + n * float(a)
        ob.data.update()

    fold = .0042 / math.sqrt(piece.get('stiff', 1))
    if not piece.get('quilt'):
        ys = np.array([v.co.y for v in ob.data.vertices])
        push([fold * (noise.noise(Vector((x * 17 + 3 * (y0 > 0), y * 3.2 + x * 4, 5 * (y0 > 0)))) + .5 * noise.noise(Vector((x * 9 - y * 16, y * 9 + x * 9, 9))))
              * min(1, abs(y0) / .015) for (x, y), y0 in zip(flat, ys)])
    if q := piece.get('quilt'):
        run = np.where(along > 0, along, -flat[:, 1] - .03)
        push(np.where((flat[:, 1] > -.05) & (along <= 0), 0, .020 * np.abs(np.sin(np.pi * run / q)) ** .55 - .004))
    if c := piece.get('rib') or piece.get('cinch'):
        at_cuff = np.where(along > 0, reach - along, 9)
        at_hem = np.where(along <= 0, flat[:, 1] - hem, 9)
        edge = np.minimum(at_cuff, at_hem)
        push(np.where(edge < c, -.007, .010 * np.exp(-((edge - c - .035) / .03) ** 2)))
        if piece.get('rib'):
            mask(ob, 'rib', np.clip((c - edge) / .006 + .5, 0, 1) * .9)
            sn = math.sin(math.radians(sl['angle'])); cs = math.cos(math.radians(sl['angle']))
            mask(ob, 'across', np.where(along > 0, np.abs(flat[:, 0]) * sn + flat[:, 1] * cs, flat[:, 0]))
            ribbed(fabric)
    if c := piece.get('cuffs'):
        push(np.where((along > 0) & (reach - along < c), .0035, 0))
    if (w := piece.get('waist')) and not piece.get('bottoms'):
        push(-.010 * np.exp(-((flat[:, 1] - w) / .02) ** 2))

    neck = None if piece.get('bottoms') else max(open_loops(ob), key=lambda l: l[:, 2].mean())

    if t := piece.get('trim'):
        ring = relax(resample(neck, 140)[0], 4)
        dye.append(cord('neck', ring, t, rib))
    bvh = tree(ob)
    if r := piece.get('band'):
        for lift, y in ((.0015, -r), (.0015, -.004)):
            for side in (-1, 1):
                pts = [bvh.ray_cast(Vector((x, side, y)), Vector((0, -side, 0)))[0] for x in np.linspace(-.3, .3, 90)]
                pts = [p + Vector((0, side * lift, 0)) for p in pts if p]
                dye.append(cord('band', pts, .0013, shade, closed=False))
    if piece.get('pouch'):
        z0, z1 = low + .10, low + .275
        edge = []
        for t in np.linspace(0, 1, 22):
            w = .165 if t < .30 else .165 - .075 * ((t - .30) / .70) ** .8
            edge.append((-w, w, z0 + (z1 - z0) * t))
        p = sheet('pouch', bvh, edge, 30, .011); finish(p, fabric, .012); dye.append(p)
    if piece.get('hood'):
        ring, at, c = resample(neck, 72)
        rows = []
        for j, t in enumerate(np.linspace(0, 1, 9)):
            # The hood lies open behind the neck, its edge falling towards the chest.
            up = (.030 + .135 * ((1 - np.cos(at)) / 2) ** 1.4) * math.sin(t * math.pi * .62)
            out = 1 + .34 * math.sin(t * math.pi * .8) + .10 * t
            back = .075 * math.sin(t * math.pi * .7) * (1 - np.cos(at)) / 2
            r = ring.copy()
            r[:, 0] = c[0] + (ring[:, 0] - c[0]) * out
            r[:, 1] = c[1] + (ring[:, 1] - c[1]) * out + back
            r[:, 2] = ring[:, 2] + up - .01 * t
            rows.append(r)
        p = ring_surface('hood', rows); finish(p, fabric, .007, 2); dye.append(p)
        dye.append(cord('hoodedge', relax(rows[-1], 2), .0065, fabric))
        for sx in (-1, 1):
            path = []
            for k in range(16):
                z = -.075 - .013 * k
                q = front(bvh, sx * (.035 + .004 * math.sin(k * .7)), z, .008)
                if q: path.append(q)
            if len(path) > 3: dye.append(cord('string', path, .0032, rib, closed=False))
    if h := piece.get('stand'):
        ring, at, c = resample(neck, 96)
        gap = np.abs(at) > .10
        rows = []
        for t in np.linspace(0, 1, 5):
            r = ring.copy(); r[:, 2] = r[:, 2] * (1 - .25 * t) + h * t
            r[:, :2] = c[:2] + (ring[:, :2] - c[:2]) * (1 + .10 * math.sin(t * math.pi) - .06 * t)
            rows.append(r[gap])
        p = ring_surface('stand', rows, closed=False); finish(p, fabric, .016 if piece.get('quilt') else .004, 2); dye.append(p)
    if piece.get('collar'):
        ring, at, c = resample(neck, 120)
        keepers = np.abs(at) > .07
        ring, at = ring[keepers], at[keepers]
        order = np.argsort(np.where(at < 0, at + 2 * math.pi, at)); ring, at = ring[order], at[order]
        f = (1 + np.cos(at)) / 2                                  # 1 at the front, 0 at the back
        flat = (ring[:, :2] - c[:2]); flat /= np.linalg.norm(flat, axis=1)[:, None]
        rows = []
        for t in np.linspace(0, 1, 4):                               # up
            r = ring.copy(); r[:, 2] += .032 * t * (1 - .35 * f); rows.append(r)
        tip = f ** 6
        for t in np.linspace(.12, 1, 6):                             # and over
            r = rows[3].copy()
            r[:, :2] += flat * ((.012 + .020 * t + .016 * tip * t)[:, None])
            r[:, 2] += .006 * math.sin(min(1, t * 3) * math.pi / 2) - (.036 + .034 * tip) * t
            r[:, 0] += np.sign(ring[:, 0]) * .022 * tip * t
            rows.append(r)
        p = ring_surface('collar', rows, closed=False); finish(p, fabric, .003, 2); dye.append(p)
    if piece.get('lapel'):
        for sx in (-1, 1):
            top_y, end = -.005, -.40
            rows = []
            for t in np.linspace(0, 1, 26):
                z = top_y + (end - top_y) * t
                inner = .075 * (1 - t) ** 1.1 + .004
                wide = .075 * (1 - max(0, t - .18) / .82) if t > .18 else .055 + .02 * t / .18
                if .15 < t < .2: wide -= .016
                line = []
                for u in np.linspace(0, 1, 7):
                    x = sx * (inner + wide * u)
                    q = front(bvh, x, min(z, -.02 - .045 * (abs(x) - .085) / .13 if abs(x) > .085 else z), .006 + .006 * math.sin(u * math.pi))
                    line.append(q if q else Vector((x, 0, z)))
                rows.append(np.array(line))
            p = ring_surface('lapel', rows, closed=False); finish(p, fabric, .004, 2); dye.append(p)
        inner = [(-(.078 * (1 - t) ** 1.1), .078 * (1 - t) ** 1.1, -.055 - .33 * t) for t in np.linspace(0, .97, 30)]
        p = sheet('lining', bvh, inner, 14, .0025); finish(p, material('lining', (.42, .42, .42), rough=.6), .001); dye.append(p)
        for sx in (-1, 1):
            p = sheet('flap', bvh, [(sx * .125 - .062, sx * .125 + .062, z) for z in np.linspace(low + .355, low + .405, 8)], 16, .006); finish(p, fabric, .005); dye.append(p)
        ring, at, c = resample(neck, 96)
        b = np.abs(at) > .75
        rows = []
        for t in np.linspace(0, 1, 6):
            r = ring.copy(); r[:, 2] += .035 * math.sin(t * math.pi * .9) - .012 * t
            r[:, :2] = c[:2] + (ring[:, :2] - c[:2]) * (1 + .30 * t)
            rows.append(r[b][np.argsort(np.where(at[b] < 0, at[b] + 2 * math.pi, at[b]))])
        p = ring_surface('collar', rows, closed=False); finish(p, fabric, .004, 2); dye.append(p)
    if piece.get('chest'):
        for sx in (-1, 1):
            p = sheet('flap', bvh, [(sx * .11 - .052, sx * .11 + .052, z) for z in np.linspace(-.262, -.215, 8)], 14, .005); finish(p, fabric, .004); dye.append(p)
            for x0, x1, z0, z1 in ((.058, .066, -.262, low + .06), (.162, .150, -.262, low + .06)):      # seams down from the pockets
                line = [front(bvh, sx * (x0 + (x1 - x0) * t), z0 + (z1 - z0) * t, .002) for t in np.linspace(0, 1, 40)]
                dye.append(cord('seam', [q for q in line if q], .0012, shade, closed=False))
    if n := piece.get('buttons'):
        lapel = piece.get('lapel')
        z0 = -.42 if lapel else (-.075 if kind != 'polo' else -.07)
        z1 = -.66 if lapel else {'polo': -.15, 'kurta': -.33}.get(kind, low + .07)
        if not lapel:
            bottom = z1 - .03 if kind in ('polo', 'kurta') else low + .004
            strip = sheet('placket', bvh, [(-.016, .016, z) for z in np.linspace(z0 + .012, bottom, 60)], 5, .0035)
            finish(strip, fabric, .004); dye.append(strip)
        for z in np.linspace(z0, z1, n):
            q = front(bvh, .012 if lapel else 0, z, .006)
            if not q: continue
            bpy.ops.mesh.primitive_cylinder_add(radius=.0085 if lapel else .0055, depth=.003, location=q, rotation=(math.pi / 2, 0, 0), vertices=28)
            b = bpy.context.object; b.data.materials.append(dark if lapel else pearl)
            m = b.modifiers.new('b', 'BEVEL'); m.width = .001; m.segments = 2
            keep.append(b)
    if piece.get('zip'):
        path = [front(bvh, 0, z, .008) for z in np.linspace(-.05, low + .01, 60)]
        path = [p for p in path if p]
        ys = np.array([p.y for p in path]); ys = np.convolve(np.pad(ys, 9, 'edge'), np.ones(19) / 19, 'valid') - .006
        path = [Vector((0, y, p.z)) for y, p in zip(ys, path)]
        keep.append(cord('zip', path, .0045, dark, closed=False))
        up = [Vector((path[0].x, path[0].y - .002 + .02 * t, path[0].z + .058 * t)) for t in np.linspace(0, 1, 6)]
        keep.append(cord('zip2', up, .0045, dark, closed=False))
        q = front(bvh, 0, -.075, .017)
        if q: keep.append(cord('pull', [q, q + Vector((0, -.002, -.022))], .0032, metal, closed=False))
    if piece.get('bottoms') and not piece.get('plain'):
        if q := front(bvh, 0, -.02, .006):
            bpy.ops.mesh.primitive_cylinder_add(radius=.0075, depth=.004, location=q, rotation=(math.pi / 2, 0, 0), vertices=28)
            bpy.context.object.data.materials.append(metal); keep.append(bpy.context.object)
        fly = [front(bvh, .03 * min(1, (z + .16) / .05) if z < -.11 else .03, z, .0025) for z in np.linspace(-.04, -.16, 20)]
        dye.append(cord('fly', [p for p in fly if p], .0011, shade, closed=False))
        for sx in (-1, 1):
            line = [front(bvh, sx * (.105 + .075 * t), -.045 - .085 * t ** 1.6, .002) for t in np.linspace(0, 1, 16)]
            dye.append(cord('pocket', [p for p in line if p], .0014, shade, closed=False))

    finish(ob, fabric)
    keep += hanger(wood, metal, bar=bool(piece.get('bottoms')), width=piece.get('width', .34 if piece.get('bottoms') else .40))
    if piece.get('bottoms'):
        for o in dye: o.location.z = -.07
        for o in keep[:-4]: o.location.z -= .07
    return dye, keep


# ─── The photo ───────────────────────────────────────────────────────────────

SCALE = 800            # pixels to the metre
RAIL_UP = .105          # rail above the neck point
MARGIN = .035           # room above the rail


def studio(kind):
    s = bpy.context.scene
    wide, tall = PIECES[kind]['size']
    near = 2 if wide < .48 else 1       # small things are shown larger
    s.render.engine = 'CYCLES'
    s.cycles.device = 'CPU'
    s.cycles.samples = 28
    s.cycles.use_denoising = True
    s.cycles.max_bounces = 5
    s.render.film_transparent = True
    s.render.use_persistent_data = True
    s.render.resolution_x, s.render.resolution_y = round(wide * SCALE * near), round(tall * SCALE * near)
    s.view_settings.view_transform = 'Standard'
    s.world = s.world or bpy.data.worlds.new('w')
    s.world.use_nodes = True
    bg = s.world.node_tree.nodes['Background']
    bg.inputs[0].default_value = (1, .985, .965, 1); bg.inputs[1].default_value = .34
    def area(loc, size, power, target=(0, 0, -.4), colour=(1, .97, .93)):
        d = bpy.data.lights.new('a', 'AREA'); d.size = size; d.energy = power; d.color = colour
        o = bpy.data.objects.new('a', d); o.location = loc
        o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
        bpy.context.collection.objects.link(o)
    area((-1.7, -1.5, 1.5), .8, 50)
    area((1.9, -1.6, .2), 1.6, 9)
    area((.3, 1.4, 1.2), 1.0, 22)
    cam = bpy.data.cameras.new('c'); cam.type = 'PERSP'; cam.lens = 85
    co = bpy.data.objects.new('c', cam); bpy.context.collection.objects.link(co)
    cam.sensor_fit = 'VERTICAL'; cam.sensor_height = 24
    dist = tall / 2 / math.tan(math.atan(12 / 85))
    mid = RAIL_UP + MARGIN - tall / 2
    co.location = (0, -dist, mid); co.rotation_euler = (math.pi / 2, 0, 0)
    if PIECES[kind].get('shoe') or PIECES[kind].get('cap'):       # on a shelf, seen a little from above
        tilt = math.radians(9 if PIECES[kind].get('shoe') else 16)
        at = Vector((0, 0, tall / 2 - .06 if PIECES[kind].get('shoe') else .085))
        co.location = at + Vector((0, -math.cos(tilt), math.sin(tilt))) * dist
        co.rotation_euler = (math.pi / 2 - tilt, 0, 0)
    s.camera = co


def render(kind, out, turns, only=None, scale=1.0):
    dye, keep = build(kind)
    root = bpy.data.objects.new('root', None); bpy.context.collection.objects.link(root)
    for o in dye + keep: o.parent = root
    s = bpy.context.scene
    s.render.resolution_percentage = int(100 * scale)
    s.render.image_settings.file_format = 'PNG'; s.render.image_settings.color_mode = 'RGBA'
    os.makedirs(out, exist_ok=True)
    for i in range(turns):
        if only and i not in only: continue
        root.rotation_euler[2] = 2 * math.pi * i / turns
        for part, mine, other in (('cloth', dye, keep), ('hard', keep, dye)):
            if not mine: continue
            s.cycles.samples = 18 if part == 'cloth' else 8
            for o in mine: o.is_holdout = False
            for o in other: o.is_holdout = True
            s.render.filepath = os.path.join(out, f'{kind}_{part}_{i:02d}.png')
            bpy.ops.render.render(write_still=True)


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('kinds', nargs='*'); a.add_argument('--out', default='out'); a.add_argument('--turns', type=int, default=24)
    a.add_argument('--only', default=''); a.add_argument('--scale', type=float, default=1)
    o = a.parse_args()
    for k in o.kinds or PIECES:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        studio(k)
        render(k, os.path.abspath(o.out), o.turns, {int(x) for x in o.only.split(',')} if o.only else None, o.scale)
        print('done', k, flush=True)
