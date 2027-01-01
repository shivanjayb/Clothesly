import 'dart:math';

import '../theme/app_theme.dart' show formatTemp, isRainy, isSnowy;
import 'about_rules.dart';
import 'avoid_rules.dart';
import 'catalog.dart';
import 'color_harmony.dart';
import 'outfit_catalog.dart';
import 'style_profile.dart';
import 'style_rules.dart';
import 'traditions.dart';
import 'wear_tips.dart' show kLikelyRain;
import 'weather_service.dart';

class RecommendationResult {
  final List<Map<String, dynamic>> items;
  final List<String> reasons; // why each item was picked, in the same order
  final String reasoning;
  final double? feels; // the temperature it was picked for, in Celsius
  final List<AvoidLine> avoid; // what not to wear today, never something in [items]
  final String? look; // which look of the outfit collection this is, for an idea
  final bool whole; // from their own clothes: dressed from top to bottom, shoes or not

  RecommendationResult({
    required this.items, this.reasons = const [], required this.reasoning, this.feels, this.avoid = const [], this.look, //
    this.whole = false,
  });
}

/// The first outfit from [start] on that isn't the same pieces as [unlike], and
/// if there is one, not [seen] today either. `shuffle` is null when every try
/// gave the same ones.
Future<({RecommendationResult result, int? shuffle})> nextOutfit(
  Future<RecommendationResult> Function(int shuffle) pick,
  int start, {
  RecommendationResult? unlike,
  bool Function(RecommendationResult)? seen,
}) async {
  Set<Object?> pieces(RecommendationResult r) => {for (final e in r.items) (e['name'], e['category'])};
  bool fresh(RecommendationResult r) => !(seen?.call(r) ?? false);
  final first = await pick(start);
  if (unlike == null) return (result: first, shuffle: start);
  final old = pieces(unlike);
  bool same(RecommendationResult r) => pieces(r).length == old.length && pieces(r).containsAll(old);
  ({RecommendationResult result, int? shuffle})? other; // seen, but not the one shown
  for (var i = start; i < start + (seen == null ? 40 : 130); i++) {
    final next = i == start ? first : await pick(i);
    if (same(next)) continue;
    if (fresh(next)) return (result: next, shuffle: i);
    other ??= (result: next, shuffle: i);
  }
  return other ?? (result: first, shuffle: null);
}

/// 0 to 1, the same for the same words on every phone and every start.
double daily(String words) {
  var h = 17;
  for (final c in words.codeUnits) {
    h = (h * 31 + c) & 0x1fffffff;
  }
  // Mixed well, or the next day adds the same to every piece and look, and they keep their order.
  for (var i = 0; i < 3; i++) {
    h = ((h ^ h >> 14) * 9176141) & 0x1fffffff;
  }
  return (h ^ h >> 14) / 0x20000000;
}

/// One of their own pieces, with everything the picker weighs about it.
class _Piece {
  final Map<String, dynamic> item;
  final String name, type, style; // name in lower case
  final Swatch? color;
  final int warmth; // 0 light, 1 warm, 2 a winter coat
  double score = 0;
  double against = 0; // how much today's weather and plans speak against it
  bool get wrong => against > 0;

  _Piece(this.item)
      : name = '${item['name'] ?? ''}'.toLowerCase(),
        type = _typeOf(item),
        style = Catalog.normaliseStyle(Catalog.styleOf(item)),
        color = swatchIn('${item['name'] ?? ''}'),
        warmth = _warmthOf('${item['name'] ?? ''}'.toLowerCase(), _typeOf(item));

  bool get waterproof => RegExp(r'\brain|waterproof|trench|parka|anorak').hasMatch(name);
  /// Traditional pieces that need another: trousers, and what goes with them.
  bool get lower =>
      RegExp(r'dhoti|mundu|veshti|churidar|panche|pajama|pyjama|lungi|hakama|trousers|\bpants|salwar$|skirt').hasMatch(name) &&
      !RegExp('suit|set').hasMatch(name);
  bool get half =>
      RegExp(r'kurta|shirt|kurti|tunic|jacket|bandhgala|sherwani|kediyu|barong').hasMatch(name) && !RegExp('suit|set').hasMatch(name);

  bool get jacketOfSuit => RegExp(r'blazer|suit').hasMatch(name);

  bool get bareLegs => type == 'Dress' && !name.contains('maxi') && !name.contains('gown') || name.contains('skirt') && !name.contains('maxi');
  bool get print => RegExp(r'stripe|check|floral|print|plaid|tartan|flannel shirt|leopard|polka|graphic').hasMatch(name);

  static int _warmthOf(String name, String type) {
    if (type == 'Outerwear') {
      if (name.contains('linen')) return 0;
      return RegExp(r'coat\b|parka|puffer|\bdown\b|shearling|sherpa').hasMatch(name) && !RegExp(r'\brain|trench|\bmac\b').hasMatch(name) ? 2 : 1;
    }
    if (type == 'Pants' || type == 'Shoes') return 0; // wool trousers don't stand in for a sweater
    if (type == 'Hoodie') return 1;
    return RegExp(r'sweater|sweatshirt|jumper|flannel|fleece|\bknit|\bwool|cardigan|thermal|turtleneck|pheran').hasMatch(name) ? 1 : 0;
  }

  /// Pieces saved with an older or unusual type are sorted by their name.
  static String _typeOf(Map<String, dynamic> item) {
    final type = Catalog.typeOf(item);
    if (Catalog.types.contains(type)) return type;
    final words = '${item['category']} ${item['name']}'.toLowerCase();
    for (final (find, is_) in const [
      ('shoes|sneakers|boots|sandals|heels', 'Shoes'), ('jacket|coat|blazer|outerwear', 'Outerwear'),
      ('pants|jeans|shorts|trousers|skirt', 'Pants'), ('dress', 'Dress'), ('hoodie', 'Hoodie'),
      ('top|shirt|sweater|blouse|polo', 'Top'), ('accessory', 'Accessory'), //
    ]) {
      if (RegExp(find).hasMatch(words)) return is_;
    }
    return type;
  }
}

/// A whole outfit. [body] is a top and a bottom, or one piece that is both.
class _Look {
  final List<_Piece> body;
  final _Piece? layer, shoes;
  final bool traditional;
  final double score, fault;
  final Harmony harmony;
  const _Look(this.body, this.layer, this.shoes, this.score, this.fault, this.harmony, {this.traditional = false});

  Iterable<_Piece> get pieces => [...body, ?layer, ?shoes];
  bool get whole => switch (body) {
        [_Piece(type: 'Dress')] => true,
        [_Piece(type: 'Traditional') && final p] => !p.half && !p.lower,
        [final top, _] => top.type != 'Outerwear', // a jacket with nothing under it
        _ => false,
      };
}

/// Rule-based outfit picker for someone's own clothes.
///
/// It scores every sensible mix of their pieces by weather, occasion, color and
/// what they told us, and puts the best first; [shuffle] walks down that list,
/// preferring pieces that weren't just shown. The list is the same all day.
/// The explanation describes only what was actually picked.
class AIService {
  Future<RecommendationResult> predictClothes({
    required WeatherData weather,
    required List<Map<String, dynamic>> wardrobe,
    String style = 'Casual',
    Occasion? occasion,
    AboutYou? about,
    BodyShape? body,
    double sensitivity = 0.5,
    bool useCelsius = true,
    int shuffle = 0,
    Palette? palette,
    bool traditional = false,
    DateTime? now,
  }) async {
    if (wardrobe.isEmpty) {
      return RecommendationResult(items: [], reasoning: 'Your wardrobe is empty, so there is nothing to pick from yet.');
    }

    final day = now ?? DateTime.now();
    final plans = occasion ??
        switch (style) {
          'Formal' => traditional ? Occasion.wedding : Occasion.office,
          'Sporty' => Occasion.workout,
          _ => Occasion.everyday,
        };
    // Sensitivity shifts how warm it "feels": 0 = runs cold (feels 5° colder), 1 = runs warm.
    final shift = (sensitivity - 0.5) * 10;
    final feels = weather.wearTemp + shift;
    final chance = weather.rainChance.round();
    final likely = weather.rainChance > kLikelyRain;
    final rainy = isRainy(weather.condition) || likely;
    final wet = rainy || isSnowy(weather.condition) || weather.snowChance > kLikelyRain;
    final training = plans == Occasion.workout;
    final guide = AboutGuide.of(about, plans);
    final fit = FitGuide.of(body) ?? guide.fit;
    final rules = AvoidRules.of(weather: weather, feels: feels, occasion: plans, useCelsius: useCelsius);
    final heritage = traditional || plans.traditional
        ? Tradition.choices(ethnicity: about?.ethnicity, country: weather.country, region: weather.region)
            .where((c) => c.theirs).map((c) => c.tradition).firstOrNull
        : null;

    // How many warm things today asks for, counting a winter coat as two.
    final (:cooler, :warmer) = laterToday(weather, feels);
    String at(HourlyForecast h) => '${formatTemp(h.temp, useCelsius: useCelsius)} by ${h.time}';
    final need = training // moving keeps you warm
        ? (feels < -8 ? 3 : feels < 3 ? 2 : feels < 12 ? 1 : 0)
        : feels < 5 ? 3 : feels < 12 ? 2 : feels < kCold + guide.layerSooner ? 1 : 0;
    final pieces = [for (final e in wardrobe) _Piece(e)];
    // Going out, a hoodie only when it is their style for it, or there is no shirt.
    final plain = !pieces.any((p) => p.type == 'Top' && !rules.firmly(p.name, p.type))
        ? const <String>{}
        : switch (plans) {
            Occasion.date || Occasion.party => const {'Hoodie'},
            Occasion.festival => const {'Hoodie', 'T-shirt'},
            _ => const <String>{},
          };
    // Bare feet in the cold are worse than the wrong style of shoe, and a hoodie at a wedding worse than a chill.
    double speaksAgainst(_Piece p) {
      bool firm(List<AvoidRule> of) => of.any((r) => r.firm && r.hitsPiece(p.name, p.type));
      final open = p.type == 'Shoes' && RegExp(_open).hasMatch(p.name);
      return (firm(rules.weather) ? 1 : 0) +
          (firm(rules.occasion) ? plans.dressy ? 1.5 : 1 : 0) +
          (open && (wet || feels < 14) ? 1 : 0) +
          (feels < 13 && p.name.contains('linen') ? 1 : 0) +
          (plain.isNotEmpty && p.name.contains('flip') ? 0.5 : 0) +
          (style == 'Formal' && feels >= 0 && RegExp('combat|hiking').hasMatch(p.name) ? 0.5 : 0) +
          (plain.contains(p.type) && p.style != style ? 1.5 : 0);
    }

    for (final p in pieces) {
      p.against = speaksAgainst(p);
      p.score = _score(p, style: style, feels: feels, rainy: rainy, palette: palette, guide: guide, rules: rules) +
          (_cutFor(fit, p) ? 0.4 : 0) +
          0.3 * daily('${day.year}-${day.month}-${day.day} $style ${p.item['id'] ?? p.name}');
    }
    final looks = _looks(pieces, style, need: need, feels: feels, rainy: rainy, snowy: wet && !rainy, plans: plans, cools: cooler != null && !(training && cooler.temp >= 11),
        warms: warmer != null, guide: guide, heritage: heritage, traditional: traditional || plans.traditional);

    final f = formatTemp(feels, useCelsius: useCelsius);
    final selected = <Map<String, dynamic>>[];
    final reasons = <String>[];
    void add(_Piece? p, String reason) {
      if (p == null) return;
      selected.add(p.item);
      final cut = _cutFor(fit, p) ? ' The cut suits your ${body != null ? 'shape' : 'proportions'}.' : '';
      reasons.add('$reason$cut${guide.why(p.name, p.type)}${p.item['favorite'] == true ? ' One of your favorites.' : ''}');
    }

    bool inStyle(_Piece p) => p.style == style;
    // Says so when the style had to give way because nothing in it was found.
    String fromStyle(_Piece p, String what) => inStyle(p)
        ? 'One of your $style $what.'
        : pieces.any((o) => o.type == p.type && inStyle(o))
            ? 'Not one of your $style $what, but it goes with the rest today.'
            : 'You have no $style $what yet, so this comes from the rest of your wardrobe.';
    String suits(_Piece p) => palette?.has(p.name) ?? false ? ' The color suits you too.' : '';

    final look = looks.isEmpty ? null : looks[shuffle % looks.length];
    final layer = look?.layer;
    final ownsWarm = pieces.any((p) => p.warmth > 0 && (p.type == 'Outerwear' || _isTop(p)));
    _Piece? top;
    for (final p in look?.body ?? const <_Piece>[]) {
      if (p.type == 'Traditional') {
        final theirs = heritage != null && _belongsTo(heritage, p.name);
        add(p, 'Traditional, from your own wardrobe.'
            '${theirs ? ' It goes with the dress of ${heritage.place}, the background you told us about.' : ''}');
      } else if (p.type == 'Dress') {
        add(p, '${fromStyle(p, 'dresses')}${suits(p)}');
      } else if (_isBottom(p)) {
        final short = _isShorts(p) || p.bareLegs; // most skirts end at the knee
        add(p, !short && rainy
            ? 'Full length, because rain is ${likely ? 'likely' : 'around'}.'
            : !short && feels < kCold
                ? 'Full length, because it’s $f for you.'
                : fromStyle(p, p.name.contains('skirt') ? 'skirts and pants' : 'pants'));
      } else {
        top = p;
        add(p, '${_topWhy(p, layer, need, f, ownsWarm: ownsWarm)}${suits(p)}');
      }
    }
    if (layer != null) {
      add(
        layer,
        feels < kCold
            ? 'It’s $f for you, so wear this on top.'
            : rainy && layer.waterproof
                ? 'Keeps the rain off.'
                : cooler != null
                    ? 'It cools to ${at(cooler)}, so take this along.'
                    : need > 0
                        ? 'A light layer a little sooner, with your age in mind.'
                        : 'Finishes the look. Carry it if you get warm.',
      );
    }
    if (look?.shoes case final s?) add(s, fromStyle(s, 'shoes'));

    final accessories = pieces.where((p) => p.type == 'Accessory').toList()..sort(_byScore);
    _Piece? extra(String words, String reason) {
      final p = accessories.where((p) => RegExp(words).hasMatch(p.name) && !p.wrong).firstOrNull;
      add(p, reason);
      return p;
    }

    if (feels < 12 && !training && (look?.body.any((p) => p.bareLegs) ?? false)) extra('tights', 'So your legs stay warm.');
    final umbrella = rainy && !training
        ? extra('umbrella|rain', likely ? 'The chance of rain reaches $chance% today.' : 'There’s rain around right now.')
        : null;
    final cold = 'At $f you’ll want this too.';
    // The headline asks for a scarf. A beanie with a blazer only when there is nothing else.
    final warmAccessory = feels >= 8
        ? null
        : training
            ? extra('beanie|glove', cold)
            : extra('scarf', cold) ?? (style == 'Formal' ? extra('glove', cold) : null) ?? extra('beanie|glove', cold);
    if (weather.sun >= 6 && !wet) extra('sunglass', 'UV is ${weather.uv!.round()} today.');

    // ─── Explanation built from the actual picks ──────────────────────────────
    final t = formatTemp(weather.wearTemp, useCelsius: useCelsius, showUnit: true);
    final parts = <String>['${weather.condition}, and it feels like $t in ${weather.cityName}.'];

    if (shift.abs() >= 1.5) {
      final treated = formatTemp(feels, useCelsius: useCelsius, showUnit: true);
      parts.add('You run ${shift < 0 ? 'cold' : 'warm'}, so this is picked for $treated.');
    }
    if (layer != null && feels < kCold) {
      parts.add('That calls for a layer: ${layer.item['name']}.');
    } else if (top != null && feels < kCold && top.warmth > 0) {
      parts.add('That calls for something warmer: ${top.item['name']}.');
    } else if (top != null && feels >= kCold && top.warmth == 0) {
      parts.add('That’s ${feels >= 24 ? 'warm' : 'mild'} enough for something light: ${top.item['name']}.');
    }
    if (warmer != null) {
      parts.add('It warms up to ${at(warmer)}${layer != null ? ', so the layer can come off' : ''}.');
    }
    if (look != null) {
      if (look.harmony.why case final why?) parts.add(why);
      if (guide.oneColor != null && look.harmony.tonal && look.body.length == 2) {
        parts.add('One line of color from top to bottom suits ${guide.oneColor}.');
      }
    }
    if (rainy && !training) {
      final rain = likely ? 'Rain is likely ($chance%)' : 'There’s rain around';
      parts.add(umbrella != null
          ? '$rain, so take your ${umbrella.item['name']}.'
          : (weather.windKmh ?? 0) >= kTooWindy || accessories.any((p) => p.name.contains('umbrella'))
              ? '$rain.'
              : '$rain. You don’t have an umbrella in your wardrobe yet.');
    }
    if (warmAccessory != null) parts.add('It’s cold enough for your ${warmAccessory.item['name']} too.');
    final missing = look?.traditional == true
        ? null
        : _missing(pieces, style, need: need, rate: (p) {
            p.against = speaksAgainst(p);
            p.score = _score(p, style: style, feels: feels, rainy: rainy, palette: palette, guide: guide, rules: rules);
          });
    if (missing != null) {
      parts.add(missing);
    } else if (selected.length < 3) {
      parts.add('Add more $style pieces for fuller outfits.');
    }

    return RecommendationResult(
      items: selected,
      reasons: reasons,
      reasoning: parts.join(' '),
      feels: feels,
      avoid: rules.lines(selected, palette: palette),
      whole: look?.whole ?? false,
    );
  }

  /// Plain pieces most people could find, for a gap in the wardrobe.
  static const _staples = {
    'shoes': {
      'Casual': ['White sneakers', 'Brown leather loafers', 'Brown Chelsea boots', 'Navy canvas sneakers'],
      'Formal': ['Brown leather loafers', 'Black leather loafers', 'Black Chelsea boots'],
      'Sporty': ['White running shoes', 'Black running shoes'],
    },
    'pants': {
      'Casual': ['Blue jeans', 'Black jeans', 'Beige chinos', 'Beige linen trousers'],
      'Formal': ['Charcoal trousers', 'Navy trousers', 'Beige chinos'],
      'Sporty': ['Black joggers', 'Navy joggers', 'Black running shorts'],
    },
    'top': {
      'Casual': ['White T-shirt', 'Light blue Oxford shirt', 'Navy wool sweater', 'Grey sweatshirt'],
      'Formal': ['White Oxford shirt', 'Light blue Oxford shirt', 'Navy wool sweater'],
      'Sporty': ['White training T-shirt', 'Grey sweatshirt'],
    },
    'warm layer': {
      'Casual': ['Blue denim jacket', 'Navy wool coat', 'Beige trench coat', 'Black puffer jacket'],
      'Formal': ['Navy blazer', 'Charcoal wool coat', 'Beige trench coat'],
      'Sporty': ['Black windbreaker', 'Black puffer jacket'],
    },
  };

  /// When one kind of piece is all that's missing for today, the plain one that
  /// would complete the most outfits, counted with what they own.
  static String? _missing(List<_Piece> pieces, String style, {required int need, required void Function(_Piece) rate}) {
    final right = [for (final p in pieces) if (!p.wrong && !_farFrom(style, p)) p];
    final tops = right.where(_isTop).toList(), bottoms = right.where(_isBottom).toList();
    final shoes = right.where((p) => p.type == 'Shoes').toList();
    final dresses = right.where((p) => p.type == 'Dress').toList();
    // Only colors decide what goes together, so pieces of one color are weighed
    // once: a big wardrobe has a hundred thousand pairs.
    List<(_Piece, int)> colors(List<_Piece> all) {
      final by = <Swatch?, List<_Piece>>{};
      for (final p in all) {
        (by[p.color] ??= []).add(p);
      }
      return [for (final same in by.values) (same.first, same.length)];
    }
    List<(List<_Piece>, int)> pairs(List<_Piece> all, List<_Piece> others) =>
        [for (final (a, n) in colors(all)) for (final (b, m) in colors(others)) ([a, b], n * m)];
    final bodies = [
      ...pairs(tops, bottoms),
      for (final (d, n) in colors(dresses)) ([d], n),
    ];
    final cold = need > 0 && !right.any((p) => p.type == 'Outerwear') && !tops.any((p) => p.warmth >= need);
    final gaps = [
      if (bodies.isEmpty && tops.isEmpty) 'top',
      if (bodies.isEmpty && bottoms.isEmpty) 'pants',
      if (shoes.isEmpty) 'shoes',
      if (cold) 'warm layer',
    ];
    if (gaps.length != 1) return null; // no single piece would do it
    final gap = gaps.single;
    final rest = switch (gap) {
      'top' => pairs(bottoms, shoes),
      'pants' => pairs(tops, shoes),
      _ => bodies,
    };

    (String, int, double)? best;
    for (final name in _staples[gap]![style] ?? _staples[gap]!['Casual']!) {
      final type = switch (gap) { 'top' => 'Top', 'pants' => 'Pants', 'shoes' => 'Shoes', _ => 'Outerwear' };
      final p = _Piece({'name': name, 'category': '$type - $style'});
      rate(p);
      if (p.wrong || gap == 'top' && (p.warmth - need).abs() > 1 || gap == 'warm layer' && p.warmth < min(need, 2)) continue;
      var outfits = 0;
      for (final (worn, times) in rest) {
        final foot = gap == 'shoes' ? p : worn.where((e) => e.type == 'Shoes').firstOrNull;
        if (Harmony.of([for (final e in [...worn, p]) if (e != foot) e.color], shoes: foot?.color).score >= 0.7) outfits += times;
      }
      if (best == null || outfits > best.$2 || outfits == best.$2 && p.score > best.$3) best = (name, outfits, p.score);
    }
    if (best == null || best.$2 < 2) return null;
    return 'You have no $gap for this yet. ${best.$1} would complete ${best.$2} outfits with your own clothes.';
  }

  static String _topWhy(_Piece p, _Piece? layer, int need, String f, {required bool ownsWarm}) {
    if (need == 0) return p.warmth == 0 ? 'Light enough for $f.' : 'Warm for $f, but the lightest that fits today.';
    if (layer != null) return p.warmth > 0 ? 'Warm enough to wear under a layer at $f.' : 'A light base under your layer.';
    if (p.warmth > 0) return 'It’s $f for you, so this is your warm layer.';
    return ownsWarm
        ? 'It’s $f for you, so put something warm on with this.'
        : 'It’s $f for you and there’s no warm layer in your wardrobe yet, so wear something under this.';
  }

  /// Whether a piece's name says it has the cut that suits them.
  static bool _cutFor(FitGuide? fit, _Piece p) {
    final cut = switch (p.type) { 'Top' || 'T-shirt' || 'Hoodie' => fit?.top, 'Pants' => fit?.bottom, 'Dress' => fit?.dress, _ => null };
    return cut != null && p.name.replaceAll('-', ' ').contains(cut.toLowerCase().replaceAll('-', ' '));
  }

  static bool _isTop(_Piece p) => p.type == 'Top' || p.type == 'T-shirt' || p.type == 'Hoodie';
  static bool _isBottom(_Piece p) => p.type == 'Pants';
  static bool _isShorts(_Piece p) => RegExp(r'\bshorts\b').hasMatch(p.name);
  static int _byScore(_Piece a, _Piece b) => b.score.compareTo(a.score);

  /// Styles that pass for each other.
  static const _near = {
    'Casual': {'Minimalist', 'Streetwear'},
    'Formal': {'Minimalist'},
    'Minimalist': {'Casual', 'Formal'},
    'Streetwear': {'Casual'},
    'Sporty': {'Casual', 'Streetwear'},
  };

  static const _open = r'sandal|flip-?flop|slides?\b|chappal|espadrille|huarache|strappy|peep-?toe|open-?toe';

  static bool _farFrom(String style, _Piece p) => p.style != style && !(_near[style]?.contains(p.style) ?? false);

  /// How well one piece suits the day by itself.
  static double _score(
    _Piece p, {
    required String style, required double feels, required bool rainy, //
    required Palette? palette, required AboutGuide guide, required AvoidRules rules,
  }) {
    var s = p.style == style ? 1.0 : (_farFrom(style, p) ? -0.6 : 0.4);
    if (style == 'Sporty' && p.style == style) s += 0.6; // to train in, cloth made for it matters more than its color
    if (_isTop(p) || p.type == 'Dress' || p.type == 'Outerwear' || p.type == 'Traditional') {
      if (palette != null) {
        final name = styleColorIn(p.name);
        if (palette.wear.contains(name)) s += 0.5;
        if (palette.avoid.contains(name)) s -= 0.5;
      }
    }
    if (rules.all.any((r) => !r.firm && r.hitsPiece(p.name, p.type))) s -= 0.4;
    if (feels >= 25 && RegExp(r'linen|\bshorts\b|cotton|sandal').hasMatch(p.name) && !(rainy && p.type != 'Top')) s += 0.3;
    if (feels < 14 && p.name.contains('linen')) s -= 0.4;
    if (p.type == 'Shoes') {
      if (rainy && RegExp('sandal|flip').hasMatch(p.name)) s -= 1;
      if ((rainy || feels < 8) && p.name.contains('boot')) s += 0.3;
      if (feels >= 27 && p.name.contains('boot')) s -= 0.4;
    }
    if (rainy && p.type == 'Pants' && _isShorts(p)) s -= 1;
    if (rainy && p.waterproof) s += 0.6;
    s += guide.weigh(p.name, p.type) * 0.1;
    if (p.item['favorite'] == true) s += 0.2;
    return s;
  }

  static bool _belongsTo(Tradition t, String name) {
    final words = name.split(RegExp('[^a-z]+')).toSet();
    return OutfitCatalog.current.wornIn(t.place)
        .where((p) => p.type == 'Traditional')
        .any((p) => words.contains(p.name.toLowerCase().split(' ').last) || name.contains(p.name.toLowerCase()));
  }

  /// Every sensible mix, best first, then reordered so that neighbors differ.
  List<_Look> _looks(
    List<_Piece> pieces,
    String style, {
    required int need, required double feels, required bool rainy, required bool snowy, required Occasion plans, required bool cools, required bool warms, //
    required AboutGuide guide,
    required Tradition? heritage, required bool traditional,
  }) {
    final training = plans == Occasion.workout;
    // The best few of each kind are plenty, and keep this quick on a phone.
    List<_Piece> top(bool Function(_Piece) of, int most, {bool warm = false}) {
      double rank(_Piece p) => p.score - (p.wrong ? 2 : 0) + (warm ? min(need, p.warmth) : 0);
      final all = pieces.where(of).toList()..sort((a, b) => rank(b).compareTo(rank(a)));
      return all.take(most).toList();
    }

    final layers = top((p) => p.type == 'Outerwear', 6, warm: true);
    var tops = top(_isTop, 10, warm: true);
    final bottoms = top(_isBottom, 10);
    final shoes = top((p) => p.type == 'Shoes', 6);
    var dresses = top((p) => p.type == 'Dress', 6, warm: true);
    if (tops.isNotEmpty && bottoms.isNotEmpty) dresses = dresses.where((p) => !_farFrom(style, p) && !(training && p.wrong)).toList();
    if (tops.isEmpty && dresses.isEmpty) tops = layers; // a jacket is better than nothing

    final bodies = <({List<_Piece> body, bool traditional})>[
      if (tops.isEmpty) for (final b in bottoms) (body: [b], traditional: false),
      for (final t in tops)
        if (bottoms.isEmpty) (body: [t], traditional: false) else for (final b in bottoms) (body: [t, b], traditional: false),
      for (final d in dresses) (body: [d], traditional: false),
      if (traditional) for (final body in _traditional(pieces, bottoms)) (body: body, traditional: true),
    ];
    if (bodies.isEmpty) bodies.add((body: const [], traditional: false));

    final rain = rainy && feels < 26 && !(training && need == 0); // rain that a jacket is worn for
    final tights = pieces.any((p) => p.type == 'Accessory' && p.name.contains('tights'));
    bool street(_Piece p) => RegExp('coat|trench|denim|leather|blazer').hasMatch(p.name); // not for training in
    final mixes = <_Look>[];
    for (final (:body, traditional: own) in bodies) {
      for (final layer in [null, ...layers]) {
        if (layer != null && body.contains(layer)) continue;
        // On a mild day only a jacket with a job to do comes along.
        // In real heat neither a blazer nor a rain jacket has one.
        final handy = layer != null &&
            (cools || rain && layer.waterproof || style == 'Formal' && layer.jacketOfSuit && !own && feels < (layer.name.contains('linen') ? 31 : 27));
        if (layer != null && need == 0 && !handy) continue;
        for (final shoe in shoes.isEmpty ? const [null] : shoes) {
          final worn = [...body, ?layer, ?shoe];
          if (worn.isEmpty) continue;
          final under = body.fold(0, (n, p) => n + p.warmth);
          // A rain jacket is there for the rain, so over a warm sweater it isn't one layer too many.
          final shell = rain && layer != null && layer.waterproof;
          final warmth = under + (layer == null || (need == 0 && handy) ? 0 : shell ? min(layer.warmth, max(0, need - under)) : layer.warmth);
          final harmony = Harmony.of([...body, ?layer].map((p) => p.color), shoes: shoe?.color);
          var total = 0.0, weights = 0.0, wrong = 0.0;
          for (final p in worn) {
            final w = p == layer || p == shoe ? 0.8 : (body.length == 1 ? 2.0 : 1.0);
            total += p.score * w;
            weights += w;
            wrong += p.against;
            if (p.type != 'Traditional' && _farFrom(style, p)) wrong += 0.5;
          }
          // A layer for tonight, and nothing hot under one that comes off.
          if (cools && need == 0 && layer == null) wrong += 1;
          if (warms && body.isNotEmpty && body.first.warmth > 0) wrong += 0.5;
          // The headline asks for a waterproof layer, so one they have is worn.
          if (rain && layer == null && layers.any((l) => l.waterproof && !l.wrong)) wrong += 1.2;
          if (rain && layer != null && !layer.waterproof && layers.any((l) => l.waterproof && !l.wrong)) wrong += training ? 0.5 : 1.5;
          if (rain && style == 'Formal' && layer != null && layer.name.contains('parka')) wrong += 0.5; // a trench coat is dressier
          if (need > 1 && !training && layer == null && layers.any((l) => !l.wrong)) wrong += 1;
          if (training && feels >= -8 && (layer?.warmth ?? 0) > 1) wrong += 0.5;
          // Nobody trains in a street coat, unless it is bitter cold or there is nothing else warm.
          if (training && layer != null && street(layer) && (feels >= -8 || layer.warmth < 2) &&
              (!layers.every(street) || tops.any((t) => t.warmth > 0 && !t.wrong))) {
            wrong += 1;
          }
          if (feels < 12 && !training && body.any((p) => RegExp(r'\btank|\bcrop|camisole').hasMatch(p.name) && _isTop(p))) wrong += 0.5;
          if (feels < 12 && !tights && body.any((p) => p.bareLegs)) wrong += feels < 8 ? 1.5 : 0.5;
          if (feels >= 14 && feels < kCold && !own && shoe != null && RegExp(_open).hasMatch(shoe.name)) wrong += 0.5;
          if (layer != null && layer.jacketOfSuit && body.any(_isShorts)) wrong += 0.5;
          if (feels < 5 && layer != null && !shell && layer.warmth < 2 && !training && layers.any((l) => l.warmth > 1 && !l.wrong)) wrong += 1;
          if (worn.where((p) => p.print).length > 1) wrong += 0.5;
          if (shoe != null && !training && (feels < -3 || snowy ? !shoe.name.contains('boot') : feels >= 27 && shoe.name.contains('boot'))) wrong += 0.5;
          final fault = (need - warmth).abs() + wrong;
          var score = total / weights + 1.2 * harmony.score - fault;
          if (guide.oneColor != null && harmony.tonal) score += 0.25;
          if (own && heritage != null && body.any((p) => _belongsTo(heritage, p.name))) score += 0.5;
          mixes.add(_Look(body, layer, shoe, score, fault, harmony, traditional: own));
        }
      }
    }

    // Leave out mixes that are clearly wrong for today when others aren't. Own
    // traditional outfits are compared among themselves.
    List<_Look> fair(Iterable<_Look> all) {
      if (all.isEmpty) return const [];
      final least = all.map((l) => l.fault).reduce(min);
      final right = all.where((l) => l.fault <= least + 0.4).toList();
      // A little less right is still better than the same clothes again.
      if (right.length < 6) {
        right.addAll(all.where((l) => l.fault > least + 0.4 && l.fault <= least + 1 && !l.pieces.any((p) => p.wrong)));
      }
      return right..sort((a, b) => b.score.compareTo(a.score));
    }

    final own = fair(mixes.where((l) => l.traditional)), modern = fair(mixes.where((l) => !l.traditional));
    if (own.isEmpty) return _varied(modern);
    // Traditional first, then turn about, as with the ideas.
    final a = _varied(own), b = _varied(modern);
    return [
      for (var i = 0; i < max(a.length, b.length); i++) ...[if (i < a.length) a[i], if (i < b.length) b[i]],
    ];
  }

  /// Up to thirty looks. Each is the best one left once pieces from the last
  /// few looks count for less, so "Another outfit" is really another.
  static List<_Look> _varied(List<_Look> ranked) {
    final left = ranked.take(300).toList(), chosen = <_Look>[];
    while (left.isNotEmpty && chosen.length < 30) {
      double worth(_Look l) {
        var s = l.score;
        for (var back = 1; back <= 3 && back <= chosen.length; back++) {
          final before = chosen[chosen.length - back];
          for (final (i, p) in l.body.indexed) {
            if (before.body.contains(p)) s -= (i == 0 ? 0.6 : 0.35) / back;
          }
          if (l.layer != null && l.layer == before.layer) s -= 0.15 / back;
          if (l.shoes != null && l.shoes == before.shoes) s -= 0.15 / back;
        }
        return s;
      }

      var best = left.first, most = worth(left.first);
      for (final l in left.skip(1)) {
        final w = worth(l);
        if (w > most) (best, most) = (l, w);
      }
      chosen.add(best);
      left.remove(best);
    }
    return chosen;
  }

  /// Their own traditional pieces as outfits: a saree or a suit is whole, and
  /// a kurta goes with traditional trousers, or with any trousers they have.
  static List<List<_Piece>> _traditional(List<_Piece> pieces, List<_Piece> bottoms) {
    final own = pieces.where((p) => p.type == 'Traditional').toList()..sort(_byScore);
    final below = own.where((p) => p.lower).take(4).toList();
    final trousers = below.isNotEmpty ? below : bottoms.where((p) => !_isShorts(p)).take(4).toList();
    final above = own.where((p) => !p.lower).take(8).toList();
    return [
      for (final p in above)
        if (p.half && trousers.isNotEmpty) for (final b in trousers) [p, b] else [p],
      if (above.isEmpty) for (final b in below) [b],
    ];
  }
}
