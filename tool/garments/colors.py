"""How often the app names the color of a piece as a person would. See README.md.

    python colors.py score OUT [tune|held]   # OUT of read_test.dart
    python colors.py fit OUT                 # the numbers of `garmentColours`

colors.json says, for each photo, which finds are the piece it is about, then the
name a person gave its color and other names that are fair.
"""
import json, re, sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).parent
SERVICES = HERE.parent.parent / 'lib/services'


def pieces(out, part):
    """Each labeled photo's find and the names that count as right, the best first."""
    found = json.loads((out / 'found.json').read_text())
    for photo, types, names in json.loads((HERE / 'colors.json').read_text())[part]:
        if photo not in found:
            print('not in', out, photo)
            continue
        all, types = found[photo]['found'], types.split('|')
        yield next((f for f in all if f['type'] in types or f['kind'] in types), all[0] if all else None), names.split('|'), photo


def score(out, part):
    rows = [(photo[:5] in ('photo', 'premi'), f, names) for f, names, photo in pieces(out, part)]
    for what, some in (('own photos', [r for r in rows if not r[0]]), ('library', [r for r in rows if r[0]]), ('all', rows)):
        got = [f and f['colour'] for _, f, _ in some]
        best = sum(g == names[0] for g, (_, _, names) in zip(got, some))
        fair = sum(g in names for g, (_, _, names) in zip(got, some))
        print(f'{part} {what}: best name {best} of {len(some)} ({best / len(some):.1%}), a fair one {fair} ({fair / len(some):.1%})')
    asked = [(f, names) for _, f, names in rows if f and f.get('maybe')]
    sure = [(f, names) for _, f, names in rows if f and not f.get('maybe')]
    print(f'asks about {len(asked)} of {len(rows)}; a fair name is among the choices for {sum(bool(set(f["maybe"]) & set(n)) for f, n in asked)}')
    print(f'when it does not ask, {sum(f["colour"] in n for f, n in sure)} of {len(sure)} are fair')
    print(Counter((f['colour'], n[0]) for _, f, n in rows if f and f['colour'] not in n).most_common(12))


def fit(out):
    import numpy as np
    from PIL import Image

    def lab(rgb):
        c = np.asarray(rgb, float) / 255
        c = np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
        x = c @ np.array([[.4124, .3576, .1805], [.2126, .7152, .0722], [.0193, .1192, .9505]]).T / [.95047, 1, 1.08883]
        f = np.where(x > .008856, np.cbrt(x), 7.787 * x + 16 / 116)
        return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)

    names = re.findall(r"^  GarmentColour\('([^']*)'", (SERVICES / 'garment_kinds.dart').read_text(), re.M)
    rgb = lambda h: [int(h[i:i + 2], 16) for i in (0, 2, 4)]
    swatch = {n.capitalize(): rgb(h) for n, h in re.findall(r"'(\w+)': \(Color\(0xFF(\w{6})\)", (SERVICES / 'color_harmony.dart').read_text())}
    swatch |= {n: rgb(h) for n, h in re.findall(r"StyleColor\(\s*'([^']*)',\s*Color\(0xFF(\w{6})\)", (SERVICES / 'style_rules.dart').read_text())}
    # Cloth in a photo is about this much darker and duller than its swatch. It
    # counts as much as 16 photos, because some colors have only a few.
    start = lab([swatch[n] for n in names]) * [.86, .72, .68] + [2, 0, 0]

    middles, counts = [], []
    for f, right, _ in pieces(out, 'tune'):
        if not f:
            continue
        p = np.asarray(Image.open(out / f['file']).convert('RGB')).reshape(-1, 3)
        middles.append(np.median(lab(p[p.min(1) <= 243]), 0))
        # The best name counts whole, the others share a half.
        counts.append([1 if n == right[0] else .5 / (len(right) - 1) if n in right else 0 for n in names])
    counts = np.array(counts)
    n = counts.sum(0)
    seen = (counts.T @ np.array(middles) + 16 * start) / (n + 16)[:, None]
    # Less than the counts say, so a common color doesn't swallow its neighbors.
    common = .7 * np.log((n + 1) / (n + 1).max())
    for name, (l, a, b), c in zip(names, seen, common):
        print(f"{name}: ({l:.0f}, {a:.0f}, {b:.0f}), {c:.1f}")


if __name__ == '__main__':
    out = Path(sys.argv[2])
    fit(out) if sys.argv[1] == 'fit' else score(out, sys.argv[3] if len(sys.argv) > 3 else 'tune')
