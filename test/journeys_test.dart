import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/avoid_rules.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/services/stylist.dart';
import 'package:shivanjay/services/wear_tips.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/garment.dart';
import 'package:shivanjay/widgets/weather_tiles.dart';

/// What the weather service says about a place whose clock is [ahead] of UTC:
/// its own time with "now", and per hour slot the temperature, the chance of
/// rain, the UV index and the words, from the day its answer starts on.
Map<String, dynamic> answerFrom(
  Duration ahead, {
  int now = 5,
  String sky = 'Clear',
  int startsDaysAgo = 0,
  int Function(int day, int slot)? temp,
  int Function(int slot)? rain,
  int Function(int slot)? uv,
  String Function(int slot)? words,
}) {
  final utc = DateTime.now().toUtc(), there = utc.add(ahead);
  String two(int n) => '$n'.padLeft(2, '0');
  String clock(DateTime t) => '${two(t.hour % 12 == 0 ? 12 : t.hour % 12)}:${two(t.minute)} ${t.hour < 12 ? 'AM' : 'PM'}';
  List<Object> is_(String v) => [{'value': v}];
  return {
    'current_condition': [
      {
        'temp_C': '$now', 'FeelsLikeC': '$now', 'windspeedKmph': '10', 'humidity': '50', 'weatherDesc': is_(sky), //
        'observation_time': clock(utc), 'localObsDateTime': '${there.toIso8601String().substring(0, 10)} ${clock(there)}',
      },
    ],
    'nearest_area': [
      {'areaName': is_('Somewhere'), 'region': is_(''), 'country': is_(''), 'latitude': '1', 'longitude': '1'},
    ],
    'weather': [
      for (var d = 0; d < 3; d++)
        {
          'date': DateTime.utc(there.year, there.month, there.day + d - startsDaysAgo).toIso8601String().substring(0, 10),
          'maxtempC': '${20 + d}', 'mintempC': '${10 + d}', 'uvIndex': '8', //
          'hourly': [
            for (var h = 0; h < 8; h++)
              {
                'time': '${h * 300}', 'tempC': '${temp?.call(d, h) ?? 10 * d + h}', 'chanceofrain': '${rain?.call(h) ?? 0}', //
                'chanceofsnow': '0', 'uvIndex': '${uv?.call(h) ?? 0}', 'weatherDesc': is_(words?.call(h) ?? 'Clear'),
              },
          ],
        },
    ],
  };
}

/// How far a place is ahead of UTC where it is [hour] o'clock right now.
Duration whereItIs(int hour) {
  final by = (hour - DateTime.now().toUtc().hour) % 24;
  return Duration(hours: by > 12 ? by - 24 : by);
}

String slotName(int hour) => '${hour % 12 == 0 ? 12 : hour % 12} ${hour < 12 ? 'AM' : 'PM'}';

void main() {
  Map<String, dynamic>? answer;
  final asked = <Uri>[];

  setUpAll(() => (PhotoLibrary.load(), OutfitCatalog.load(), RecentLooks.load()).wait);
  setUp(() {
    answer = null;
    asked.clear();
    WeatherService.forget();
    LocationService.forget();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (_) async => 0); // location is off
  });

  Future<WeatherData> weatherIn(String city) => http.runWithClient(
        () => WeatherService().getLocalWeather(city),
        () => MockClient((r) async {
          if (r.url.host != 'wttr.in') return http.Response('{}', 200);
          asked.add(r.url);
          if (answer == null) throw http.ClientException('offline');
          return http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
        }),
      );

  group('a city keeps its own time', () {
    for (final hours in [-11, -8, 0, 5, 9, 13]) {
      test('$hours hours from UTC', () async {
        final ahead = Duration(hours: hours), there = DateTime.now().toUtc().add(ahead), slot = there.hour ~/ 3;
        answer = answerFrom(ahead);
        final w = await weatherIn('Somewhere');
        expect(w.hourly.first.time, slotName(slot * 3));
        expect(w.hourly.first.temp, slot);
        expect((w.today.month, w.today.day, w.today.hour), (there.month, there.day, there.hour));
      });
    }

    test('also offline, a day later', () async {
      final ahead = whereItIs(1); // just past midnight there
      answer = answerFrom(ahead, startsDaysAgo: 1);
      await weatherIn('Somewhere');
      final kept = await LocalStore.read('forecast'); // as after the app was closed
      await WeatherService.forget();
      await LocalStore.write('forecast', kept!);
      answer = null;
      final w = await weatherIn('Somewhere');
      expect(w.savedAt, isNotNull);
      expect(w.temp, 10, reason: 'the first hour of the second day');
    });

    test('and yesterday isn’t called Today when the answer is from before midnight', () async {
      answer = answerFrom(whereItIs(1), startsDaysAgo: 1);
      final w = await weatherIn('Somewhere');
      expect([for (final d in w.daily) (d.day, d.maxTemp)], [('Today', 21), ('Tomorrow', 22)]);
      expect(w.hourly.first.temp, 10);
    });
  });

  test('a city may hold any letters', () async {
    answer = answerFrom(Duration.zero);
    for (final city in ['São Paulo', 'Kraków', '東京', 'Washington, D.C.', 'St. John’s #2', '50% off/town?']) {
      await weatherIn(city);
      expect(Uri.decodeComponent(asked.last.path.substring(1).replaceAll('+', ' ')), city);
      expect(asked.last.query, 'format=j1');
    }
  });

  group('words of the weather', () {
    test('snow in showers isn’t rain', () {
      for (final snow in ['Light snow showers', 'Moderate or heavy snow showers', 'Light showers of ice pellets', 'Snowstorm', 'Blizzard']) {
        expect(isRainy(snow), isFalse, reason: snow);
        expect(weatherIcon(snow), CupertinoIcons.cloud_snow_fill, reason: snow);
        expect(sceneFor(snow), SceneKind.snow, reason: snow);
      }
      for (final rain in ['Light rain shower', 'Rain and snow', 'Light sleet showers', 'Thunderstorm', 'Thundery outbreaks possible', 'Patchy light drizzle']) {
        expect(isRainy(rain), isTrue, reason: rain);
      }
    });

    test('what isn’t a clear sky has no sun', () {
      for (final dull in ['Haze', 'Smoke', 'Fog', 'Mist', 'Freezing fog', 'Widespread dust', 'Sandstorm']) {
        expect(weatherIcon(dull), CupertinoIcons.cloud_fog_fill, reason: dull);
        expect(sceneFor(dull), SceneKind.cloudy, reason: dull);
        expect(isRainy(dull), isFalse, reason: dull);
      }
      expect(weatherIcon('Clear'), CupertinoIcons.moon_stars_fill); // the service says Sunny by day
      expect(weatherIcon('Sunny'), CupertinoIcons.sun_max_fill);
    });
  });

  group('late in the day', () {
    test('the headline is about what is still to come', () async {
      // It rained at noon and was warm; now it is a dry, cold evening.
      answer = answerFrom(whereItIs(22), now: 6, temp: (d, h) => h < 6 ? 27 : 5, rain: (h) => h < 6 ? 90 : 0, words: (h) => h < 6 ? 'Heavy rain' : 'Clear');
      final w = await weatherIn('Somewhere');
      expect(w.rainChance, 0);
      expect(todayHeadline(w), 'Jacket or coat, and closed shoes.');
    });

    test('but not only about the warmest hour of a cold morning', () async {
      answer = answerFrom(whereItIs(8), now: 4, temp: (d, h) => h < 4 ? 4 : 12);
      expect(todayHeadline(await weatherIn('Somewhere')), 'Jacket or coat, and closed shoes.', reason: 'the outfit has a layer too');
      WeatherService.forget();
      answer = answerFrom(whereItIs(8), now: 9, temp: (d, h) => h < 4 ? 9 : 23);
      expect(todayHeadline(await weatherIn('Somewhere')), 'Light jacket or a warm top.');
    });

    test('nobody needs sunglasses at night', () async {
      answer = answerFrom(whereItIs(22), now: 26, temp: (_, _) => 26, uv: (h) => h == 4 ? 9 : 0);
      final night = await weatherIn('Somewhere');
      expect(night.uv, 0);
      final look = Stylist().suggest(weather: night, occasion: Occasion.everyday, sensitivity: 0.5);
      expect(look.items.map((i) => i['name']), isNot(contains('Sunglasses')));
      WeatherService.forget();
      answer = answerFrom(whereItIs(9), now: 26, temp: (_, _) => 26, uv: (h) => h == 4 ? 9 : 0);
      expect((await weatherIn('Somewhere')).uv, 9);
    });

    test('nobody is given a sun hat at night, or sunglasses in the mist', () async {
      Future<Set<Object?>> worn(Future<WeatherData> weather) async {
        final w = await weather;
        return {
          for (final o in Occasion.values)
            for (var i = 0; i < 20; i++)
              for (final item in Stylist().suggest(weather: w, occasion: o, shuffle: i).items) item['name'],
        };
      }

      int noon(int h) => h == 4 ? 9 : 0;
      answer = answerFrom(whereItIs(22), now: 28, temp: (_, _) => 28, uv: noon);
      expect(await worn(weatherIn('Somewhere')), isNot(contains('Straw sun hat')));
      WeatherService.forget();
      answer = answerFrom(whereItIs(10), now: 28, temp: (_, _) => 28, uv: noon);
      expect(await worn(weatherIn('Somewhere')), containsAll(['Straw sun hat', 'Sunglasses']));
      WeatherService.forget();
      answer = answerFrom(whereItIs(10), now: 28, sky: 'Mist', temp: (_, _) => 28, uv: noon, words: (_) => 'Fog');
      expect(await worn(weatherIn('Somewhere')), isNot(contains('Sunglasses')));
      final own = await AIService().predictClothes(weather: await weatherIn('Somewhere'), wardrobe: [
        for (final (name, type) in [('White tee', 'T-shirt'), ('Blue jeans', 'Pants'), ('Sunglasses', 'Accessory')])
          {'id': name, 'name': name, 'category': '$type - Casual'},
      ]);
      expect(own.items.map((i) => i['name']), isNot(contains('Sunglasses')));
      WeatherService.forget();
      answer = answerFrom(whereItIs(7), now: 28, sky: 'Mist', temp: (_, _) => 28, uv: noon); // it clears up
      expect(await worn(weatherIn('Somewhere')), contains('Sunglasses'));
    });
  });

  testWidgets('the tiles fit the weather outside: cold air is never sticky, and drizzle is no dry day', (tester) async {
    Future<List<String>> tiles(double feels, String sky, {double rain = 0}) async {
      final weather = WeatherData(
        temp: feels, condition: sky, description: '', cityName: 'Oslo', rainChance: rain, windKmh: 5, feelsLike: feels, humidity: 90, //
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: WhyTiles(weather: weather, feels: feels, celsius: true))),
      ));
      await tester.pump(const Duration(seconds: 1));
      return [for (final t in tester.widgetList<Text>(find.byType(Text))) ?t.data];
    }

    expect(await tiles(30, 'Sunny'), containsAll(['Sticky: loose, breathable fabric', 'Should stay dry']));
    expect(await tiles(8, 'Light drizzle'), containsAll(['Damp air', 'Rain today', 'There’s rain around right now']));
    expect(await tiles(-20, 'Light snow'), containsAll(['Frosty air', 'Snow today', 'There’s snow around right now']));
    expect(await tiles(8, 'Light drizzle', rain: 90), contains('Expect to get wet'));
  });

  test('sunglasses and a mask are drawn in the colors they are usually made in', () {
    expect(garmentColor('Sunglasses', 'Accessory').computeLuminance(), lessThan(.05));
    expect(garmentColor('N95 mask', 'Accessory').computeLuminance(), greaterThan(.7));
    expect(garmentColor('Tortoiseshell sunglasses', 'Accessory'), garmentColor('Sunglasses', 'Accessory'));
  });

  group('a storm', () {
    WeatherData storm(double wind) => WeatherData(
          temp: 12, condition: 'Heavy rain', description: '', cityName: 'Wick', rainChance: 95, windKmh: wind, feelsLike: 8, humidity: 80, //
        );

    test('is no weather for an umbrella', () async {
      const wardrobe = [
        {'id': '1', 'name': 'Navy Sweater', 'category': 'Top - Casual'},
        {'id': '2', 'name': 'Blue Jeans', 'category': 'Pants - Casual'},
        {'id': '3', 'name': 'Black Umbrella', 'category': 'Accessory - Casual'},
      ];
      for (final (wind, takes) in [(20.0, true), (80.0, false)]) {
        final ideas = Stylist().suggest(weather: storm(wind), occasion: Occasion.everyday, sensitivity: 0.5);
        expect(ideas.items.any((i) => i['name'] == 'Black umbrella'), takes, reason: 'Ideas at $wind');
        final own = await AIService().predictClothes(weather: storm(wind), wardrobe: wardrobe);
        expect(own.items.any((i) => i['id'] == '3'), takes, reason: 'My clothes at $wind');
        final without = await AIService().predictClothes(weather: storm(wind), wardrobe: wardrobe.sublist(0, 2));
        expect(without.reasoning.contains('umbrella'), takes, reason: without.reasoning);
      }
    });

    test('blows in the unit someone reads', () {
      String why({required bool useCelsius}) => AvoidRules.of(weather: storm(80), feels: 8, occasion: Occasion.everyday, useCelsius: useCelsius)
          .all.map((r) => r.why).firstWhere((w) => w.startsWith('Wind'));
      expect(why(useCelsius: true), 'Wind is 80 km/h.');
      expect(why(useCelsius: false), 'Wind is 50 mph.');
    });
  });
}
