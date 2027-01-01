import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/color_harmony.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/services/sample_wardrobe.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/style_rules.dart';
import 'package:shivanjay/services/stylist.dart';
import 'package:shivanjay/services/traditions.dart';
import 'package:shivanjay/services/try_on.dart';
import 'package:shivanjay/services/weather_service.dart';

import 'taste_wardrobes.dart';

final _day = DateTime(2026, 12, 26);

WeatherData _weather(double temp, {double rain = 0, double? uv, double? humidity, double? wind, String condition = 'Overcast', String? country, String? region,
        Map<String, double> later = const {}}) =>
    WeatherData(
        temp: temp, condition: condition, description: '', cityName: 'Pune, India', rainChance: rain, uv: uv, //
        humidity: humidity, windKmh: wind, country: country, region: region, //
        hourly: [
          HourlyForecast(time: 'Now', temp: temp, condition: condition),
          for (final MapEntry(:key, :value) in later.entries) HourlyForecast(time: key, temp: value, condition: condition),
        ]);

Map<String, dynamic> _piece(String name, String category, {bool favorite = false}) =>
    {'id': name, 'name': name, 'category': category, 'favorite': favorite};

Future<RecommendationResult> _own(List<Map<String, dynamic>> wardrobe, WeatherData weather,
        {Occasion occasion = Occasion.everyday, AboutYou? about, Palette? palette, BodyShape? body, int shuffle = 0, double sensitivity = 0.5, DateTime? now}) =>
    AIService().predictClothes(
        weather: weather, wardrobe: wardrobe, style: occasion.style, occasion: occasion, about: about, palette: palette, body: body, //
        shuffle: shuffle, sensitivity: sensitivity, traditional: occasion.traditional, now: now ?? _day);

RecommendationResult _idea(WeatherData weather, Occasion occasion, {AboutYou? about, StyleProfile? style, int shuffle = 0}) =>
    Stylist().suggest(weather: weather, occasion: occasion, about: about, style: style, shuffle: shuffle, now: _day);

String _names(RecommendationResult r) => r.items.map((i) => i['name']).join(', ');
String _all(RecommendationResult r) => '${_names(r)} ${r.reasons.join(' ')} ${r.reasoning} ${r.avoid}';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await OutfitCatalog.load();
  });

  test('details survive being saved, as a year of birth', () {
    const a = AboutYou(name: ' Sam ', age: 34, gender: Gender.nonbinary, ethnicity: 'Punjabi', job: 'Nurse', heightCm: 171.5, weightKg: 64);
    final row = a.toRow();
    expect(row['birth_year'], DateTime.now().year - 34);
    expect(row['full_name'], 'Sam');
    final back = AboutYou.fromRow(row);
    expect(back.toRow(), row);
    expect((back.age, back.heightCm, back.weightKg), (34, 171.5, 64));
    expect(AboutYou.fromRow(null).isEmpty, isTrue);
    expect(const AboutYou(name: '  ').isEmpty, isTrue);
    expect(const AboutYou(age: 20).isEmpty, isFalse);
  });

  test('occasions come in the order people look for them', () {
    expect(Occasion.values.map((o) => o.name), [
      'everyday', 'office', 'formal', 'college', 'date', 'party', 'wedding', 'festival', 'workout', 'travel', //
    ]);
    expect(Occasion.formal.label, 'Business');
    expect((Occasion.college.label, Occasion.college.style), ('College', 'Casual'));
  });

  test('photo try-on stays off', () => expect(kTryOnActive, isFalse));

  group('colors', () {
    double score(List<String> names) => Harmony.of(names.map(swatchIn)).score;
    test('one color with quiet ones beats two strong ones', () {
      expect(score(['Teal T-shirt', 'Navy Chinos']), greaterThan(score(['Coral T-shirt', 'Emerald Trousers'])));
      expect(score(['Cream Sweater', 'Camel Trousers']), greaterThan(0.9));
      expect(score(['Rust Shirt', 'Teal Trousers']), greaterThan(score(['Mustard Shirt', 'Cobalt Trousers', 'Rose Jacket'])));
    });
    test('the reason names the colors and stays quiet when they are unknown', () {
      expect(Harmony.of(['Teal T-shirt', 'Blue Jeans'].map(swatchIn)).why, 'Teal leads, and denim keeps it calm.');
      expect(Harmony.of(['Black Tee', 'Black Jeans'].map(swatchIn)).why, startsWith('Black all the way'));
      expect(Harmony.of(['Tee', 'Trousers'].map(swatchIn)).why, isNull);
    });
  });

  group('what not to wear', () {
    List<String> what(RecommendationResult r) => r.avoid.map((a) => a.what).toList();
    test('follows the weather, with the real numbers', () {
      final cold = _idea(_weather(9, rain: 70), Occasion.office);
      expect(cold.avoid, contains((what: 'Shorts and sandals', why: 'It feels like 9°.')));
      expect(cold.avoid, contains((what: 'Suede and canvas shoes', why: 'Rain is likely, up to 70%.')));
      final hot = _idea(_weather(33, uv: 9), Occasion.everyday,
          style: const StyleProfile(depth: SkinDepth.deep, undertone: Undertone.warm));
      expect(what(hot), containsAll(['Heavy knits', 'Dark tops in strong sun']));
    });
    test('follows the occasion and the palette', () {
      expect(what(_idea(_weather(20), Occasion.formal)), contains('Ripped jeans'));
      const style = StyleProfile(depth: SkinDepth.light, undertone: Undertone.cool);
      final named = Palette.of(style)!.avoid.first.name;
      expect(what(_idea(_weather(20), Occasion.formal, style: style)).last, startsWith(named));
    });
    test('never contradicts what they own, whatever the day', () async {
      final wardrobe = [for (final p in samplePieces) _piece(p.name, p.category)];
      for (final o in Occasion.values) {
        for (var t = -8.0; t <= 40; t += 6) {
          for (final rain in [0.0, 80.0]) {
            for (var n = 0; n < 6; n++) {
              final r = await _own(wardrobe, _weather(t, rain: rain, uv: 8, humidity: 70, wind: 40), occasion: o, shuffle: n);
              expect(r.avoid.length, inInclusiveRange(2, 4), reason: '$o $t ${_names(r)} ${r.avoid}');
              final worn = _names(r).toLowerCase();
              for (final w in what(r)) {
                final word = switch (w) {
                  'Shorts' || 'Shorts and sandals' => 'shorts',
                  'Heavy knits' => RegExp('sweater|hoodie'),
                  'A thick coat' => 'coat',
                  'Sneakers' => 'sneaker',
                  'Jeans' || 'Jeans and T-shirts' => 'jeans',
                  'T-shirts and hoodies' => RegExp('t-shirt|hoodie'),
                  'Boots and dress shoes' => RegExp('boots|oxford shoes|heels'),
                  _ => 'nothing like this',
                };
                expect(worn, isNot(contains(word)), reason: '$o $t $w');
              }
            }
          }
        }
      }
    });
  });

  group('the whole day', () {
    final wardrobe = [
      _piece('White T-shirt', 'T-shirt - Casual'), _piece('Cream Hoodie', 'Hoodie - Casual'), //
      _piece('Denim Jacket', 'Outerwear - Casual'), _piece('Stone Chinos', 'Pants - Casual'),
    ];
    test('brings a layer for a cool evening', () async {
      final day = _weather(24, later: {'6 PM': 19, '9 PM': 13, '12 AM': 4});
      final own = await _own(wardrobe, day);
      expect(_names(own), 'White T-shirt, Stone Chinos, Denim Jacket');
      expect(own.reasons.last, 'It cools to 13° by 9 PM, so take this along.');
      expect(_all(_idea(day, Occasion.everyday)), contains('It cools to 13° by 9 PM, so take a layer.'));
      // Tonight after midnight is another day.
      expect(_names(await _own(wardrobe, _weather(24, later: {'9 PM': 21, '12 AM': 4}))), isNot(contains('Jacket')));
    });
    test('goes light under a layer when it warms up', () async {
      final day = _weather(13, later: {'12 PM': 20, '3 PM': 25});
      final own = await _own(wardrobe, day);
      expect(_names(own), 'White T-shirt, Stone Chinos, Denim Jacket');
      expect(own.reasoning, contains('It warms up to 25° by 3 PM, so the layer can come off.'));
      final idea = _idea(day, Occasion.everyday);
      expect(_all(idea), allOf(contains('Light enough for 25° by 3 PM'), contains('so add a layer')));
    });
  });

  test('training clothes are for training, also in the cold', () async {
    final wardrobe = [
      for (final s in sampleWardrobe(PhotoLibrary.empty, Wears.menswear)) _piece(s.piece.name, s.piece.category), //
    ];
    for (final t in [9.0, 16.0, 26.0]) {
      final names = _names(await _own(wardrobe, _weather(t), occasion: Occasion.workout));
      expect(names, allOf(contains('Running Shoes'), isNot(contains('Tailored')), isNot(contains('Knit'))));
    }
  });

  group('their own wardrobe', () {
    test('puts the best colors together', () async {
      final r = await _own([
        _piece('Coral Shirt', 'Top - Casual'), _piece('Emerald Trousers', 'Pants - Casual'), //
        _piece('Navy Chinos', 'Pants - Casual'), _piece('White Sneakers', 'Shoes - Casual'),
      ], _weather(21));
      expect(_names(r), 'Coral Shirt, Navy Chinos, White Sneakers');
      expect(r.reasoning, contains('Coral leads, and navy keeps it calm.'));
    });

    test('adds a layer when it is cold, in order from top to toe', () async {
      final wardrobe = [
        _piece('Camel Scarf', 'Accessory'), _piece('Black Boots', 'Shoes - Casual'), _piece('Gray Wool Coat', 'Outerwear - Casual'), //
        _piece('Blue Jeans', 'Pants - Casual'), _piece('White Shorts', 'Pants - Casual'), _piece('White T-shirt', 'T-shirt - Casual'),
      ];
      final cold = await _own(wardrobe, _weather(4));
      expect(_names(cold), 'White T-shirt, Blue Jeans, Gray Wool Coat, Black Boots, Camel Scarf');
      expect(cold.reasons.length, cold.items.length);
      expect(_names(await _own(wardrobe, _weather(24))), isNot(contains('Coat')));
    });

    test('a dress or a traditional outfit stands in for top and bottom', () async {
      final wardrobe = [
        _piece('Navy Dress', 'Dress - Formal'), _piece('Black Heels', 'Shoes - Formal'), //
        _piece('Cream Kurta', 'Traditional - Formal'), _piece('White Churidar', 'Traditional - Formal'),
        _piece('White Shirt', 'Top - Formal'), _piece('Charcoal Trousers', 'Pants - Formal'),
      ];
      final wedding = await _own(wardrobe, _weather(25), occasion: Occasion.wedding, about: const AboutYou(ethnicity: 'Punjabi'));
      expect(wedding.items.take(2).map((i) => i['name']), ['Cream Kurta', 'White Churidar']);
      expect(wedding.reasons.first, contains('Punjab'));
      expect(_names(wedding), isNot(contains('Trousers')));
      for (var n = 0; n < 8; n++) {
        final r = await _own(wardrobe, _weather(25), occasion: Occasion.office, shuffle: n);
        final types = r.items.map(Catalog.typeOf).toList();
        expect(types, isNot(contains('Traditional')));
        if (types.contains('Dress')) expect(types.toSet().intersection({'Top', 'Pants'}), isEmpty);
      }
    });

    test('is the same all day, and each other outfit really is another', () async {
      final wardrobe = [
        for (final s in sampleWardrobe(PhotoLibrary.empty, Wears.menswear)) _piece(s.piece.name, s.piece.category), //
      ];
      expect(_names(await _own(wardrobe, _weather(20))), _names(await _own(wardrobe, _weather(20))));
      final seen = <String>{};
      var last = await nextOutfit((n) => _own(wardrobe, _weather(20), shuffle: n), 0);
      for (var i = 0; i < 10; i++) {
        seen.add(_names(last.result));
        last = await nextOutfit((n) => _own(wardrobe, _weather(20), shuffle: n), last.shuffle! + 1, unlike: last.result);
      }
      expect(seen.length, 10);
    });

    test('two weeks of the same weather bring different outfits', () async {
      const colors = ['Navy', 'White', 'Rust', 'Olive', 'Black', 'Cream', 'Burgundy', 'Sky blue'];
      const kinds = [
        ('oxford shirt', 'Top'), ('tee', 'T-shirt'), ('hoodie', 'Hoodie'), ('wool overcoat', 'Outerwear'), ('chinos', 'Pants'), //
        ('leather sneakers', 'Shoes'), ('wool scarf', 'Accessory'), ('midi dress', 'Dress'), ('chinos', 'Pants'),
      ];
      var outfits = 0;
      for (var person = 0; person < 12; person++) {
        final random = Random(person);
        String id() => [for (var i = 0; i < 32; i++) random.nextInt(16).toRadixString(16)].join();
        final wardrobe = [
          for (var i = 0; i < 58; i++)
            {..._piece('${colors[random.nextInt(8)]} ${kinds[i % 9].$1}', '${kinds[i % 9].$2} - Casual'), 'id': id(), 'favorite': i % 7 == 0},
        ];
        outfits += {for (var d = 4; d < 18; d++) _names(await _own(wardrobe, _weather(9), now: DateTime(2027, 1, d)))}.length;
      }
      expect(outfits / 12, greaterThan(6));
    });

    test('dresses for the plan from what there is, also in the cold', () async {
      const colors = ['Navy', 'White', 'Rust', 'Olive', 'Black', 'Cream', 'Burgundy', 'Sky blue'];
      const kinds = [
        ('oxford shirt', 'Top'), ('tee', 'T-shirt'), ('hoodie', 'Hoodie'), ('wool overcoat', 'Outerwear'), ('chinos', 'Pants'), //
        ('leather sneakers', 'Shoes'), ('wool scarf', 'Accessory'), ('midi dress', 'Dress'), ('jeans', 'Pants'),
      ];
      final wardrobe = [
        for (var i = 0; i < 58; i++) _piece('${colors[(i * 3 + i ~/ 9) % 8]} ${kinds[i % 9].$1}', '${kinds[i % 9].$2} - Casual'),
        _piece('Black leather loafers', 'Shoes - Casual'),
      ];
      for (final temp in [-4.0, 2.0, 9.0, 14.0, 22.0]) {
        for (var i = 0; i < 4; i++) {
          Future<String> worn(Occasion o) async => _names(await _own(wardrobe, _weather(temp), occasion: o, shuffle: i));
          for (final o in [Occasion.formal, Occasion.wedding]) {
            expect(await worn(o), allOf(isNot(matches('hoodie|tee|jeans|sneakers')), contains('loafers')), reason: '${o.name} at $temp');
          }
          for (final o in [Occasion.party, Occasion.date, Occasion.festival]) {
            expect(await worn(o), isNot(contains('hoodie')), reason: '${o.name} at $temp');
          }
          expect(await worn(Occasion.workout), isNot(matches('dress|overcoat')), reason: 'a workout at $temp');
        }
      }
    });

    test('keeps feet and legs out of the cold and the rain when it can', () async {
      final few = [
        for (final (name, type) in [
          ('Cream sweater', 'Top'), ('White tee', 'T-shirt'), ('Blue jeans', 'Pants'), ('Black shorts', 'Pants'), ('White summer dress', 'Dress'), //
          ('Beige trench coat', 'Outerwear'), ('Cream teddy coat', 'Outerwear'), ('Leather sandals', 'Shoes'), ('White sneakers', 'Shoes'),
        ])
          _piece(name, '$type - Casual'),
      ];
      for (final temp in [-3.0, 7.0, 14.0]) {
        for (final o in Occasion.values) {
          if (o.dressy && temp == 14) continue; // sneakers are no better there
          expect(_names(await _own(few, _weather(temp), occasion: o)), isNot(contains('sandals')), reason: '${o.name} at $temp');
        }
      }
      final wet = _names(await _own(few, _weather(9, rain: 85, condition: 'Light rain')));
      expect(wet, allOf(contains('trench'), contains('jeans'), contains('sneakers')));
    });

    test('what is worn fits the headline and the plan, for everyone with enough clothes', () async {
      final wrong = <String>{};
      for (final w in [
        for (final t in [-18.0, -3.0, 3.0, 9.0, 21.0, 30.0]) ...[_weather(t), t < 2 ? _weather(t, condition: 'Light snow') : _weather(t, rain: 85, condition: 'Light rain')],
      ]) {
        for (final o in Occasion.values) {
          for (final (who, wardrobe) in [('men', menswear(100)), ('women', womenswear(100))]) {
            for (var i = 0; i < 4; i++) {
              final r = await _own(wardrobe, w, occasion: o, shuffle: i);
              final worn = _names(r).toLowerCase(), t = w.temp, snow = w.condition.contains('snow'), rain = w.rainChance > 0;
              void no(String what, bool when, String words) {
                if (when && RegExp(words).hasMatch(worn)) wrong.add('$what: $who ${o.name} at $t in ${w.condition}: $worn');
              }

              no('thin cloth in the cold', t < 13, 'linen');
              no('summer shoes', t < 5 || o == Occasion.workout, 'boat shoes|espadrille');
              no('open shoes', t < 14 || rain, 'strappy|flip');
              no('too casual', o.style == 'Formal' && t >= 0, 'combat|hiking');
              no('not for business', o == Occasion.formal, 'track pants|sweatpants|leggings');
              no('beach shoes', o == Occasion.date || o == Occasion.party, 'flip');
              if (snow && o != Occasion.workout && !worn.contains('boot')) wrong.add('no grip: $who ${o.name} at $t: $worn');
              if (o != Occasion.workout && !rain && t < 5 && !RegExp('coat|parka|puffer').hasMatch(worn)) wrong.add('no coat: $who ${o.name} at $t: $worn');
              if (o != Occasion.workout && t < 5 && !worn.contains('scarf')) wrong.add('no scarf: $who ${o.name} at $t: $worn');
              if (o != Occasion.workout && rain && t < 26 && !RegExp('rain|trench|parka').hasMatch(worn)) wrong.add('nothing for the rain: $who ${o.name} at $t: $worn');
            }
          }
        }
      }
      expect(wrong, isEmpty);
    });

    test('a tennis dress is for training in, another dress is not', () async {
      final wardrobe = [
        _piece('White tennis dress', 'Dress - Sporty'), _piece('Navy midi dress', 'Dress - Casual'), _piece('Black running top', 'T-shirt - Sporty'), //
        _piece('Black leggings', 'Pants - Sporty'), _piece('Running shoes', 'Shoes - Sporty'),
      ];
      final worn = {for (var i = 0; i < 4; i++) _names(await _own(wardrobe, _weather(24), occasion: Occasion.workout, shuffle: i))}.join(' | ');
      expect(worn, allOf(contains('tennis dress'), contains('leggings'), isNot(contains('midi'))));
    });

    test('a workout starts with training clothes, whatever color suits someone', () async {
      for (final tone in Undertone.values) {
        final palette = Palette.of(StyleProfile(undertone: tone, depth: SkinDepth.medium));
        for (var d = 1; d <= 14; d++) {
          for (final t in [10.0, 24.0]) {
            for (final wardrobe in [menswear(100), womenswear(100)]) {
              final r = await _own(wardrobe, _weather(t), occasion: Occasion.workout, palette: palette, now: DateTime(2027, 1, d));
              expect(Catalog.styleOf(r.items.first), 'Sporty', reason: '${tone.name}, day $d at $t: ${_names(r)}');
            }
          }
        }
      }
    });

    test('no shorts under a blazer when there are trousers', () async {
      final r = await _own([
        _piece('Light blue Oxford shirt', 'Top - Casual'), _piece('Black shorts', 'Pants - Casual'), _piece('Beige chinos', 'Pants - Casual'), //
        _piece('Navy blazer', 'Outerwear - Formal'), _piece('White sneakers', 'Shoes - Casual'),
      ], _weather(22), occasion: Occasion.festival);
      expect(_names(r), allOf(contains('blazer'), contains('chinos')));
    });

    test('a favorite wins between equals', () async {
      final wardrobe = [
        for (var i = 0; i < 4; i++) _piece('White Shirt $i', 'Top - Casual'), //
        _piece('Navy Chinos', 'Pants - Casual'),
      ];
      var wins = 0;
      for (var i = 0; i < 4; i++) {
        final r = await _own([for (final (j, p) in wardrobe.indexed) {...p, 'favorite': i == j}], _weather(22));
        if (r.items.first['favorite'] == true) wins++;
      }
      expect(wins, greaterThanOrEqualTo(3));
    });

    test('says so when nothing fits the occasion', () async {
      final r = await _own([_piece('White T-shirt', 'T-shirt - Casual'), _piece('Blue Jeans', 'Pants - Casual')], _weather(22),
          occasion: Occasion.formal);
      expect(r.reasons.last, contains('You have no Formal pants yet'));
    });
  });

  group('what people say about themselves', () {
    test('gender only decides until they choose what they wear', () {
      const woman = AboutYou(gender: Gender.woman);
      String ids(StyleProfile? s) => [
            for (var n = 0; n < 12; n++) _names(_idea(_weather(20), Occasion.wedding, about: woman, style: s, shuffle: n)),
          ].join();
      expect(ids(null), contains('heels'));
      expect(ids(null), isNot(contains('Oxford shoes')));
      expect(ids(const StyleProfile(wears: Wears.menswear)), isNot(contains('heels')));
    });

    test('without a gender, the model they chose decides', () {
      String ids(String figure) => [
            for (var n = 0; n < 12; n++)
              _names(_idea(_weather(20), Occasion.wedding, about: AboutYou.fromRow({'model': {'figure': figure}}), shuffle: n)),
          ].join();
      expect(ids('woman'), allOf(contains('heels'), isNot(contains('Oxford shoes'))));
      expect(ids('man'), isNot(contains('heels')));
      expect(ids('neutral'), allOf(contains('heels'), contains('silk tie')));
      expect(AboutYou.fromRow({'gender': 'man', 'model': {'figure': 'woman'}}).wears, Wears.menswear);
    });

    test('work picks the shoes and says why', () async {
      final builder = _idea(_weather(20), Occasion.office, about: const AboutYou(job: 'Construction worker'));
      expect(_all(builder), allOf(contains('boots'), contains('your job keeps you on your feet')));
      for (var n = 0; n < 6; n++) {
        final nurse = _idea(_weather(20), Occasion.office, about: const AboutYou(job: 'Nurse'), shuffle: n);
        expect(_all(nurse), allOf(isNot(contains('loafers')), contains('Closed and comfortable, which your job calls for.')));
      }
      final own = await _own([
        _piece('White T-shirt', 'T-shirt - Casual'), _piece('Navy Chinos', 'Pants - Casual'), //
        _piece('Brown Sandals', 'Shoes - Casual'), _piece('Brown Boots', 'Shoes - Casual'),
      ], _weather(20), about: const AboutYou(job: 'Gardener'));
      expect(own.reasons.last, contains('your job keeps you on your feet'));
      // A job says nothing about a wedding.
      expect(_all(_idea(_weather(20), Occasion.wedding, about: const AboutYou(job: 'Nurse'))), isNot(contains('your job')));
    });

    test('jobs are read for what they are', () {
      String shoes(String job) {
        final r = _idea(_weather(20), Occasion.office, about: AboutYou(job: job));
        return r.reasons[r.items.indexWhere((i) => Catalog.typeOf(i) == 'Shoes')];
      }

      expect(shoes('Lawn care'), isNot(contains('dresses up')));
      expect(shoes('Law student'), contains('classroom'));
      expect(shoes('Corporate lawyer'), contains('dresses up'));
      expect(shoes('Software engineer'), contains('line of work'));
      expect(shoes('Mechanical engineer'), contains('line of work'));
      expect(shoes('Astronaut'), 'Right for the office.');
    });

    test('no outfit or reason ever mentions weight, size or a number about the body', () async {
      final wardrobe = [for (final p in samplePieces) _piece(p.name, p.category)];
      final no = RegExp(r'\b(weight|weigh|bmi|kg|cm|size|slim\w*|fat|thin|big|plus|short|tall|skinny|flatter\w*)\b');
      for (final cm in [152.0, 170.0, 196.0]) {
        for (final kg in [45.0, 70.0, 130.0]) {
          for (final age in [16, 22, 45, 70]) {
            for (final o in Occasion.values) {
              final about = AboutYou(age: age, heightCm: cm, weightKg: kg, gender: Gender.man);
              for (final r in [_idea(_weather(14), o, about: about), await _own(wardrobe, _weather(14), occasion: o, about: about)]) {
                final said = '${r.reasons.join(' ')} ${r.reasoning} ${r.avoid.map((a) => '${a.what} ${a.why}')}'.toLowerCase();
                expect(no.firstMatch(said)?.group(0), isNull, reason: said);
              }
            }
          }
        }
      }
    });

    test('height shapes lines and layers', () {
      String ideas(double cm, double t) => [
            for (var n = 0; n < 8; n++) _all(_idea(_weather(t), Occasion.everyday, about: AboutYou(heightCm: cm), shuffle: n)),
          ].join();
      expect(ideas(150, 14), contains('one line of color, which suits your height'));
      expect(ideas(150, 14), contains('ends near the waist'));
      expect(ideas(195, 11), contains('A longer layer'));
      expect(ideas(172, 14), isNot(contains('your height')));
    });

    test('body shape picks the cut among their own pieces', () async {
      final wardrobe = [
        for (final cut in ['Skinny', 'Wide Leg', 'High-Waisted', 'Straight Leg']) _piece('$cut Black Trousers', 'Pants - Casual'), //
        _piece('White T-shirt', 'T-shirt - Casual'),
      ];
      for (final (shape, cut) in [(BodyShape.invertedTriangle, 'Wide Leg'), (BodyShape.hourglass, 'High-Waisted'), (BodyShape.oval, 'Straight Leg')]) {
        final r = await _own(wardrobe, _weather(21), body: shape);
        expect(r.items.last['name'], startsWith(cut));
        expect(r.reasons.last, contains('The cut suits your shape.'));
      }
    });

    test('a layer comes sooner from 65', () {
      String at(int age) => _all(_idea(_weather(20), Occasion.everyday, about: AboutYou(age: age)));
      expect(at(70), contains('a little sooner, with your age in mind'));
      expect(at(30), isNot(contains('sooner')));
    });

    test('ethnicity offers its own traditional dress first, then the local one, then nothing else', () {
      final place = _weather(25, country: 'India', region: 'Kerala');
      RecommendationResult wedding(String? e, int n) =>
          _idea(place, Occasion.wedding, about: AboutYou(ethnicity: e, gender: Gender.woman), shuffle: n);
      expect(_all(wedding('Punjabi', 0)), allOf(contains('Patiala'), contains('from Punjab, the background you told us about')));
      expect(_all(wedding('Punjabi', 2)), contains('Kasavu'));
      expect(_all(wedding('South Asian', 0)), contains('Kasavu'));
      expect(_all(wedding('Indian', 0)), contains('Kasavu')); // home is closer than the whole country
      for (final o in Occasion.values.where((o) => !o.traditional)) {
        expect(_all(_idea(place, o, about: const AboutYou(ethnicity: 'Punjabi'))), _all(_idea(place, o)));
      }
    });

    test('names of peoples are read with care', () {
      expect(Tradition.named('Indian (Punjabi)')!.place, 'Punjab');
      expect(Tradition.named('Punjabi', country: 'Pakistan')!.place, 'Pakistan');
      expect(Tradition.named('Bengali')!.place, 'West Bengal');
      expect(Tradition.named('Bengali', country: 'Bangladesh')!.place, 'Bangladesh');
      expect(Tradition.named('Malayali')!.place, 'Kerala');
      expect(Tradition.named('Malay')!.place, 'Malaysia');
      for (final none in [null, '', 'Native American', 'American Indian', 'West Indian', 'South Asian', 'White', 'Prefer not to say']) {
        expect(Tradition.named(none), isNull, reason: none);
      }
      for (final t in ['Kerala', 'Japan', 'the UAE', 'Korea', 'Telangana and Andhra Pradesh', 'the Philippines']) {
        expect(Tradition.named(t)?.place, t);
      }
    });
  });
}
