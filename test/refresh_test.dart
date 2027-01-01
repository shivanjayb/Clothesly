import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shivanjay/screens/forecast_screen.dart';
import 'package:shivanjay/screens/home_screen.dart';
import 'package:shivanjay/screens/wardrobe_screen.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/ui.dart';

import 'fake_account.dart';
import 'saved_forecast_test.dart' show forecastAnswer;

void main() {
  late FakeAccount server;

  setUpAll(() => FakeAccount.connect(() => server));
  setUp(() {
    server = FakeAccount();
    server.profile()['location'] = 'Oslo';
    WeatherService.forget();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (_) async => 0); // location is off
    return FakeAccount.signIn();
  });

  testWidgets('pulling down shows at once what was changed on another phone', (tester) async {
    await http.runWithClient(() async {
      Future<void> wait() async {
        for (var i = 0; i < 14; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
      }

      await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Scaffold(body: ForecastScreen(onNavTap: (_) {}))));
      await wait();
      expect(find.text('10°'), findsWidgets);
      server.edit(server.profile(), {'temp_unit': 'Fahrenheit'});
      var done = false;
      tester.widget<LargeTitlePage>(find.byType(LargeTitlePage)).onRefresh!().then((_) => done = true);
      await wait();
      expect(done, isTrue);
      expect(find.text('50°'), findsWidgets);
      expect((await DatabaseService().profileOnPhone())!['temp_unit'], 'Fahrenheit');
    }, () => MockClient((r) async => http.Response(r.url.host == 'wttr.in' ? forecastAnswer(now: 10) : '{}', 200)));
  });

  testWidgets('a wardrobe that can’t load doesn’t claim to be a copy', (tester) async {
    server.online = false;
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Scaffold(body: WardrobeScreen(onNavTap: (_) {}))));
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(find.text('Wardrobe unavailable'), findsOneWidget);
    expect(find.textContaining('the copy on this phone'), findsNothing);
    expect(find.text('0 pieces'), findsNothing);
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
      await tester.pump(const Duration(seconds: 30));
    }, () => MockClient((r) async => http.Response(r.url.host == 'wttr.in' ? forecastAnswer(now: 10) : '{}', 200)));
  });
}
