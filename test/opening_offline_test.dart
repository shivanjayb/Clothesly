import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shivanjay/screens/home_screen.dart';
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';
import 'saved_forecast_test.dart' show forecastAnswer;

void main() {
  late FakeAccount server;
  final db = DatabaseService();
  const geolocator = MethodChannel('flutter.baseflow.com/geolocator');
  void location(Future<Object?> Function(MethodCall) answer) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(geolocator, answer);

  setUpAll(() => FakeAccount.connect(() => server));
  setUp(() {
    server = FakeAccount();
    location((_) async => 0); // off
    return WeatherService.forget();
  });
  tearDown(() async {
    server.online = true;
    await Supabase.instance.client.auth.signOut().onError((_, _) {});
  });

  Future<Duration> time(String what, Future<Object?> Function() work) async {
    final clock = Stopwatch()..start();
    await work();
    // ignore: avoid_print
    print('$what: ${clock.elapsedMilliseconds} ms');
    return clock.elapsed;
  }

  test('after a night without internet everything opens at once', () async {
    server.add('Coat', id: 'c');
    await FakeAccount.signIn();
    await db.getClothes();
    await db.getLooks();
    await db.getProfile();
    Sync.restart();
    server.online = false;
    // The session ran out, and it can't be renewed; supabase tries that for seconds.
    await Supabase.instance.client.auth.setInitialSession(jsonEncode(FakeAccount.session(ann, left: const Duration(hours: -8))));
    DatabaseService.start();
    const soon = Duration(milliseconds: 300);
    expect(await time('profile', db.getProfile), lessThan(soon));
    expect(await time('clothes', db.getClothes), lessThan(soon));
    expect(await time('looks', db.getLooks), lessThan(soon));
    expect((await db.getClothes()).single['name'], 'Coat');
    // A save shows at once, and is done after a moment.
    final saving = db.setFavorite('c', true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await db.clothesOnPhone()).single['favorite'], isTrue);
    expect(await time('save', () => saving), lessThan(const Duration(seconds: 2)));
  });

  http.Client weather(Future<http.Response> Function() answer) =>
      MockClient((r) => r.url.host == 'wttr.in' ? answer() : Future.value(http.Response('{}', 200)));

  test('offline the saved forecast doesn’t wait for a position nobody can give', () async {
    await http.runWithClient(() => WeatherService().getLocalWeather('Oslo'), () => weather(() async => http.Response(forecastAnswer(now: 10), 200)));
    final found = Completer<void>();
    location((call) async {
      if (call.method == 'checkPermission') return 2; // while in use
      await found.future; // no cell towers, no Wi-Fi
      throw PlatformException(code: 'LOCATION_UPDATE_FAILURE');
    });
    LocationService.locate().ignore(); // earlier tests refused it
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(LocationService.refused, isFalse);
    await http.runWithClient(() async {
      late WeatherData got;
      final took = await time('forecast', () async => got = await WeatherService().getLocalWeather('Oslo').timeout(const Duration(seconds: 5)));
      expect(got.savedAt, isNotNull);
      expect(took, lessThan(const Duration(seconds: 3)));
    }, () => weather(() async => throw const SocketException('offline')));
    found.complete();
  });

  test('a forecast that arrives after signing out isn’t kept for the next person', () async {
    await FakeAccount.signIn();
    await Sync.current();
    final asked = Completer<void>(), reply = Completer<http.Response>();
    await http.runWithClient(() async {
      final late = WeatherService().getLocalWeather('Oslo');
      await asked.future;
      await AuthService().signOut();
      reply.complete(http.Response(forecastAnswer(now: 10), 200));
      await late;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await LocalStore.read('forecast'), isNull);
      await expectLater(WeatherService().getLocalWeather(null), throwsA(isA<NoPlaceException>()));
    }, () => weather(() {
      if (!asked.isCompleted) asked.complete();
      return reply.future;
    }));
  });

  testWidgets('what one person was looking at on Today isn’t there for the next', (tester) async {
    server.profile()['location'] = server.profile(ben)['location'] = 'Oslo';
    Future<void> today(String who) async {
      await FakeAccount.signIn(who);
      await tester.pumpWidget(MaterialApp(key: ValueKey(who), theme: AppTheme.theme, home: Scaffold(body: HomeScreen(onNavTap: (_) {}))));
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await http.runWithClient(() async {
      await today(ann);
      ChoiceRow dressFor() => tester.widget(find.byType(ChoiceRow));
      final first = dressFor().value, other = dressFor().options.last;
      dressFor().onChanged(other);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
      await today(ann); // such as after looking at another tab
      expect(dressFor().value, other);
      await tester.pumpWidget(const SizedBox());
      await today(ben);
      expect(dressFor().value, first);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }, () => weather(() async => http.Response(forecastAnswer(now: 10), 200)));
  });
}
