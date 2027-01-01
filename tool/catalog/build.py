"""Puts the outfit collection together.

    python3 tool/catalog/build.py            # writes the bundled copy and the migration
    python3 tool/catalog/build.py --report   # also prints what it made, to read through

Reads garments.txt and traditions.txt. Modern looks are every mix that passes
the rules in `fits_together`, thinned out so that no two are nearly the same.
Traditional looks are written by hand. The same input always gives the same output.
"""
import argparse, collections, colorsys, functools, hashlib, itertools, json, pathlib, random, re, sys

HERE = pathlib.Path(__file__).parent
ROOT = HERE.parent.parent

# Raise this whenever the data changes, or phones keep the copy they have.
VERSION = 2

COLORS = dict(
    NA='Navy', CH='Charcoal', BK='Black', WH='White', PB='Powder blue', CO='Cobalt', EM='Emerald', LA='Lavender', PL='Plum',
    RO='Rose', BU='Burgundy', TE='Teal', SA='Sage', ST='Stone', CR='Cream', CA='Camel', OL='Olive', BR='Chocolate',
    MU='Mustard', RU='Rust', CL='Coral')
OCCASIONS = dict(e='everyday', o='office', f='formal', c='college', d='date', p='party', w='wedding', v='festival', g='workout',
                 t='travel', h='home')
VIBES = dict(c='classic', m='minimal', s='street', b='soft', o='outdoor', a='athletic', g='evening', l='lounge')
TOPS = ('T-shirt', 'Top', 'Hoodie')


def styles():
    """The colors of the app, from the one place that defines them."""
    code = (ROOT / 'lib/services/style_rules.dart').read_text()
    out = {}
    for name, rgb, rest in re.findall(r"StyleColor\('([^']+)', Color\(0xFF(\w{6})\), [-\d.]+(.*?)\),", code):
        r, g, b = (int(rgb[i:i + 2], 16) / 255 for i in (0, 2, 4))
        h, l, s = colorsys.rgb_to_hls(r, g, b)
        out[name] = dict(h=h * 360, l=l, s=s, base='base: true' in rest)
    assert set(COLORS.values()) == set(out), set(COLORS.values()) ^ set(out)
    return out


STYLES = styles()


def slug(name):
    return re.sub('[^a-z0-9]+', '-', name.lower()).strip('-')


def flags(text):
    photo = re.search(r'photo=([a-z0-9 -]+?)(?= (?:wet|wind|open|stiff|big|pat|adds|set)\b|$)', text)
    rest = text.replace(photo.group(0), '') if photo else text
    out = {'photo': photo.group(1).strip() if photo else None}
    for word in rest.split():
        key, _, value = word.partition('=')
        out[key] = value or True
    return out


def garment(name, kind, who, span, material, colors, flag, cut=None, formality=4, vibes='', occasions='wv'):
    low, high = (int(x) for x in re.fullmatch(r'(-?\d+)\.\.(\d+)', span).groups())
    f = flags(flag)
    return dict(
        id=slug(name), name=name, type=kind, who=dict(M='men', W='women', A='all')[who], material=material, cut=cut,
        low=low, high=high, formality=formality, vibes=[VIBES[v] for v in vibes], occasions=[OCCASIONS[o] for o in occasions],
        colors=[] if colors == '-' else [COLORS[c] for c in colors.split()], places=[],
        seasons=[s for s, yes in dict(winter=low < 8, spring=low < 20 and high > 10, summer=high > 24, fall=low < 20 and high > 10).items() if yes],
        rain=2 if 'wet+' in f else 0 if 'wet-' in f else 1, wind=2 if 'wind+' in f else 0 if 'wind-' in f else 1,
        warmth=int(f.get('adds', 0)), photo=f['photo'], _f=f)


def read_garments():
    out, kind = {}, None
    for line in (HERE / 'garments.txt').read_text().splitlines():
        if not line.strip() or line.startswith('#'): continue
        if line.startswith('['):
            kind = line.strip('[]')
            continue
        name, who, span, material, cut, formality, vibes, occasions, colors, flag = (x.strip() for x in line.split('|'))
        g = garment(name, kind, who, span, material, colors, flag, None if cut == '-' else cut, int(formality), vibes, occasions)
        assert g['id'] not in out, name
        out[g['id']] = g
    return out


def read_traditions(garments):
    looks, part = [], None
    for line in (HERE / 'traditions.txt').read_text().splitlines():
        if not line.strip() or line.startswith('#'): continue
        if line.startswith('['):
            part = line
            continue
        cells = [x.strip() for x in line.lstrip('= ').split('|')]
        if part == '[Pieces]':
            name, kind, who, span, material, colors, flag = cells
            g = garment(name, dict(T='Traditional', S='Shoes', X='Accessory')[kind], who, span, material, colors, flag)
            assert g['id'] not in garments, name
            garments[g['id']] = g
            continue
        place, who, pieces, *only = cells
        pieces = [garments[slug(p)] for p in pieces.split(',')]
        for g in pieces:
            assert g['who'] in ('all', dict(M='men', W='women')[who]), (place, g['name'])
            if place not in g['places'] and g['type'] != 'Pants': g['places'].append(place)
        worn = [g for g in pieces if g['type'] != 'Accessory']
        low, high = max(g['low'] for g in worn), min(g['high'] for g in worn)
        if high - low < 6: sys.exit(f"{place}: {', '.join(g['name'] for g in pieces)} only suit {low}..{high}")
        picks, taken = [], random.Random(place + who + pieces[0]['id'])
        for g in pieces:
            mine = [c for c in g['colors'] if who == 'M' or c not in ('White', 'Black')]  # left to the couple, and to mourning
            c = taken.choice(mine or g['colors']) if g['colors'] and g['type'] == 'Traditional' and not any(p[1] for p in picks) else None
            picks.append((g['id'], c or (g['colors'][0] if g['colors'] else None)))
        looks.append(dict(
            id=mark(place, who, [g['id'] for g in pieces]), name=f"{upper(pieces[0]['name'])} from {place}",
            who=dict(M='men', W='women')[who], place=place, low=low, high=high,
            occasions=[OCCASIONS[o] for o in (only[0] if only else 'wv')],
            pieces=[dict(garment=g, **({'color': c} if c else {})) for g, c in picks], rain=0 if any(g['rain'] == 0 for g in worn) else 1))
    return looks


def mark(*parts):
    return hashlib.sha1(json.dumps(parts).encode()).hexdigest()[:10]


def upper(s):
    return s[0].upper() + s[1:]


# ─── What goes with what ─────────────────────────────────────────────────────

# Kept in step with AvoidRules in lib/services/avoid_rules.dart; the tests hold
# every look against the real ones.
STIFF = 'oxford|heel|derby|pump|brogue'
GYM = r'training|running|\bgym|track|wicking|leggings'
NEVER = dict(
    everyday=[(STIFF, ['Shoes'])], college=[(STIFF, ['Shoes'])], travel=[(STIFF, ['Shoes']), ('skinny|corset', None)],
    office=[(GYM.replace('running|', ''), None)], date=[(GYM, None)], party=[(GYM, None)], festival=[(GYM, None)],
    formal=[('sneaker|trainer|running', ['Shoes'])], wedding=[('jean|denim', None), ('sneaker|trainer|running', ['Shoes'])],
    workout=[('jean|denim|cotton', None), ('boot|sandal|heel|slipper|oxford|loafer', ['Shoes'])], home=[])
HEAVY = r'sweater|jumper|\bknit|\bwool|fleece|flannel|hoodie|cardigan|puffer|\bcoat|parka'

# Cloth that wants to be the only one of its kind in a look.
TEXTURES = 'denim|corduroy|velvet|satin|sequins|leather|suede|lace|tweed|tulle|chiffon|fleece|seersucker|tartan|linen-knit'
SOFT_PANTS = 'jogger|sweatpants|track pants|leggings|sweat shorts'
TAILORED = 'blazer|suit jacket'
# Kit for one sport, or one kind of weather, wants the rest of it too.
ONLY_WITH = [
    ('cycling shoes', 'cycling (jacket|shorts)'), ('court tennis shoes', 'tennis (skirt|dress)|performance polo|track pants'),
    ('cycling jacket', 'cycling shoes|running tights'), ('tennis (skirt|dress)', 'court tennis shoes'),
    ('performance polo', 'court tennis shoes'), ('ski jacket', 'ski pants'), ('ski pants', 'ski jacket'), ('ski jacket', 'snow boots'),
    ('thermal ski top', 'ski pants'), ('rain boots', 'rain|waxed|waterproof'), ('track jacket', 'track pants|training|running|jeans|jogger'),
]
# Pairs that pass every other rule and still look wrong together.
CLASHES = [
    ('hoodie|graphic|tank|rugby|resort|camp-collar|ringer|boxy|jersey|overshirt', TAILORED),
    ('(tweed|corduroy|oversized) blazer', 'parka'),
    ('hoodie|sweatshirt|pullover|T-shirt', 'silk scarf|pearl'),
    ('tank|graphic|cropped T-shirt|ribbed tank', 'coat$|coat,'),
    ('tank|T-shirt|camp-collar|resort|henley', '(over|pea |wool |wrap |car |duffle )coat'),
    ('poplin|dress shirt|Oxford|bow-collar|crepe|peplum|silk blouse|satin', 'cargo|utility|carpenter|jogger|hiking|sweat|hoodie|fleece|parka$|puffer'),
    ('shawl-collar|chunky|fisherman|cable-knit|mohair', TAILORED),
    ('rugby|Breton|Fair Isle|varsity', 'tailored trousers|crepe|satin|leather-look'),
    ('sweater|turtleneck|hoodie|cardigan|flannel|pullover', 'sandal|espadrille|canvas|linen|boat shoes|shorts'),
    ('gown|evening|cocktail|sequin|tulle|slip dress', 'denim jacket|bomber|field|rain jacket|fleece|quilted|parka|puffer|blazer|track|coach|sneaker'),
    ('sweater dress|knit dress|pinafore|tweed dress', TAILORED + '|bomber|coach|windbreaker'),
    ('chiffon|lace|tea dress|pleated midi dress|wrap dress', 'puffer|bomber|coach|windbreaker|field|fleece|parka$|varsity|biker|sneaker'),
    ('gown|midi dress|cocktail|sequin|chiffon|slip dress|velvet dress|tulle|satin slip', 'loafers|brogues|leather backpack|tote|corduroy|tweed|denim jacket|fleece|bomber'),
    ('dress|skirt', 'walking shoes|hiking|trail|cycling|derby|brogues|desert boots|driving'),
    ('pencil skirt|A-line wool skirt|sheath|shift', 'sneaker|combat|lace-up boots|bomber|denim jacket|rain jacket'),
    ('knit midi skirt|satin slip skirt|leather-look skirt|sequin skirt|tulle skirt', 'graphic|rugby|flannel|puffer|field|rain jacket|sandals$|canvas'),
    ('shorts', 'boot|Oxford|brogue|derby|monk|penny|tassel|suede loafers|heel|flats|coat|sweater|hoodie|jacket|dress shirt|silk|satin'),
    ('biker|faux-leather', 'chinos|linen|joggers|cargo|corduroy|tailored trousers|loafers|boat|polo|Oxford|camp-collar'),
    ('trench|overcoat|wool coat|wrap coat|car coat|mac coat|cocoon', 'cargo|carpenter|jogger|sweatpants|utility|hiking|graphic'),
    ('raincoat|rain jacket|trench|mac coat', 'sandal|suede|canvas|espadrille|linen'),
    ('snow boots|rain boots|hiking boots', 'tailored|crepe|blazer|cigarette|satin|pleated|trench|dress shirt|poplin'),
    ('sherpa|puffer|down|parka|shearling', 'loafers|ballet|Mary Jane|flats|canvas|boat'),
    ('teddy|duffle|shearling|sherpa', 'satin|crepe|tailored|cigarette|sequin'),
    ('velvet|satin|sequin|metallic|lace', 'chinos|cargo|corduroy|hiking|cotton shorts|fleece|quilted'),
    ('leather-look', 'chinos|leather jacket|loafers|sneakers'),
    ('palazzo|wide-leg|bootcut|paperbag', 'ankle boots|high-top|chunky|oversized|big'),
    ('cropped trousers', 'boots|high-top|sweater'),
    ('Fair Isle|cable-knit|fisherman|chunky', 'fine-knit|pleated|crepe|dress shoes'),
    ('merino T-shirt|quick-dry|hiking', 'loafers|jeans|blazer|chinos'),
    ('varsity|college', 'chinos$|leather sneakers'),
    ('sequin', 'velvet|satin|lace|metallic'),
    ('track pants', 'boots|denim'),
    ('hiking', 'clogs|ballet|retro|canvas shoes|suede'),
    ('utility', 'utility|field|cargo'),
    ('linen|seersucker|eyelet|resort', 'corduroy|tweed|moleskin|flannel|leather|wool|boots'),
]
CLASHES = [(re.compile(a), re.compile(b)) for a, b in CLASHES]


def texture(g):
    return re.findall(TEXTURES, f"{g['name']} {g['material']}".lower().replace('faux ', ''))


@functools.lru_cache(None)
def clash(a, b):
    return any(x.search(a) and y.search(b) or x.search(b) and y.search(a) for x, y in CLASHES)


def short(g):
    return 'shorts' in g['name']


def skirt(g):
    return 'skirt' in g['name']


def get_along(a, b):
    """The quick part of the rules, for two garments. Most mixes stop here."""
    a, b = (a, b) if a['id'] < b['id'] else (b, a)
    known = PAIRS.get((a['id'], b['id']))
    if known is None:
        one_set = a['_f'].get('set') == b['_f'].get('set')
        known = PAIRS[a['id'], b['id']] = (
            bool(set(a['vibes']) & set(b['vibes'])) and abs(a['formality'] - b['formality']) <= 1 and
            (one_set or 'Shoes' in (a['type'], b['type']) or not set(texture(a)) & set(texture(b))) and
            min(a['high'], b['high']) > max(a['low'] - 26, b['low'] - 26) and not clash(a['name'], b['name']))
    return known


PAIRS = {}


def allowed(g, occasion):
    return occasion in g['occasions'] and not any(
        re.search(words, g['name'].lower()) and (not kinds or g['type'] in kinds) for words, kinds in NEVER[occasion])


def fits_together(top, bottom, dress, layers, shoes, occasion):
    """The hand-written rules. Returns the air a look is for, or None."""
    main = [g for g in (dress, top, bottom, *layers, shoes) if g]
    cloth = [g for g in main if g is not shoes]
    if not all(get_along(a, b) for a, b in itertools.combinations(main, 2)): return None
    if not all(allowed(g, occasion) for g in main): return None
    if not set.intersection(*(set(g['vibes']) for g in main)): return None
    level = [g['formality'] for g in main]
    if max(level) - min(level) > 1: return None
    if occasion == 'office' and max(g['formality'] for g in cloth) < 3: return None
    # A set is worn whole, and in one piece of cloth.
    sets = collections.Counter(g['_f'].get('set') for g in main if 'set' in g['_f'])
    if len(sets) > 1 or any(n != 2 for n in sets.values()): return None
    pats = [g for g in cloth if 'pat' in g['_f']]
    if len(pats) > (2 if any('set' in g['_f'] for g in pats) else 1): return None
    if sum('big' in g['_f'] for g in (top, bottom) if g) > 1: return None
    seen = collections.Counter(t for g in {(g['_f'].get('set') or g['id']): g for g in cloth}.values() for t in set(texture(g)))
    if any(n > 1 for n in seen.values()): return None
    f = shoes['_f']
    if 'tallboot' in f and not (dress or skirt(bottom) or 'leggings' in bottom['name']): return None
    if bottom and re.search(SOFT_PANTS, bottom['name']):
        soft = top['type'] in ('T-shirt', 'Hoodie') or re.search('pullover|top$|sweater|cardigan|henley', top['name'])
        if occasion not in ('workout', 'home') and (not soft or not re.search('sneaker|trail|ankle boots|combat|knee-high|snow', shoes['name'])): return None
        if 'leggings' in bottom['name'] and occasion != 'workout' and not ('big' in top['_f'] or 'warm' in top['_f'] or top['type'] == 'Hoodie'): return None
    if any(re.search(a, g['name']) for a, _ in ONLY_WITH for g in main):
        for a, needs in ONLY_WITH:
            if any(re.search(a, g['name']) for g in main) and not any(re.search(needs, g['name']) for g in main if not re.search(a, g['name'])): return None
    if top and layers and 'big' in top['_f'] and 'big' in layers[0]['_f'] and layers[0]['warmth'] < 15: return None
    # Nobody wears linen under a coat, or cotton and jersey under a winter one.
    if len(layers) > 1 and layers[0]['low'] > (10 if layers[-1]['warmth'] >= 20 else 12): return None
    if top and 'warm' in top['_f'] and layers and layers[0]['warmth'] < 10: return None
    if dress and 'gown' in dress['name'] and layers and not re.search('coat', layers[0]['name']): return None
    if occasion == 'wedding' and not dress and max(level) < 4: return None
    if occasion == 'wedding' and shoes['who'] != 'men' and (dress or bottom['who'] == 'women') and 'loafers' in shoes['name']: return None

    # Warmth: a layer lets thinner clothes go into colder air, up to a point.
    warm = sum(l['warmth'] for l in layers)
    under = top or dress
    reach = warm if 'warm' in under['_f'] or occasion == 'workout' else min(warm, 22 if len(layers) > 1 else 15)
    if dress: reach = min(warm, 17)
    # A coat for deep cold does more than the caps above allow for.
    if layers and layers[-1]['warmth'] >= 20 and under['low'] < (16 if len(layers) > 1 else 12): reach = max(reach, min(warm, 30 if len(layers) > 1 else 24))
    # Summer cloth stays summer cloth, whatever goes over it.
    if under['low'] >= 21: reach = min(reach, 6)
    elif under['low'] >= 16: reach = min(reach, 11)
    low = max([under['low'] - reach, shoes['low'], *(l['low'] for l in layers if l is layers[-1]), *([bottom['low']] if bottom else [])])
    high = min(g['high'] for g in main)
    names = ' '.join(g['name'].lower() for g in main if g is not shoes)
    if not layers and occasion != 'home': low = max(low, 4 if occasion == 'workout' else 14)
    if re.search(HEAVY, ' '.join(g['name'].lower() for g in main)): high = min(high, 24)
    if re.search(r'\bcoat|parka|puffer', names): high = min(high, 18)
    if re.search(r'\bshorts\b', names): low = max(low, 8 if occasion == 'workout' else 18)
    if re.search('sandal|espadrille', shoes['name']): low = max(low, 14)
    return (low, high) if high - low >= 5 else None


# ─── Colors ──────────────────────────────────────────────────────────────────

NAMED = [('denim', (218, .44)), ('jeans', (218, .44)), ('white', None), ('black', None), ('leather', (22, .31)), ('brown', (22, .36))]


def tone(name):
    s = STYLES[name]
    return s['h'], s['l'], s['s'], s['base'] or name == 'White'


def close(a, b):
    gap = abs(a[0] - b[0])
    return ((a[2] < .12 and b[2] < .12) or min(gap, 360 - gap) <= 25) and abs(a[1] - b[1]) <= .35


def harmony(names):
    """The same marks as color_harmony.dart gives, for colors with a name."""
    all_ = [tone(n) for n in dict.fromkeys(names)]
    if len(all_) < 2: return .85
    if all(close(a, b) for a, b in itertools.combinations(all_, 2)): return .95
    loud = [c for c in all_ if not c[3]]
    if not loud: return .85
    if len(loud) == 1: return 1
    worst = .8
    for a, b in itertools.combinations(loud, 2):
        gap = min(abs(a[0] - b[0]), 360 - abs(a[0] - b[0]))
        strong = all(c[2] >= .4 and .2 < c[1] < .75 for c in (a, b))
        worst = min(worst, .8 if gap <= 45 else .7 if gap >= 150 else .1 if strong else .5)
    return worst - (.2 if len(loud) > 2 else 0)


def dye(pieces, shoes, rng, used, wedding):
    """A color for every piece that comes in some, or None when none agree."""
    def options(g, role):
        if not g['colors']: return [None]
        quiet = [c for c in g['colors'] if STYLES[c]['base'] or c == 'White']
        if wedding and role == 'lead':  # white is left to the couple
            return [c for c in g['colors'] if c not in ('White', 'Cream', 'Stone')] or g['colors']
        return g['colors'] if role == 'lead' or not quiet else quiet

    best = None
    for _ in range(40):
        colors, ok = {}, True
        for i, g in enumerate(pieces):
            twin = next((p for p in pieces[:i] if g['_f'].get('set') and p['_f'].get('set') == g['_f'].get('set')), None)
            shared = [c for c in g['colors'] if twin is None or c == colors.get(twin['id'])]
            colors[g['id']] = shared[0] if twin and shared else rng.choice(options(g, 'lead' if i == 0 or g['type'] == 'Dress' else 'rest'))
        named = [c for c in colors.values() if c]
        score = harmony(named) + rng.random() * .1
        if len(named) > len(set(named)) + (1 if any('set' in g['_f'] for g in pieces) else 0) and set(named) != {'Black'}: score -= .5
        darks = [c for c in named if STYLES[c]['l'] < .3]
        if len(set(darks)) > 1 and len(set(named)) == len(set(darks)): score -= .3  # navy, black and brown make mud
        lead = colors[pieces[0]['id']]
        score -= .05 * used[pieces[0]['id'], lead] + (.004 * used[lead] if lead else 0)
        if best is None or score > best[0]: best = (score, colors)
    colors = best[1]
    used[pieces[0]['id'], colors[pieces[0]['id']]] += 1
    used[colors[pieces[0]['id']]] += 1
    if shoes['colors']:
        dark = any(colors.get(g['id']) in ('Black', 'Charcoal') for g in pieces[1:] or pieces)
        order = ['Black', 'White', 'Charcoal'] if dark else ['Chocolate', 'Camel', 'White', 'Stone', 'Cream']
        colors[shoes['id']] = next((c for c in order if c in shoes['colors']), shoes['colors'][0])
    return colors


# ─── The collection ──────────────────────────────────────────────────────────

BANDS = [(-24, 11), (-14, 12), (-5, 13), (3, 12), (9, 14), (13, 14), (17, 14), (21, 14), (25, 14), (29, 14), (34, 12), (39, 13),
         (6, 7)]  # air, looks wanted; last, what falls between the big coats and the light ones
MORE = dict(everyday=1.35, office=1.25, travel=.9, workout=.8, party=1.2, wedding=1.2)


def extras(look, garments, who, occasion, low, high, rng, used):
    """At most one thing that finishes it, and a tie with a suit."""
    main = [g for g in look if g]
    vibes = set.intersection(*(set(g['vibes']) for g in main))
    names = ' '.join(g['name'] for g in main)
    pat = any('pat' in g['_f'] for g in main)
    suit = 'suit jacket' in names or 'dinner' in names
    out = []

    def pick(words):
        if re.search(SOFT_PANTS + '|drawstring|leather-look', names): words = re.sub('leather belt|belt', 'crossbody', words)
        fit = [g for g in garments if re.search(words, g['name']) and occasion in g['occasions'] and vibes & set(g['vibes'])
               and g['who'] in ('all', who) and g['low'] <= low + 3 and g['high'] >= high - 3
               and not (pat and 'pat' in g['_f'])]
        if fit:
            g = min(fit, key=lambda g: (used[g['id']], rng.random()))
            used[g['id']] += 1
            out.append(g)

    if occasion in ('workout', 'home'):
        if rng.random() < .3 and occasion == 'workout': pick('gym bag|headband|running gloves')
        return out
    if who == 'men' and re.search('dress shirt|poplin|Oxford shirt', names):
        if 'dinner' in names: pick('bow tie')
        elif suit:
            pick('silk tie')
            if occasion == 'wedding' and 'overcoat' not in names and high <= 24 and rng.random() < .6: pick('suit waistcoat')
        elif occasion == 'office' and re.search('(tweed|corduroy|hopsack) blazer', names): pick('knit tie')
    if high <= 11 and rng.random() < .6: pick('scarf|gloves|beanie')
    if any(skirt(g) or g['type'] == 'Dress' for g in main) and high <= 15 and 'sandal' not in names: pick('wool tights|sheer tights')
    if len(out) == 0:
        pick(dict(college='backpack|tote', travel='weekender|backpack|crossbody|belt', wedding='pocket square|clutch|earrings|watch', party='earrings|clutch|necklace|belt|watch|crossbody',
                  date='necklace|watch|belt|earrings|silk scarf', office='watch|belt|tote|backpack|silk scarf', formal='tote|watch|belt|earrings').get(occasion)
             or 'beanie|knit gloves|cap|bucket|sun hat|belt|tote|crossbody|watch|scarf')
    return out[:2]


def title(top, bottom, dress, layers):
    first = dress['name'] if dress else f"{top['name']} and {bottom['name']}"
    suit = next((l for l in layers if 'suit jacket' in l['name']), None)
    if suit and bottom: first = f"{suit['name'].replace(' jacket', '')} with {article(top['name'])}"
    rest = [l for l in layers if l is not suit]
    return upper(first) + (f" under {article(rest[-1]['name'])}" if rest else '')


def article(name):
    plural = name.endswith('s') and not name.endswith('ss')
    return name if plural else f"{'an' if name[0].lower() in 'aeiou' and not name.startswith('uni') else 'a'} {name}"


def modern(garments):
    rng = random.Random(7)
    used, dyed, chosen, names = collections.Counter(), collections.Counter(), {}, {'men': set(), 'women': set()}
    by = lambda kinds: [g for g in garments if g['type'] in kinds]
    tops, bottoms, dresses, layers, shoes, small = (by(k) for k in (TOPS, ['Pants'], ['Dress'], ['Outerwear'], ['Shoes'], ['Accessory']))

    coats = {g['id'] for g in layers if g['warmth'] >= 20}

    for (air, want), occasion, who in itertools.product(BANDS, OCCASIONS.values(), ('men', 'women')):
        if occasion == 'home' and not -5 <= air <= 34: continue
        mine = lambda pool: [g for g in pool if allowed(g, occasion) and g['who'] in ('all', who)]
        t, b, d, l, s = mine(tops), mine(bottoms), mine(dresses) if who == 'women' else [], mine(layers), mine(shoes)
        s = [g for g in s if g['low'] <= air < g['high']]
        b = [g for g in b if g['low'] <= air < g['high']]
        l = [g for g in l if air < g['high']]
        outer = [g for g in l if g['low'] <= air]
        over = [g for g in outer if re.search('coat$|parka', g['name']) and g['formality'] >= 3]
        stacks = [()] + [(g,) for g in outer]
        # A coat goes over a jacket that belongs to the look.
        stacks += [(i, o) for i in l if re.search(TAILORED, i['name']) for o in over if get_along(i, o)]
        bodies = [(x, y, None) for x in t for y in b if get_along(x, y)] + [(None, None, x) for x in d]

        d_ids = {g['id'] for g in d}

        def covers(r):
            return r and r[0] <= air < r[1]

        def near(key):
            if (key, who) in chosen: return True
            twice = 0
            for (k, w), x in chosen.items():
                # Only next to looks for the same air: a summer shirt isn't worn out by spring.
                if w != who or not x['low'] <= air < x['high']: continue
                a, b = key - coats, k - coats  # in deep cold everyone has the same coat on
                same = len(a & b)
                if same and same >= max(len(a), len(b)) - 1:
                    # Oxford shirt and chinos, Oxford shirt and jeans: two looks,
                    # but a third with the same shirt is one too many.
                    if len(a) == len(b) == 2 and same == 1 and not d_ids & key: twice += 1
                    else: return True
                    if twice > (2 if len(have) + found_here > 4 else 5): return True
            return False

        have = [x for x in chosen.values() if x['who'] in (who, 'all') and occasion in x['occasions'] and x['low'] <= air < x['high']]
        need = round(want * MORE.get(occasion, 1)) - len(have)
        dry = sum(x['rain'] > 0 for x in have)
        tries = misses = found_here = 0
        while need > 0 and misses < 130:
            tries += 1
            misses += 1
            score = lambda g: used[g['id']] + rng.random()
            # Pairs outnumber dresses a hundred to one, so half the time a dress goes first.
            pool = rng.sample(bodies, min(180, len(bodies))) if not d or misses % 2 else [(None, None, x) for x in d]
            pool.sort(key=lambda x: sum(score(g) for g in x if g))
            found = None
            for x, y, z in pool[:12]:
                right = [st for st in stacks if all(get_along(g, i) for g in (x, y, z) if g for i in st)]
                some = sorted(rng.sample(right, min(24, len(right))), key=lambda st: sum(score(g) for g in st))
                right = [g for g in s if all(get_along(g, i) for i in (x, y, z) if i)]
                walk = sorted(rng.sample(right, min(10, len(right))), key=score)
                for st in some:
                    for f in walk:
                        r = fits_together(x, y, z, st, f, occasion)
                        if not covers(r): continue
                        worn = [g for g in (x, y, z, *st, f) if g]
                        rain = 0 if any(g['rain'] == 0 for g in worn) or (y and short(y)) else 2 if any(g['rain'] == 2 for g in st) else 1
                        if dry < 6 and not rain and misses < 70 and air < 39: continue
                        key = frozenset(g['_f'].get('set') or g['id'] for g in worn if g is not f)  # a suit counts once
                        if near(key): continue
                        found = (x, y, z, st, f, r, rain, key)
                        break
                    if found: break
                if found: break
            if not found: continue
            x, y, z, st, f, (low, high), rain, key = found
            name = title(x, y, z, st)
            if name in names[who]: continue
            worn = [g for g in (x, y, z, *st) if g]
            colors = dye(worn, f, rng, dyed, occasion == 'wedding' and who == 'women')
            named = [colors[g['id']] for g in worn if colors.get(g['id'])]
            if harmony(named) < .7: continue
            names[who].add(name)
            for g in (*worn, f): used[g['id']] += 1
            # The same look may suit other plans just as well.
            also = [o for o in OCCASIONS.values() if o == occasion or
                    (o not in ('home', 'workout') and occasion not in ('home', 'workout') and fits_together(x, y, z, st, f, o))]
            add = extras((x, y, z, *st, f), small, who, occasion, low, high, rng, used)
            pale = [c in ('White', 'Cream', 'Stone') for c in named]
            if who == 'women' and named and (all(pale) or colors.get(worn[0]['id']) in ('White', 'Cream')):  # white is left to the couple
                also = [o for o in also if o != 'wedding']
                if not also: continue
            also = [o for o in also if o == occasion or all(o in g['occasions'] for g in add)]
            pieces = []
            for g in (*worn, f, *add):
                shoe = colors.get(f['id']) or ('Black' if 'black' in f['name'] else 'Chocolate' if 'brown' in f['name'] else None)
                leather = 'leather' in g['material'] and shoe in g['colors'] and shoe
                suit = next((colors.get(l['id']) for l in st if 'suit' in l['name']), None) if 'waistcoat' in g['name'] else None
                c = colors.get(g['id']) or (suit in g['colors'] and suit) or leather or (rng.choice([k for k in g['colors'] if STYLES[k]['base'] or k == 'White'] or g['colors']) if g['colors'] else None)
                pieces.append(dict(garment=g['id'], **({'color': c} if c else {})))
            chosen[key, who] = dict(id=mark(who, [p['garment'] for p in pieces]), name=name, who=who, place=None, low=low, high=high,
                                    occasions=also, pieces=pieces, rain=rain)
            need, misses, found_here = need - 1, 0, found_here + 1
            dry += rain > 0
    return list(chosen.values())


# ─── Writing it out ──────────────────────────────────────────────────────────

def quote(v):
    if v is None: return 'null'
    if isinstance(v, bool): return str(v).lower()
    if isinstance(v, int): return str(v)
    if isinstance(v, list) and v and isinstance(v[0], dict): return "'" + json.dumps(v, separators=(',', ':')).replace("'", "''") + "'"
    if isinstance(v, list): return "'{" + ','.join('"' + x + '"' for x in v) + "}'"
    return "'" + str(v).replace("'", "''") + "'"


def seed(catalog):
    def rows(table, items):
        cols = list(items[0])
        lines = ',\n'.join('  (' + ', '.join(quote(x[c]) for c in cols) + ')' for x in items)
        return f"insert into public.{table} ({', '.join(cols)}) values\n{lines};\n"

    return '\n'.join([
        '-- Everything below is written by tool/catalog/build.py. Phones look at the\n-- version first and only fetch the rest when it is newer than their own.',
        'delete from public.catalog_outfits;\ndelete from public.catalog_garments;\n',
        rows('catalog_garments', catalog['garments']), rows('catalog_outfits', catalog['outfits']),
        f"insert into public.catalog_version (id, version) values (true, {catalog['version']})\n"
        'on conflict (id) do update set version = excluded.version, published_at = now();\n'])


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument('--report', action='store_true')
    args.add_argument('--sql', type=pathlib.Path, default=ROOT / 'supabase/migrations/20261227160000_outfit_catalog.sql')
    args.add_argument('--data-only', action='store_true', help='leave the tables out, for a later update')
    args = args.parse_args()

    garments = read_garments()
    everyday = list(garments.values())
    traditional = read_traditions(garments)
    looks = modern(everyday) + traditional
    strip = lambda g: {k: v for k, v in g.items() if not k.startswith('_')}
    catalog = dict(version=VERSION, garments=[strip(g) for g in garments.values()], outfits=looks)

    ids = [x['id'] for x in looks]
    assert len(ids) == len(set(ids))
    worn = {p['garment'] for x in looks for p in x['pieces']}
    idle = [g['name'] for g in garments.values() if g['id'] not in worn]

    # One item to a line, so a change reads well in a diff.
    line = lambda x: json.dumps(x, separators=(',', ':'), ensure_ascii=False)
    (ROOT / 'assets/catalog.json').write_text(
        f'{{"version":{VERSION},\n"garments":[\n' + ',\n'.join(map(line, catalog['garments'])) +
        '\n],\n"outfits":[\n' + ',\n'.join(map(line, looks)) + '\n]}\n')
    args.sql.write_text(('' if args.data_only else (HERE / 'schema.sql').read_text() + '\n') + seed(catalog))
    print(f'{len(garments)} garments, {len(looks)} looks ({len(traditional)} traditional, {len({x["place"] for x in traditional})} places)')
    print('never worn:', ', '.join(idle) or 'none')
    if args.report:
        for o in OCCASIONS.values():
            for who in ('men', 'women'):
                mine = [x for x in looks if o in x['occasions'] and x['who'] == who and not x['place']]
                print(f'\n== {o}, {who}: {len(mine)};', ' '.join(f'{a}:{sum(x["low"] <= a < x["high"] for x in mine)}/{sum(x["low"] <= a < x["high"] and x["rain"] > 0 for x in mine)}' for a, _ in BANDS))
                for x in sorted(mine, key=lambda x: x['low']):
                    print(f'  {x["low"]:>3}..{x["high"]:<3}', ', '.join(f"{p.get('color', '')} {garments[p['garment']]['name']}".strip() for p in x['pieces']))


if __name__ == '__main__':
    main()
