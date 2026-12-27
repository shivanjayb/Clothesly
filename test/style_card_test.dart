import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/style_card.dart';
import 'package:shivanjay/widgets/weather_tiles.dart';

void main() {
  testWidgets('the style card and weather tiles fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      home: MediaQuery(
        data: const MediaQueryData(size: Size(320, 4000), textScaler: TextScaler.linear(2)),
        child: Scaffold(
          body: ListView(children: [
            const StyleCard(StyleProfile(
                face: FaceShape.round, depth: SkinDepth.deep, undertone: Undertone.cool, body: BodyShape.oval, wears: Wears.womenswear)),
            WhyTiles(weather: WeatherData(
              temp: 31, condition: 'Overcast', description: '', cityName: 'Pune, India', aqi: 168, uv: 9, humidity: 78,
              daily: [DailyForecast(day: 'Today', maxTemp: 34, minTemp: 26, condition: 'Overcast')],
            ), feels: 34, celsius: true),
          ]),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Copernicus'), findsOneWidget);
  });
}
