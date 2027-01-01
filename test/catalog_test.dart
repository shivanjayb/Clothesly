import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/avoid_rules.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/color_harmony.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/style_rules.dart';
import 'package:shivanjay/services/stylist.dart';
import 'package:shivanjay/services/traditions.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/widgets/garment.dart';
import 'package:shivanjay/widgets/garment3d.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

WeatherData _weather(double temp, {String sky = 'Overcast', double rain = 0, double? humidity, String? country, String? region}) => WeatherData(
    temp: temp, condition: sky, description: '', cityName: 'Here', rainChance: rain, humidity: humidity, country: country, region: region); //

/// A newer copy waiting in the database.
class _Tables implements CatalogSource {
  final Map<String, dynamic> copy;
  final Object? error;
  int asked = 0, read = 0;
  _Tables(this.copy, {this.error});

  @override
  Future<int?> version() async {
    asked++;
    if (error != null) throw error!;
    return copy['version'] as int?;
  }

  @override
  Future<List<Map<String, dynamic>>> garments() async {
    read++;
    return (copy['garments'] as List).cast();
  }

  @override
  Future<List<Map<String, dynamic>>> outfits() async => (copy['outfits'] as List).cast();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final json = jsonDecode(File('assets/catalog.json').readAsStringSync()) as Map<String, dynamic>;
  Map<String, dynamic> again() => jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
  final catalog = OutfitCatalog.parse(json);
  final garments = catalog.garments.values.toList(), looks = catalog.looks;
  String words(CatalogLook l) => '${l.name} (${l.id})';

  group('the collection', () {
    test('is large, and the app understands every row of it', () {
      expect(garments, hasLength((json['garments'] as List).length));
      expect(looks, hasLength((json['outfits'] as List).length));
      expect(garments.length, greaterThanOrEqualTo(400));
      expect(looks.length, greaterThanOrEqualTo(600));
    });

    test('the tables are filled with the same rows as the bundled copy', () {
      final sql = File('supabase/migrations/20261227160000_outfit_catalog.sql').readAsStringSync();
      int rows(String table) {
        final from = sql.indexOf('insert into public.$table');
        return RegExp(r"^  \('", multiLine: true).allMatches(sql.substring(from, sql.indexOf(';\n', from))).length;
      }

      expect(rows('catalog_garments'), garments.length);
      expect(rows('catalog_outfits'), looks.length);
      expect(sql, contains(RegExp('insert into public.catalog_version[^;]*\\b${catalog.version}\\b')));
      for (final table in ['garments', 'outfits', 'version']) {
        expect(sql, contains('alter table public.catalog_$table enable row level security'));
      }
      expect(sql, isNot(contains(RegExp('for (insert|update|delete|all)'))));
    });

    test('every garment has a known type, plain words and colors we can draw', () {
      const materials = {'polyester', 'nylon', 'cotton', 'linen', 'wool', 'silk', 'leather'};
      for (final g in garments) {
        expect(Catalog.types, contains(g.type), reason: g.id);
        expect(g.name, matches(RegExp(r'^[A-Za-z][A-Za-z\- ]+$')), reason: g.id);
        expect(g.name, isNot(contains(RegExp(r'\b(AI|brand)\b'))));
        expect(g.formality, inInclusiveRange(1, 5), reason: g.id);
        expect(g.places.difference(Tradition.places.toSet()), isEmpty, reason: g.id);
        // Named colors and materials aren't said twice: "White white sneakers".
        if (g.colors.isNotEmpty) expect(styleColors.where((c) => ' ${g.name} '.contains(' ${c.name.toLowerCase()} ')), isEmpty, reason: g.id);
        expect(g.material, isNotEmpty);
      }
      expect({for (final g in garments) ...materials.where(g.material.contains)}, materials);
    });

    test('every garment is drawn as what it is', () {
      const outer = {GarmentModel.jacket, GarmentModel.zipup, GarmentModel.denim, GarmentModel.blazer, GarmentModel.coat};
      const tops = {GarmentModel.shirt, GarmentModel.polo, GarmentModel.sweater, GarmentModel.tee, GarmentModel.hoodie};
      final right = <String, Set<Object>>{
        'Top': tops,
        'T-shirt': {GarmentModel.tee},
        'Hoodie': {GarmentModel.hoodie},
        'Outerwear': outer,
        'Pants': {GarmentModel.trousers, GarmentModel.shorts, GarmentModel.skirt, GarmentShape.trousers, GarmentShape.skirt},
        'Dress': {GarmentModel.dress},
        'Shoes': {
          GarmentModel.sneaker, GarmentModel.loafer, GarmentModel.sandal, GarmentModel.flat, GarmentModel.pump, GarmentModel.boot, GarmentModel.tallboot, //
          GarmentShape.shoe,
        },
        'Traditional': {...tops, GarmentModel.kurta, GarmentModel.saree, GarmentModel.trousers, ...GarmentShape.values},
        'Accessory': {GarmentModel.scarf, GarmentModel.cap, ...GarmentShape.values},
      };
      for (final g in garments) {
        final model = GarmentModel.of(g.name, g.type), shape = GarmentShape.of(g.name, g.type);
        final Object drawn = model ?? shape;
        expect(right[g.type], contains(drawn), reason: g.name);
        expect(shape, isNot(GarmentShape.hanger), reason: g.name); // the last resort
        if (g.name.contains(RegExp(r'skirt$|kilt'))) expect(drawn, anyOf(GarmentModel.skirt, GarmentShape.skirt), reason: g.name);
      }
    });

    test('sunglasses and a mask are no clothes hanger, and a wrapped cloth is no skirt', () {
      expect(GarmentShape.of('Sunglasses', 'Accessory'), GarmentShape.glasses);
      expect(GarmentShape.of('N95 mask', 'Accessory'), GarmentShape.mask);
      for (final name in ['white silk veshti', 'kasavu mundu', 'Punjabi tehmat', 'paso longyi', 'macawiis', 'tupenu', 'ie faitaga', 'sarong']) {
        expect(GarmentShape.of(name, 'Traditional'), GarmentShape.wrap, reason: name);
      }
    });

    test('a piece whose name gives no color is drawn in its usual one', () {
      expect(garmentColor('foustanella', 'Traditional').computeLuminance(), greaterThan(0.7));
      expect(garmentColor('embroidered abaya', 'Traditional').computeLuminance(), lessThan(0.05));
      expect(garmentColor('dark trousers', 'Traditional').computeLuminance(), lessThan(0.05));
      expect(garmentColor('gold bangles', 'Accessory'), garmentColor('kundan jewelry', 'Accessory'));
      expect(garmentColor('Navy pakol', 'Accessory'), garmentColor('Navy suit', 'Top')); // its name goes first
    });

    test('a garment that names a photo is that garment', () async {
      final photos = await PhotoLibrary.load();
      final named = garments.where((g) => g.photo != null);
      expect(named, isNotEmpty);
      expect({for (final g in named) g.photo}.difference({for (final p in photos.photos) p.garment.toLowerCase()}), isEmpty);
    });

    test('every look is whole, for one person, in colors that go together', () {
      for (final l in looks) {
        final types = [for (final g in l.worn) g.type];
        int count(String t) => types.where((e) => e == t).length;
        expect(count('Shoes'), 1, reason: words(l));
        if (l.place == null) {
          expect(count('Dress') == 1 ? count('Top') + count('T-shirt') + count('Hoodie') + count('Pants') : 0, 0, reason: words(l));
          if (count('Dress') == 0) expect(count('Pants'), 1, reason: words(l));
          expect(count('Outerwear'), lessThanOrEqualTo(2), reason: words(l));
          expect(count('Traditional'), 0, reason: words(l));
          final clothes = l.pieces.where((p) => p.garment.type != 'Accessory' && p.garment.type != 'Shoes');
          final mix = Harmony.of([for (final p in clothes) p.color != null ? swatchOf(p.color!) : swatchIn(p.garment.name)]);
          if (clothes.length > 1) expect(mix.score, greaterThanOrEqualTo(0.7), reason: words(l));
          final formal = [for (final p in clothes) p.garment.formality];
          expect(formal.reduce((a, b) => a > b ? a : b) - formal.reduce((a, b) => a < b ? a : b), lessThanOrEqualTo(2), reason: words(l));
        }
        final who = l.womens ? 'men' : 'women';
        expect(l.worn.where((g) => g.who == who), isEmpty, reason: words(l));
        for (final p in l.pieces) {
          if (p.color != null) expect(p.garment.colors, contains(p.color), reason: words(l));
        }
      }
    });

    test('every look can be worn in the weather it says, by the app’s own rules', () {
      for (final l in looks) {
        if (l.place != null) continue;
        for (final o in l.occasions) {
          final low = l.low.clamp(-15, 38), high = (l.high - 1).clamp(-15, 38);
          for (final t in {low, (low + high) ~/ 2, high}) {
            final sky = l.rain == 2 ? 'Rain' : 'Overcast';
            final rules = AvoidRules.of(weather: _weather(t.toDouble(), sky: sky), feels: t.toDouble(), occasion: o);
            for (final g in l.worn) {
              expect(rules.firmly(g.name, g.type), isFalse, reason: '${g.name} at $t for ${o.name}: ${words(l)}');
            }
          }
        }
      }
    });

    test('no two looks differ only by a color or a small thing', () {
      final seen = <String, CatalogLook>{};
      for (final l in looks.where((l) => l.place == null)) {
        final key = '${l.womens} ${[for (final g in l.worn) if (g.type != 'Accessory') g.id]..sort()}';
        expect(seen[key], isNull, reason: '${words(l)} is ${seen[key]?.name}');
        seen[key] = l;
      }
      final names = {for (final g in garments) '${g.type} ${g.who} ${(g.name.toLowerCase().split(RegExp('[ -]'))..sort()).join()}'};
      expect(names, hasLength(garments.length));
    });

    test('men and women have something for every plan, from frost to heat and in rain', () {
      Iterable<CatalogLook> right(Occasion? o, bool womens, int t) =>
          looks.where((l) => l.place == null && l.womens == womens && (o == null ? l.atHome : l.occasions.contains(o)) && l.low <= t && t < l.high);
      for (final womens in [false, true]) {
        for (final o in Occasion.values) {
          for (final t in [0, 6, 12, 18, 22, 27, 33]) {
            expect(right(o, womens, t), isNotEmpty, reason: '${o.name} at $t, womens: $womens');
          }
          expect(right(o, womens, 12).where((l) => l.rain > 0), isNotEmpty, reason: '${o.name} in rain, womens: $womens');
        }
        for (final t in [-15, 38]) {
          expect(right(Occasion.everyday, womens, t), isNotEmpty);
        }
        expect(right(null, womens, 20), isNotEmpty);
      }
    });

    test('every place the app knows has dress for men and women, at weddings and festivals', () {
      for (final place in Tradition.places) {
        for (final womens in [false, true]) {
          final its = looks.where((l) => l.place == place && l.womens == womens);
          for (final o in [Occasion.wedding, Occasion.festival]) {
            expect(its.where((l) => l.occasions.contains(o)), isNotEmpty, reason: '$place, ${o.name}, womens: $womens');
          }
        }
      }
      expect({for (final l in looks) ?l.place}, Tradition.places.toSet());
    });
  });

  group('a newer collection', () {
    late Directory folder;
    setUpAll(OutfitCatalog.load);
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('catalog');
      disk.storeFolder = () async => folder;
    });
    tearDown(() => folder.delete(recursive: true));
    final day = DateTime(2026, 5, 4, 9);

    test('is kept for the next start, and asked for once a day', () async {
      final from = _Tables(again()..['version'] = 9);
      await OutfitCatalog.refresh(from, now: day);
      expect((await LocalStore.read('catalog') as Map)['version'], 9);
      expect(OutfitCatalog.current.version, catalog.version); // today's outfits stay put
      await OutfitCatalog.refresh(from, now: day.add(const Duration(hours: 20)));
      expect(from.read, 1);
      final asked = from.asked;
      await OutfitCatalog.refresh(from, now: day.add(const Duration(hours: 25)));
      expect(from.asked, greaterThan(asked));
    });

    test('is left alone when it is no newer', () async {
      final from = _Tables(again());
      await OutfitCatalog.refresh(from, now: day);
      expect((from.read, await LocalStore.read('catalog')), (0, null));
    });

    test('is refused when it is broken', () async {
      await OutfitCatalog.refresh(_Tables({'version': 9, 'garments': json['garments'], 'outfits': <Map<String, dynamic>>[]}), now: day);
      expect(await LocalStore.read('catalog'), isNull);
    });

    test('is not fetched again and again when it is broken', () async {
      final broken = _Tables({'version': 9, 'garments': json['garments'], 'outfits': <Map<String, dynamic>>[]});
      await OutfitCatalog.refresh(broken, now: day);
      await OutfitCatalog.refresh(broken, now: day.add(const Duration(hours: 1)));
      expect(broken.read, 1);
      await OutfitCatalog.refresh(broken, now: day.add(const Duration(hours: 25)));
      expect(broken.read, 2);
    });

    test('is not missed when there are no tables, or no connection', () async {
      final none = _Tables(json, error: const PostgrestException(message: 'no such table', code: 'PGRST205'));
      await OutfitCatalog.refresh(none, now: day);
      await OutfitCatalog.refresh(none, now: day.add(const Duration(hours: 1)));
      expect(none.asked, 1); // the server answered, so tomorrow is soon enough
      await LocalStore.delete('catalog-checked');
      final offline = _Tables(json, error: const SocketException('offline'));
      await OutfitCatalog.refresh(offline, now: day);
      await OutfitCatalog.refresh(offline, now: day);
      expect(offline.asked, 2);
      expect(OutfitCatalog.current.looks, isNotEmpty);
    });

    test('rows from a later version of the app are skipped', () {
      final copy = again();
      (copy['garments'] as List).add({...(copy['garments'] as List).first as Map, 'id': 'moon-boots', 'type': 'Spacewear'});
      final look = (copy['outfits'] as List).first as Map;
      (copy['outfits'] as List)
        ..add({...look, 'id': 'a', 'pieces': [...look['pieces'] as List, {'garment': 'moon-boots'}]})
        ..add({...look, 'id': 'b', 'occasions': ['everyday', 'spacewalk']})
        ..add({'id': 'c'});
      final read = OutfitCatalog.parse(copy);
      expect(read.garments, hasLength(garments.length));
      expect(read.looks.map((l) => l.id), containsAll(['b']));
      expect(read.looks.map((l) => l.id), isNot(contains('a')));
      expect(read.looks, hasLength(looks.length + 1));
      expect(() => OutfitCatalog.parse({'version': 2}), throwsFormatException);
      expect(() => OutfitCatalog.parse(null), throwsFormatException);
    });
  });

  group('ideas', () {
    final day = DateTime(2026, 5, 4);

    test('keep coming, and each is really another', () {
      final stylist = Stylist(catalog: catalog);
      for (final t in [2.0, 14.0, 24.0, 32.0]) {
        final ids = [
          for (var i = 0; i < 20; i++)
            stylist.suggest(weather: _weather(t), occasion: Occasion.everyday, about: const AboutYou(gender: Gender.man), shuffle: i, now: day).look,
        ];
        expect(ids.toSet().length, greaterThanOrEqualTo(t > 30 || t < 5 ? 12 : 20), reason: '$t');
      }
    });

    test('shown yesterday stay away today, and today’s order holds', () {
      final recent = RecentLooks();
      List<String?> first(DateTime now, [int n = 6]) => [
            for (var i = 0; i < n; i++)
              Stylist(catalog: catalog, recent: recent)
                  .suggest(weather: _weather(20), occasion: Occasion.everyday, about: const AboutYou(gender: Gender.woman), shuffle: i, now: now).look,
          ];
      final today = first(day);
      for (final l in today) {
        recent.saw(l!, day);
      }
      expect(first(day), today);
      expect(recent.today(today.first!, day), isTrue);
      final tomorrow = day.add(const Duration(days: 1));
      expect(first(tomorrow).toSet().intersection(today.toSet()), isEmpty);
      expect(recent.today(today.first!, tomorrow), isFalse);
      expect(recent.daysSince(today.first!, day.add(const Duration(days: 20))), isNull);
    });

    test('called right for today are, traditional ones too', () {
      final stylist = Stylist(catalog: catalog);
      for (final (country, temp) in [('India', 41.0), ('India', 2.0), ('Norway', 28.0), ('Japan', 33.0), ('India', 30.0)]) {
        final right = stylist.browse(weather: _weather(temp, country: country), occasion: Occasion.wedding, now: day);
        for (final l in right.where((l) => l.place != null)) {
          expect(temp >= l.low && temp < l.high, isTrue, reason: '${words(l)} for ${l.low} to ${l.high}, at $temp');
        }
        if (temp == 30) expect(right.where((l) => l.place == 'India'), isNotEmpty);
      }
      final wet = stylist.browse(weather: _weather(26, sky: 'Rain', country: 'Fiji'), occasion: Occasion.wedding, now: day);
      expect(wet.where((l) => l.place != null && l.rain == 0), isEmpty);
    });

    test('never put smooth soles on snow while other shoes go with the look', () {
      final weather = _weather(-2, sky: 'Snow');
      for (final o in [Occasion.wedding, Occasion.formal, Occasion.party]) {
        final rules = AvoidRules.of(weather: weather, feels: -2, occasion: o);
        for (final gender in [Gender.man, Gender.woman]) {
          for (var i = 0; i < 12; i++) {
            final result = Stylist(catalog: catalog)
                .suggest(weather: weather, occasion: o, about: AboutYou(gender: gender), shuffle: i, now: day);
            for (final item in result.items) {
              expect(rules.all.where((r) => r.firm && r.hits(item)), isEmpty, reason: '${item['name']} for ${o.name}, number $i');
            }
          }
        }
      }
    });

    test('have grip for a workout in the snow', () {
      for (final gender in [Gender.man, Gender.woman]) {
        for (var i = 0; i < 12; i++) {
          final result = Stylist(catalog: catalog)
              .suggest(weather: _weather(-3, sky: 'Snow'), occasion: Occasion.workout, about: AboutYou(gender: gender), shuffle: i, now: day);
          final shoes = result.items.singleWhere((e) => Catalog.typeOf(e) == 'Shoes');
          expect('${shoes['name']}', contains('trail running shoes'), reason: 'number $i');
        }
      }
    });

    test('change from day to day when the weather does not, and never within one', () {
      // For whoever pages through Looks to try, where nothing keeps the last ones back.
      var again = 0, days = 0;
      for (final temp in [2.0, 14.0, 20.0, 31.0]) {
        for (final o in Occasion.values) {
          for (final gender in [Gender.man, Gender.woman]) {
            String first(int day, [int hour = 8]) => Stylist(catalog: catalog)
                .browse(weather: _weather(temp), occasion: o, about: AboutYou(gender: gender), now: DateTime(2026, 5, day, hour)).first.id;
            expect(first(4, 23), first(4));
            final month = [for (var d = 1; d <= 30; d++) first(d)];
            for (var d = 1; d < 30; d++) {
              days++;
              if (month[d] == month[d - 1]) again++;
            }
          }
        }
      }
      expect(again / days, lessThan(0.25)); // 0.35 with a hash that isn’t mixed
    });

    test('say of local dress only what is true, and leave folk dress to its own days', () {
      RecommendationResult ask(String country, int shuffle, {Occasion occasion = Occasion.wedding, String? ethnicity}) => Stylist(catalog: catalog)
          .suggest(weather: _weather(22, country: country), occasion: occasion, shuffle: shuffle, now: day,
              about: AboutYou(gender: Gender.man, ethnicity: ethnicity));
      String? place(RecommendationResult r) => catalog.looks.firstWhere((l) => l.id == r.look).place;
      // Nobody goes to a wedding in Athens in a foustanella because it's the custom for guests.
      expect((place(ask('Greece', 0)), place(ask('Greece', 1))), (null, 'Greece'));
      expect(place(ask('Greece', 0, ethnicity: 'Greek')), 'Greece'); // unless it is theirs
      expect(place(ask('India', 0)), 'India');
      final greek = ask('Greece', 1);
      expect('${greek.reasoning} ${greek.reasons.join(' ')}', isNot(contains(RegExp('what people wear|right for a'))));
    });

    test('leave white and black to others at a wedding, in traditional dress too', () {
      for (final l in looks.where((l) => l.womens && l.place != null && l.occasions.contains(Occasion.wedding))) {
        for (var d = 1; d < 6; d++) {
          final items = Stylist(catalog: catalog).wear(l, weather: _weather(22), occasion: Occasion.wedding, now: DateTime(2026, 5, d));
          expect(items.where((i) => Catalog.typeOf(i) == 'Traditional' && RegExp('^(White|Black) (?!silk blouse)').hasMatch('${i['name']}')), isEmpty,
              reason: words(l));
        }
      }
    });

    test('can be browsed by plan, weather and place', () {
      final stylist = Stylist(catalog: catalog);
      const man = AboutYou(gender: Gender.man);
      final now = stylist.browse(weather: _weather(30), occasion: Occasion.travel, about: man, now: day);
      expect(now, isNotEmpty);
      expect(now.every((l) => l.occasions.contains(Occasion.travel) && !l.womens && l.layers.isEmpty), isTrue);
      final any = stylist.browse(weather: _weather(30), occasion: Occasion.travel, about: man, today: false, now: day);
      expect(any.length, looks.where((l) => !l.womens && l.place == null && l.occasions.contains(Occasion.travel)).length);
      expect(any.map((l) => l.id).toSet(), hasLength(any.length));
      final ghana = stylist.browse(weather: _weather(-5), occasion: Occasion.wedding, place: 'Ghana', now: day);
      expect(ghana.map((l) => l.place).toSet(), {'Ghana'});
      expect(ghana.map((l) => l.womens).toSet(), {true, false}); // nothing said, so both
      expect(stylist.browse(weather: _weather(20), occasion: null, about: man, now: day).every((l) => l.atHome), isTrue);
      for (final l in any.take(60)) {
        final items = stylist.wear(l, weather: _weather(30), occasion: Occasion.travel, about: man, now: day);
        expect({for (final i in items) i['id']}, hasLength(l.pieces.length));
        expect(items.every((i) => Catalog.types.contains(Catalog.typeOf(i))), isTrue);
      }
    });
  });
}
