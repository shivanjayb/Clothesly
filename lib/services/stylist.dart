import 'dart:math';

import '../theme/app_theme.dart' show formatTemp, isRainy, isSnowy;
import 'about_rules.dart';
import 'ai_service.dart' show RecommendationResult, daily;
import 'avoid_rules.dart';
import 'catalog.dart';
import 'color_harmony.dart';
import 'outfit_catalog.dart';
import 'outfit_photos.dart';
import 'style_profile.dart';
import 'style_rules.dart';
import 'traditions.dart';
import 'wear_tips.dart' show kLikelyRain;
import 'weather_service.dart';

const _tops = {'Top', 'T-shirt', 'Hoodie'};
final _foulWeather = RegExp('rain|snow|ski |waterproof|wellington');
const _bare = r'sandal|espadrille|slipper|huarache|flip|chappal|\b(geta|zori)\b';

bool _dark(String name) => isDark(swatchIn(name)?.color);

/// Everything about today and the person that a look is held against.
class _Day {
  final WeatherData weather;
  final Occasion? occasion; // null for a day at home
  final StyleProfile? style;
  final AboutYou? about;
  final DateTime date;
  final RecentLooks recent;
  final double feels;
  final bool wet, strongSun;
  final AvoidRules rules;
  final AboutGuide guide;
  final FitGuide? fit;
  final Palette? palette;
  final HourlyForecast? cooler, warmer;

  _Day._(this.weather, this.occasion, this.style, this.about, this.date, this.recent, this.feels, this.rules, this.guide,
      ({HourlyForecast? cooler, HourlyForecast? warmer}) later)
      : wet = isRainy(weather.condition) || isSnowy(weather.condition) || weather.falling.chance > kLikelyRain,
        strongSun = weather.sun >= 6 && feels >= 22,
        fit = FitGuide.of(style?.body) ?? guide.fit,
        palette = Palette.of(style),
        cooler = later.cooler,
        warmer = later.warmer;

  factory _Day({
    required WeatherData weather, required Occasion? occasion, StyleProfile? style, AboutYou? about, //
    required double sensitivity, bool useCelsius = true, DateTime? now, RecentLooks? recent,
  }) {
    final feels = weather.wearTemp + (sensitivity - 0.5) * 10;
    final plans = occasion ?? Occasion.everyday;
    return _Day._(weather, occasion, style, about, now ?? DateTime.now(), recent ?? RecentLooks(), feels,
        AvoidRules.of(weather: weather, feels: feels, occasion: plans, useCelsius: useCelsius), AboutGuide.of(about, plans),
        laterToday(weather, feels));
  }

  double get _shift => feels - weather.wearTemp;
  Wears get wears => style?.wears ?? about?.wears ?? Wears.both;

  /// An hour that asks for a layer that now doesn't: later today, or a little
  /// sooner for someone who feels the cold more easily.
  double? get _layerFor {
    final at = cooler != null
        ? cooler!.temp + _shift
        : feels >= kCold && feels - guide.layerSooner < kCold
            ? feels - guide.layerSooner
            : null;
    return occasion == Occasion.workout && (at ?? 0) >= 11 ? null : at; // training keeps you warm
  }

  bool suits(CatalogGarment g) =>
      (occasion == Occasion.workout || feels < 27 || (weather.humidity ?? 0) < 65 || !RegExp('polyester|nylon').hasMatch(g.material)) &&
      !(g.rain == 0 && (g.type == 'Shoes' ? wet : g.type == 'Outerwear' && wet && !isSnowy(weather.condition))) &&
      !rules.firmly(g.name, g.type);

  static double _off(double air, int low, int high) =>
      air < low ? 0.35 + 0.15 * (low - air) : air >= high ? 0.35 + 0.15 * (air - high) : 0;

  /// What speaks against a look today; 0 when nothing does.
  double fault(CatalogLook l) {
    var f = 0.0;
    if (_layerFor case final later?) {
      f += l.layers.isEmpty ? 0.8 : _off(later, l.low, l.high) + _off(feels, l.bareLow, l.bareHigh);
    } else {
      f += _off(feels, l.low, l.high);
      if (warmer case final h? when occasion != Occasion.workout) {
        f += l.layers.isEmpty ? 0.6 : _off(h.temp + _shift, -60, l.bareHigh);
      }
    }
    for (final garment in l.worn) {
      if (garment.type == 'Accessory') continue;
      if (!suits(garment)) f += 1;
      if (strongSun && garment.type != 'Shoes' && garment.type != 'Pants') {
        final dark = garment.colors.isEmpty ? _dark(garment.name) : garment.colors.every((c) => isDark(c.color));
        if (dark) f += 0.4;
      }
    }
    if (feels >= 27 && l.layers.any((g) => feels >= g.high)) f += 0.7; // a jacket in the heat is worse than a warm shirt
    if (feels < 5 && l.low > feels - 4) f += 0.31; // in the cold, rather a coat with something to spare
    if (wet && l.rain == 0) f += 0.6;
    if (!wet && l.layers.any((g) => RegExp('rain|waterproof').hasMatch(g.name))) f += 0.5;
    return f;
  }

  /// Whether the air and the rain now are what a look is for, as it is.
  bool wearable(CatalogLook l) => feels >= l.low && feels < l.high && !(wet && l.rain == 0);

  /// How well a look suits the person, the weather's finer points and the day.
  double worth(CatalogLook l) {
    var s = 0.7 * daily('${date.year}-${date.month}-${date.day} ${occasion?.name} ${l.id}');
    for (final (i, garment) in l.worn.indexed) {
      if (garment.type == 'Accessory') continue;
      s += 0.11 * min(guide.weigh(garment.name, garment.type), 8);
      if (_cutFor(garment) case final cut? when garment.cut?.toLowerCase() == cut.toLowerCase()) s += 0.25;
      if (feels >= 24 && _breathes(garment)) s += 0.15;
      if (i > 0 || palette == null || garment.colors.isEmpty) continue;
      if (garment.colors.any(palette!.wear.contains)) s += 0.35;
      if (garment.colors.every(palette!.avoid.contains)) s -= 0.35;
    }
    if (l.rain == 2) s += wet ? 0.5 : -0.4;
    if ((weather.windKmh ?? 0) >= 30 && l.layers.any((g) => g.wind == 2)) s += 0.2;
    if (recent.daysSince(l.id, date) case final days?) s -= 1.8 - 0.1 * days;
    return s;
  }

  /// Shoes that go with [l] and that someone's work calls for more than its own,
  /// or, when the look is for [now], ones to wear when the ground spoils its own.
  CatalogGarment? betterShoes(CatalogLook l, Iterable<CatalogGarment> all, {required bool now}) {
    final own = l.worn.where((g) => g.type == 'Shoes').firstOrNull;
    if (own == null || l.place != null) return null;
    final legs = l.worn.any((g) => g.type == 'Dress' || RegExp('short|skirt').hasMatch(g.name));
    int weigh(CatalogGarment g) => guide.suitsWork(g.name, g.type) ? guide.weigh(g.name, g.type) : 0;
    final right = [
      for (final g in all)
        if (g.type == 'Shoes' && (g.who == 'all' || (g.who == 'women') == l.womens))
          if (g.places.isEmpty && feels >= g.low && !(wet && g.rain == 0) && !(!wet && _foulWeather.hasMatch(g.name)) && suits(g))
            if (l.body.every((b) => (b.formality - g.formality).abs() <= 1 && b.vibes.intersection(g.vibes).isNotEmpty)) g,
    ];
    var better = [
      if ((occasion == Occasion.office || occasion == Occasion.everyday) && !legs && feels < 28)
        for (final g in right) if (weigh(g) > weigh(own) + 2) g,
    ];
    if (better.isEmpty && now && occasion != Occasion.workout && !suits(own)) {
      better = [for (final g in right) if (feels < g.high && (legs || !g.name.contains('knee-high'))) g];
    }
    // Snow asks for grip, also of someone who trains in it.
    final (:name, :chance) = weather.falling;
    if (now && occasion == Occasion.workout && own.rain < 2 && (isSnowy(weather.condition) || name == 'Snow' && chance > kLikelyRain)) {
      better = [for (final g in right) if (g.rain == 2 && g.name.contains('running')) g];
    }
    return better.isEmpty ? null : better[(daily(l.id) * better.length).floor() % better.length];
  }

  /// The cut of [g] that suits them, when it is something with a cut to choose.
  String? _cutFor(CatalogGarment g) => RegExp('short|skirt|jogger|legging|tights|suit|tank').hasMatch(g.name)
      ? null
      : switch (g.type) { 'Pants' => fit?.bottom, 'Dress' => fit?.dress, _ => _tops.contains(g.type) ? fit?.top : null };

  /// The cut to ask for by name: only where the garment is made in every cut.
  String? cutToAskFor(CatalogGarment g) => g.cut == null && occasion != Occasion.workout && occasion != null ? _cutFor(g) : null;
}

bool _breathes(CatalogGarment g) => RegExp('linen|cotton|wicking|seersucker|chambray').hasMatch('${g.name} ${g.material}');

/// Suggests a whole outfit to aim for, from the weather, the occasion, the
/// person's colours, shape and details, and what is worn locally. The outfits
/// come from [OutfitCatalog], never from the wardrobe: `AIService` does that.
class Stylist {
  final OutfitCatalog? _catalog;
  final RecentLooks? recent; // looks to keep back for a while
  Stylist({OutfitCatalog? catalog, this.recent}) : _catalog = catalog;

  OutfitCatalog get _all => _catalog ?? OutfitCatalog.current;

  final _last = <bool, ({List<Object?> of, List<CatalogLook> looks})>{}; // by womenswear or not

  /// Load the catalog before the first call: `await OutfitCatalog.load()`.
  RecommendationResult suggest({
    required WeatherData weather,
    required Occasion occasion,
    StyleProfile? style,
    AboutYou? about,
    double sensitivity = 0.5,
    bool useCelsius = true,
    int shuffle = 0,
    OutfitPhotos photos = PhotoLibrary.empty,
    DateTime? now,
  }) {
    final day = _Day(
        weather: weather, occasion: occasion, style: style, about: about, sensitivity: sensitivity, useCelsius: useCelsius,
        now: now, recent: recent);
    final wears = day.wears;
    // `both` takes turns between the two.
    final womens = wears == Wears.womenswear || (wears == Wears.both && shuffle.isOdd);
    final turn = wears == Wears.both ? shuffle ~/ 2 : shuffle;

    // Walking on to the next outfit asks for the same list again and again.
    final of = [_all, weather, occasion, style, about, sensitivity, RecentLooks.dayOf(day.date)];
    List<CatalogLook> list(bool womens) {
      var last = _last[womens];
      if (last == null || !of.indexed.every((e) => last!.of[e.$1] == e.$2)) {
        last = _last[womens] = (of: of, looks: _lineUp(day, womens));
        if (womens && wears == Wears.both) {
          // Some looks are in both lists, with the same clothes.
          final mens = {for (final l in list(false)) _clothes(l)}, others = [for (final l in last.looks) if (!mens.contains(_clothes(l))) l];
          if (others.isNotEmpty) last = _last[womens] = (of: of, looks: others);
        }
      }
      return last.looks;
    }

    final looks = list(womens);
    if (looks.isEmpty) throw StateError('The outfit collection has not been loaded.');
    return _explain(looks[turn % looks.length], day, photos: photos, shuffle: shuffle, useCelsius: useCelsius);
  }

  static String _clothes(CatalogLook l) =>
      ([for (final g in l.worn) if (g.type != 'Accessory' && g.type != 'Outerwear') g.id]..sort()).join(' ');

  /// Looks to page through, best first: the ones right for today, or all of
  /// them. No [occasion] means a day at home, and [place] asks for the dress of
  /// one tradition.
  List<CatalogLook> browse({
    required WeatherData weather, required Occasion? occasion, String? place, bool today = true, //
    StyleProfile? style, AboutYou? about, double sensitivity = 0.5, DateTime? now,
  }) {
    final day = _Day(weather: weather, occasion: occasion, style: style, about: about, sensitivity: sensitivity, now: now);
    List<CatalogLook> of(bool womens) => place != null
        ? [for (final l in _all.looks) if (l.womens == womens && l.place == place && l.occasions.contains(occasion)) l]
        : _lineUp(day, womens, most: 1000, strict: today, all: !today);
    return switch (day.wears) {
      Wears.menswear => of(false),
      Wears.womenswear => of(true),
      Wears.both => _inTurn([of(true), of(false)]),
    };
  }

  /// The pieces of a look for the browse page, in colors that suit the person.
  List<Map<String, dynamic>> wear(
    CatalogLook look, {
    required WeatherData weather, required Occasion? occasion, StyleProfile? style, AboutYou? about, //
    double sensitivity = 0.5, OutfitPhotos photos = PhotoLibrary.empty, DateTime? now,
  }) {
    final day = _Day(weather: weather, occasion: occasion, style: style, about: about, sensitivity: sensitivity, now: now);
    final items = [
      for (final (i, (:garment, :color)) in _dye(look, day, photos).indexed)
        _item('look-${look.id}-$i', garment, garment.named(color), color, look.womens, photos, occasion?.style ?? 'Casual'),
    ];
    return [for (var slot = 0; slot < 5; slot++) ...() {
      final here = items.where((e) => Catalog.wornOrder(e) == slot);
      return slot == 2 ? here.toList().reversed : here; // the coat first, as in _explain
    }()];
  }

  static List<T> _inTurn<T>(List<List<T>> lists) => [
        for (var i = 0; i < lists.fold(0, (n, l) => max(n, l.length)); i++)
          for (final l in lists) if (i < l.length) l[i],
      ];

  /// Every look worth suggesting, best first. Weddings and festivals start with
  /// the tradition someone names as theirs, or what's worn locally, and then
  /// take turns with a modern look.
  List<CatalogLook> _lineUp(_Day day, bool womens, {int most = 60, bool strict = false, bool all = false}) {
    final o = day.occasion;
    final works = o == Occasion.office;
    final modern = _best(day, [
      for (final l in _all.looks)
        if (l.womens == womens && l.place == null)
          if (o == null ? l.atHome : l.occasions.contains(o) || works && _forWork(l, day)) l,
    ], most: most, strict: strict, all: all);
    if (o == null || !o.traditional) return modern;

    final here = day.weather;
    final places = <String>{
      for (final c in Tradition.choices(ethnicity: day.about?.ethnicity, country: here.country, region: here.region)) c.tradition.place,
      ?Tradition.near(country: here.country)?.place, // what the whole country shares
    };
    final traditional = _inTurn([
      for (final place in places)
        _ranked(
          [
            for (final l in _all.looks)
              if (l.womens == womens && l.place == place && l.occasions.contains(o) && (!strict || day.wearable(l))) l,
          ],
          // Best known first, unless the weather or the last days speak against it.
          (l, i) => day.fault(l) + 0.5 * i + (day.recent.daysSince(l.id, day.date) == null ? 0 : 1.2),
        ),
    ]);
    // Folk dress is for a guest whose own it is.
    final local = Tradition.near(country: here.country, region: here.region);
    final modernFirst = o == Occasion.wedding && (local?.forFolkDays ?? false) &&
        Tradition.named(day.about?.ethnicity, country: here.country) == null;
    return _inTurn(modernFirst ? [modern, traditional] : [traditional, modern]);
  }

  static List<CatalogLook> _ranked(List<CatalogLook> looks, double Function(CatalogLook, int) cost) {
    final costs = {for (final (i, l) in looks.indexed) l: cost(l, i)};
    return looks..sort((a, b) => costs[a]!.compareTo(costs[b]!));
  }

  static final _dayOff = RegExp('graphic|hoodie|tank|short|sweat|jogger|ringer|cargo|crop|boxy|denim skirt|\\bcap\\b|beanie|bucket hat');

  /// Some work asks for shoes that an office look rarely has.
  static bool _forWork(CatalogLook l, _Day day) =>
      l.occasions.contains(Occasion.everyday) &&
      !l.worn.any((g) => _dayOff.hasMatch(g.name)) &&
      l.pieces.any((p) => p.garment.type == 'Shoes' && day.guide.suitsWork(p.garment.name, 'Shoes')) &&
      l.pieces.every((p) => p.garment.formality >= 2);

  /// The looks nothing speaks against, or the closest ones, reordered so that
  /// neighbors really differ.
  static List<CatalogLook> _best(_Day day, List<CatalogLook> looks, {required int most, bool strict = false, bool all = false}) {
    if (looks.isEmpty) return looks;
    final faults = {for (final l in looks) l: day.fault(l)};
    // Shoes someone's work calls for come before everything but the weather.
    int shoes(CatalogLook l) => [
          for (final g in l.worn)
            if (g.type == 'Shoes' && day.guide.suitsWork(g.name, g.type)) day.guide.weigh(g.name, g.type),
        ].fold(0, max);
    final calm = looks.where((l) => faults[l]! < 0.3);
    final right = (calm.isEmpty ? looks : calm).map(shoes).reduce(max);
    if (right > 0 && !all) {
      for (final l in looks) {
        if (shoes(l) <= right - 3) faults[l] = faults[l]! + 0.7;
      }
    }

    final ranked = [...looks]..sort((a, b) => faults[a]!.compareTo(faults[b]!));
    final least = faults[ranked.first]!;
    final fair = all
        ? ranked
        : strict
            ? ranked.where((l) => faults[l]! < 0.3).toList()
            : ranked.where((l) => faults[l]! <= least + 0.3).toList();
    if (!strict && fair.length < 24) {
      // A little less right, and so further down the list. In a frost or heat few
      // are made for, the closest few still beat the same one again.
      final more = ranked.skip(fair.length).toList();
      fair.addAll(more.indexed.take(24 - fair.length).where((e) => fair.length + e.$1 < 4 || faults[e.$2]! <= least + (fair.length + e.$1 < 8 ? 1 : 0.55)).map((e) => e.$2).toList());
    }
    final worth = {for (final l in fair) l: day.worth(l) - 1.5 * faults[l]!};
    fair.sort((a, b) => worth[b]!.compareTo(worth[a]!));
    return _varied(fair.take(max(most, 160)).toList(), worth, most);
  }

  /// Each is the best one left once garments from the last few count for less,
  /// so "Another outfit" is really another.
  static List<CatalogLook> _varied(List<CatalogLook> ranked, Map<CatalogLook, double> worth, int most) {
    final left = [...ranked], chosen = <CatalogLook>[];
    final less = <CatalogGarment, double>{}; // how freshly a garment was shown
    while (left.isNotEmpty && chosen.length < most) {
      double now(CatalogLook l) {
        var s = worth[l]!;
        for (final garment in l.worn) {
          final seen = less[garment];
          if (seen != null) {
            s -= seen * switch (garment.type) { 'Outerwear' => 0.4, 'Shoes' => 0.3, 'Accessory' => 0.1, _ => 1.1 };
          }
        }
        return s;
      }

      var best = left.first, high = now(best);
      for (final l in left.skip(1)) {
        if (worth[l]! <= high) break; // the rest can only be worth less
        final s = now(l);
        if (s > high) (best, high) = (l, s);
      }
      chosen.add(best);
      left.remove(best);
      less.updateAll((_, v) => v * 0.75);
      for (final g in best.worn) {
        less[g] = 1;
      }
    }
    return chosen;
  }

  // ─── Colors ────────────────────────────────────────────────────────────────

  /// The look in the colors that suit someone best. It keeps the catalog's own
  /// colors unless their palette, strong sun or a photo speaks for others that
  /// go together just as well.
  List<CatalogPiece> _dye(CatalogLook look, _Day day, OutfitPhotos photos, {bool now = false}) {
    final pieces = [...look.pieces];
    if (day.betterShoes(look, _all.garments.values, now: now) case final g?) {
      final at = pieces.indexWhere((p) => p.garment.type == 'Shoes');
      final was = pieces[at].color;
      pieces[at] = (garment: g, color: g.colors.contains(was) ? was : g.colors.firstOrNull);
    }
    bool counts(CatalogPiece p) =>
        p.color != null && p.garment.type != 'Shoes' && (p.garment.type != 'Accessory' || p.garment.name.contains('waistcoat'));
    // Pieces in one color belong together, like a suit, and change together.
    Set<int> alike(int of) => {for (final (i, p) in pieces.indexed) if (counts(p) && p.color == pieces[of].color) i};
    final leads = pieces.indexWhere((p) => counts(p) && p.garment.type != 'Pants' && p.garment.type != 'Outerwear');
    if (leads < 0) return pieces;
    final lead = alike(leads);
    final legs = pieces.indexWhere((p) => counts(p) && p.garment.type == 'Pants');
    final base = legs < 0 || lead.contains(legs) ? const <int>{} : alike(legs);

    List<StyleColor> shared(Set<int> of) =>
        [for (final c in pieces[of.first].garment.colors) if (of.every((i) => pieces[i].garment.colors.contains(c))) c];
    final palette = day.palette;
    final who = look.womens ? 'woman' : 'man';
    double shown(Set<int> of, StyleColor c) {
      final g = pieces[of.first].garment;
      final has = g.photo == null ? const <String>{} : photos.coloursOf(g.photo!, who: who);
      return has.isEmpty || has.contains(c.name) ? 0 : -0.4;
    }

    final guests = day.occasion == Occasion.wedding && look.womens;
    final small = {for (final p in pieces) if (p.garment.type == 'Accessory') ?p.color};
    final legsColors = base.isEmpty
        ? const <StyleColor?>[null]
        : <StyleColor?>[for (final b in shared(base)) if (b.base || b.name == 'White' || b == pieces[legs].color) b];
    (double, StyleColor, StyleColor?)? best;
    for (final c in shared(lead)) {
      final own = c == pieces[leads].color;
      // Left to the couple, and in many places to mourning.
      if (guests && !own && (look.place == null ? const {'White', 'Cream', 'Stone'} : const {'White', 'Black'}).contains(c.name)) continue;
      var s = shown(lead, c) + (own ? 0.25 : 0) + 0.5 * daily('${day.date.day} ${look.id} ${c.name}');
      if (palette != null) {
        final at = palette.wear.indexOf(c);
        s += at >= 0 ? 1 - 0.05 * at : palette.avoid.contains(c) ? -1 : 0;
      }
      if (day.strongSun && isDark(c.color)) s -= 1.6;
      if (small.contains(c)) s -= 0.4;
      for (final b in legsColors) {
        var t = s + (b == null ? 0 : shown(base, b) + (b == pieces[legs].color ? 0.2 : 0));
        if (b == c) t -= day.guide.oneColor != null ? 0.2 : 0.7;
        if (b != null && b != c && isDark(b.color) && isDark(c.color)) t -= 0.3;
        if (b != null && day.guide.oneColor != null && closeInTone(b.color, c.color)) t += 1.1;
        final mix = Harmony.of([
          for (final (i, p) in pieces.indexed)
            if (p.garment.type != 'Accessory' && p.garment.type != 'Shoes')
              lead.contains(i) ? swatchOf(c) : base.contains(i) ? swatchOf(b!) : p.color != null ? swatchOf(p.color!) : swatchIn(p.garment.name),
        ]);
        if (mix.score < 0.7 && !(own && (b == null || b == pieces[legs].color))) continue;
        t += 0.5 * mix.score;
        if (best == null || t > best.$1) best = (t, c, b);
      }
    }
    if (best == null) return pieces;
    for (final i in lead) {
      pieces[i] = (garment: pieces[i].garment, color: best.$2);
    }
    for (final i in base) {
      pieces[i] = (garment: pieces[i].garment, color: best.$3);
    }
    return pieces;
  }

  static Map<String, dynamic> _item(
      String id, CatalogGarment g, String name, StyleColor? colour, bool womens, OutfitPhotos photos, String style) {
    final photo = g.photo == null ? null : photos.of(g.photo!, who: womens ? 'woman' : 'man', colour: colour?.name);
    return {
      'id': id,
      'name': name,
      'category': '${g.type} - $style',
      'image_url': photo?.url,
      'image_credit': photo?.credit,
      'image_source': photo?.source,
    };
  }

  // ─── Saying why ────────────────────────────────────────────────────────────

  RecommendationResult _explain(CatalogLook look, _Day day,
      {required OutfitPhotos photos, required int shuffle, required bool useCelsius}) {
    final occasion = day.occasion!;
    final (:weather, :feels, :guide, :fit, :palette, :cooler, :warmer) = (
      weather: day.weather, feels: day.feels, guide: day.guide, fit: day.fit, palette: day.palette, cooler: day.cooler, warmer: day.warmer, //
    );
    final f = formatTemp(feels, useCelsius: useCelsius);
    final likely = weather.rainChance > kLikelyRain;
    final rainy = isRainy(weather.condition) || likely;
    final falls = likely ? 'likely' : 'around';
    final style = day.style, about = day.about, wears = day.wears;
    String at(HourlyForecast h) => '${formatTemp(h.temp, useCelsius: useCelsius)} by ${h.time}';

    final items = <Map<String, dynamic>>[];
    final reasons = <String>[];
    void add(CatalogGarment g, StyleColor? colour, String reason) {
      final cut = look.place == null ? day.cutToAskFor(g) : null;
      final name = cut == null ? g.named(colour) : _upper([cut, ?colour?.name.toLowerCase(), g.name].join(' '));
      items.add(_item('idea-${occasion.name}-$shuffle-$name', g, name, colour, look.womens, photos, occasion.style));
      reasons.add(reason);
    }

    void extra(String type, String name, String reason) {
      items.add({
        'id': 'idea-${occasion.name}-$shuffle-$name', 'name': name, 'category': '$type - ${occasion.style}', //
        'image_url': null, 'image_credit': null, 'image_source': null,
      });
      reasons.add(reason);
    }

    String flatters(StyleColor? c) => c == null || palette == null || !palette.wear.contains(c)
        ? ''
        : ' ${c.name} suits your ${style!.undertone!.label.toLowerCase()} undertone.';
    String cutWhy(CatalogGarment g) => day.cutToAskFor(g) == null ? '' : ' ${_upper(fit!.why)}.';

    final pieces = _dye(look, day, photos, now: true);
    if (_tightsFor(look, pieces, day) case final p?) pieces.add(p);
    final worn = [for (final p in pieces) if (p.garment.type != 'Accessory') p];
    final layers = [for (final p in worn) if (p.garment.type == 'Outerwear') p];
    final shoes = worn.where((p) => p.garment.type == 'Shoes').firstOrNull;
    Swatch? swatch(CatalogPiece p) => p.color != null ? swatchOf(p.color!) : swatchIn(p.garment.name);

    final local = look.place != null;
    final theirs = local &&
        Tradition.choices(ethnicity: about?.ethnicity, country: weather.country, region: weather.region)
            .any((c) => c.theirs && c.tradition.place == look.place);
    Harmony? harmony;

    if (local) {
      for (final (i, (:garment, :color)) in pieces.indexed) {
        // The dress stays as it is worn there; only the way to it needs other shoes.
        final barefoot = garment.type == 'Shoes' && RegExp(_bare).hasMatch(garment.name);
        final onTheWay = !barefoot ? '' : feels < 10 ? 'It feels like $f' : day.wet ? 'It’s wet outside' : '';
        add(
          garment,
          color,
          i == 0
              ? '${theirs ? 'Traditional dress from ${look.place}, the background you told us about.' : 'Traditional dress from ${look.place}.'}'
                  '${flatters(color)}'
              : 'Goes with it in ${look.place}.${onTheWay.isEmpty ? '' : ' $onTheWay, so wear closed shoes on the way.'}',
        );
      }
      if (feels < look.low) {
        extra('Outerwear', look.low - feels > 8 ? 'Charcoal wool coat' : 'Charcoal wool shawl', 'It feels like $f for you, so carry a warm layer.');
      }
    } else {
      // When it warms up, what's under the layer is for the middle of the day.
      final sheds = warmer != null && layers.isNotEmpty && look.bareHigh > warmer.temp + feels - weather.wearTemp;
      String cloth(CatalogGarment g) => sheds
          ? 'Light enough for ${at(warmer)}. Keep the layer on until then.'
          : _fabric(g, feels, f, weather, layered: layers.isNotEmpty, training: occasion == Occasion.workout);
      final tights = pieces.any((p) => p.garment.name.contains('tights') && p.garment.type == 'Accessory');
      final neck = occasion == Occasion.workout ? null : necklineFor(style?.face);
      final top = worn.where((p) => p.garment.type != 'Pants' && p.garment.type != 'Outerwear').first;

      String legs(CatalogPiece p) {
        final name = p.garment.name;
        final open = RegExp('short|skirt').hasMatch(name);
        final length = open
            ? tights
                ? 'With tights it suits $f.'
                : feels >= 28 ? 'Keeps you cool at $f.' : feels >= kCold ? 'Warm enough for bare legs at $f.' : 'Comfortable at $f.'
            : name.contains('cropped')
                ? 'Comfortable at $f.'
                : rainy
                    ? 'Full length, because rain is $falls.'
                    : feels < 12
                        ? 'Full length, because it feels like $f.'
                        : feels < 28 ? 'Full length, and comfortable at $f.' : 'Full length, but light enough for $f.';
        final (b, c) = (p.color, swatch(top));
        final line = b != null && c != null && closeInTone(b.color, c.color);
        final color = b == null
            ? ''
            : !line
                ? ' ${b.name} lets the top stand out.'
                : guide.oneColor != null
                    ? ' ${b.name} keeps to one line of color, which suits ${guide.oneColor}.'
                    : ' ${b.name} stays close to the color of the top.';
        return '$length$color${cutWhy(p.garment)}${guide.why(name, p.garment.type)}';
      }

      String over(CatalogPiece p) {
        final g = p.garment;
        final why = layers.length > 1 && p == layers.first
            ? 'Part of the look, so keep it on indoors.'
            : cooler != null
                ? 'It cools to ${at(cooler)}, so take a layer.'
                : feels < kCold
                    ? 'It feels like $f for you, so add a layer.'
                    : guide.layerSooner > 0 && feels - guide.layerSooner < kCold
                        ? 'A light layer a little sooner, with your age in mind.'
                        : rainy && g.rain == 2
                            ? 'Keeps the rain off.'
                            : 'Finishes the look. Carry it if you get warm.';
        return '$why${guide.why(g.name, g.type)}';
      }

      for (final p in pieces) {
        final (:garment, :color) = p;
        final why = guide.why(garment.name, garment.type);
        switch (garment.type) {
          case 'Pants':
            add(garment, color, legs(p));
          case 'Outerwear':
            add(garment, color, over(p));
          case 'Shoes':
            final closed = rainy && !RegExp(_bare).hasMatch(garment.name);
            add(garment, color, '${closed ? 'Closed shoes, because rain is $falls.' : 'Right for ${_dressedFor(occasion)}.'}$why');
          case 'Accessory':
            // Small things only when today has a use for them.
            if (day.suits(garment) && feels >= garment.low - 4 && feels < garment.high + 4 && !(rainy && garment.rain == 0) &&
                !(day.wet && RegExp(r'\b(hat|cap)\b').hasMatch(garment.name)) &&
                !(weather.sun < 3 && garment.name.contains('sun hat'))) {
              add(garment, color, _finish(garment, matches: color != null && color == shoes?.color, suit: layers.isNotEmpty, f: f, day: day));
            }
          default:
            final dress = garment.type == 'Dress';
            add(garment, color, '${cloth(garment)}${flatters(color)}${cutWhy(garment)}$why${dress || neck == null ? '' : ' $neck'}');
        }
      }
      harmony = Harmony.of([for (final p in worn) if (p != shoes) swatch(p)], shoes: shoes == null ? null : swatch(shoes));
    }

    // Whatever else the air asks for.
    if (rainy && occasion != Occasion.workout && (weather.windKmh ?? 0) < kTooWindy) {
      final chance = weather.rainChance.round();
      extra('Accessory', 'Black umbrella', chance > 0 ? 'The chance of rain reaches $chance% today.' : 'There’s rain around right now.');
    }
    if ((weather.aqi ?? 0) > 100) {
      extra('Accessory', 'N95 mask', 'Air quality is ${aqiLabel(weather.aqi!).toLowerCase()} (AQI ${weather.aqi}), so cover up outdoors.');
    }
    if (weather.sun >= 6 && !day.wet) {
      extra('Accessory', 'Sunglasses', 'UV is ${weather.uv!.round()} today. Wear sunscreen too.');
    }
    final running = _all.garments['running-gloves'];
    if (feels < 8 && occasion == Occasion.workout) {
      if (running != null && !items.any((i) => '${i['name']}'.contains('glove'))) {
        add(running, running.colors.firstOrNull, 'At $f your hands get cold first.');
      }
    } else if (feels < 8 && !local && !items.any((i) => '${i['name']}'.contains('scarf'))) {
      final has = _all.garments['wool-scarf'];
      final taken = {for (final p in worn) p.color};
      final free = [...?has?.colors.where((c) => c.base && !taken.contains(c))];
      final colour = free.isEmpty
          ? styleColors.firstWhere((c) => c.name == 'Charcoal')
          : free[(daily('${look.id} scarf') * free.length).floor() % free.length];
      if (has == null) {
        extra('Accessory', '${colour.name} wool scarf', 'At $f you’ll want this too.');
      } else {
        add(has, colour, 'At $f you’ll want this too.');
      }
    }

    // Top to toe, then the extras.
    final order = [for (var i = 0; i < items.length; i++) i]
      ..sort((a, b) {
        final slots = Catalog.wornOrder(items[a]).compareTo(Catalog.wornOrder(items[b]));
        // A coat before the jacket under it: it is what shows, also on the model.
        return slots != 0 ? slots : Catalog.typeOf(items[a]) == 'Outerwear' ? b.compareTo(a) : a.compareTo(b);
      });

    return RecommendationResult(
      look: look.id,
      items: [for (final i in order) items[i]],
      reasons: [for (final i in order) reasons[i]],
      avoid: day.rules.lines(items, palette: palette),
      feels: feels,
      reasoning: [
        'Picked for ${_dressedFor(occasion)} at ${formatTemp(weather.wearTemp, useCelsius: useCelsius, showUnit: true)} in ${weather.cityName.split(',').first}.',
        if (local)
          theirs
              ? 'It follows the traditional dress of ${look.place}, the background you told us about. Ask for another outfit to see a modern one.'
              : 'It follows the traditional dress of ${look.place}. Ask for another outfit to see a modern one.',
        if (!local && warmer != null) 'It warms up to ${at(warmer)}.',
        ?harmony?.why,
        if (palette != null) palette.why,
        if (!local && fit != null) FitGuide.of(style?.body) != null ? 'For your shape, ${fit.why}.' : '${_upper(fit.why)}.',
        if (style == null && wears != Wears.both)
          'Shown as ${wears.label.toLowerCase()}, going by the ${about?.gender != null ? 'gender you gave' : 'model you chose'}. Add your style to change that.'
        else if (style == null)
          'Add your style to get your own colors and fits.',
      ].join(' '),
    );
  }

  /// Tights for bare legs in the cold, when the look has none of its own.
  CatalogPiece? _tightsFor(CatalogLook look, List<CatalogPiece> pieces, _Day day) {
    if (!look.womens || look.place != null || day.feels >= 12 || day.occasion == Occasion.workout) return null;
    bool any(bool Function(CatalogGarment) of) => pieces.any((p) => of(p.garment));
    if (any((g) => RegExp('tights|gown').hasMatch(g.name)) || !any((g) => g.type == 'Dress' || g.name.contains('skirt'))) return null;
    final g = _all.garments[day.feels >= 7 && look.body.first.formality >= 4 ? 'sheer-tights' : 'wool-tights'];
    return g == null ? null : (garment: g, color: g.colors.firstOrNull);
  }

  static String _fabric(CatalogGarment g, double feels, String f, WeatherData w, {required bool layered, required bool training}) {
    final humid = (w.humidity ?? 0) >= 65;
    if (feels >= 24) {
      if (_breathes(g)) {
        return humid
            ? 'It breathes, which helps at $f with ${w.humidity!.round()}% humidity.'
            : 'It breathes, which helps at $f.';
      }
      return 'Light enough for $f.';
    }
    if (feels < 16 && feels < g.low) {
      return layered ? 'A light base under your layer.' : training ? 'You’ll warm up once you start.' : 'Comfortable at $f.';
    }
    if (feels < 16 && layered) return 'Warm enough to wear under a layer at $f.';
    return feels < 16 ? 'Warm enough for $f.' : 'Comfortable at $f.';
  }

  static String _finish(CatalogGarment g, {required bool matches, required bool suit, required String f, required _Day day}) {
    bool is_(String words) => RegExp(words).hasMatch(g.name);
    if (is_('tights')) return 'Keeps your legs warm at $f.';
    if (is_('gym|headband|running')) return 'Handy when you train.';
    if (is_('scarf|glove|beanie') && day.feels < 16) return 'At $f you’ll want this too.';
    if (is_('clutch')) return 'Just big enough for the few things you need.';
    if (is_('bag|backpack')) return 'Room for what you carry.';
    if (is_('belt') && matches) return 'It matches the shoes.';
    if (is_(r'\bhat|\bcap\b') && day.weather.sun >= 3 && !day.wet) return 'Shade for your face.';
    if (suit && is_(r'\btie\b|pocket square|waistcoat')) return 'Finishes the jacket.';
    return 'A small finishing touch.';
  }

  static String _dressedFor(Occasion o) => switch (o) {
        Occasion.everyday => 'an everyday look',
        Occasion.office => 'the office',
        Occasion.formal => 'a business day',
        Occasion.college => 'a day at college',
        Occasion.wedding => 'a wedding',
        Occasion.festival => 'a festival',
        Occasion.party => 'a party',
        Occasion.date => 'a date',
        Occasion.workout => 'a workout',
        Occasion.travel => 'a travel day',
      };

  static String _upper(String s) => s[0].toUpperCase() + s.substring(1);
}

/// US air quality index, in the EPA's own words.
String aqiLabel(int aqi) => switch (aqi) {
      <= 50 => 'Good',
      <= 100 => 'Moderate',
      <= 150 => 'Unhealthy for sensitive groups',
      <= 200 => 'Unhealthy',
      <= 300 => 'Very unhealthy',
      _ => 'Hazardous',
    };
