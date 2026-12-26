import 'dart:math';

import '../services/weather_service.dart';
import '../theme/app_theme.dart' show formatTemp, isRainy;
import 'catalog.dart';
import 'style_rules.dart';

class RecommendationResult {
  final List<Map<String, dynamic>> items;
  final List<String> reasons; // why each item was picked, in the same order
  final String reasoning;
  final double? feels; // the temperature it was picked for, in Celsius

  RecommendationResult({required this.items, this.reasons = const [], required this.reasoning, this.feels});
}

/// The first outfit from [start] on that isn't the same pieces as [unlike].
/// `shuffle` is null when every try gave the same ones.
Future<({RecommendationResult result, int? shuffle})> nextOutfit(
  Future<RecommendationResult> Function(int shuffle) pick,
  int start, {
  RecommendationResult? unlike,
}) async {
  Set<Object?> pieces(RecommendationResult r) => {for (final e in r.items) (e['name'], e['category'])};
  final first = await pick(start);
  if (unlike == null) return (result: first, shuffle: start);
  final old = pieces(unlike);
  bool same(RecommendationResult r) => pieces(r).length == old.length && pieces(r).containsAll(old);
  if (!same(first)) return (result: first, shuffle: start);
  for (var i = start + 1; i < start + 40; i++) {
    final next = await pick(i);
    if (!same(next)) return (result: next, shuffle: i);
  }
  return (result: first, shuffle: null);
}

/// Rule-based outfit picker.
///
/// Picks are deterministic for a given day + style, so leaving and coming back
/// shows the same outfit; [shuffle] asks for a different combination.
/// The explanation describes only what was actually picked.
class AIService {
  Future<RecommendationResult> predictClothes({
    required WeatherData weather,
    required List<Map<String, dynamic>> wardrobe,
    String style = 'Casual',
    double sensitivity = 0.5,
    bool useCelsius = true,
    int shuffle = 0,
    Palette? palette,
    bool traditional = false,
  }) async {
    if (wardrobe.isEmpty) {
      return RecommendationResult(items: [], reasoning: 'Your wardrobe is empty, so there is nothing to pick from yet.');
    }

    final now = DateTime.now();
    final rng = Random(Object.hash(now.year, now.month, now.day, style, shuffle));
    T? pick<T>(List<T> list) => list.isEmpty ? null : list[rng.nextInt(list.length)];

    // Sensitivity shifts how warm it "feels": 0 = runs cold (feels 5° colder), 1 = runs warm.
    final shift = (sensitivity - 0.5) * 10;
    final feels = weather.wearTemp + shift;
    final isCold = feels < 18;
    final rainy = isRainy(weather.condition) || weather.rainChance > 40;

    String lc(Map<String, dynamic> e) => '${e['category']} ${e['name']}'.toLowerCase();
    bool ofType(Map<String, dynamic> e, List<String> keys) => keys.any(lc(e).contains);
    List<Map<String, dynamic>> inStyle(List<Map<String, dynamic>> pool) {
      final styled = pool.where((e) => Catalog.normaliseStyle(Catalog.styleOf(e)) == style).toList();
      return styled.isNotEmpty ? styled : pool;
    }

    final tops = inStyle(wardrobe.where((e) => ofType(e, ['top', 't-shirt', 'hoodie', 'outerwear', 'jacket'])).toList());
    final bottoms = inStyle(wardrobe.where((e) => ofType(e, ['pants', 'jeans', 'shorts', 'trousers'])).toList());
    final shoes = inStyle(wardrobe.where((e) => ofType(e, ['shoes', 'sneakers', 'boots'])).toList());
    final accessories = wardrobe.where((e) => ofType(e, ['accessory'])).toList();

    const warmWords = ['hoodie', 'jacket', 'sweater', 'flannel', 'outerwear', 'knit'];
    final warmTops = tops.where((e) => warmWords.any(lc(e).contains)).toList();
    final lightTops = tops.where((e) => !warmWords.any(lc(e).contains)).toList();

    final f = formatTemp(feels, useCelsius: useCelsius);
    final chance = weather.rainChance.round();
    final selected = <Map<String, dynamic>>[];
    final reasons = <String>[];
    void add(Map<String, dynamic>? item, String reason) {
      if (item == null) return;
      selected.add(item);
      reasons.add(reason);
    }

    // Says so when the style had to give way because nothing in it was found.
    String fromStyle(Map<String, dynamic>? item, String what) =>
        item != null && Catalog.normaliseStyle(Catalog.styleOf(item)) == style
            ? 'One of your $style $what.'
            : 'You have no $style $what yet, so this comes from the rest of your wardrobe.';

    // A wedding or festival starts with traditional pieces, a dress stands in
    // for top and trousers, and colours that suit the person come first.
    final own = traditional ? wardrobe.where((e) => Catalog.typeOf(e) == 'Traditional').toList() : const <Map<String, dynamic>>[];
    final dresses = inStyle(wardrobe.where((e) => Catalog.typeOf(e) == 'Dress').toList());
    final whole = own.isNotEmpty ? own : (dresses.isNotEmpty && (tops.isEmpty || rng.nextInt(3) == 0) ? dresses : null);
    List<Map<String, dynamic>> suited(List<Map<String, dynamic>> pool) {
      final best = pool.where((e) => palette?.has('${e['name']}') ?? false).toList();
      return best.isEmpty ? pool : best;
    }

    final one = whole == null ? null : pick(suited(whole));
    add(one, own.isNotEmpty ? 'Traditional, from your own wardrobe.' : fromStyle(one, 'dresses'));

    final top = one != null ? null : pick(suited(isCold && warmTops.isNotEmpty ? warmTops : (!isCold && lightTops.isNotEmpty ? lightTops : tops)));
    add(
      top,
      isCold
          ? (warmTops.isNotEmpty
              ? 'It’s $f for you, so this is your warm layer.'
              : 'It’s $f for you and there’s no warm layer in your wardrobe yet, so wear something under this.')
          : 'Light enough for $f.${palette?.has('${top?['name']}') ?? false ? ' The color suits you too.' : ''}',
    );

    final noShorts = isCold || rainy;
    final bottomPool = noShorts ? bottoms.where((e) => !lc(e).contains('shorts')).toList() : bottoms;
    final bottom = one != null ? null : pick(bottomPool.isNotEmpty ? bottomPool : bottoms);
    final covered = bottom != null && noShorts && !lc(bottom).contains('shorts');
    add(
      bottom,
      covered
          ? (rainy ? 'Full length, because rain is likely.' : 'Full length, because it’s $f for you.')
          : fromStyle(bottom, 'pants'),
    );

    final shoe = pick(shoes);
    add(shoe, fromStyle(shoe, 'shoes'));

    Map<String, dynamic>? umbrella;
    if (rainy) {
      umbrella = pick(accessories.where((e) => lc(e).contains('umbrella') || lc(e).contains('rain')).toList());
      add(umbrella, chance > 0 ? 'The chance of rain reaches $chance% today.' : 'It’s raining right now.');
    }
    Map<String, dynamic>? warmAccessory;
    if (feels < 8) {
      warmAccessory = pick(accessories.where((e) => ['beanie', 'scarf', 'glove'].any(lc(e).contains)).toList());
      add(warmAccessory, 'At $f you’ll want this too.');
    }

    // ─── Explanation built from the actual picks ──────────────────────────────
    final t = formatTemp(weather.wearTemp, useCelsius: useCelsius, showUnit: true);
    final parts = <String>['It’s ${weather.condition.toLowerCase()} and feels like $t in ${weather.cityName}.'];

    if (shift.abs() >= 1.5) {
      final treated = formatTemp(feels, useCelsius: useCelsius, showUnit: true);
      parts.add(shift < 0
          ? 'You run cold, so I treated it like $treated.'
          : 'You run warm, so I treated it like $treated.');
    }
    if (top != null) {
      parts.add(isCold
          ? 'That calls for a warmer layer: ${top['name']}.'
          : 'That’s mild enough for something light: ${top['name']}.');
    }
    if (rainy) {
      parts.add(umbrella != null
          ? 'Rain is likely ($chance%), so I added your ${umbrella['name']}.'
          : 'Rain is likely ($chance%). You don’t have an umbrella in your wardrobe yet.');
    }
    if (warmAccessory != null) parts.add('It’s cold enough for your ${warmAccessory['name']} too.');
    if (selected.length < 3) parts.add('Add more $style pieces for fuller outfits.');

    return RecommendationResult(items: selected, reasons: reasons, reasoning: parts.join(' '), feels: feels);
  }
}
