import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/services/photo_analysis.dart';
import 'package:shivanjay/services/sample_wardrobe.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/style_rules.dart';
import 'package:shivanjay/services/stylist.dart';
import 'package:shivanjay/services/traditions.dart';
import 'package:shivanjay/services/weather_service.dart';

WeatherData _weather(double temp, {double rain = 0, int? aqi, double? uv, double? humidity, String? country, String? region}) =>
    WeatherData(
      temp: temp, condition: 'Overcast', description: '', cityName: 'Pune, India', rainChance: rain, //
      aqi: aqi, uv: uv, humidity: humidity, country: country, region: region,
      daily: [DailyForecast(day: 'Today', maxTemp: temp + 3, minTemp: temp - 5, condition: 'Overcast')],
    );

/// A face drawn from its proportions: an outline as wide as [cheeks] at the
/// eyes and [jaw] at the mouth, [below] from brow to chin.
Map<Object?, Object?> _face({double cheeks = 200, double jaw = 164, double below = 187, double brows = 160, double tilt = 0}) {
  const cx = 300.0, brow = 200.0;
  final eye = brow + below * 0.18, mouth = brow + below * 0.68, chin = brow + below;
  List<double> flat(List<(double, double)> points) => [
        for (final (x, y) in points) ...[
          cx + (x - cx) * cos(tilt) - (y - 300) * sin(tilt),
          300 + (x - cx) * sin(tilt) + (y - 300) * cos(tilt),
        ],
      ];
  List<(double, double)> dot(double x, double y) => [(x - 8, y), (x, y - 3), (x + 8, y)];
  return {
    'count': 1,
    'contour': flat([
      (cx - cheeks / 2, brow), (cx - cheeks / 2, eye + 40), (cx - jaw / 2, mouth), (cx - 30, chin), //
      (cx + 30, chin), (cx + jaw / 2, mouth), (cx + cheeks / 2, eye + 40), (cx + cheeks / 2, brow),
    ]),
    'leftBrow': flat([(cx - brows / 2, brow), (cx - 40, brow), (cx - 20, brow)]),
    'rightBrow': flat([(cx + 20, brow), (cx + 40, brow), (cx + brows / 2, brow)]),
    'lips': flat(dot(cx, mouth)),
    'leftEye': flat(dot(cx - 45, eye)),
    'rightEye': flat(dot(cx + 45, eye)),
  };
}

FaceShape _shape(Map<Object?, Object?> m) => faceShapeOf(FacePoints.fromMap(m)!);

/// A body of straight rows, with widths as a share of the photo.
Map<Object?, Object?> _body(double shoulders, double waist, double hips, {bool arms = false}) {
  const w = 200, h = 400;
  final mask = Uint8List(w * h);
  for (var y = 60; y < h; y++) {
    final t = (y / h - 0.25) / 0.3; // 0 at the shoulders, 1 at the hips
    final width = t < 0.4 ? shoulders : (t < 0.85 ? waist : hips);
    for (var x = ((0.5 - width / 2) * w).round(); x < (0.5 + width / 2) * w; x++) {
      mask[y * w + x] = 255;
    }
  }
  return {
    'leftShoulder': [0.62, 0.25], 'rightShoulder': [0.38, 0.25], 'leftHip': [0.57, 0.55], 'rightHip': [0.43, 0.55], //
    'arms': arms ? [for (var y = 0.36; y < 0.6; y += 0.03) ...[0.5, y]] : <double>[],
    'mask': mask, 'maskWidth': w, 'maskHeight': h,
  };
}

BodyShape _shapeOf(double s, double w, double h) => bodyShapeOf(BodyOutline.fromMap(_body(s, w, h))!);

/// Two to four lines about what not to wear, none of them about the outfit.
void _checkAvoid(RecommendationResult r) {
  expect(r.avoid.length, inInclusiveRange(2, 4), reason: '${r.items.map((i) => i['name'])} ${r.avoid}');
  final worn = r.items.map((i) => '${i['name']}'.toLowerCase()).join(' | ');
  for (final (:what, :why) in r.avoid) {
    expect(why, endsWith('.'));
    final words = switch (what) {
      'Shorts' => ['shorts'],
      'Shorts and sandals' => ['shorts', 'sandal'],
      'Heavy knits' => ['jumper', 'knit', 'hoodie', 'sweater'],
      'A thick coat' => ['coat'],
      'Suede and canvas shoes' => ['suede', 'canvas'],
      'Sneakers' => ['sneaker', 'running shoes'],
      'Jeans' || 'Jeans and T-shirts' => ['jeans', if (what != 'Jeans') 'cotton t-shirt'],
      'T-shirts and hoodies' => ['cotton t-shirt', 'hoodie'],
      'Boots and dress shoes' => ['boots', 'oxford shoes', 'heels'],
      'A full suit' => ['suit jacket'],
      'Stiff dress shoes' => ['oxford shoes', 'heels'],
      _ when what.endsWith('near your face') => what.replaceAll(' near your face', '').toLowerCase().split(' and '),
      _ => const <String>[],
    };
    for (final w in words) {
      expect(worn, isNot(contains(w)), reason: '$what / $worn');
    }
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await OutfitCatalog.load();
  });

  group('reading a face', () {
    test('proportions decide the shape', () {
      expect(_shape(_face()), FaceShape.oval);
      expect(_shape(_face(below: 225)), FaceShape.oblong);
      expect(_shape(_face(below: 158)), FaceShape.round);
      expect(_shape(_face(jaw: 184)), FaceShape.square);
      expect(_shape(_face(jaw: 140, brows: 170)), FaceShape.heart);
      expect(_shape(_face(jaw: 140, brows: 140)), FaceShape.diamond);
    });

    test('a tilted head or mirrored sides change nothing', () {
      for (final tilt in [-0.3, 0.3]) {
        expect(_shape(_face(jaw: 184, tilt: tilt)), FaceShape.square);
        expect(_shape(_face(below: 225, tilt: tilt)), FaceShape.oblong);
      }
      final m = _face(jaw: 140, brows: 170);
      expect(_shape({...m, 'leftEye': m['rightEye'], 'rightEye': m['leftEye'], 'leftBrow': m['rightBrow'], 'rightBrow': m['leftBrow']}),
          FaceShape.heart);
    });

    test('hidden parts give no reading', () => expect(FacePoints.fromMap({..._face(), 'lips': <double>[]}), isNull));

    PixelPhoto plain(int r, int g, int b) => PixelPhoto(
        Uint8List.fromList([for (var i = 0; i < 600 * 600; i++) ...[r, g, b, 255]]), 600, 600);

    test('skin is read across the whole range', () {
      final p = FacePoints.fromMap(_face())!;
      expect(readSkin(plain(243, 215, 200), p).depth, SkinDepth.light);
      expect(readSkin(plain(195, 145, 112), p).depth, SkinDepth.medium);
      expect(readSkin(plain(160, 110, 80), p).depth, SkinDepth.brown);
      expect(readSkin(plain(80, 50, 38), p).depth, SkinDepth.deep);
    });

    test('photos too dark or too bright are refused', () {
      final p = FacePoints.fromMap(_face())!;
      expect(() => readSkin(plain(8, 6, 5), p), throwsA(isA<PhotoProblem>()));
      expect(() => readSkin(plain(254, 252, 250), p), throwsA(isA<PhotoProblem>()));
    });
  });

  group('reading a body', () {
    test('widths decide the shape', () {
      expect(_shapeOf(0.36, 0.31, 0.35), BodyShape.rectangle);
      expect(_shapeOf(0.36, 0.24, 0.36), BodyShape.hourglass);
      expect(_shapeOf(0.32, 0.28, 0.38), BodyShape.triangle);
      expect(_shapeOf(0.44, 0.31, 0.34), BodyShape.invertedTriangle);
      expect(_shapeOf(0.36, 0.38, 0.36), BodyShape.oval);
    });
    test('arms over the waist ask for another photo', () {
      expect(() => bodyShapeOf(BodyOutline.fromMap(_body(0.36, 0.3, 0.36, arms: true))!), throwsA(isA<PhotoProblem>()));
    });
    test('a missing joint gives no reading', () {
      expect(BodyOutline.fromMap({..._body(0.36, 0.3, 0.36), 'leftHip': <double>[]}), isNull);
    });
  });

  test('every undertone and depth gets its own palette, never both wear and avoid', () {
    final seen = <String>{};
    for (final d in SkinDepth.values) {
      for (final u in Undertone.values) {
        final p = Palette.of(StyleProfile(depth: d, undertone: u))!;
        expect(p.wear.toSet().intersection(p.avoid.toSet()), isEmpty);
        seen.add(p.wear.map((c) => c.name).join());
      }
    }
    expect(seen.length, 12);
    expect(Palette.of(const StyleProfile(depth: SkinDepth.medium)), isNull);
  });

  test('a rectangle or fuller shape gets a relaxed fit', () {
    expect(FitGuide.of(BodyShape.rectangle)!.top, 'Relaxed');
    expect(FitGuide.of(BodyShape.oval)!.top, 'Relaxed');
  });

  test('a style survives being saved', () {
    const s = StyleProfile(
        face: FaceShape.heart, depth: SkinDepth.brown, undertone: Undertone.warm, body: BodyShape.invertedTriangle, wears: Wears.menswear);
    expect(StyleProfile.fromRow(s.toRow())!.toRow(), s.toRow());
    expect(StyleProfile.fromRow(StyleProfile.emptyRow), isNull);
    // The database refuses any word that isn't in its own list.
    final sql = Directory('supabase/migrations').listSync().whereType<File>().map((f) => f.readAsStringSync()).join();
    for (final v in [...FaceShape.values, ...SkinDepth.values, ...Undertone.values, ...BodyShape.values, ...Wears.values]) {
      expect(sql, contains("'${v.name}'"));
    }
  });

  group('the stylist', () {
    final day = DateTime(2026, 12, 21);
    test('has a full, explained outfit for every occasion, person and temperature', () {
      for (final o in Occasion.values) {
        for (final wears in Wears.values) {
          for (final body in [null, ...BodyShape.values]) {
            for (var t = -10.0; t <= 42; t += 4) {
              for (var shuffle = 0; shuffle < 4; shuffle++) {
                final r = Stylist().suggest(
                  weather: _weather(t, country: 'India', region: 'Maharashtra'),
                  occasion: o,
                  style: StyleProfile(depth: SkinDepth.brown, undertone: Undertone.warm, body: body, wears: wears),
                  shuffle: shuffle,
                  now: day,
                );
                expect(r.items.length, greaterThanOrEqualTo(2), reason: '$o $wears $t');
                expect(r.reasons.length, r.items.length);
                expect(r.items.map((i) => i['id']).toSet().length, r.items.length, reason: '${r.items}');
                expect(r.items.every((i) => Catalog.types.contains(Catalog.typeOf(i))), isTrue);
                expect('${r.items}${r.reasons}${r.reasoning}', isNot(contains('null null')));
                _checkAvoid(r);
              }
            }
          }
        }
      }
    });

    test('is the same all day, and another when asked', () {
      String names(int shuffle) => Stylist()
          .suggest(weather: _weather(20), occasion: Occasion.office, shuffle: shuffle, now: day)
          .items.map((i) => i['name']).join();
      expect(names(0), names(0));
      expect({for (var i = 0; i < 6; i++) names(i)}.length, greaterThan(3));
    });

    test('dresses for the place at weddings and festivals, then offers a modern look', () {
      List<String> types(int shuffle, {String? country = 'India'}) => Stylist()
          .suggest(
              weather: _weather(28, country: country, region: 'Maharashtra'),
              occasion: Occasion.wedding,
              style: const StyleProfile(wears: Wears.womenswear),
              shuffle: shuffle,
              now: day)
          .items.map(Catalog.typeOf).toList();
      expect(types(0), contains('Traditional'));
      expect(types(1), isNot(contains('Traditional')));
      expect(types(0, country: null), isNot(contains('Traditional')));
      expect(Tradition.near(country: 'India', region: 'Kerala')!.place, 'Kerala');
      expect(Tradition.near(country: 'India', region: 'Goa')!.place, 'India');
    });

    test('answers rain, bad air, strong sun and cold', () {
      String all(WeatherData w) {
        final r = Stylist().suggest(weather: w, occasion: Occasion.everyday, now: day);
        return '${r.items.map((i) => i['name'])} ${r.reasons}'.toLowerCase();
      }

      expect(all(_weather(20, rain: 80)), contains('umbrella'));
      expect(all(_weather(20, aqi: 180)), contains('n95'));
      expect(all(_weather(20, aqi: 60)), isNot(contains('n95')));
      expect(all(_weather(30, uv: 9)), contains('sunglasses'));
      expect(all(_weather(2)), allOf(contains(RegExp('coat|parka|puffer')), contains('scarf')));
      expect(all(_weather(33)), isNot(contains('coat')));
    });
  });

  test('their own rain jacket comes along when rain is likely, over whatever is warm enough', () async {
    Map<String, dynamic> piece(String name, String category) => {'id': name, 'name': name, 'category': category};
    final wardrobe = [
      piece('Burgundy Sweater', 'Hoodie - Casual'), piece('Gray Hoodie', 'Hoodie - Casual'), piece('White Tee', 'T-shirt - Casual'), //
      piece('Navy Rain Jacket', 'Outerwear - Casual'), piece('Khaki Chinos', 'Pants - Casual'), piece('White Sneakers', 'Shoes - Casual'),
    ];
    Future<List<dynamic>> worn(double temp, double rain, int n) async =>
        (await AIService().predictClothes(weather: _weather(temp, rain: rain), wardrobe: wardrobe, shuffle: n)).items.map((i) => i['name']).toList();
    for (final temp in [6.0, 11.0, 13.0, 18.0]) {
      for (var n = 0; n < 4; n++) {
        expect(await worn(temp, 70, n), contains('Navy Rain Jacket'), reason: '$temp degrees, outfit $n');
      }
    }
    expect(await worn(29, 0, 0), isNot(contains('Navy Rain Jacket')));
  });

  test('a skirt of their own is never called full length, or pants', () async {
    Map<String, dynamic> piece(String name, String category) => {'id': name, 'name': name, 'category': category};
    Future<String> why(String bottom, double temp) async {
      final r = await AIService().predictClothes(
        weather: _weather(temp, rain: 70),
        wardrobe: [piece('White Tee', 'T-shirt - Casual'), piece(bottom, 'Pants - Casual'), piece('White Sneakers', 'Shoes - Casual')],
      );
      return r.reasons[r.items.indexWhere((i) => i['name'] == bottom)];
    }

    for (final temp in [5.0, 18.0]) {
      expect(await why('Burgundy Skirt', temp), 'One of your Casual skirts and pants.');
      expect(await why('Khaki Chinos', temp), startsWith('Full length'));
      expect(await why('Green Maxi Skirt', temp), startsWith('Full length'));
    }
  });

  test('another outfit is never the same one, and says so when there is no other', () async {
    Map<String, dynamic> piece(String name, String category) => {'id': name, 'name': name, 'category': category};
    final wardrobe = [piece('White Tee', 'T-shirt - Casual'), piece('Jeans', 'Pants - Casual'), piece('Boots', 'Shoes - Casual')];
    Future<RecommendationResult> pick(int n) =>
        AIService().predictClothes(weather: _weather(24), wardrobe: wardrobe, shuffle: n);
    final only = await nextOutfit(pick, 0);
    expect((await nextOutfit(pick, 1, unlike: only.result)).shuffle, isNull);
    wardrobe.add(piece('Navy Tee', 'T-shirt - Casual'));
    var last = await nextOutfit(pick, 0);
    for (var i = 0; i < 20; i++) {
      final next = await nextOutfit(pick, last.shuffle! + 1, unlike: last.result);
      expect(next.result.items.first['name'], isNot(last.result.items.first['name']));
      last = next;
    }
  });

  group('photos', () {
    final library = PhotoLibrary.parse(jsonEncode([
      {'garment': 'linen shirt', 'colour': 'White', 'who': 'man', 'url': 'a', 'credit': 'A', 'source': 's'},
      {'garment': 'shirt', 'who': 'any', 'url': 'b', 'credit': 'B', 'source': 's'},
    ]));
    test('match the garment and never contradict its colour', () {
      expect(library.of('Relaxed white linen shirt', who: 'man', colour: 'White')!.url, 'a');
      expect(library.of('Relaxed rust linen shirt', who: 'man', colour: 'Rust'), isNull);
      expect(library.of('Linen shirt', who: 'woman')!.url, 'b');
      expect(library.of('Chinos'), isNull);
      expect(library.search('white linen shirts').first.url, 'a');
    });
    test('the bundled list is complete, licensed and credited', () {
      final all = PhotoLibrary.parse(File('assets/photos.json').readAsStringSync()).photos;
      for (final p in all) {
        expect(Uri.parse(p.url).host, 'images.unsplash.com', reason: p.garment);
        expect(p.credit.trim(), isNotEmpty);
        expect(p.source, startsWith('https://unsplash.com/'));
        expect({'man', 'woman', 'any'}, contains(p.who));
        if (p.colour != null) expect(styleColors.map((c) => c.name), contains(p.colour));
      }
      expect(all.map((p) => '${p.garment}${p.colour}${p.who}').toSet().length, all.length);
    });
    test('every sample wardrobe piece has a real photo', () {
      final library = PhotoLibrary.parse(File('assets/photos.json').readAsStringSync());
      for (final wears in Wears.values) {
        final pieces = sampleWardrobe(library, wears);
        for (final (:piece, :photo) in pieces) {
          expect(photo, isNotNull, reason: piece.name);
        }
        expect(pieces.length, greaterThan(20));
        for (final type in ['Top', 'Outerwear', 'Pants', 'Shoes', 'Accessory']) {
          expect(pieces.any((p) => p.piece.category.startsWith(type)), isTrue, reason: '$wears $type');
        }
      }
    });
  });
}
