"""Packs the renders for the app.

    python pack.py CLOTHES MODEL ../../assets/showroom [KIND KIND ...]

With kinds named, only those are packed and everything else stays as it is.
CLOTHES is what garments.py and room.py wrote, MODEL what worn.py wrote.

Each kind of piece becomes one file: its turn as WebP pictures one after the
other, cropped to what they show. `showroom.json` says where each one is and
where it goes. Three layers per step: `cloth` (grey, dyed by the app), `hard`
(hanger, buttons, zips) and `shadow` (what it throws on the wall, tiny).
Layers for a model are called `on_<kind>` (neutral), `w_<kind>` (woman) and
`m_<kind>` (man); only a body throws a shadow. `outlines` in the json says how
wide and deep each model is at every height, so the app can bend it.
"""
import io, json, os, sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))


def sizes():
    """Picture sizes in metres, read without starting Blender."""
    import re
    text = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'garments.py')).read()
    block = text[text.index('PIECES = {'):text.index('\n}\n', text.index('PIECES = {'))]
    return {k: (float(w), float(h)) for k, w, h in re.findall(r"^    '(\w+)': dict\(.*?size=\(([\d.]+), ([\d.]+)\)", block, re.M)
            } | {k: (float(w), float(h)) for k, w, h in re.findall(r"^    '(\w+)': dict\(body\(\(([\d.]+), ([\d.]+)\)", block, re.M)}


def unpoked(im):
    """Rubs out specks of the hanger's wood that show through the shoulders."""
    a = np.asarray(im).copy()
    spots, n = ndimage.label(a[..., 3] > 6)
    for i, at in enumerate(ndimage.find_objects(spots), 1):
        here = spots[at] == i
        if here.sum() < 400:
            r, _, b = (np.average(a[at][..., c][here], weights=a[at][..., 3][here]) for c in range(3))
            if r - b > 30: a[at][..., 3][here] = 0
    return Image.fromarray(a)


def met(im, body):
    """Where a hand or arm lies over clothing, or a sole meets its shoe, both edges are soft, and the wall would
    shine through between them. There the clothing is made whole, up to under the edge of the other."""
    a = np.asarray(im).copy(); c = a[..., 3].astype(int)
    a[..., 3][(c > 12) & (c < 255) & (body > 0) & (c + body > 215)] = 255
    return Image.fromarray(a)


def webp(im, q):
    o = io.BytesIO(); im.save(o, 'WEBP', quality=q, method=6, alpha_quality=85); return o.getvalue()


FIGURES = {'on_': [], 'w_': ['hair', 'long'], 'm_': ['short']}               # and the hair each can have
worn = lambda kind: kind.startswith(tuple(FIGURES))


def model_sizes():
    import re
    text = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'worn.py')).read()
    size = tuple(float(v) for v in re.search(r'^WIDE, TALL = ([\d.]+), ([\d.]+)', text, re.M).groups())
    block = text[text.index('WORN = {'):text.index('\n}\n', text.index('WORN = {'))]
    kinds = re.findall(r"^    '(\w+)': dict\(", block, re.M)
    return {f + k: size for f, hair in FIGURES.items() for k in kinds + hair}


def below():
    import re
    return int(re.search(r'^BELOW = (\d+)', open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'worn.py')).read(), re.M).group(1))


HEELED = ('_arch', '_pump', '_boot', '_tallboot')                            # these go on below the picture
SOLED = {'sneaker', 'loafer', 'sandal', 'flat', 'pump', 'boot', 'tallboot'} | {f + k for f in FIGURES for k in ('boot', 'tallboot')}

HEMS = {'zipup': .532, 'denim': .532, 'jacket': .562}                       # done up jackets, and how far down their hems are
LONG = {'blazer': .516, 'coat': .516}                                       # and where a longer one's cuffs begin: `_closed` in garment3d.dart


def edge(alpha, body, hem, long=False):
    """How wide a jacket is, so that the app can keep what is under it from sticking out beside it: the height it
    starts at, left and right of its hem without the sleeves, then left and right for every two hundredths of the
    picture's height from its collar down to where it is closed. All as parts of the picture. A long one is cut
    off at its cuffs instead, sleeves and all."""
    a = np.asarray(alpha) > 60; h, w = a.shape
    top = int(a.any(1).argmax())
    y = round(hem * h)
    if long:
        sides = [np.flatnonzero(a[y])]
    else:
        # The hand in front of the hem has left a hole in it.
        runs, _ = ndimage.label((np.asarray(alpha)[y] > 20) | (body[y] > 20)); sides = [np.flatnonzero(runs == runs[w // 2])]
    for y in np.arange(top, (.4 if long else .33) * h, h / 200): sides.append(np.flatnonzero(a[round(y)]))
    return [round(top / h, 4)] + [round(float(v), 3) for x in sides for v in (x[0] / w + .002, x[-1] / w - .002)]


def pack(clothes, model, out, *only):
    os.makedirs(out, exist_ok=True)
    book = json.load(open(os.path.join(out, 'showroom.json'))) if only else {'rail': .035}
    pieces = book.setdefault('pieces', {})
    for kind, size in (sizes() | model_sizes()).items():
        if only and kind not in only: continue
        src = model if worn(kind) else clothes
        blob, steps, edges = bytearray(), [], []
        for i in range(24):
            step = {}
            alpha = None
            for part in ('cloth', 'hard'):
                f = os.path.join(src, f'{kind}_{part}_{i:02d}.png')
                if not os.path.exists(f): continue
                im = Image.open(f).convert('RGBA')
                if part == 'hard' and not worn(kind): im = unpoked(im)
                if part == 'cloth' and worn(kind) and not kind.endswith(('_body', *HEELED)):
                    skin = [os.path.join(src, f"{kind.split('_')[0]}_body_{p}_{i:02d}.png") for p in ('cloth', 'hard')]
                    if all(map(os.path.exists, skin)):
                        body = np.max([np.asarray(Image.open(s).convert('RGBA'))[..., 3] for s in skin], 0).astype(int)
                        im = met(im, body)
                sole = os.path.join(src, f'{kind}_hard_{i:02d}.png')
                if part == 'cloth' and kind in SOLED and os.path.exists(sole):
                    im = met(im, np.asarray(Image.open(sole).convert('RGBA'))[..., 3].astype(int))
                full = im.size
                if kind.endswith(HEELED): full = im.width, im.height - below()
                a = im.getchannel('A')
                alpha = a if alpha is None else Image.fromarray(np.maximum(np.asarray(alpha), np.asarray(a)))
                box = a.point(lambda v: 255 if v > 6 else 0).getbbox()
                if not box: continue
                data = webp(im.crop(box), 80 if part == 'cloth' and not worn(kind) else 84)
                step[part] = [len(blob), len(data)] + [round(v / full[k % 2], 4) for k, v in enumerate(box)]
                blob += data
            if alpha is None: break
            if worn(kind) and not kind.endswith('_body'):
                if (k := kind.split('_')[1]) in HEMS | LONG: edges.append(edge(alpha, body, (HEMS | LONG)[k], k in LONG))
                steps.append(step); continue
            small = alpha.resize((round(size[0] * 90), round(size[1] * 90)), Image.LANCZOS)
            pad = 12
            wide = Image.new('L', (small.width + 2 * pad, small.height + 2 * pad)); wide.paste(small, (pad, pad))
            wide = wide.filter(ImageFilter.GaussianBlur(4.5))
            shade = Image.merge('RGBA', [Image.new('L', wide.size, v) for v in (58, 44, 34)] + [wide])
            data = webp(shade, 40)
            step['shadow'] = [len(blob), len(data), round(-pad / small.width, 4), round(-pad / small.height, 4), round(1 + pad / small.width, 4), round(1 + pad / small.height, 4)]
            blob += data
            steps.append(step)
        if len(steps) < 24:
            print('not finished:', kind, len(steps)); continue
        open(os.path.join(out, kind + '.bin'), 'wb').write(blob)
        pieces[kind] = {'size': size, 'steps': steps} | ({'edges': edges} if edges else {})
        print(kind, len(blob) // 1024, 'KB')
    if not only: book = book | {'outlines': {p: json.load(open(f)) for p in FIGURES if os.path.exists(f := os.path.join(model, p + 'outline.json'))}, 'pieces': pieces}
    json.dump(book, open(os.path.join(out, 'showroom.json'), 'w'), separators=(',', ':'))


CANVAS = np.array([245, 242, 237.])


def room(src, out):
    f = os.path.join(src, 'room.png')
    if not os.path.exists(f): return
    soft = np.asarray(Image.open(f).convert('RGB')).astype(float)
    h, w, _ = soft.shape
    # The render is a touch grey: bring the lit wall up to the app's own white.
    soft = np.clip(soft * (CANVAS / soft[h // 8:h // 3, w // 4:-w // 4].mean((0, 1))), 0, 255)
    # Sunlight through a window with six panes, low from the left, falling at a slant.
    big = Image.new('L', (w, h)); d = ImageDraw.Draw(big)
    ox, oy, right, down = w * .30, h * .055, np.array([w * .44, h * .115]), np.array([w * -.03, h * .56])
    at = lambda u, v: tuple(np.array([ox, oy]) + right * u + down * v)
    for u0, u1 in ((0, .485), (.515, 1)):
        for v0, v1 in ((0, .47), (.495, .735), (.76, 1)):
            d.polygon([at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)], fill=255)
    sun = np.asarray(big.filter(ImageFilter.GaussianBlur(w * .016))).astype(float) / 255
    floor = np.argmax(np.abs(np.diff(soft[:, w // 2].mean(1)[int(h * .85):]))) + int(h * .85)
    sun[floor:] = 0
    lit = soft * np.array([.972, .962, .95])
    lit = lit + sun[..., None] * (np.array([255, 249, 236]) * (soft / CANVAS) - lit) * .75
    # The floor melts into the page below it.
    fade = np.clip((h * .998 - np.arange(h)) / (h * .06), 0, 1); fade = fade * fade * (3 - 2 * fade)
    alpha = np.repeat((fade * 255)[:, None, None], w, 1)
    grain = np.random.default_rng(1).normal(0, 1.1, (h, w, 1))                 # keeps the soft light from showing steps
    for name, im in (('sun', lit + grain), ('soft', soft + grain)):
        Image.fromarray(np.concatenate([np.clip(im, 0, 255), alpha], 2).astype('uint8'), 'RGBA').save(os.path.join(out, f'room_{name}.webp'), quality=90, method=6)


if __name__ == '__main__':
    os.makedirs(sys.argv[3], exist_ok=True)
    if len(sys.argv) < 5: room(sys.argv[1], sys.argv[3])
    pack(*sys.argv[1:])
