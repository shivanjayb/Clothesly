import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/widgets/sync_line.dart';

/// The weather service's answer for three days, a degree warmer every hour slot.
Map<String, dynamic> _answer({DateTime? from, int now = 5}) {
  List<Object> words(String v) => [{'value': v}];
  final first = from ?? DateTime.now();
  return {
    'current_condition': [
      {'temp_C': '$now', 'FeelsLikeC': '3', 'windspeedKmph': '40', 'humidity': '90', 'weatherDesc': words('Snow')},
    ],
    'nearest_area': [
      {'areaName': words('Oslo'), 'region': words(''), 'country': words('Norway'), 'latitude': '59.9', 'longitude': '10.7'},
    ],
    'weather': [
      for (var d = 0; d < 3; d++)
        {
          'date': DateTime(first.year, first.month, first.day + d).toIso8601String().substring(0, 10),
          'maxtempC': '${20 + d}', 'mintempC': '${10 + d}', 'uvIndex': '3', //
          'hourly': [
            for (var h = 0; h < 8; h++)
              {
                'time': '${h * 300}', 'tempC': '${10 * d + h}', 'FeelsLikeC': '${10 * d + h - 1}', 'windspeedKmph': '7', 'humidity': '55',
                'chanceofrain': '0', 'chanceofsnow': '0', 'weatherDesc': words('Clear'), //
              },
          ],
        },
    ],
  };
}

/// The same as the service sends it.
String forecastAnswer({int now = 5}) => jsonEncode(_answer(now: now));

void main() {
  final asked = <String>[];
  late http.Response? Function() answer; // null: no internet

  setUp(() {
    asked.clear();
    WeatherService.forget();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (_) async => 0); // location is off
  });

  Future<T> online<T>(Future<T> Function() body) => http.runWithClient(
        body,
        () => MockClient((request) async {
          if (request.url.host != 'wttr.in') return http.Response('{"current":{"us_aqi":42}}', 200);
          asked.add(request.url.path);
          return answer() ?? (throw http.ClientException('offline'));
        }),
      );
  http.Response ok(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

  Future<void> reopen() async {
    // As after the app was closed: only what is on the disk is left.
    final kept = await LocalStore.read('forecast');
    await WeatherService.forget();
    if (kept != null) await LocalStore.write('forecast', kept);
  }

  test('offline shows the last forecast for this hour, and when it is from', () async {
    answer = () => ok(_answer());
    final fresh = await online(() => WeatherService().getLocalWeather('Oslo'));
    expect((fresh.savedAt, fresh.temp, fresh.aqi), (null, 5, 42));
    await reopen();
    answer = () => null;
    final old = await online(() => WeatherService().getLocalWeather('Oslo'));
    expect(old.savedAt!.difference(DateTime.now()).inMinutes, 0);
    expect(old.cityName, contains('Oslo'));
    expect(old.temp, DateTime.now().hour ~/ 3); // forecast for now, not what was measured then
    expect((old.condition, old.windKmh, old.humidity, old.aqi), ('Clear', 7, 55, null));
    expect(asked.length, 2);
    // Never taken for fresh: the next look asks again.
    answer = () => ok(_answer(now: 8));
    expect((await online(() => WeatherService().getLocalWeather('Oslo'))).savedAt, isNull);
  });

  test('yesterday’s forecast is read from today on, and one from last week not at all', () async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    Future<void> keep(DateTime from) => LocalStore.write('forecast', {'key': 'Oslo', 'at': from.toIso8601String(), 'data': _answer(from: from)});
    answer = () => null;
    await keep(yesterday);
    final old = await online(() => WeatherService().getLocalWeather('Oslo'));
    expect((old.temp, old.daily.length, old.daily.first.maxTemp), (10 + DateTime.now().hour ~/ 3, 2, 21));
    await keep(DateTime.now().subtract(const Duration(days: 7)));
    await expectLater(online(() => WeatherService().getLocalWeather('Oslo')), throwsA(isA<UnreachableException>()));
  });

  test('a city the service doesn’t know never shows another city’s forecast', () async {
    answer = () => ok(_answer());
    await online(() => WeatherService().getLocalWeather('Oslo'));
    answer = () => http.Response('Unknown location', 404);
    await expectLater(online(() => WeatherService().getLocalWeather('Osloo')), throwsA(isA<WeatherException>()));
  });

  test('a damaged forecast counts as none, and signing out forgets it', () async {
    await LocalStore.write('forecast', {'key': 'Oslo', 'at': 'never', 'data': []});
    answer = () => null;
    await expectLater(online(() => WeatherService().getLocalWeather('Oslo')), throwsA(isA<WeatherException>()));
    answer = () => ok(_answer());
    await online(() => WeatherService().getLocalWeather('Oslo'));
    await WeatherService.forget();
    expect(await LocalStore.read('forecast'), isNull);
  });

  test('says when it is from', () {
    final now = DateTime(2026, 12, 27, 0, 30);
    expect(savedAtWords(DateTime(2026, 12, 27, 0, 5), now), '12:05 AM today');
    expect(savedAtWords(DateTime(2026, 12, 26, 20), now), '8:00 PM yesterday');
    expect(savedAtWords(DateTime(2026, 12, 25, 12, 9), now), '12:09 PM on Friday');
  });
}
