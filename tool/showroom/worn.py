"""Draws the outfit on a model: a plain mannequin, and each kind of clothing worn by it.

    pip install bpy pillow scipy scikit-image
    python worn.py body tee trousers --out DIR        (all when none is named)

Every layer is rendered on its own with whatever could stand in front of it cut
out, so the app can stack any top on any trousers: body, shoes, bottom, top,
outer layer. The front of the model faces -Y, its feet stand at 0.
"""
import argparse, hashlib, json, math, os, urllib.request
import bpy, bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from scipy import ndimage
from skimage.measure import marching_cubes
from garments import (material, smooth, finish, cord, ring_surface, sheet, tree, front, relax, resample, open_loops, new_mesh)

# ─── The model ───────────────────────────────────────────────────────────────

STEP, FINE = .0085, .004             # grids: clothes are cut from the first, the model from the second, metres
LO, HI = np.array([-.62, -.40, -.02]), np.array([.62, .42, 1.90])
TALLNESS = 1.79
MESH = 'https://raw.githubusercontent.com/makehumancommunity/makehuman/master/makehuman/data/'
KEEP = os.environ.get('MODEL_DIR') or os.path.join(os.path.expanduser('~'), '.cache', 'clothesly-model')


def fetch(path):
    """MakeHuman's base mesh, shapes and joints: public domain (CC0). Kept outside the project."""
    os.makedirs(KEEP, exist_ok=True)
    f = os.path.join(KEEP, os.path.basename(path))
    if not os.path.exists(f):
        urllib.request.urlretrieve(MESH + path, f + '.part'); os.replace(f + '.part', f)
    return f


def turned(a, b):
    """The shortest rotation that takes direction a to direction b."""
    a, b = a / np.linalg.norm(a), np.array(b, float) / np.linalg.norm(b)
    v, c = np.cross(a, b), a @ b
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + k + k @ k / (1 + c)


def posed():
    """Half woman, half man, stood up straight with the arms down. Returns points, faces, joints and who is an arm or a leg."""
    v, faces, on = [], [], False
    for l in open(fetch('3dobjs/base.obj')):
        s = l.split()
        if not s: continue
        if s[0] == 'v': v.append([float(x) for x in s[1:4]])
        elif s[0] == 'g': on = s[1] == 'body'
        elif s[0] == 'f' and on: faces.append([int(x.split('/')[0]) - 1 for x in s[1:]])
    v = np.array(v)
    mix = [(f'{o}-{g}-young', w / 3) for o in ('caucasian', 'asian', 'african') for g, w in (('male', .55), ('female', .45))]
    mix += [(f'universal-{g}-young-maxmuscle-averageweight', w * .06) for g, w in (('male', .55), ('female', .45))]
    mix += [(f'universal-{g}-young-averagemuscle-minweight', w * .42) for g, w in (('male', .55), ('female', .45))]
    mix += [(f'proportions/{g}-young-averagemuscle-averageweight-idealproportions', w * .9) for g, w in (('male', .6), ('female', .4))]
    for name, w in mix:
        for l in open(fetch(f'targets/macrodetails/{name}.target')):
            if l[0] in '#\n': continue
            i, *d = l.split(); v[int(i)] += w * np.array([float(x) for x in d])
    v = np.stack([v[:, 0], -v[:, 2], v[:, 1]], 1)                      # the front looks along -Y, up is Z
    used = np.unique(np.concatenate([np.array(f) for f in faces]))
    k = TALLNESS / np.ptp(v[used, 2]); v = v * k; v[:, 2] -= v[used, 2].min()
    rig = json.load(open(fetch('rigs/default.mhskel'))); bones = rig['bones']
    weights = json.load(open(fetch('rigs/default_weights.mhw')))['weights']
    at = lambda n, end='head': v[rig['joints'][bones[n][end]]].mean(0)
    head = {n: at(n) for n in bones}
    spin = {}
    # Shoulders eased down, arms along the sides, elbows and fingers a little bent.
    arm, fore = head['lowerarm01.L'] - head['upperarm01.L'], head['wrist.L'] - head['lowerarm01.L']
    a = math.radians(5); drop = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
    up = turned(drop @ arm, (.140, .045, -1)); low = turned(up @ drop @ fore, (.100, -.150, -1))
    nod = lambda d: (lambda q: np.array([[1, 0, 0], [0, math.cos(q), -math.sin(q)], [0, math.sin(q), math.cos(q)]]))(math.radians(d))
    spin['neck01'], spin['head'] = nod(-11), nod(6)
    spin['clavicle.L'] = drop; spin['upperarm01.L'] = up; spin['lowerarm01.L'] = low
    hip, foot = head['upperleg01.L'], head['foot.L']
    spin['upperleg01.L'] = turned(foot - hip, np.array([.098, foot[1], foot[2]]) - hip)
    spin['foot.L'] = spin['upperleg01.L'].T
    curl = lambda d: (lambda r: np.array([[math.cos(r), 0, math.sin(r)], [0, 1, 0], [-math.sin(r), 0, math.cos(r)]]))(math.radians(d))
    straight = low @ up @ drop
    base = {f: (straight @ head[f'finger{f}-1.L'])[1] for f in (2, 3, 4, 5)}; mid = sum(base.values()) / 4
    for f, bend_ in ((2, 9), (3, 12), (4, 14), (5, 16)):
        d = straight @ (at(f'finger{f}-3.L', 'tail') - head[f'finger{f}-1.L'])
        close = turned(d, (d[0], (mid - base[f]) * .34 - .008, d[2]))
        for j in (1, 2, 3): spin[f'finger{f}-{j}.L'] = curl(bend_) @ (close if j == 1 else np.eye(3))
    d = straight @ (at('finger1-3.L', 'tail') - head['finger1-1.L']); spin['finger1-1.L'] = turned(d, (d[0] * .5, d[1] * .55, d[2] - .02))
    whole = {}
    def place(n):
        if n not in whole:
            p = bones[n]['parent']; R, t = place(p) if p else (np.eye(3), np.zeros(3))
            if n in spin:                                              # turns are given in the room, not in the bone
                here = R @ head[n] + t; R = spin[n] @ R; t = here - R @ head[n]
            whole[n] = R, t
        return whole[n]
    out, total = np.zeros_like(v), np.zeros(len(v))
    side = np.zeros((len(v), 2))
    for n, pairs in weights.items():
        i = np.array([p[0] for p in pairs]); w = np.array([p[1] for p in pairs]); R, t = place(n)
        out[i] += w[:, None] * (v[i] @ R.T + t); total[i] += w
        if n.startswith(('upperarm', 'lowerarm', 'wrist', 'finger', 'metacarpal')): side[i, 0] += w
        if n.startswith(('upperleg', 'lowerleg', 'foot', 'toe')): side[i, 1] += w
    ok = total > 0; out[ok] /= total[ok, None]; out[~ok] = v[~ok]; side[ok] /= total[ok, None]
    joints = {n: place(n)[0] @ head[n] + place(n)[1] for n in ('upperarm01.L', 'lowerarm01.L', 'wrist.L', 'finger3-1.L', 'upperleg01.L', 'lowerleg01.L', 'foot.L', 'neck01', 'head')}
    return out, faces, joints, side


def person():
    """Distance to the model on the fine grid (right half), for trunk, arm and leg apart and for all of it."""
    f = os.path.join(KEEP, 'model-%s.npz' % hashlib.md5(open(__file__, encoding='utf8').read().split('# ─── Shapes')[0].encode()).hexdigest()[:10])
    if os.path.exists(f):
        z = np.load(f); return {k: z[k] for k in z.files}
    v, faces, joints, side = posed()
    ax = [np.arange(l, h, FINE) for l, h in zip((-FINE * 4, LO[1], LO[2]), HI)]
    bvh = BVHTree.FromPolygons([Vector(p) for p in v], faces)
    solid = np.zeros([len(a) for a in ax], bool); used = np.unique(np.concatenate([np.array(q) for q in faces]))
    top_ = v[used, 0].max() + .01
    for i, x in enumerate(ax[0]):
        if x > top_: break
        for k, z in enumerate(ax[2]):
            y, hits = LO[1], []
            while len(hits) < 40:
                h = bvh.ray_cast(Vector((x + 1e-5, y, z + 1e-5)), Vector((0, 1, 0)))
                if h[0] is None: break
                hits.append(h[0].y); y = h[0].y + 1e-5
            if z > joints['head'][2] - .075 and len(hits) > 1: hits = [hits[0], hits[-1]]          # no mouth, no eyes
            for a, b in zip(hits[::2], hits[1::2]): solid[i, (ax[1] >= a) & (ax[1] <= b), k] = True
    nd = ndimage
    from scipy.spatial import cKDTree
    solid = nd.binary_fill_holes(solid)
    dist = lambda m: (nd.distance_transform_edt(~m) - nd.distance_transform_edt(m)).astype(np.float32) * FINE
    whole = dist(solid)
    close = np.argwhere((np.abs(whole) < FINE * 3.1) & (ax[2][None, None] < joints['head'][2] - .04))
    for i, j, k in close:                                              # a voxel's distance is a staircase: measure
        whole[i, j, k] = math.copysign(bvh.find_nearest(Vector((ax[0][i], ax[1][j], ax[2][k])))[3], whole[i, j, k])
    # A shop model: no ears, no lips, only the planes of a face.
    H_ = joints['head']; cutz = int((H_[2] - .01 - LO[2]) / FINE)
    crop = solid[..., cutz:]; r = 5; ball = np.sum(np.indices((2 * r + 1,) * 3) ** 0 * 0, 0) + (np.sum((np.indices((2 * r + 1,) * 3) - r) ** 2, 0) <= r * r)
    crop = nd.binary_opening(np.pad(crop, ((r, r), (r, r), (r, r)), mode='edge'), ball > 0)[r:-r, r:-r, r:-r]
    crop = nd.binary_closing(np.pad(crop, r), ball > 0)[r:-r, r:-r, r:-r] | crop
    face = nd.gaussian_filter(dist(np.concatenate([solid[..., :cutz], crop], -1)), 3.0, mode='nearest')
    body_ = nd.gaussian_filter(whole, 2.6, mode='nearest')
    hand = nd.gaussian_filter(whole, .9, mode='nearest')
    z = ax[2][None, None]; x = ax[0][:, None, None]
    up = np.clip((z - H_[2] + .02) / .05, 0, 1); low = np.clip((joints['wrist.L'][2] - z) / .03, 0, 1) * (x > .19)
    whole = (body_ * (1 - up) + face * up) * (1 - low) + hand * low
    _, near = cKDTree(v[used]).query(np.argwhere(solid) * FINE + [ax[0][0], LO[1], LO[2]])
    label = np.zeros(solid.shape, np.int8); label[solid] = np.where(side[used][near, 0] > .5, 1, np.where(side[used][near, 1] > .5, 2, 0))
    parts = {n: nd.gaussian_filter(dist(solid & (label == i)), 2, mode='nearest') for n, i in (('trunk', 0), ('arm', 1), ('leg', 2))}
    out = dict(all=whole, **parts, **{'at_' + k: p for k, p in joints.items()})
    np.savez(f + '.part.npz', **{k: np.asarray(p, np.float32) for k, p in out.items()}); os.replace(f + '.part.npz', f)
    return out


# ─── Shapes: distance to a surface, negative inside ──────────────────────────

def grid():
    ax = [np.arange(l, h, STEP) for l, h in zip(LO, HI)]
    X, Y, Z = np.meshgrid(*ax, indexing='ij')
    return np.stack([np.abs(X), Y, Z], -1).astype(np.float32), X.astype(np.float32)


P, X = grid()


def join(a, b, k):
    h = np.clip(.5 + .5 * (b - a) / k, 0, 1)
    return b + (a - b) * h - k * h * (1 - h)


def column(rows, grow=lambda z: 0.0, square=2.3):
    """Stacked ovals (height, half width, half depth, how far back, how far out); `grow` is the room at each height."""
    z = P[..., 2]
    r = rows[np.argsort(rows[:, 0])]
    lz = np.arange(LO[2], HI[2], STEP)[:P.shape[2]]
    v = np.stack([np.interp(lz, r[:, 0], r[:, k]) for k in range(1, 5)], 1); g = np.array([grow(t) for t in lz])
    a, b, c, m = (v[:, 0] + g)[None, None], (v[:, 1] + g)[None, None], v[:, 2][None, None], v[:, 3][None, None]
    q = (np.abs((P[..., 0] - m) / a) ** square + np.abs((P[..., 1] - c) / b) ** square) ** (1 / square)
    d = (q - 1) * np.minimum(a, b)
    return np.maximum(d, np.maximum(r[0, 0] - z, z - r[-1, 0]))


def limb(a, b, ra, rb, flat=1.0):
    ab = b - a
    t = np.clip(((P - a) @ ab) / (ab @ ab), 0, 1)
    d = P - (a + ab * t[..., None])
    d = d * np.array([1, 1 / flat, 1])
    return np.linalg.norm(d, axis=-1) - (ra + (rb - ra) * t)


def oval(c, r):
    c, r = np.array(c), np.array(r)
    q = np.linalg.norm((P - c) / r, axis=-1)
    return (q - 1) * r.min()


MAN = person()


def trimmed(v, f, c):
    """Keeps the part of a mesh where `c`, one value per point, is not above 0."""
    out, faces, made = list(v), [], {}
    def between(i, j):
        k = (min(i, j), max(i, j))
        if k not in made:
            t = c[i] / (c[i] - c[j]); made[k] = len(out); out.append(v[i] + (v[j] - v[i]) * t)
        return made[k]
    for t in f:
        keep = [c[i] <= 0 for i in t]
        if all(keep): faces.append(tuple(t)); continue
        if not any(keep): continue
        ring = []
        for a in range(len(t)):
            i, j = t[a], t[(a + 1) % len(t)]
            if c[i] <= 0: ring.append(i)
            if (c[i] <= 0) != (c[j] <= 0): ring.append(between(i, j))
        faces.append(tuple(ring))
    return np.array(out), faces


def points(ob): return np.array([v.co for v in ob.data.vertices])


def surface(field, name, cut=None, step=STEP, lo=LO):
    """The zero surface as a mesh; `cut` gives a value per point, and what is above 0 goes."""
    v, f, *_ = marching_cubes(field, 0)
    v = v * step + lo
    if cut is not None: v, f = trimmed(v, f, cut(v))
    ob = new_mesh(name, [tuple(p) for p in v], [tuple(int(i) for i in t) for t in f])
    tidy(ob, step)
    s = ob.modifiers.new('even', 'SMOOTH'); s.factor = .5; s.iterations = 4
    bake(ob)
    return ob


def tidy(ob, step=STEP):
    bm = bmesh.new(); bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=step * .18)
    bmesh.ops.delete(bm, geom=[x for x in bm.verts if not x.link_faces], context='VERTS')
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # Marching leaves crumbs where shapes barely touch.
    seen, parts = set(), []
    for s in bm.verts:
        if s in seen: continue
        part, todo = [], [s]; seen.add(s)
        while todo:
            x = todo.pop(); part.append(x)
            for e in x.link_edges:
                o = e.other_vert(x)
                if o not in seen: seen.add(o); todo.append(o)
        parts.append(part)
    big = max(map(len, parts))
    bmesh.ops.delete(bm, geom=[x for p in parts if len(p) < big * .1 for x in p], context='VERTS')
    bm.to_mesh(ob.data); bm.free()


def bake(ob):
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    me = bpy.data.meshes.new_from_object(ev)
    ob.modifiers.clear(); ob.data = me


def ramp(z, *pairs):
    a = np.array(pairs, float); a = a[np.argsort(a[:, 0])]
    return float(np.interp(z, a[:, 0], a[:, 1]))


def along(p, a, b):
    return ((p * [1, 1, 1] - a) @ (b - a)) / np.dot(b - a, b - a)


def by_arm(v):
    """How far down the arm a point is: 0 shoulder, 1 elbow, 2 wrist."""
    q = v.copy(); q[:, 0] = np.abs(q[:, 0])
    t1, t2 = along(q, SHOULDER, ELBOW), along(q, ELBOW, WRIST)
    return np.where(t1 < 1, t1, 1 + np.maximum(t2, 0))


MAN = person()
SHOULDER, ELBOW, WRIST, HIP, KNEE, ANKLE = (MAN['at_' + n].astype(float) for n in ('upperarm01.L', 'lowerarm01.L', 'wrist.L', 'upperleg01.L', 'lowerleg01.L', 'foot.L'))


def on_grid(name):
    """One part of the model, on the grid clothes are cut from."""
    at = (P - [-FINE * 4, LO[1], LO[2]]) / FINE
    return ndimage.map_coordinates(MAN[name], np.moveaxis(at, -1, 0), order=1, mode='nearest').astype(np.float32)


TRUNK, ARM, LEG = on_grid('trunk'), on_grid('arm'), on_grid('leg')
HIPS = join(TRUNK, LEG, .015)


def at(field, v):
    return ndimage.map_coordinates(field, ((v - LO) / STEP).T, order=1, mode='nearest')


def outline(field, low, high):
    """The ovals a shape fits in, height by height."""
    rows = []
    for k in range(round((low - LO[2]) / STEP), round((high - LO[2]) / STEP)):
        i, j = np.nonzero(field[:, :, k] < 0)
        if len(i) < 4: continue
        x, y = P[i, 0, 0, 0], P[0, j, 0, 1]
        out = 0 if x.min() < STEP else (x.min() + x.max()) / 2
        rows.append((LO[2] + k * STEP, x.max() - out + STEP / 2, (y.max() - y.min() + STEP) / 2, (y.max() + y.min()) / 2, out))
    return np.array(rows)


def hung(rows, fall):
    """Cloth falls from the widest point above it and only comes in by `fall` a metre: 1 clings, 0 hangs straight."""
    w, f, b = rows[:, 1].copy(), rows[:, 3] - rows[:, 2], rows[:, 3] + rows[:, 2]
    for i in range(len(rows) - 2, -1, -1):
        dz = (rows[i + 1, 0] - rows[i, 0]) * fall
        w[i] = max(w[i], w[i + 1] - dz); f[i] = min(f[i], f[i + 1] + dz); b[i] = max(b[i], b[i + 1] - dz)
    return np.stack([rows[:, 0], w, (b - f) / 2, (b + f) / 2, rows[:, 4]], 1)


# ease: room round the body by height; fall: how much it comes in below the chest; arm: room at shoulder, elbow, cuff;
# cuff: where the sleeve ends; neck: half width, front and back height of the opening.
WORN = {
    'tee': dict(ease=((1.45, .006), (1.30, .010), (1.10, .016), (.80, .016)), fall=.10, arm=(.010, .022, .02), cuff=.70, hem=.835, neck=(.084, 1.440, 1.512), trim=.0055),
    'shirt': dict(ease=((1.45, .007), (1.30, .012), (1.10, .018), (.78, .020)), fall=.10, arm=(.010, .014, .014), cuff=1.98, hem=.805, neck=(.070, 1.462, 1.522), collar=True, buttons=7),
    'sweater': dict(ease=((1.45, .012), (1.30, .017), (1.10, .024), (.86, .010)), fall=.10, arm=(.015, .020, .010), cuff=2.02, hem=.845, neck=(.080, 1.450, 1.518), trim=.009, knit=True),
    'hoodie': dict(ease=((1.45, .016), (1.30, .024), (1.10, .034), (.88, .014)), fall=.08, arm=(.021, .027, .012), cuff=2.04, hem=.830, neck=(.080, 1.452, 1.520), hood=True, pouch=True),
    'jacket': dict(ease=((1.45, .018), (1.30, .026), (1.10, .034), (.90, .014)), fall=.06, arm=(.020, .024, .012), cuff=2.02, hem=.795, neck=(.074, 1.465, 1.522), stand=.055, zip=True, quilt=.075),
    'blazer': dict(ease=((1.45, .017), (1.30, .021), (1.10, .020), (.78, .034)), fall=.22, arm=(.019, .019, .019), cuff=1.94, hem=.765, neck=(.076, 1.455, 1.520), lapel=True, buttons=2, stiff=3),
    'coat': dict(ease=((1.45, .022), (1.30, .028), (1.10, .032), (.80, .044), (.45, .070)), fall=.10, arm=(.026, .028, .026), cuff=2.02, hem=.470, neck=(.078, 1.455, 1.520), lapel=True, buttons=3, stiff=3, long=True),
    'kurta': dict(ease=((1.45, .008), (1.30, .014), (1.10, .022), (.80, .026), (.50, .045)), fall=.08, arm=(.012, .018, .018), cuff=1.96, hem=.500, neck=(.068, 1.468, 1.522), stand=.026, buttons=4, long=True, slit=.74),
    'dress': dict(ease=((1.45, .005), (1.30, .006), (1.13, .006), (.90, .040), (.50, .130)), fall=1.0, arm=(.006, .012, .02), cuff=.34, hem=.520, neck=(.098, 1.405, 1.500), long=True, pleats=.010, sash=1.125),
    'trousers': dict(leg=((.90, .010), (.60, .010), (.10, .012)), fall=.055, waist=1.055, hem=.026, shoe=True),
    'shorts': dict(leg=((.90, .012), (.70, .018), (.45, .026)), fall=.03, waist=1.055, hem=.560),
    'sneaker': dict(feet=True),
    'body': dict(),
}
WIDE, TALL = .92, 1.96               # the picture, in metres


def shoe(grow):
    """The shoe round the model's foot."""
    d = LEG - .007 - grow
    x, y = ANKLE[0], ANKLE[1]
    d = join(d, limb(np.array([x + .002, y + .045, .040]), np.array([x + .010, y - .085, .036]), .036 + grow, .040 + grow), .02)
    d = join(d, limb(np.array([x + .010, y - .085, .034]), np.array([x + .016, y - .165, .028]), .040 + grow, .032 + grow), .02)
    return np.maximum(d, P[..., 2] - .15)


def garment(kind):
    """The shape of a piece before it hangs, and where to cut it open."""
    g = WORN[kind]; Z = P[..., 2]
    if 'leg' in g:
        room = lambda z: ramp(z, *g['leg'])
        rows = hung(outline(LEG, .06, .86), g['fall']); low = rows[0].copy(); low[0] = 0; rows = np.vstack([low, rows])
        legs = join(column(rows, room, square=2.1), LEG - .006, .02)
        trunk = join(column(hung(outline(HIPS, .87, 1.16), .5), lambda t: .006, square=2.2), HIPS - .008, .02) + np.clip(.90 - Z, 0, 1) * 2
        d = join(legs, trunk, .018)
        if g.get('shoe'): d = join(d, np.maximum(shoe(.007), Z - .125), .03)               # opens over the shoe
        rise = .055 if g.get('shoe') else 0
        return d, lambda v: np.maximum(v[:, 2] - g['waist'], g['hem'] + rise * np.clip((ANKLE[1] + .035 - v[:, 1]) / .10, 0, 1) - v[:, 2])
    ease = np.interp(Z, *np.array(sorted(g['ease'])).T).astype(np.float32)
    rows = hung(outline(HIPS, .87, 1.27), g['fall'])
    low = rows[0].copy(); low[0] = .30; rows = np.vstack([low, rows])                          # cut from longer cloth than the hem
    torso = join(column(rows, lambda z: ramp(z, *g['ease']), square=2.25), TRUNK - ease, .03)
    if g.get('pleats'):
        a = np.arctan2(X, -(P[..., 1] - .01))
        torso = torso + g['pleats'] * np.sin(a * 17) * np.clip((1.06 - Z) / .35, 0, 1)
    s, e, w = g['arm']
    sleeve = join(limb(SHOULDER + (ELBOW - SHOULDER) * .22, ELBOW, .043 + s, .039 + e), limb(ELBOW, WRIST + (WRIST - ELBOW) * .12, .039 + e, .026 + w), .03)
    sleeve = join(sleeve, np.maximum(ARM - .003 - s * .6, WRIST[2] + .02 - Z), .02)
    d = join(torso, sleeve, np.interp(Z, (1.20, 1.36), (.004, .035)).astype(np.float32))

    def cut(v):
        arm = (at(sleeve, v) < at(torso, v)) & (v[:, 2] < 1.40)
        wide, front_, back = g['neck']; x = np.abs(v[:, 0])
        side = 1.535; mid = back + (front_ - back) * smoothstep((.015 - v[:, 1]) / .06)
        neck = v[:, 2] - (mid + (side - mid) * np.minimum(1, x / wide) ** 2.6 + np.maximum(0, x - wide) * 4)
        hem = g['hem'] - v[:, 2]
        if q := g.get('slit'): hem = np.maximum(hem, np.where(v[:, 2] < q, .004 - np.abs(v[:, 1] - rows[0, 3]), -1))
        return np.where(arm, (by_arm(v) - g['cuff']) * .25, np.maximum(neck, hem))
    return d, cut


def smoothstep(t):
    t = np.clip(t, 0, 1); return t * t * (3 - 2 * t)


def settle(ob, over, kind, frames=20):
    """Lets the cloth drop onto the model, a little long at the waist and elbows so that it folds there."""
    g = WORN[kind]; s = bpy.context.scene
    for o in over:
        o.modifiers.new('solid', 'COLLISION'); o.collision.thickness_outer = .003; o.collision.cloth_friction = 12; o.collision.damping = .8
    pins = ob.vertex_groups.new(name='pin'); taut = ob.vertex_groups.new(name='taut')
    v = points(ob); z = v[:, 2]; before = v.copy()
    if 'leg' in g:
        held = smoothstep((z - g['waist'] + .10) / .06); calm = smoothstep((z - .80) / .12)
    else:
        t = by_arm(v); arm = np.abs(v[:, 0]) > np.interp(z, (.80, 1.30), (.215, .195))
        calm = np.where(arm, 1 - smoothstep((t - .25) / .5), smoothstep((z - 1.16) / .14))
        held = smoothstep((z - 1.40) / .06) * (np.abs(v[:, 0]) < .17)
    for i in range(len(v)):
        if held[i] > 0: pins.add([i], float(held[i]), 'REPLACE')
        taut.add([i], float(calm[i]), 'REPLACE')
    m = ob.modifiers.new('cloth', 'CLOTH'); c, k = m.settings, g.get('stiff', 1)
    s.gravity = (0, 0, -6)
    c.quality = 5; c.mass = .25
    c.tension_stiffness = c.compression_stiffness = 18 * k; c.shear_stiffness = 6 * k; c.bending_stiffness = 1.1 * k * k
    c.tension_damping = c.compression_damping = 8; c.air_damping = 2
    c.vertex_group_mass = 'pin'; c.vertex_group_shrink = 'taut'; c.shrink_min = -g.get('grow', .018) / k; c.shrink_max = 0
    m.collision_settings.collision_quality = 2; m.collision_settings.distance_min = .003; m.collision_settings.use_self_collision = False
    m.point_cache.frame_end = frames; s.frame_start, s.frame_end = 1, frames
    for f in range(1, frames + 1): s.frame_set(f)
    bake(ob); s.frame_set(1)
    for o in over: o.modifiers.clear()
    # Shoulders stay as cut; nothing of the model may show through.
    v = points(ob); v = v + (before - v) * (calm * .55)[:, None]
    solid = np.minimum(np.where((P[..., 2] < WRIST[2] + .01) & (P[..., 0] > .19), 9, on_grid('all')), garment('trousers')[0] if 'leg' not in g and kind != 'dress' else 9)
    if 'leg' in g: solid = np.minimum(solid, shoe(.001))
    for _ in range(4):
        d = at(solid, v); n = np.stack([at(solid, v + e) - at(solid, v - e) for e in np.eye(3) * STEP * .7], 1)
        n /= np.maximum(np.linalg.norm(n, axis=1), 1e-6)[:, None]
        v = v + n * np.clip(.005 - d, 0, .012)[:, None]
    ob.data.vertices.foreach_set('co', v.ravel()); ob.data.update()


def shoes(fabric, sole_m):
    Z = P[..., 2]; x, y = ANKLE[0], ANKLE[1]
    up = surface(np.maximum(shoe(0), .020 - Z), 'upper', lambda v: v[:, 2] - .086 - .016 * smoothstep((v[:, 1] - y - .01) / .05) - .010 * smoothstep((y - .03 - v[:, 1]) / .03))
    finish(up, fabric, .003, 1)
    sole = surface(np.maximum(shoe(.005), np.maximum(Z - .026, -.001 - Z)), 'sole'); sole.data.materials.append(sole_m); smooth(sole)
    keep, b = [sole], tree(up)
    for sx in (-1, 1):
        for at_y in np.linspace(y - .058, y - .112, 5):
            pts = [b.ray_cast(Vector((sx * (x + .006 + u * .022), at_y, .14)), Vector((0, 0, -1)))[0] for u in np.linspace(-1, 1, 9)]
            pts = [p + Vector((0, 0, .003)) for p in pts if p]
            if len(pts) > 3: keep.append(cord('lace', pts, .0026, sole_m, closed=False))
    return [up], keep


def dressed(kind, over):
    """Builds one layer; `over` is what it lies on."""
    g = WORN[kind]; grey = (.80, .80, .80)
    fabric = material('fabric', grey, bump='knit' if g.get('knit') else 'weave')
    rib = material('rib', (.76,) * 3, bump='rib'); shade = material('inner', (.62,) * 3)
    metal = material('metal', (.62, .62, .64), rough=.22, sheen=0); dark = material('dark', (.10, .095, .09), rough=.35, sheen=0)
    pearl = material('pearl', (.82, .80, .76), rough=.25, sheen=0)
    if g.get('feet'): return shoes(material('canvas', grey, bump='weave'), material('sole', (.86, .85, .82), rough=.5, sheen=0))
    ob = surface(*[(d, kind, c) for d, c in [garment(kind)]][0])
    settle(ob, over, kind)
    if q := g.get('quilt'):
        co = points(ob); t = by_arm(co); arm = np.abs(co[:, 0]) > np.interp(co[:, 2], (.80, 1.30, 1.45), (.225, .205, .19))
        run = np.where(arm, t * .27, 1.44 - co[:, 2])
        for v, r, z in zip(ob.data.vertices, run, co[:, 2]):
            if z < 1.45: v.co += v.normal * float(.016 * abs(math.sin(math.pi * r / q)) ** .55 - .003)
        ob.data.update()
    bvh = tree(ob); dye, keep = [ob], []
    def button(q, r, m):
        bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=.003, location=q, rotation=(math.pi / 2, 0, 0), vertices=24)
        o = bpy.context.object; o.data.materials.append(m); keep.append(o)
    if 'leg' in g:
        w = g['waist']
        for y in (w - .040, w - .003):
            for side in (-1, 1):
                pts = [bvh.ray_cast(Vector((x, side, y)), Vector((0, -side, 0)))[0] for x in np.linspace(-.24, .24, 70)]
                dye.append(cord('band', [p + Vector((0, side * .0015, 0)) for p in pts if p], .0014, shade, closed=False))
        fly = [front(bvh, .024 if z > w - .14 else .024 * max(0, (z - w + .19) / .05), z, .002) for z in np.linspace(w - .04, w - .19, 20)]
        dye.append(cord('fly', [p for p in fly if p], .0011, shade, closed=False))
        for sx in (-1, 1):
            line = [front(bvh, sx * (.095 + .055 * t), w - .043 - .085 * t ** 1.6, .002) for t in np.linspace(0, 1, 16)]
            dye.append(cord('pocket', [p for p in line if p], .0014, shade, closed=False))
        if q := front(bvh, 0, w - .02, .004): button(q, .007, metal)
        finish(ob, fabric, .0024, 1); return dye, keep
    neck = max(open_loops(ob), key=lambda l: l[:, 2].mean())
    low = g['hem']
    if t := g.get('trim'): dye.append(cord('neck', relax(resample(neck, 120)[0], 5), t, rib))
    if h := g.get('stand'):
        ring, at, c = resample(relax(neck, 6), 96); k = np.abs(at) > .10; ring, at = ring[k], at[k]
        ring = ring[np.argsort(np.where(at < 0, at + 2 * math.pi, at))]; rows = []                 # open in front, whole at the back
        for t in np.linspace(0, 1, 5):
            r = ring.copy(); r[:, 2] += h * t; r[:, :2] = c[:2] + (ring[:, :2] - c[:2]) * (1 - .10 * t); rows.append(r)
        p = ring_surface('stand', rows, closed=False); finish(p, fabric, .012 if g.get('quilt') else .003, 2); dye.append(p)
    if g.get('collar'):
        ring, at, c = resample(relax(neck, 6), 120); k = np.abs(at) > .07; ring, at = ring[k], at[k]
        o = np.argsort(np.where(at < 0, at + 2 * math.pi, at)); ring, at = ring[o], at[o]
        f = (1 + np.cos(at)) / 2; out = ring[:, :2] - c[:2]; out /= np.linalg.norm(out, axis=1)[:, None]; tip = f ** 6; rows = []
        for t in np.linspace(0, 1, 4):
            r = ring.copy(); r[:, 2] += .032 * t * (1 - .35 * f); rows.append(r)
        for t in np.linspace(.12, 1, 6):
            r = rows[3].copy(); r[:, :2] += out * ((.010 + .016 * t + .014 * tip * t)[:, None])
            r[:, 2] += .006 * math.sin(min(1, t * 3) * math.pi / 2) - (.036 + .030 * tip) * t; r[:, 0] += np.sign(ring[:, 0]) * .020 * tip * t; rows.append(r)
        p = ring_surface('collar', rows, closed=False); finish(p, fabric, .003, 2); dye.append(p)
    if g.get('hood'):
        ring, at, c = resample(relax(neck, 6), 72); back = (1 - np.cos(at)) / 2; rows = []
        for t in np.linspace(0, 1, 9):
            r = ring.copy(); r[:, :2] = c[:2] + (ring[:, :2] - c[:2]) * (1 + .26 * math.sin(t * math.pi * .8) + .08 * t)
            r[:, 1] += .075 * math.sin(t * math.pi * .7) * back; r[:, 2] += (.018 + .034 * back ** 1.4) * math.sin(t * math.pi * .75) - .015 * t; rows.append(r)
        p = ring_surface('hood', rows); finish(p, fabric, .008, 2); dye.append(p); dye.append(cord('edge', relax(rows[-1], 2), .0065, fabric))
        for sx in (-1, 1):
            path = [front(bvh, sx * (.034 + .003 * math.sin(k * .7)), 1.405 - .012 * k, .007) for k in range(15)]
            dye.append(cord('string', [p for p in path if p], .0030, rib, closed=False))
    if g.get('pouch'):
        edge = [(-w, w, low + .075 + .165 * t) for t in np.linspace(0, 1, 20) for w in [.125 if t < .3 else .125 - .06 * ((t - .3) / .7) ** .8]]
        p = sheet('pouch', bvh, edge, 26, .009); finish(p, fabric, .009, 1); dye.append(p)
    if g.get('lapel'):
        top_, end = 1.435, 1.135
        for sx in (-1, 1):
            rows = []
            for t in np.linspace(0, 1, 24):
                z = top_ + (end - top_) * t; inner = .062 * (1 - t) ** 1.1 + .004
                wide = .062 * (1 - max(0, t - .22) / .78) if t > .22 else .046 + .016 * t / .22
                if .18 < t < .24: wide -= .013
                rows.append(np.array([front(bvh, sx * (inner + wide * u), z, .005 + .005 * math.sin(u * math.pi)) or Vector((sx * inner, -.1, z)) for u in np.linspace(0, 1, 7)]))
            p = ring_surface('lapel', rows, closed=False); finish(p, fabric, .004, 2); dye.append(p)
            for z in (low + (.42 if g.get('long') else .175),):
                p = sheet('flap', bvh, [(sx * .100 - .050, sx * .100 + .050, zz) for zz in np.linspace(z, z + .045, 8)], 14, .005); finish(p, fabric, .005); dye.append(p)
        opened = lambda v: np.where(v[:, 1] < 0, np.minimum(.004 + .062 * np.clip((v[:, 2] - end) / (top_ - end), 0, 1.3) ** 1.1 - np.abs(v[:, 0]), v[:, 2] - end), -1)
        edge = [front(bvh, .012, z, .0015) for z in np.linspace(end - .005, low + .004, 60)]
        dye.append(cord('edge', [p for p in edge if p], .0016, shade, closed=False))
        ring, at, c = resample(relax(neck, 6), 96); b = np.abs(at) > .85; rows = []
        for t in np.linspace(0, 1, 6):
            r = ring.copy(); r[:, 2] += .030 * math.sin(t * math.pi * .9) - .014 * t; r[:, :2] = c[:2] + (ring[:, :2] - c[:2]) * (1 + .26 * t)
            rows.append(r[b][np.argsort(np.where(at[b] < 0, at[b] + 2 * math.pi, at[b]))])
        p = ring_surface('collar', rows, closed=False); finish(p, fabric, .004, 2); dye.append(p)
    if n := g.get('buttons'):
        lap = g.get('lapel'); z0, z1 = (1.115, 1.115 - .11 * (n - 1)) if lap else (1.40, low + .06 if kind == 'shirt' else 1.18)
        if not lap:
            p = sheet('placket', bvh, [(-.014, .014, z) for z in np.linspace(1.425, low + .004 if kind == 'shirt' else 1.15, 50)], 5, .003); finish(p, fabric, .003); dye.append(p)
        for z in np.linspace(z0, z1, n):
            if q := front(bvh, .010 if lap else 0, z, .005): button(q, .009 if lap else .0055, dark if lap else pearl)
    if g.get('zip'):
        path = [p for p in (front(bvh, 0, z, .004) for z in np.linspace(1.43, low + .01, 60)) if p]
        keep.append(cord('zip', path, .0042, dark, closed=False))
    if g.get('lapel'):                                                 # open at the chest, so what is under it shows
        v = points(ob); v, f = trimmed(v, [tuple(p.vertices) for p in ob.data.polygons], opened(v))
        ob.data = bpy.data.meshes.new('open'); ob.data.from_pydata([tuple(p) for p in v], [], [tuple(int(i) for i in t) for t in f]); tidy(ob)
    finish(ob, fabric, .0024, 1)
    return dye, keep


def studio(scale):
    s = bpy.context.scene
    s.render.engine = 'CYCLES'; s.cycles.device = 'CPU'; s.cycles.use_denoising = True; s.cycles.max_bounces = 5
    s.render.film_transparent = True; s.render.use_persistent_data = True
    s.render.resolution_x, s.render.resolution_y = round(WIDE * 560), round(TALL * 560); s.render.resolution_percentage = int(100 * scale)
    s.view_settings.view_transform = 'Standard'
    s.world = s.world or bpy.data.worlds.new('w'); s.world.use_nodes = True
    bg = s.world.node_tree.nodes['Background']; bg.inputs[0].default_value = (1, .985, .965, 1); bg.inputs[1].default_value = .36
    def area(loc, size, power):
        d = bpy.data.lights.new('a', 'AREA'); d.size = size; d.energy = power; d.color = (1, .97, .93)
        o = bpy.data.objects.new('a', d); o.location = loc
        o.rotation_euler = (Vector((0, 0, 1)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); bpy.context.collection.objects.link(o)
    area((-2.4, -2.2, 3.0), 1.2, 120); area((2.6, -2.2, 1.5), 2.2, 24); area((.4, 2.2, 2.6), 1.4, 50)
    cam = bpy.data.cameras.new('c'); cam.lens = 85; cam.sensor_fit = 'VERTICAL'; cam.sensor_height = 24
    o = bpy.data.objects.new('c', cam); bpy.context.collection.objects.link(o)
    o.location = (0, -TALL / 2 / (12 / 85), TALL / 2 - .03); o.rotation_euler = (math.pi / 2, 0, 0); s.camera = o


def model(rough=False):
    d = MAN['all'][4:]; d = np.concatenate([d[:0:-1], d]); n = MAN['all'].shape[0] - 4
    if rough: return surface(np.where((P[..., 2] < WRIST[2] + .01) & (P[..., 0] > .19), 9, on_grid('all')).astype(np.float32), 'body')
    ob = surface(d, 'body', step=FINE, lo=np.array([-(n - 1) * FINE, LO[1], LO[2]]))
    ob.data.materials.append(material('stone', (.70, .665, .62), rough=.55, sheen=.1)); smooth(ob)
    return ob


def show(kinds, out, turns, only, scale):
    os.makedirs(out, exist_ok=True)
    for kind in kinds:
        bpy.ops.wm.read_factory_settings(use_empty=True); studio(scale)
        man = model(); behind = [man]
        if kind == 'body': dye, keep = [], [man]; behind = []
        else:
            rough = [model(rough=True)]
            if kind not in ('sneaker', 'trousers', 'shorts', 'dress'):            # arms go behind trousers too
                shape, cut = garment('trousers'); legs = surface(shape, 'legs', cut); behind.append(legs); rough.append(legs)
            if kind in ('trousers', 'shorts'):
                a, b = shoes(material('c', (1, 1, 1)), material('s', (1, 1, 1))); behind += a + b; rough += a + b[:1]
            dye, keep = dressed(kind, rough)
            bpy.data.objects.remove(rough[0])
            if WORN[kind].get('lapel'):                                          # the back of the collar stays behind a shirt
                shape, cut = garment('tee'); behind.append(surface(shape, 'under', lambda v: np.maximum(cut(v), 1.42 - v[:, 2])))
        s = bpy.context.scene
        for o in s.objects: o.select_set(False)
        s.render.image_settings.file_format = 'PNG'; s.render.image_settings.color_mode = 'RGBA'
        root = bpy.data.objects.new('root', None); bpy.context.collection.objects.link(root)
        for o in dye + keep + behind: o.parent = root
        for i in range(turns):
            if only and i not in only: continue
            root.rotation_euler[2] = 2 * math.pi * i / turns
            for part, mine, other in (('cloth', dye, keep), ('hard', keep, dye)):
                if not mine: continue
                s.cycles.samples = 12 if part == 'cloth' or kind == 'body' else 6
                for o in mine: o.is_holdout = False
                for o in other + behind: o.is_holdout = True
                s.render.filepath = os.path.join(out, f'on_{kind}_{part}_{i:02d}.png'); bpy.ops.render.render(write_still=True)
        print('done', kind, flush=True)


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('kinds', nargs='*'); a.add_argument('--out', default='out'); a.add_argument('--turns', type=int, default=24)
    a.add_argument('--only', default=''); a.add_argument('--scale', type=float, default=1)
    o = a.parse_args()
    show(o.kinds or list(WORN), os.path.abspath(o.out), o.turns, {int(x) for x in o.only.split(',')} if o.only else None, o.scale)
