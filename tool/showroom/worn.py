"""Draws the outfit on a model: a plain mannequin, and each kind of clothing worn by it.

    pip install bpy pillow scipy scikit-image
    python worn.py body tee trousers --out DIR        (all when none is named)
    python worn.py --figure woman --out DIR           (or man; neutral when not said)

Every layer is rendered on its own with whatever could stand in front of it cut
out, so the app can stack any top on any trousers: body, shoes, bottom, top,
outer layer, hair. `trousers` open over a sneaker, `slacks` end above any other
shoe. A heel bends the foot: `arch` is the feet that go with a `pump`, in place
of the body's own. The body is `cloth` (skin, dyed by the app) and `hard` (the
plain fitted top and shorts it always has on). The front of the model faces -Y, its feet stand at 0.
"""
import argparse, hashlib, json, math, os, sys, urllib.request
import bpy, bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from scipy import ndimage
from skimage.measure import marching_cubes
from garments import (material, mask, ribbed, smooth, finish, cord, ring_surface, sheet, tree, front, relax, resample, open_loops, new_mesh)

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


# Who wears the clothes: the shapes mixed (male, female), how much muscle, slimness and proportion, how far the
# upper and lower arm hang out, how much of the head is rubbed smooth, where the hands begin beside
# the legs, and how far apart the feet stand.
FIGURES = {
    'neutral': dict(prefix='on_', sex=(.55, .45), muscle=.06, slim=.42, ideal=(.54, .36), out=(.140, .100), head=(5, 3.0), hand=.19, foot=.098),
    'woman': dict(prefix='w_', sex=(0, 1), muscle=0, slim=.30, ideal=(0, .80), out=(.185, .150), head=(0, 1.4), hand=.20, foot=.100),
    'man': dict(prefix='m_', sex=(1, 0), muscle=.12, slim=.30, ideal=(.80, 0), out=(.130, .100), head=(0, 1.4), hand=.205, foot=.120),
}
FIGURE = next((a.split('=')[-1] if '=' in a else sys.argv[i + 1] for i, a in enumerate(sys.argv) if a.startswith('--figure')), 'neutral')
WHO = FIGURES[FIGURE]


def posed():
    """The figure stood up straight with the arms down. Returns points, faces, joints and who is an arm or a leg."""
    v, faces, on = [], [], False
    for l in open(fetch('3dobjs/base.obj')):
        s = l.split()
        if not s: continue
        if s[0] == 'v': v.append([float(x) for x in s[1:4]])
        elif s[0] == 'g': on = s[1] == 'body'
        elif s[0] == 'f' and on: faces.append([int(x.split('/')[0]) - 1 for x in s[1:]])
    v = np.array(v)
    sexes = [(g, w) for g, w in zip(('male', 'female'), WHO['sex']) if w]
    mix = [(f'{o}-{g}-young', w / 3) for o in ('caucasian', 'asian', 'african') for g, w in sexes]
    mix += [(f'universal-{g}-young-maxmuscle-averageweight', w * WHO['muscle']) for g, w in sexes if WHO['muscle']]
    mix += [(f'universal-{g}-young-averagemuscle-minweight', w * WHO['slim']) for g, w in sexes]
    mix += [(f'proportions/{g}-young-averagemuscle-averageweight-idealproportions', w) for g, w in zip(('male', 'female'), WHO['ideal']) if w]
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
    up = turned(drop @ arm, (WHO['out'][0], .045, -1)); low = turned(up @ drop @ fore, (WHO['out'][1], -.150, -1))
    nod = lambda d: (lambda q: np.array([[1, 0, 0], [0, math.cos(q), -math.sin(q)], [0, math.sin(q), math.cos(q)]]))(math.radians(d))
    spin['neck01'], spin['head'] = nod(-11), nod(6)
    spin['clavicle.L'] = drop; spin['upperarm01.L'] = up; spin['lowerarm01.L'] = low
    hip, foot = head['upperleg01.L'], head['foot.L']
    spin['upperleg01.L'] = turned(foot - hip, np.array([WHO['foot'], foot[1], foot[2]]) - hip)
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
    f = os.path.join(KEEP, 'model-' + FIGURE + '-%s.npz' % hashlib.md5(open(__file__, encoding='utf8').read().split('# ─── Shapes')[0].encode()).hexdigest()[:10])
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
    # A shop model: no eyes, no mouth, only the planes of a face.
    H_ = joints['head']; cutz = int((H_[2] - .01 - LO[2]) / FINE)
    crop = solid[..., cutz:]; r = 5; ball = np.sum(np.indices((2 * r + 1,) * 3) ** 0 * 0, 0) + (np.sum((np.indices((2 * r + 1,) * 3) - r) ** 2, 0) <= r * r)
    q = WHO['head'][0]; small = np.sum((np.indices((2 * q + 1,) * 3) - q) ** 2, 0) <= q * q
    if q: crop = nd.binary_opening(np.pad(crop, ((r, r), (r, r), (r, r)), mode='edge'), small)[r:-r, r:-r, r:-r]
    crop = nd.binary_closing(np.pad(crop, r), ball > 0)[r:-r, r:-r, r:-r] | crop
    face = nd.gaussian_filter(dist(np.concatenate([solid[..., :cutz], crop], -1)), WHO['head'][1], mode='nearest')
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
    'zipup': dict(ease=((1.45, .014), (1.30, .020), (1.10, .030), (.945, .030), (.905, .008), (.80, .006)), fall=.10, arm=(.017, .020, .009), cuff=2.02, hem=.865, neck=(.074, 1.465, 1.522), stand=.046, zip=True, rib=.052, stiff=1.6, grow=.024, opens=(1.315, .046)),
    'denim': dict(ease=((1.45, .013), (1.30, .017), (1.10, .022), (.93, .017), (.80, .013)), fall=.12, arm=(.015, .015, .015), cuff=2.00, hem=.870, neck=(.074, 1.462, 1.522), collar=True, band=.045, buttons=5, stiff=2, opens=(1.325, .050)),
    'blazer': dict(ease=((1.45, .017), (1.30, .021), (1.10, .020), (.78, .034)), fall=.22, arm=(.019, .019, .019), cuff=1.94, hem=.765, neck=(.076, 1.455, 1.520), lapel=True, buttons=2, stiff=3),
    'coat': dict(ease=((1.45, .022), (1.30, .028), (1.10, .032), (.80, .044), (.45, .070)), fall=.10, arm=(.026, .028, .026), cuff=2.02, hem=.470, neck=(.078, 1.455, 1.520), lapel=True, buttons=3, stiff=3, long=True),
    'kurta': dict(ease=((1.45, .008), (1.30, .014), (1.10, .022), (.80, .026), (.50, .045)), fall=.08, arm=(.012, .018, .018), cuff=1.96, hem=.500, neck=(.068, 1.468, 1.522), stand=.026, buttons=4, long=True, slit=.74),
    'dress': dict(ease=((1.45, .005), (1.30, .006), (1.13, .006), (.90, .040), (.50, .130)), fall=1.0, arm=(.006, .012, .02), cuff=.34, hem=.520, neck=(.098, 1.405, 1.500), long=True, pleats=.010, sash=1.125),
    'trousers': dict(leg=((.90, .010), (.60, .010), (.10, .012)), fall=.055, waist=1.055, hem=.026, shoe=True),
    'shorts': dict(leg=((.90, .012), (.70, .018), (.45, .026)), fall=.03, waist=1.055, hem=.560),
    'skirt': dict(skirt=((1.055, .004), (.95, .010), (.80, .030), (.56, .075)), waist=1.055, hem=.590, pleats=.006),
    'slacks': dict(leg=((.90, .010), (.60, .010), (.10, .012)), fall=.055, waist=1.055, hem=.072),
    'sneaker': dict(feet=True),
    'sandal': dict(low=True),
    'flat': dict(low=True),
    'loafer': dict(low=True),
    'arch': dict(low=True),
    'pump': dict(low=True),
    'boot': dict(low=True),
    'tallboot': dict(low=True),
    'body': dict(),
}
# What a figure wears differently.
FITS = {
    'woman': {
        'tee': dict(fall=.34, cuff=.52, neck=(.080, 1.418, 1.500), arm=(.007, .017, .02), hem=.850),
        'shirt': dict(fall=.24, neck=(.064, 1.448, 1.510)),
        'sweater': dict(fall=.22, neck=(.076, 1.432, 1.505)),
        'hoodie': dict(fall=.14, neck=(.074, 1.440, 1.508)),
        'jacket': dict(fall=.14, neck=(.068, 1.452, 1.510)),
        'zipup': dict(fall=.18, neck=(.068, 1.452, 1.510)),
        'denim': dict(fall=.28, neck=(.068, 1.450, 1.510)),
        'blazer': dict(fall=.42, neck=(.070, 1.440, 1.508)),
        'coat': dict(fall=.26, neck=(.072, 1.440, 1.508)),
        'kurta': dict(fall=.26, neck=(.062, 1.455, 1.510)),
        'dress': dict(neck=(.090, 1.385, 1.490)),
        'trousers': dict(fall=.09), 'slacks': dict(fall=.09),
    },
    'man': {'tee': dict(fall=.06), 'dress': dict(neck=(.092, 1.415, 1.505))},
}
for _k, _v in FITS.get(FIGURE, {}).items(): WORN[_k].update(_v)
WIDE, TALL = .92, 1.96               # the picture, in metres
BELOW = 40                           # and how many more pixels it goes down for feet in heels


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
    if 'skirt' in g:
        rows = hung(outline(HIPS, .87, 1.16), .0); low = rows[0].copy(); low[0] = .50; rows = np.vstack([low, rows])
        d = np.maximum(join(column(rows, lambda z: ramp(z, *g['skirt']), square=2.15), HIPS - .006, .02), .50 - Z)
        d = d + g['pleats'] * np.sin(np.arctan2(X, -(P[..., 1] - .01)) * 15) * np.clip((.96 - Z) / .30, 0, 1)
        return d, lambda v: np.maximum(v[:, 2] - g['waist'], g['hem'] - v[:, 2])
    if 'leg' in g:
        room = lambda z: ramp(z, *g['leg'])
        rows = hung(outline(LEG, .06, .86), g['fall']); low = rows[0].copy(); low[0] = 0; rows = np.vstack([low, rows])
        legs = join(column(rows, room, square=2.1), LEG - .006, .02)
        if FIGURE != 'neutral': legs = np.maximum(legs, .011 - P[..., 0] - np.clip((Z - .82) / .05, 0, 1))   # two legs, not one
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
    if FIGURE != 'neutral':                                            # the sleeve ends, and the side behind the arm stays whole
        sleeve = np.maximum(sleeve, (by_arm(P.reshape(-1, 3)).reshape(P.shape[:3]) - g['cuff'] - .04) * .25)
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


def sleeved(v): return (at(ARM, v) < at(HIPS, v)) & (np.abs(v[:, 0]) > SHOULDER[0] * .9)


def edges(v, g):
    """How far each point is from the hem or its cuff, in metres."""
    return np.where(sleeved(v), (g['cuff'] - by_arm(v)) * np.linalg.norm(WRIST - ELBOW), v[:, 2] - g['hem'])


def lines(ob, value, keep=None):
    """Where `value`, one number per point, passes 0 on a piece: loops of points for a seam."""
    v = points(ob); c = value(v)
    v2, f = trimmed(v, [tuple(p.vertices) for p in ob.data.polygons], c)
    tmp = new_mesh('tmp', [tuple(p) for p in v2], f); out = []
    for l in open_loops(tmp):
        on = np.abs(value(l)) < .0016
        if keep is not None: on &= keep(l)
        i = np.flatnonzero(~on)
        if len(i): l, on = np.roll(l, -i[0], 0), np.roll(on, -i[0])                        # begins at a gap, or goes all round
        for run in np.split(np.arange(len(l)), np.flatnonzero(np.diff(on.astype(int))) + 1):
            if on[run[0]] and len(run) > 6:
                p = l[run].copy()
                for _ in range(5): p[1:-1] = (p[:-2] + 2 * p[1:-1] + p[2:]) / 4
                out.append((p, not len(i)))
    bpy.data.objects.remove(tmp)
    return out


def settle(ob, over, kind, frames=20):
    """Lets the cloth drop onto the model, a little long at the waist and elbows so that it folds there."""
    g = WORN[kind]; s = bpy.context.scene
    for o in over:
        o.modifiers.new('solid', 'COLLISION'); o.collision.thickness_outer = .003; o.collision.cloth_friction = 12; o.collision.damping = .8
    pins = ob.vertex_groups.new(name='pin'); taut = ob.vertex_groups.new(name='taut')
    v = points(ob); z = v[:, 2]; before = v.copy()
    if 'waist' in g:
        held = smoothstep((z - g['waist'] + .10) / .06); calm = smoothstep((z - .80) / .12)
    else:
        t = by_arm(v); arm = np.abs(v[:, 0]) > np.interp(z, (.80, 1.30), (.215, .195)) * SHOULDER[0] / .202
        calm = np.where(arm, 1 - smoothstep((t - .25) / .5), smoothstep((z - 1.16) / .14))
        held = smoothstep((z - 1.40) / .06) * (np.abs(v[:, 0]) < .17)
        if r := g.get('rib') or g.get('band'): held = np.maximum(held, smoothstep((r - edges(v, g)) / .02 + .5))   # the cloth between gathers on it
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
    solid = np.minimum(np.where((P[..., 2] < WRIST[2] + .01) & (P[..., 0] > WHO['hand']), 9, on_grid('all')), garment('trousers')[0] if 'waist' not in g and kind != 'dress' else 9)
    if 'leg' in g and kind != 'slacks': solid = np.minimum(solid, shoe(.001))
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


# ─── Shoes that aren't sneakers ──────────────────────────────────────────────

DROP = {'arch': .036, 'pump': .036, 'boot': .028, 'tallboot': .028}   # how far below the floor the ball of the foot goes in heels; the app lifts the model by it
HAIRLINE = .0025                     # the grid shoes are cut from
CUT = .210                           # where the bent feet join the body


class Foot:
    """The model's right foot on a grid of its own, and how long and wide it is."""
    def __init__(s, top=.24, ahead=.205, side=0):
        s.lo = np.array([max(.004, ANKLE[0] - .075 - side), ANKLE[1] - ahead, -.022])
        ax = [np.arange(l, h, HAIRLINE) for l, h in zip(s.lo, (ANKLE[0] + .085 + side, ANKLE[1] + .105, top))]
        s.x, s.y, s.z = np.meshgrid(*ax, indexing='ij')
        s.d = s.near(np.stack([s.x, s.y, s.z], -1))
        slab = (s.d < 0) & (s.z > .006) & (s.z < .03)
        ys = ax[1][slab.any((0, 2))]; s.toe, s.heel = ys.min(), ys.max(); s.long = s.heel - s.toe
        i = [np.flatnonzero(slab[:, j].any(1)) for j in range(len(ax[1]))]
        rows = [(y, (ax[0][k[0]] + ax[0][k[-1]]) / 2, (ax[0][k[-1]] - ax[0][k[0]]) / 2) for y, k in zip(ax[1], i) if len(k) > 3]
        rows = np.array(rows); rows[:, 1:] = ndimage.gaussian_filter1d(rows[:, 1:], 4, axis=0, mode='nearest'); s.rows = rows
        s.ball = s.toe + .30 * s.long; s.wide = rows[:, 2].max()

    def near(s, p):
        """Distance to the model, measured finely."""
        q = (p - [-FINE * 4, LO[1], LO[2]]) / FINE
        return ndimage.map_coordinates(MAN['all'], np.moveaxis(q, -1, 0), order=3, mode='nearest')

    def middle(s, y): return np.interp(y, s.rows[:, 0], s.rows[:, 1])

    def last(s, room, tip, point, high, tall=.93):
        """The foot with a shoe's toe before it: how much longer, how pointed (2 is round) and how high over the toes."""
        end = s.toe - tip; t = np.clip((s.ball - s.y) / (s.ball - end), 0, 1.4)
        w = np.maximum((s.wide + room) * np.maximum(1 - t ** point, 0) ** (1 / 1.8), .002)
        h = np.maximum(high * np.sqrt(np.maximum(1 - (t * tall) ** 2.2, 0)), .003)
        box = ((np.abs((s.x - s.middle(np.maximum(s.y, s.toe + .02))) / w) ** 2.3 + (np.abs(s.z) / h) ** 2.3) ** (1 / 2.3) - 1) * np.minimum(w, h)
        box = np.maximum(box, np.maximum(end - s.y, s.y - s.ball - .012))
        # Straight sides down to the sole, where a bare foot is rounded.
        low = np.min(np.where((s.z > .004) & (s.z < .030), s.d, 9), 2, keepdims=True)
        return join(join(s.d - room, np.maximum(low - room, s.z - .020), .008), box, .010)


def pitched(p, foot, angle):
    """Where points of a flat foot go when it stands on its toes: the ankle bends, and the toes stay on the floor."""
    def turn(q, y, z, a):
        c, n = np.cos(a), np.sin(a); dy, dz = q[:, 1] - y, q[:, 2] - z
        return np.stack([q[:, 0], y + dy * c - dz * n, z + dy * n + dz * c], 1)
    toes = smoothstep((foot.ball + .034 - p[:, 1]) / .068)
    p = turn(p, foot.ball, .006, -angle * toes)
    bend = smoothstep((.165 - p[:, 2]) / .115)
    return turn(p, ANKLE[1], ANKLE[2], angle * bend) - [0, .012, 0] * bend[:, None]         # the heel stays under the leg


def slope(foot, sole, drop):
    """The angle that takes the bottom of a shoe `sole` thick down to `drop`."""
    y = np.linspace(foot.toe - .01, foot.heel, 80); p = np.stack([y * 0, y, y * 0 - sole], 1)
    low, high = 0, .8
    for _ in range(30):
        mid = (low + high) / 2
        low, high = (mid, high) if pitched(p, foot, mid)[:, 2].min() > -drop else (low, mid)
    return low


def pair(ob, mat, thick=0, move=None, level=1):
    """A right shoe, moved if need be, and its left one."""
    v = points(ob); f = [tuple(p.vertices) for p in ob.data.polygons]; n = len(v)
    if move: v = move(v)
    bpy.data.objects.remove(ob)
    new = new_mesh('pair', [tuple(p) for p in np.vstack([v, v * [-1, 1, 1]])], f + [tuple(i + n for i in reversed(t)) for t in f])
    if thick: finish(new, mat, thick, level)
    else: new.data.materials.append(mat); smooth(new)
    return new


BOOTS = {'boot': .178, 'tallboot': .425}                 # and where they end


def boots(kind, foot, leather, cut):
    """Plain leather boots on a low heel. They hide the whole foot, so the model's own is left out under them."""
    top_, drop, thick = BOOTS[kind], DROP[kind], .010
    angle = slope(foot, thick, drop); bent = lambda v: pitched(v, foot, angle)
    ax = foot.x[:, 0, 0], foot.y[0, :, 0], foot.z[0, 0]
    rows = []
    for k, z in enumerate(ax[2]):                                      # how wide and deep the leg is, from the ankle up
        i, j = np.nonzero(foot.d[:, :, k] < 0)
        if z > .095: rows.append((z, ax[0][i].min(), ax[0][i].max(), ax[1][j].min(), ax[1][j].max()))
    r = np.array(rows); r[:, 1:] = ndimage.gaussian_filter1d(r[:, 1:], 5, axis=0, mode='nearest')
    for i in range(len(r) - 2, -1, -1): r[i, 4] = max(r[i, 4], r[i + 1, 4] - (r[i + 1, 0] - r[i, 0]) * .22)      # leather does not go in over the heel
    x0, x1, y0, y1 = (np.interp(foot.z, r[:, 0], r[:, k]) for k in (1, 2, 3, 4))
    a, b = (x1 - x0) / 2 + .0042, (y1 - y0) / 2 + .0060
    shaft = ((np.abs((foot.x - (x0 + x1) / 2) / a) ** 2.2 + np.abs((foot.y - (y0 + y1) / 2) / b) ** 2.2) ** (1 / 2.2) - 1) * np.minimum(a, b)
    # Over the toes the leather runs down in one line, without the foot's own bumps.
    L, end = foot.long, foot.toe - .019
    h = np.interp(foot.y, (end, foot.ball, foot.toe + .52 * L), (.046, .056, .092)); w = foot.wide + .005
    ahead = np.clip((foot.ball - foot.y) / (foot.ball - end), 0, 2)
    vamp = ((np.abs((foot.x - foot.middle(np.maximum(foot.y, foot.toe + .02))) / w) ** 2.3 + (np.abs(foot.z) / h) ** 2.3 + ahead ** 2.6) ** (1 / 2.3) - 1) * w
    low = np.min(np.where((foot.z > .004) & (foot.z < .030), foot.d, 9), 2, keepdims=True)                      # straight sides down to the sole
    d = join(foot.d - .005, np.maximum(low - .005, foot.z - .020), .008)
    d = join(join(d, np.maximum(vamp, foot.y - foot.toe - .50 * L), .020), np.maximum(shaft, (.070 - foot.z) * .6), .030)
    d = ndimage.gaussian_filter(d, 2.2, mode='nearest')
    up = pair(cut(np.maximum(d, -.004 - foot.z), 'upper', lambda v: v[:, 2] - top_), leather, .003, move=bent, level=0)
    dark = material('sole', (.030, .025, .022), rough=.6, sheen=0)
    flat = np.min(np.where((foot.z > -.001) & (foot.z < .009), d, 9), 2, keepdims=True)                          # the boot's outline on the floor
    sole = pair(cut(np.maximum(flat - .0012, np.maximum(foot.z - .002, -thick - foot.z)), 'sole'), dark, move=bent)
    # The heel stands straight down from the sloping sole.
    bx = [ax[0], np.arange(ANKLE[1] - .02, foot.heel + .03, HAIRLINE), np.arange(-drop - .008, .03, HAIRLINE)]
    X_, Y_, Z_ = np.meshgrid(*bx, indexing='ij'); c, s = np.cos(angle), np.sin(angle)
    seat = bent(np.stack([ax[1] * 0, ax[1], ax[1] * 0 - .005], 1)); on = np.interp(Y_, seat[:, 1], seat[:, 2])
    y = ANKLE[1] + (Y_ + .012 - ANKLE[1]) * c + (on - ANKLE[2]) * s                                             # where that was before the foot bent
    out = ndimage.map_coordinates(flat[:, :, 0], [(X_ - ax[0][0]) / HAIRLINE, (y - ax[1][0]) / HAIRLINE], order=1, mode='nearest')
    under = np.clip(on - Z_, 0, .03)
    front_ = foot.heel - .30 * foot.long - .012 + under * .25
    heel = np.maximum.reduce([out - .0022 + under * .04, front_ - Y_, -drop - Z_, Z_ - on])
    block = pair(surface(heel.astype(np.float32), 'heel', step=HAIRLINE, lo=np.array([q[0] for q in bx])), dark)
    return [up], [sole, block]


def other_shoes(kind, angle=None, shelf=False):
    """What isn't a sneaker, round the bare foot: what is dyed, and what keeps its colour."""
    foot = Foot(.24 if kind != 'tallboot' else .50, .24 if kind in BOOTS else .205, .03 if kind == 'tallboot' else 0); leather = material('leather', (.80, .80, .80), rough=.42, sheen=0)
    cut = lambda d, name, c=None: surface(d.astype(np.float32), name, c, step=HAIRLINE, lo=foot.lo)
    if kind == 'arch' and angle is not None: bent = lambda v: pitched(v, foot, angle)
    elif kind in ('arch', 'pump'):
        drop = DROP[kind]; angle = slope(foot, .004, drop); bent = lambda v: pitched(v, foot, angle)
    if kind == 'arch':
        skin = material('skin', (.70, .70, .70), rough=.62, sheen=.04)
        return [pair(cut(foot.d, 'foot', lambda v: v[:, 2] - CUT), skin, move=bent)], []
    if kind in BOOTS: return boots(kind, foot, leather, cut)
    if kind == 'sandal':
        if shelf: foot.d = ndimage.gaussian_filter(foot.d, 3.2)                  # no instep to lie over there
        low = np.min(np.where((foot.z > .004) & (foot.z < .030), foot.d, 9), 2, keepdims=True)
        bed = pair(cut(np.maximum(low - .005, np.maximum(foot.z - .010, .001 - foot.z)), 'bed'), material('bed', (.30, .21, .15), rough=.6, sheen=0))
        def band(at_, half, lean):
            return pair(cut(foot.d - .0025, 'band', lambda v: np.maximum.reduce([np.abs(v[:, 1] - lean * (v[:, 2] - .03) - (foot.toe + at_ * foot.long)) - half, .004 - v[:, 2], v[:, 2] - .12])), leather, .003)
        return [band(.30, .075 * foot.long, .25), band(.49 if shelf else .55, .055 * foot.long, -.15)], [bed]
    y0, y1 = foot.toe, foot.heel; L = foot.long
    if kind == 'loafer':
        d = foot.last(.0045, .016, 2.6, .046)
        top_ = ((y0, .15), (y0 + .30 * L, .085), (y0 + .44 * L, .068), (y0 + .64 * L, .056), (y1, .066))
        up = pair(cut(np.maximum(d, .008 - foot.z), 'upper', lambda v: v[:, 2] - np.interp(v[:, 1], *np.array(top_).T)), leather, .003)
        under = .0065 * smoothstep((foot.y - y0 - .36 * L) / .012) * smoothstep((y0 + .68 * L - foot.y) / .004)          # the step before the heel
        sole = pair(cut(np.maximum(d - .003, np.maximum(foot.z - .013, under - .001 - foot.z)), 'sole'), material('sole', (.030, .025, .022), rough=.6, sheen=0))
        return [up], [sole]
    # A low cut one with a pointed toe: flat, or on a heel.
    d = foot.last(.0030, *((.014, 1.9, .034) if kind == 'flat' else (.026, 1.5, .030, .985)))
    top_ = ((y0, .080), (y0 + .24 * L, .046), (y0 + .50 * L, .034), (y0 + .62 * L, .032), (y1 - .02, .046), (y1, .050))
    trim = lambda v: v[:, 2] - np.interp(v[:, 1], *np.array(top_).T)
    if kind == 'flat':
        up = pair(cut(np.maximum(d, .004 - foot.z), 'upper', trim), leather, .0022)
        sole = pair(cut(np.maximum(d - .0012, np.maximum(foot.z - .006, -.001 - foot.z)), 'sole'), material('sole', (.16, .12, .10), rough=.6, sheen=0))
        return [up], [sole]
    up = pair(cut(np.maximum(d, -.004 - foot.z), 'upper', trim), leather, .0022, move=bent)
    # The heel, from under the sloping seat down to the floor.
    y = np.linspace(foot.ball, y1 + .004, 60); seat = bent(np.stack([y * 0, y, y * 0 - .002], 1))
    ax = [np.arange(foot.middle(y1) - .035, foot.middle(y1) + .035, HAIRLINE), np.arange(ANKLE[1] - .06, y1 + .06, HAIRLINE), np.arange(-drop - .01, .06, HAIRLINE)]
    X_, Y_, Z_ = np.meshgrid(*ax, indexing='ij'); back = seat[-1, 1] - .002
    t = np.clip((Z_ + drop) / drop, 0, 1.3) ** 1.6; r = .0070 + .0110 * t; rear = back - .004 - .004 * (1 - t) ** 2
    heel = (((np.abs(X_ - foot.middle(y1)) / r) ** 2.4 + (np.abs(Y_ - rear + r) / r) ** 2.4) ** (1 / 2.4) - 1) * r
    heel = np.maximum(heel, np.maximum(-drop - Z_, Z_ - np.interp(Y_, seat[:, 1], seat[:, 2])))
    block = pair(surface(heel.astype(np.float32), 'heel', step=HAIRLINE, lo=np.array([a[0] for a in ax])), leather)
    return [up, block], []


def shelf_shoes(kind):
    """The same shoes for the shelf, where they are seen from close by: finer edges, and what makes a loafer one."""
    if kind not in ('loafer', 'flat', 'pump'): return other_shoes(kind, shelf=True)
    foot = Foot(ahead=.24); leather = material('leather', (.80, .80, .80), rough=.42, sheen=0); dark = material('sole', (.030, .025, .022), rough=.6, sheen=0)
    cut = lambda d, name, c=None: surface(d.astype(np.float32), name, c, step=HAIRLINE, lo=foot.lo)
    y0, y1, L = foot.toe, foot.heel, foot.long
    tip, blunt, over, room = dict(loafer=(.018, 2.6, .050, .0050), flat=(.018, 2.1, .040, .0035), pump=(.026, 1.75, .037, .0035))[kind]
    thick = .012 if kind == 'loafer' else .004
    move, drop = None, 0
    if kind == 'pump': drop = DROP[kind]; angle = slope(foot, thick, drop); move = lambda v: pitched(v, foot, angle)
    h = np.interp(foot.y, (y0 - tip, foot.ball, y0 + .52 * L), (over * .8, over, over + .034)); w = foot.wide + room
    ahead = np.clip((foot.ball - foot.y) / (foot.ball - y0 + tip), 0, 2)
    toe = ((np.abs((foot.x - foot.middle(np.maximum(foot.y, y0 + .02))) / w) ** 2.3 + (np.abs(foot.z) / h) ** 2.3 + ahead ** blunt) ** (1 / 2.3) - 1) * w
    low = np.min(np.where((foot.z > .004) & (foot.z < .030), foot.d, 9), 2, keepdims=True)
    d = join(foot.d - room, np.maximum(low - room, foot.z - .020), .008)
    d = ndimage.gaussian_filter(join(d, np.maximum(toe, foot.y - y0 - .50 * L), .016), 1.8, mode='nearest')
    rim = dict(loafer=((-.1, .15), (.30, .110), (.40, .082), (.47, .062), (.62, .053), (.85, .056), (1.05, .064)),
               flat=((-.1, .10), (.16, .085), (.24, .050), (.32, .036), (.50, .031), (.75, .036), (1.05, .050)),
               pump=((-.1, .10), (.16, .085), (.24, .050), (.32, .035), (.50, .031), (.75, .040), (1.05, .056)))[kind]
    from scipy.interpolate import PchipInterpolator
    line = PchipInterpolator(*np.array(rim).T); top_ = lambda v: v[:, 2] - line(np.clip((v[:, 1] - y0) / L, -.1, 1.05))
    up = pair(cut(np.maximum(d, -foot.z), 'upper', top_), leather, .0026, move=move)
    flat = np.min(np.where((foot.z > -.001) & (foot.z < .009), d, 9), 2, keepdims=True)
    out = flat - (.0022 if kind == 'loafer' else .0004)
    if kind == 'loafer':
        under = .006 * smoothstep((foot.y - y0 - .36 * L) / .012) * smoothstep((y0 + .68 * L - foot.y) / .004)
        sole = pair(cut(np.maximum(out, np.maximum(foot.z - .002, under - thick - foot.z)), 'sole'), dark)
        near = lambda v: np.interp(v[:, 1], foot.rows[:, 0], foot.rows[:, 1])
        def strip(a, b, high, low_=0):                                                          # leather laid over leather
            return pair(cut(d - .0022, 'strip', lambda v: np.maximum.reduce([v[:, 1] - y0 - b * L, y0 + a * L - v[:, 1], v[:, 2] - high, low_ - v[:, 2], top_(v) + .004])), leather, .0022)
        dye = [up, strip(.395, .485, .12, .006)]
        # The seam round the top of the toes.
        b = tree(up); seam = material('seam', (.42, .42, .42)); m = foot.middle(foot.ball)
        for side in (-1, 1):
            pts = []
            for t in np.linspace(-math.pi / 2, math.pi / 2, 60):
                c, s = math.cos(t), math.sin(t); y = y0 + (.385 - .285 * max(c, 0) ** .7) * L
                hit = b.ray_cast(Vector((side * (foot.middle(y) + (foot.wide - .010) * abs(s) ** .8 * math.copysign(1, s)), y, .2)), Vector((0, 0, -1)))[0]
                if hit: pts.append(np.array(hit) + [0, 0, .0004])
            pts = np.array(pts)
            for _ in range(4): pts[1:-1] = (pts[:-2] + 2 * pts[1:-1] + pts[2:]) / 4
            c = cord('seam', [tuple(p) for p in pts], .0011, seam, closed=False)
            me = bpy.data.meshes.new_from_object(c.evaluated_get(bpy.context.evaluated_depsgraph_get())); bpy.data.objects.remove(c)
            o = bpy.data.objects.new('seam', me); bpy.context.collection.objects.link(o); dye.append(o)
        return dye, [sole]
    sole = pair(cut(np.maximum(out, np.maximum(foot.z - .001, -thick - foot.z)), 'sole'), dark, move=move)
    if kind == 'flat': return [up], [sole]
    # A slim heel that grows out of the whole seat.
    ax = foot.x[:, 0, 0], foot.y[0, :, 0]; bx = [ax[0], np.arange(ANKLE[1] - .03, y1 + .03, HAIRLINE), np.arange(-drop - .008, .03, HAIRLINE)]
    X_, Y_, Z_ = np.meshgrid(*bx, indexing='ij'); c, s = np.cos(angle), np.sin(angle)
    seat = move(np.stack([ax[1] * 0, ax[1], ax[1] * 0 - .002], 1)); on = np.interp(Y_, seat[:, 1], seat[:, 2]); under = np.clip(on - Z_, 0, .05)
    y = ANKLE[1] + (Y_ + .012 - ANKLE[1]) * c + (on - ANKLE[2]) * s
    o = ndimage.map_coordinates(out[:, :, 0], [(X_ - ax[0][0]) / HAIRLINE, (y - ax[1][0]) / HAIRLINE], order=1, mode='nearest')
    slim = .0135 * smoothstep(under / .030)
    heel = np.maximum.reduce([o + slim, y1 - .24 * L - .012 + .018 * smoothstep(under / .026) - Y_, -drop - Z_, Z_ - on])
    return [up, pair(surface(heel.astype(np.float32), 'heel', step=HAIRLINE, lo=np.array([q[0] for q in bx])), leather)], [sole]


def dressed(kind, over):
    """Builds one layer; `over` is what it lies on."""
    g = WORN[kind]; grey = (.80, .80, .80)
    fabric = material('fabric', grey, bump='knit' if g.get('knit') else 'weave')
    rib = material('rib', (.76,) * 3, bump='rib'); shade = material('inner', (.62,) * 3); deep = material('seam', (.38,) * 3)
    metal = material('metal', (.62, .62, .64), rough=.22, sheen=0); dark = material('dark', (.10, .095, .09), rough=.35, sheen=0)
    pearl = material('pearl', (.82, .80, .76), rough=.25, sheen=0)
    if g.get('low'): return other_shoes(kind)
    if g.get('feet'): return shoes(material('canvas', grey, bump='weave'), material('sole', (.86, .85, .82), rough=.5, sheen=0))
    ob = surface(*[(d, kind, c) for d, c in [garment(kind)]][0])
    settle(ob, over, kind)
    if q := g.get('quilt'):
        co = points(ob); t = by_arm(co); arm = np.abs(co[:, 0]) > np.interp(co[:, 2], (.80, 1.30, 1.45), (.225, .205, .19)) * SHOULDER[0] / .202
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
    if 'skirt' in g:
        for z in (g['waist'] - .034, g['waist'] - .003):
            for side in (-1, 1):
                pts = [bvh.ray_cast(Vector((x, side, z)), Vector((0, -side, 0)))[0] for x in np.linspace(-.24, .24, 70)]
                dye.append(cord('band', [p + Vector((0, side * .0015, 0)) for p in pts if p], .0014, shade, closed=False))
        finish(ob, fabric, .0024, 1); return dye, keep
    neck = max(open_loops(ob), key=lambda l: l[:, 2].mean())
    low = g['hem']
    # A jacket done up to the chest: how far each side of the middle its front lies, by height.
    parted = 0
    if o := g.get('opens'):
        end, half_ = o; top_ = g['neck'][1]
        lip = lambda z: half_ * np.clip((np.asarray(z) - end) / (top_ - end), 0, 1.6) ** .9
        parted = math.asin(min(1, half_ * .98 / np.abs(neck[:, 0]).max())); opened = lambda v: np.where(v[:, 1] < 0, np.minimum(lip(v[:, 2]) - np.abs(v[:, 0]), v[:, 2] - end), -1)
    def seam(value, keep=None):
        for p, loop in lines(ob, value, keep): dye.append(cord('seam', p, .0019, deep, closed=loop))
    if b := g.get('band'):                                             # sewn like a jean jacket: waistband, cuffs, yoke, two seams down from each pocket
        seam(lambda v: b - edges(v, g))
        cap_ = SHOULDER[0] * .90
        seam(lambda v: np.abs(v[:, 0]) - cap_ - .16 * np.clip(1.36 - v[:, 2], 0, 1) ** 1.6, lambda v: v[:, 2] > 1.305)
        yoke = lambda v: 1.335 - v[:, 2] - np.where(v[:, 1] > 0, .015, 0)
        inside_ = lambda v: (np.abs(v[:, 0]) < cap_ - .002) & (np.abs(v[:, 0]) > np.where(v[:, 1] < 0, .016, -1))
        seam(yoke, inside_)
        for x0, x1 in ((.052, .040), (.125, .098)):
            seam(lambda v: np.abs(v[:, 0]) - (x1 + (x0 - x1) * (v[:, 2] - low) / (1.30 - low)), lambda v: (v[:, 1] < 0) & (v[:, 2] < 1.335) & (v[:, 2] > low + b))
        seam(lambda v: np.abs(v[:, 0]) - (.060 + .060 * (v[:, 2] - low) / (1.32 - low)), lambda v: (v[:, 1] > .02) & (v[:, 2] < 1.32) & (v[:, 2] > low + b))
        for sx in (-1, 1):
            p = sheet('flap', bvh, [(sx * .0885 - .040, sx * .0885 + .040, z) for z in np.linspace(1.292, 1.337, 8)], 14, .004); finish(p, fabric, .004); dye.append(p)
            if q := front(bvh, sx * .0885, 1.302, .010): button(q, .0055, metal)
    if t := g.get('trim'): dye.append(cord('neck', relax(resample(neck, 120)[0], 5), t, rib))
    if h := g.get('stand'):
        ring, at, c = resample(relax(neck, 6), 96); k = np.abs(at) > max(.10, parted); ring, at = ring[k], at[k]
        ring = ring[np.argsort(np.where(at < 0, at + 2 * math.pi, at))]; rows = []                 # open in front, whole at the back
        for t in np.linspace(-.18 if parted else 0, 1, 6 if parted else 5):
            r = ring.copy(); r[:, 2] += h * t; r[:, :2] = c[:2] + (ring[:, :2] - c[:2]) * (1 - .10 * t); rows.append(r)
        if parted: keep += [cord('zip', [r[i] for r in rows[1:]], .0032, dark, closed=False) for i in (0, -1)]
        p = ring_surface('stand', rows, closed=False); finish(p, fabric, .012 if g.get('quilt') else .003, 2); dye.append(p)
    if g.get('collar'):
        ring, at, c = resample(relax(neck, 6), 120); k = np.abs(at) > max(.07, parted); ring, at = ring[k], at[k]
        o = np.argsort(np.where(at < 0, at + 2 * math.pi, at)); ring, at = ring[o], at[o]
        f = (1 + np.cos((np.abs(at) - parted) * math.pi / (math.pi - parted))) / 2; out = ring[:, :2] - c[:2]; out /= np.linalg.norm(out, axis=1)[:, None]; tip = f ** 6; rows = []
        for t in np.linspace(0, 1, 4):
            r = ring.copy(); r[:, 2] += .032 * t * (1 - .35 * f); rows.append(r)
        for t in np.linspace(.12, 1, 6):
            r = rows[3].copy(); r[:, :2] += out * ((.010 + .016 * t + .014 * tip * t)[:, None])
            r[:, 2] += .006 * math.sin(min(1, t * 3) * math.pi / 2) - (.036 + .030 * tip) * t; r[:, 0] += np.sign(ring[:, 0]) * .020 * tip * t; rows.append(r)
        if parted:                                                     # its fold is sewn shut near the ends, or you see through under it
            for i in (5, -6):
                end_ = new_mesh('end', [tuple(r[i]) for r in rows] + [tuple(rows[0][i] - [0, 0, .03]), tuple(rows[-1][i] - [0, 0, .02])], [(*range(len(rows)), len(rows) + 1, len(rows))])
                end_.data.materials.append(shade); dye.append(end_)
            r = rows[0].copy(); r[:, :2] += out * .011; r[:, 2] -= .013; rows.insert(0, r)          # and starts under the cloth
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
        p = sheet('pouch', bvh, edge, 26, .003); finish(p, fabric, .003, 1); dye.append(p)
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
        lap = g.get('lapel'); z0, z1 = (1.115, 1.115 - .11 * (n - 1)) if lap else (end - .012, low + .022) if parted else (1.40, low + .06 if kind == 'shirt' else 1.18)
        if not lap:
            p = sheet('placket', bvh, [(-.014, .014, z) for z in np.linspace(end - .001 if parted else 1.425, low + .004 if kind == 'shirt' or parted else 1.15, 50)], 5, .003); finish(p, fabric, .003); dye.append(p)
        for z in np.linspace(z0, z1, n):
            if q := front(bvh, .010 if lap else 0, z, .005): button(q, .009 if lap else .0075 if parted else .0055, dark if lap else metal if parted else pearl)
    if g.get('zip'):
        path = [p for p in (front(bvh, 0, z, .004) for z in np.linspace(end if parted else 1.43, low + .01, 60)) if p]
        if parted:                                                     # runs smoothly, over its tape, and up both sides of the opening
            keep.append(cord('tape', [p + Vector((0, .003, 0)) for p in path], .0042, dark, closed=False))
            ys = np.array([p.y for p in path]); ys = np.convolve(np.pad(ys, 12, 'edge'), np.ones(25) / 25, 'valid'); path = [Vector((0, float(np.clip(y, p.y - .006, p.y + .001)), p.z)) for y, p in zip(ys, path)]
            for sx in (-1, 1):
                up = [front(bvh, sx * float(lip(z)), z, .003) for z in np.linspace(end, neck[np.argmin(np.abs(neck[:, 0] - sx * half_) + (neck[:, 1] > 0)), 2] + .002, 24)]
                keep.append(cord('zip', [p for p in up if p], .0032, dark, closed=False))
            keep.append(cord('pull', [path[0] + Vector((0, -.004, .002)), path[0] + Vector((0, -.006, -.020))], .0034, metal, closed=False))
        keep.append(cord('zip', path, .0042, dark, closed=False))
    if g.get('lapel') or parted:                                                 # open at the chest, so what is under it shows
        v = points(ob); v, f = trimmed(v, [tuple(p.vertices) for p in ob.data.polygons], opened(v))
        ob.data = bpy.data.meshes.new('open'); ob.data.from_pydata([tuple(p) for p in v], [], [tuple(int(i) for i in t) for t in f]); tidy(ob)
    if r := g.get('rib'):
        co = points(ob); e = edges(co, g); wrist = sleeved(co)
        round_ = np.where(wrist, np.arctan2(np.abs(co[:, 0]) - WRIST[0], -(co[:, 1] - WRIST[1])) * .040, np.arctan2(co[:, 0], -co[:, 1]) * .165)
        mask(ob, 'rib', np.clip((r - e) / .006 + .5, 0, 1)); mask(ob, 'across', round_ * .8); ribbed(fabric)
    finish(ob, fabric, .0024, 1)
    return dye, keep


def studio(scale, below=0):
    s = bpy.context.scene
    s.render.engine = 'CYCLES'; s.cycles.device = 'CPU'; s.cycles.use_denoising = True; s.cycles.max_bounces = 5
    s.render.film_transparent = True; s.render.use_persistent_data = True
    s.render.resolution_x, s.render.resolution_y = round(WIDE * 560), round(TALL * 560) + below; s.render.resolution_percentage = int(100 * scale)
    s.view_settings.view_transform = 'Standard'
    s.world = s.world or bpy.data.worlds.new('w'); s.world.use_nodes = True
    bg = s.world.node_tree.nodes['Background']; bg.inputs[0].default_value = (1, .985, .965, 1); bg.inputs[1].default_value = .36
    def area(loc, size, power):
        d = bpy.data.lights.new('a', 'AREA'); d.size = size; d.energy = power; d.color = (1, .97, .93)
        o = bpy.data.objects.new('a', d); o.location = loc
        o.rotation_euler = (Vector((0, 0, 1)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); bpy.context.collection.objects.link(o)
    area((-2.4, -2.2, 3.0), 1.2, 120); area((2.6, -2.2, 1.5), 2.2, 24); area((.4, 2.2, 2.6), 1.4, 50)
    cam = bpy.data.cameras.new('c'); cam.lens = 85; cam.sensor_fit = 'VERTICAL'
    more = 1 + below / round(TALL * 560); cam.sensor_height = 24 * more; cam.shift_y = (1 / more - 1) / 2
    o = bpy.data.objects.new('c', cam); bpy.context.collection.objects.link(o)
    o.location = (0, -TALL / 2 / (12 / 85), TALL / 2 - .03); o.rotation_euler = (math.pi / 2, 0, 0); s.camera = o


def model(rough=False, above=0):
    d = MAN['all'][4:]; d = np.concatenate([d[:0:-1], d]); n = MAN['all'].shape[0] - 4
    if rough: return surface(np.where((P[..., 2] < WRIST[2] + .01) & (P[..., 0] > WHO['hand']), 9, on_grid('all')).astype(np.float32), 'body')
    lo = np.array([-(n - 1) * FINE, LO[1], LO[2]])
    ob = surface(d, 'body', (lambda v: above - v[:, 2]) if above else None, step=FINE, lo=lo)
    ob.data.materials.append(material('skin', (.70, .70, .70), rough=.62, sheen=.04)); smooth(ob)
    return ob


def base():
    """The plain fitted top and shorts a figure always has on. They end well inside every piece of clothing."""
    d = MAN['all'][4:]; d = np.concatenate([d[:0:-1], d]); n = MAN['all'].shape[0] - 4
    lo = np.array([-(n - 1) * FINE, LO[1], LO[2]]); w = SHOULDER[0]
    def cut(v):
        x, y, z = np.abs(v[:, 0]), v[:, 1], v[:, 2]
        deep = np.where(y < -.02, 1.345, 1.40)                                                 # the neck, lower in front
        neck = z - deep - np.clip((x / (w * .60)) ** 5, 0, 4) * .10
        hole = np.where(z > 1.20, x - np.interp(z, (1.20, 1.27, 1.34, 1.46), (w * 1.05, w * .90, w * .76, w * .74)), -1)
        side = np.where((z > .95) & (z <= 1.30), at(TRUNK, v) - at(ARM, v), -1)                # not the arms
        hand = np.where(z <= .95, x - WHO['hand'], -1)
        return np.maximum.reduce([neck, hole, side, hand, .775 - z])
    ob = surface(d - .0022, 'base', cut, step=FINE, lo=lo)
    ob.data.materials.append(material('jersey', (.60, .58, .555), bump='weave')); smooth(ob)
    return ob


def plain(ob):
    """The same shape as a bare mesh: curves and modifiers cost Cycles gigabytes."""
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    new = bpy.data.objects.new(ob.name, me); new.matrix_world = ob.matrix_world; bpy.context.collection.objects.link(new)
    bpy.data.objects.remove(ob); return new


def window(obs):
    """Renders only the part of the picture these stand in; the rest stays empty."""
    s = bpy.context.scene; bpy.context.view_layer.update(); at_ = []
    for o in obs:
        co = np.empty(len(o.data.vertices) * 3, np.float32); o.data.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
        m = np.array(o.matrix_world); co = co @ m[:3, :3].T + m[:3, 3]
        cam = np.array(s.camera.matrix_world.inverted()); co = co @ cam[:3, :3].T + cam[:3, 3]
        f = 85 / s.camera.data.sensor_height
        at_.append(np.stack([co[:, 0] / -co[:, 2] * f * s.render.resolution_y / s.render.resolution_x + .5, co[:, 1] / -co[:, 2] * f + .5 - s.camera.data.shift_y], 1))
    at_ = np.concatenate(at_); lo, hi = at_.min(0) - .012, at_.max(0) + .012
    s.render.use_border = True; s.render.use_crop_to_border = False
    s.render.border_min_x, s.render.border_min_y = (float(v) for v in np.clip(lo, 0, 1)); s.render.border_max_x, s.render.border_max_y = (float(v) for v in np.clip(hi, 0, 1))


# Simple hair, as on a shop model: where it starts on the face (how far back, how high) and how thick it is.
HAIR = {
    'short': dict(line=((-.150, 1.752), (-.105, 1.744), (-.078, 1.722), (-.064, 1.690), (-.056, 1.662), (-.044, 1.660), (-.034, 1.694), (-.018, 1.704), (.000, 1.690), (.012, 1.645), (.024, 1.606), (.080, 1.600)), side=.009, top=.022),
    'hair': dict(line=((-.150, 1.756), (-.105, 1.748), (-.080, 1.722), (-.062, 1.694), (-.048, 1.680), (-.036, 1.698), (-.018, 1.706), (.000, 1.690), (.012, 1.650), (.024, 1.618), (.080, 1.606)), side=.010, top=.017, bun=True),
    'long': dict(line=((-.150, 1.758), (-.105, 1.750), (-.080, 1.724), (-.064, 1.690), (-.054, 1.640), (-.046, 1.610), (.080, 1.600)), side=.014, top=.018, fall=1.405),
}


def hair(kind):
    g = HAIR[kind]; a = MAN['all'][4:]; n = a.shape[0]; cut_ = round((1.38 - LO[2]) / FINE)
    ax = [np.arange(n) * FINE, LO[1] + np.arange(a.shape[1]) * FINE, LO[2] + np.arange(cut_, a.shape[2]) * FINE]
    x, y, z = np.meshgrid(*ax, indexing='ij'); d = a[..., cut_:]
    edge = np.interp(y, *np.array(g['line']).T)
    top_ = smoothstep((z - 1.68) / .07); in_ = .28 + .72 * smoothstep((z - edge) / .030)       # thin where it starts
    comb = np.sin(np.arctan2(x, 1.80 - z + .10) * 60 + 8 * np.sin(y * 24)) * .6 + np.sin(np.arctan2(x, 1.80 - z + .10) * 27 + y * 40) * .4
    d = np.maximum(d - ((g['side'] + (g['top'] - g['side']) * top_) * in_ + .0011 * comb), (edge - z) * .8)
    if low := g.get('fall'):                                           # down the back, to the shoulders
        half = np.interp(z, (low, 1.56, 1.66, 1.72), (.096, .088, .088, .070)); deep = np.interp(z, (low, 1.50, 1.58, 1.66), (.020, .030, .046, .060))
        mid = np.interp(z, (low, 1.45, 1.52, 1.58, 1.66), (.094, .088, .058, .034, .016))
        fell = (((x / half) ** 2.6 + (np.abs(y - mid) / deep) ** 2.6) ** (1 / 2.6) - 1) * deep - .0013 * np.sin(x * 300 + 4 * np.sin(z * 20))
        fell = np.maximum(fell, np.maximum(z - 1.70, low + .022 * (x / .09) ** 2 - z))
        d = join(d, fell, .022)
    if g.get('bun'):
        d = join(d, np.sqrt((x / 1.2) ** 2 + ((y - .094) / .95) ** 2 + (z - 1.675) ** 2) - .031 - .0010 * np.sin(np.arctan2(z - 1.675, x) * 5 + y * 160), .006)
    d = ndimage.gaussian_filter(np.concatenate([d[:0:-1], d]).astype(np.float32), .8)
    ob = surface(d, kind, step=FINE, lo=np.array([-(n - 1) * FINE, LO[1], LO[2] + cut_ * FINE]))
    ob.data.materials.append(material('hair', (.60, .60, .60), rough=.5, sheen=.12)); smooth(ob)
    return ob


def measure(out):
    """How wide the model is, height by height, so the app can bend it and its clothes alike: height, half width,
    front, back, and where the arm starts and ends (0 when there is none)."""
    rows = []
    for z in np.arange(.02, 1.80, .04):
        k = round((z - LO[2]) / STEP); i, j = np.nonzero(HIPS[:, :, k] < 0); a = np.nonzero(ARM[:, :, k] < 0)[0]
        if len(i) < 2: continue
        x = P[:, 0, 0, 0]; y = P[0, :, 0, 1]
        rows.append([round(float(v), 3) for v in (LO[2] + k * STEP, x[i].max() + STEP / 2, y[j].min() - STEP / 2, y[j].max() + STEP / 2,
                                                  *((x[a].min(), x[a].max()) if len(a) else (0, 0)))])
    json.dump(rows, open(os.path.join(out, WHO['prefix'] + 'outline.json'), 'w'))


def show(kinds, out, turns, only, scale):
    os.makedirs(out, exist_ok=True)
    for kind in kinds:
        bpy.ops.wm.read_factory_settings(use_empty=True); studio(scale, BELOW if kind in DROP else 0)
        man = model(); behind = [man]
        if kind == 'body': dye, keep, behind = [man], [base()], []; measure(out)
        elif kind in HAIR: dye, keep = [hair(kind)], []
        elif kind == 'arch': dye, keep = other_shoes(kind); behind = [model(above=CUT)]; bpy.data.objects.remove(man)
        elif kind in DROP:
            dye, keep = other_shoes(kind); behind = other_shoes('arch', slope(Foot(), .010, DROP[kind]) if kind in BOOTS else None)[0] + [model(above=CUT)]; bpy.data.objects.remove(man)
        else:
            rough = [model(rough=True)]
            if kind not in ('sneaker', 'trousers', 'slacks', 'shorts', 'skirt', 'dress') and not WORN[kind].get('low'):   # arms go behind trousers too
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
        dye, keep, behind = ([plain(o) for o in part] for part in (dye, keep, behind))
        root = bpy.data.objects.new('root', None); bpy.context.collection.objects.link(root)
        for o in dye + keep + behind: o.parent = root
        for i in range(turns):
            if only and i not in only: continue
            root.rotation_euler[2] = 2 * math.pi * i / turns
            for part, mine, other in (('cloth', dye, keep), ('hard', keep, dye)):
                f = os.path.join(out, f'{WHO["prefix"]}{kind}_{part}_{i:02d}.png')
                if not mine or os.path.exists(f): continue                       # a stopped run goes on where it was
                window(mine)
                s.cycles.samples = 12 if part == 'cloth' or kind == 'body' else 6
                for o in mine: o.is_holdout = False
                for o in other + behind: o.is_holdout = True
                s.render.filepath = f + '.part.png'; bpy.ops.render.render(write_still=True); os.replace(f + '.part.png', f)
        print('done', kind, flush=True)


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('kinds', nargs='*'); a.add_argument('--out', default='out'); a.add_argument('--turns', type=int, default=24)
    a.add_argument('--figure', default='neutral', choices=list(FIGURES)); a.add_argument('--only', default=''); a.add_argument('--scale', type=float, default=1)
    o = a.parse_args()
    show(o.kinds or list(WORN) + {'woman': ['hair', 'long'], 'man': ['short']}.get(FIGURE, []), os.path.abspath(o.out), o.turns, {int(x) for x in o.only.split(',')} if o.only else None, o.scale)
