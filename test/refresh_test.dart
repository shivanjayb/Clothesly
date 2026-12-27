import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shivanjay/screens/forecast_screen.dart';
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
}
