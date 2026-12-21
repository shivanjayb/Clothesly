import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/wear_tips.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/foggy_window.dart';
import 'package:shivanjay/widgets/hour_timeline.dart';
import 'package:shivanjay/widgets/ui.dart';

DailyForecast _day(double hi, String condition) =>
    DailyForecast(day: 'Today', maxTemp: hi, minTemp: hi - 6, condition: condition);

WeatherData _weather({double rain = 0, String condition = 'Overcast'}) => WeatherData(
      temp: 11,
      condition: condition,
      description: '',
      cityName: 'Portland',
      rainChance: rain,
      hourly: [
        HourlyForecast(time: '9 AM', temp: 10, condition: 'Mist'),
        HourlyForecast(time: '12 PM', temp: 13, condition: 'Clear'),
      ],
      daily: [_day(14, condition)],
    );

Widget _app(Widget child, {bool still = false}) => MaterialApp(
      theme: AppTheme.theme,
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: c!,
      ),
      home: Scaffold(body: child),
    );

/// The grey whose relative luminance is [l].
Color _grey(double l) {
  final v = l <= 0.0031308 ? l * 12.92 : 1.055 * pow(l, 1 / 2.4) - 0.055;
  return Color.from(alpha: 1, red: v.toDouble(), green: v.toDouble(), blue: v.toDouble());
}

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  test('weather descriptions map to a scene', () {
    expect(sceneFor('Thundery outbreaks possible'), SceneKind.storm);
    expect(sceneFor('Patchy light rain with thunder'), SceneKind.storm);
    expect(sceneFor('Light sleet'), SceneKind.snow);
    expect(sceneFor('Patchy light drizzle'), SceneKind.rain);
    expect(sceneFor('Partly cloudy'), SceneKind.cloudy);
    expect(sceneFor('Sunny'), SceneKind.clear);
  });

  test('text stays readable over the brightest glass and over white photos', () {
    final shader = File('shaders/foggy_glass.frag').readAsStringSync();
    final cap = double.parse(RegExp(r'kMaxLuma = ([\d.]+)').firstMatch(shader)!.group(1)!);
    final window = _grey(cap);
    final panel = Color.alphaBlend(AppColors.surface, window);
    final overPhoto = Color.alphaBlend(AppColors.surfaceDense, Colors.white);
    final selectedTab = Color.alphaBlend(AppColors.surfaceMuted, Color.alphaBlend(AppColors.surfaceDense, window));
    final formError = Color.alphaBlend(AppColors.dangerSoft, window);

    void readable(String name, Color text, Color behind) =>
        expect(_contrast(text, behind), greaterThanOrEqualTo(4.5), reason: name);
    for (final (name, color) in [
      ('ink', AppColors.ink),
      ('inkSecondary', AppColors.inkSecondary),
      ('inkTertiary', AppColors.inkTertiary),
      ('danger', AppColors.danger),
      ('accent', AppColors.accent),
    ]) {
      readable('$name on the window', color, window);
      readable('$name on a panel', color, panel);
      readable('$name on a sheet', color, AppColors.solid);
    }
    readable('ink over a photo', AppColors.ink, overPhoto);
    readable('selected tab', AppColors.accent, selectedTab);
    readable('danger in a message', AppColors.danger, formError);
    readable('button label', AppColors.onInk, AppColors.ink);
  });

  test('advice follows temperature and rain', () {
    expect(wearTip(_day(5, 'Clear')).text, contains('Warm coat'));
    expect(wearTip(_day(30, 'Clear')).text, contains('Breathable'));
    expect(wearTip(_day(30, 'Light rain')).text, contains('Waterproof'));
    expect(wearTip(_day(14, 'Overcast'), rainChance: 70).text, contains('Waterproof'));
    expect(todayHeadline(_weather(rain: 70)), endsWith('Up to 70% chance of rain.'));
    expect(todayHeadline(_weather(rain: 10)), isNot(contains('rain')));
  });

  test('the timeline starts with the measured weather, then real forecast hours', () {
    final t = _weather().timeline;
    expect([for (final h in t) h.time], ['Now', '12 PM']);
    expect(t.first.temp, 11);
    expect(t.first.condition, 'Overcast');
  });

  testWidgets('taps reach controls on the window', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(FoggyWindow(
      child: Center(child: AppButton(label: 'Go', expand: false, onPressed: () => taps++)),
    )));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue); // water keeps moving
    await tester.tap(find.text('Go'));
    expect(taps, 1);
  });

  testWidgets('the window holds still under Reduce Motion', (tester) async {
    await tester.pumpWidget(_app(const FoggyWindow(child: SizedBox()), still: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('timeline: tap picks an hour, play steps through and returns to now', (tester) async {
    var hour = 0;
    await tester.pumpWidget(_app(StatefulBuilder(
      builder: (_, set) => HourTimeline(
        labels: const ['Now', '12 PM', '3 PM'],
        value: hour,
        onChanged: (h) => set(() => hour = h),
      ),
    )));
    await tester.tapAt(tester.getTopRight(find.byType(HourTimeline)) + const Offset(-4, 20));
    await tester.pump();
    expect(hour, 2);

    await tester.tapAt(tester.getTopLeft(find.byType(HourTimeline)) + const Offset(60, 20));
    await tester.pump();
    expect(hour, 0);

    await tester.tap(find.bySemanticsLabel('Play the next hours'));
    await tester.pump();
    expect(hour, 1);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(hour, 2);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(hour, 0);
    expect(find.bySemanticsLabel('Play the next hours'), findsOneWidget);
  });

  testWidgets('the tab bar fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(MediaQuery(
      data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(2)),
      child: ClotheslyBottomNav(activeTab: NavTab.home, onTap: (_) {}),
    )));
    expect(tester.takeException(), isNull);
  });
}
