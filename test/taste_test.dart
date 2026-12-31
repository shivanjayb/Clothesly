// Holds what the app would suggest against `taste.dart`, over a wide grid of
// days, plans, people and wardrobes.
//
// The grid here is a part of the whole, so that it stays quick. For all of it,
// with every outfit written out to read:
//   TASTE=all TASTE_OUT=/some/file flutter test test/taste_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/style_rules.dart';
import 'package:shivanjay/services/stylist.dart';
import 'package:shivanjay/services/traditions.dart';
import 'package:shivanjay/services/weather_service.dart';

import 'taste.dart';
import 'taste_wardrobes.dart';

final _all = Platform.environment['TASTE'] == 'all';
final _today = DateTime(2026, 12, 21);

/// Every kind of day: dry, at night, wet, windy, and one that changes by evening.
final days = <WeatherData>[
  for (final t in const <double>[-25, -16, -9, -4, 1, 4, 7, 10, 13, 16, 19, 22, 25, 28, 31, 35, 39, 45]) ...[
    _day(t, 'Sunny', uv: t < 10 ? 2 : t < 20 ? 5 : 9, humidity: t > 35 ? 30 : 50),
    _day(t, 'Clear', uv: 0, humidity: 60),
    if (t <= 1) ...[
      _day(t, 'Light snow', humidity: 85, snow: 80, uv: 1),
      _day(t, 'Light snow showers', humidity: 85, snow: 30, uv: 1),
    ] else if (t <= 35) ...[
      _day(t, 'Moderate rain', humidity: 92, rain: 85, uv: 2),
      _day(t, 'Patchy rain nearby', humidity: 80, rain: 25, uv: 3),
    ],
    if (t <= 25) _day(t, 'Overcast', wind: 48, feels: t - 4, humidity: 70, uv: 2),
    if (t > 25) _day(t, 'Partly cloudy', humidity: 82, feels: t + 3, uv: 7),
    if (t >= 10 && t <= 31) _day(t, 'Sunny', uv: 5, humidity: 50, by: t - 8),
    if (t >= 4 && t <= 19) _day(t, 'Sunny', uv: 5, humidity: 50, by: t + 9),
  ],
];

WeatherData _day(double t, String sky, {
  double wind = 8, double? feels, double humidity = 50, double rain = 0, double snow = 0, double? uv, double? by, //
  String country = 'United States of America', String? region,
}) => WeatherData(
      temp: t, condition: sky, description: sky, cityName: 'Springfield', windKmh: wind, feelsLike: feels, humidity: humidity, //
      rainChance: rain, snowChance: snow, uv: uv, country: country, region: region,
      hourly: [
        HourlyForecast(time: '3 PM', temp: t, condition: sky),
        HourlyForecast(time: '6 PM', temp: by ?? t, condition: sky),
        HourlyForecast(time: '9 PM', temp: by ?? t - 1, condition: sky),
      ],
      daily: [DailyForecast(day: 'Today', maxTemp: by != null && by > t ? by : t + 1, minTemp: by != null && by < t ? by : t - 4, condition: sky)],
    );

WeatherData _in(WeatherData w, String? country, [String? region]) => WeatherData(
      temp: w.temp, condition: w.condition, description: w.description, cityName: w.cityName, windKmh: w.windKmh, feelsLike: w.feelsLike, //
      humidity: w.humidity, rainChance: w.rainChance, snowChance: w.snowChance, uv: w.uv, country: country, region: region,
      hourly: w.hourly, daily: w.daily,
    );

const _colorings = [null, Undertone.warm, Undertone.cool, Undertone.neutral];
const _ages = [14, 30, 52, 80];

/// What went wrong, by kind, with the first few examples of each.
class _Tally {
  final count = <String, int>{}, examples = <String, List<String>>{};
  var outfits = 0;
  final _file = Platform.environment['TASTE_OUT'] == null ? null : (StringBuffer());

  void add(String who, RecommendationResult r, List<String> wrong) {
    outfits++;
    final what = r.items.map((i) => i['name']).join(', ');
    _file?.writeln('$who: $what${wrong.isEmpty ? '' : '\n     !! ${wrong.join('; ')}'}');
    for (final kind in {for (final w in wrong) w.startsWith('untrue') || w.startsWith('skips') || w.startsWith('against') ? w : w.split(':').first}) {
      count[kind] = (count[kind] ?? 0) + 1;
      final some = examples[kind] ??= [];
      if (some.length < 6) some.add('$who: $what [${wrong.where((w) => w.startsWith(kind)).join('; ')}]');
    }
  }

  void nothingWrong(String name) {
    if (_file != null) File('${Platform.environment['TASTE_OUT']}.$name').writeAsStringSync('$_file');
    final list = count.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    if (_all || list.isNotEmpty) {
      printOnFailure('$name: ${list.fold(0, (n, e) => n + e.value)} objections to $outfits outfits');
      for (final e in list) {
        printOnFailure('${e.value} x ${e.key}');
        examples[e.key]!.forEach(printOnFailure);
      }
    }
    expect(count, isEmpty, reason: 'of $outfits outfits');
  }
}

Set<Object?> _pieces(RecommendationResult r) =>
    {for (final i in r.items) if (Catalog.typeOf(i) != 'Accessory' && Catalog.typeOf(i) != 'Outerwear') i['name']};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(OutfitCatalog.load);

  test('ideas for any day, plan and person', () {
    final tally = _Tally(), stylist = Stylist();
    var turn = 0;
    for (final w in days) {
      for (final o in Occasion.values) {
        for (final gender in [Gender.man, Gender.woman, if (_all || turn % 5 == 0) Gender.nonbinary]) {
          turn++;
          for (final (k, tone) in _colorings.indexed) {
            if (!_all && k != turn % 4) continue;
            final age = _ages[(turn ~/ 3 + k) % 4];
            final womens = switch (gender) { Gender.man => false, Gender.woman => true, _ => null };
            final style = tone == null
                ? null
                : StyleProfile(undertone: tone, depth: SkinDepth.medium, wears: womens == null ? Wears.both : womens ? Wears.womenswear : Wears.menswear);
            final before = <Set<Object?>>[];
            for (var s = 0; s < 4; s++) {
              final r = stylist.suggest(weather: w, occasion: o, style: style, about: AboutYou(gender: gender, age: age), shuffle: s, now: _today);
              final wrong = objections(r, o, Air(w, r.feels), womens: womens);
              if (before.any((b) => b.length == _pieces(r).length && b.containsAll(_pieces(r)))) wrong.add('the same look again');
              before.add(_pieces(r));
              tally.add('${gender.name} $age ${tone?.name} ${o.name} ${w.wearTemp}° ${w.condition} #$s', r, wrong);
            }
          }
        }
      }
    }
    tally.nothingWrong('ideas');
  });

  test('traditional dress is of the right place, everywhere', () {
    final tally = _Tally(), stylist = Stylist();
    final some = [for (final (i, w) in days.indexed) if (_all ? i % 3 == 0 : i % 17 == 4) w];
    for (final (n, t) in Tradition.all.indexed) {
      for (final (i, w) in some.indexed) {
        for (final o in const [Occasion.wedding, Occasion.festival]) {
          for (final womens in [true, false]) {
            // There, as a guest from elsewhere, and far away with it as their own.
            for (final (theirs, here) in [(false, _in(w, t.countries.first, t.regions.firstOrNull)), (true, _in(w, 'Iceland'))]) {
              if (!_all && (n + i) % 2 != (theirs ? 0 : 1)) continue;
              final about = AboutYou(gender: womens ? Gender.woman : Gender.man, ethnicity: theirs ? (t.place == 'Georgia' ? 'Georgian' : t.place) : null);
              for (var s = 0; s < 3; s++) {
                final r = stylist.suggest(weather: here, occasion: o, about: about, shuffle: s, now: _today);
                final look = OutfitCatalog.current.looks.firstWhere((l) => l.id == r.look);
                final wrong = objections(r, o, Air(here, r.feels), womens: womens);
                final right = {t.place, Tradition.near(country: t.countries.first)?.place};
                if (look.place != null && !right.contains(look.place)) wrong.add('dress of ${look.place} in ${t.place}');
                if (!look.occasions.contains(o)) wrong.add('not for this occasion');
                final modern = o == Occasion.wedding && t.forFolkDays && !theirs;
                if (s == 0 && (look.place == null) != modern) wrong.add(modern ? 'folk dress first' : 'their dress isn’t first');
                if (look.place != null && w.wearTemp < look.low && !r.items.any((i) => '${i['name']}'.contains('wool'))) wrong.add('nothing warm over it');
                if (r.reasoning.contains('you told us about') != (theirs && look.place != null)) wrong.add('untrue: whose dress it is');
                tally.add('${t.place} ${theirs ? 'theirs' : 'there'} ${womens ? 'woman' : 'man'} ${o.name} ${w.wearTemp}° ${w.condition} #$s', r, wrong);
              }
            }
          }
        }
      }
    }
    tally.nothingWrong('traditions');
  });

  test('outfits from small and large wardrobes', () async {
    final tally = _Tally(), closet = AIService();
    for (final (n, w) in days.indexed) {
      for (final o in Occasion.values) {
        for (final womens in [true, false]) {
          for (final (k, size) in const [3, 8, 25, 100].indexed) {
            if (!_all && ((n + o.index).isOdd || k != (n ~/ 2 + o.index + (womens ? 0 : 1)) % 4)) continue;
            final own = womens ? womenswear(size) : menswear(size);
            Set<Object?>? before;
            for (var s = 0; s < 3; s++) {
              final tone = _colorings[(n + o.index) % 4];
              final r = await closet.predictClothes(
                weather: w, wardrobe: own, style: o.style, occasion: o, traditional: o.traditional, shuffle: s, now: _today, //
                about: AboutYou(gender: womens ? Gender.woman : Gender.man, age: _ages[(n ~/ 2 + o.index) % 4]),
                palette: Palette.of(tone == null ? null : StyleProfile(undertone: tone, depth: SkinDepth.medium)),
              );
              final wrong = objections(r, o, Air(w, r.feels), womens: womens, wardrobe: own);
              final worn = {for (final i in r.items) if (Catalog.typeOf(i) != 'Accessory') i['name']};
              if (size >= 25 && before != null && before.length == worn.length && before.containsAll(worn)) wrong.add('the same look again');
              before = worn;
              tally.add('$size ${womens ? 'women' : 'men'} ${tone?.name} ${o.name} ${w.wearTemp}° ${w.condition} #$s', r, wrong);
            }
          }
        }
      }
    }
    tally.nothingWrong('wardrobes');
  });

  test('odd names and missing categories are dressed as well as they can be', () async {
    const own = [
      {'id': '1', 'name': 'blue thing', 'category': 'Top - Casual'}, {'id': '2', 'name': 'H&M top', 'category': 'Top - '}, //
      {'id': '3', 'name': 'नीली कमीज़', 'category': 'Top - Casual'}, {'id': '4', 'name': 'pantalón negro', 'category': 'Pants - Casual'},
      {'id': '5', 'name': '👖', 'category': 'Pants'}, {'id': '6', 'name': '', 'category': 'Shoes - Casual'},
      {'id': '7', 'name': null, 'category': null}, {'id': '8', 'name': 'zapatos', 'category': 'Shoes - Formal'},
    ];
    for (final w in [_day(-9, 'Light snow', snow: 80), _day(16, 'Moderate rain', rain: 85), _day(35, 'Sunny')]) {
      for (final o in Occasion.values) {
        for (final wardrobe in [own, for (final one in own) [one]]) {
          final r = await AIService().predictClothes(weather: w, wardrobe: wardrobe, style: o.style, occasion: o, traditional: o.traditional, now: _today);
          final words = '${r.reasoning} ${r.reasons.join(' ')}';
          expect(words, isNot(contains('null')), reason: '${o.name} ${w.temp}: $words');
          expect(r.reasons, hasLength(r.items.length));
          if (wardrobe == own) expect(r.items.map(Catalog.typeOf).toSet(), containsAll({'Top', 'Pants', 'Shoes'}), reason: '${o.name} ${w.temp}');
        }
      }
    }
  });

  test('Another outfit is another one, or says there is none', () async {
    for (final w in [_day(-9, 'Clear'), _day(16, 'Moderate rain', rain: 85), _day(35, 'Sunny')]) {
      for (final o in Occasion.values) {
        for (final size in const [3, 8, 25]) {
          Future<RecommendationResult> pick(int s) => AIService().predictClothes(
              weather: w, wardrobe: menswear(size), style: o.style, occasion: o, traditional: o.traditional, shuffle: s, now: _today);
          Set<Object?> all(RecommendationResult r) => {for (final i in r.items) i['name']};
          final first = await pick(0), next = await nextOutfit(pick, 1, unlike: first);
          final changed = !(all(next.result).length == all(first).length && all(next.result).containsAll(all(first)));
          expect(changed, next.shuffle != null, reason: '$size ${o.name} ${w.temp}');
          if (size > 8) expect(changed, isTrue, reason: '$size ${o.name} ${w.temp}: ${all(first)}');
        }
      }
    }
  });

  test('a country typed as the background is found by its name', () {
    for (final t in Tradition.all) {
      if (t.place == 'Georgia') continue; // also a state of the US, so only "Georgian" counts
      final found = Tradition.choices(ethnicity: t.place, country: 'Iceland').where((c) => c.theirs).map((c) => c.tradition.place);
      expect(found, contains(t.place));
    }
  });
}
