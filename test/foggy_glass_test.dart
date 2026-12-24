import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/wear_tips.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/clothesline.dart';
import 'package:shivanjay/widgets/foggy_window.dart';
import 'package:shivanjay/widgets/garment.dart';
import 'package:shivanjay/widgets/glass_controls.dart';
import 'package:shivanjay/widgets/hour_timeline.dart';
import 'package:shivanjay/widgets/liquid_glass.dart';
import 'package:shivanjay/widgets/motion.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:shivanjay/widgets/weather_tiles.dart';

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
    expect(LiquidGlass.maxLuma, cap); // bent glass is as dark as the window, whatever is behind it
    final overPhoto = Color.alphaBlend(AppColors.surfaceDense, Colors.white); // where glass can't bend light
    final bar = Color.alphaBlend(AppColors.surfaceDeep, window);
    final selectedTab = Color.alphaBlend(AppColors.surfaceMuted, bar);
    final segment = Color.alphaBlend(AppColors.surfaceMuted, Color.alphaBlend(AppColors.surfaceDeep, panel));
    final destructive = Color.alphaBlend(AppColors.dangerSoft, bar);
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
      readable('$name on a sheet', color, bar);
      readable('$name on a solid sheet', color, AppColors.solid);
    }
    readable('ink over a photo', AppColors.ink, overPhoto);
    readable('selected tab', AppColors.accent, selectedTab);
    readable('selected segment', AppColors.ink, segment);
    readable('destructive button', AppColors.danger, destructive);
    readable('danger in a message', AppColors.danger, formError);
    readable('button label', AppColors.onInk, AppColors.ink);
    readable('ink over the rain tile', AppColors.ink, Color.alphaBlend(AppColors.water, panel));
    readable('secondary ink over the rain tile', AppColors.inkSecondary, Color.alphaBlend(AppColors.water, panel));
    readable('care label', AppColors.onLabelSecondary, AppColors.label);
    // Whatever colour a piece is, its card has to carry dark text.
    for (var hue = 0.0; hue < 360; hue += 15) {
      for (final (sat, light) in [(0.05, 0.1), (0.05, 0.9), (0.3, 0.5), (1.0, 0.5)]) {
        final tint = cardTint(HSLColor.fromAHSL(1, hue, sat, light).toColor());
        readable('garment card $hue/$sat', AppColors.onLabelSecondary, tint);
      }
    }
  });

  test('a T-shirt is a T-shirt', () {
    final tee = {'category': 'T-shirt - Casual'};
    expect(Catalog.typeOf(tee), 'T-shirt');
    expect(Catalog.styleOf(tee), 'Casual');
  });

  test('every piece picked comes with its own reason', () async {
    final wardrobe = [
      for (final (i, type) in Catalog.types.indexed) {'id': '$i', 'name': 'Blue $type', 'category': '$type - Casual'},
    ];
    for (final rain in [0.0, 80.0]) {
      final r = await AIService().predictClothes(weather: _weather(rain: rain), wardrobe: wardrobe);
      expect(r.items, isNotEmpty);
      expect(r.reasons.length, r.items.length);
      expect(r.reasons.every((w) => w.trim().isNotEmpty), isTrue);
    }
  });

  group('the clothesline', () {
    Widget line({Object key = 'a', int count = 3, double wind = 0, ValueChanged<int>? onFocus, bool still = false}) => _app(
          Clothesline(
            lineKey: key,
            count: count,
            height: 300,
            cardWidth: 180,
            wind: wind,
            onFocus: onFocus,
            builder: (_, i, focused, forward) =>
                GestureDetector(onTap: forward, child: ColoredBox(color: Colors.white, child: Text('$key$i'))),
          ),
          still: still,
        );

    testWidgets('comes to rest, and stays still under Reduce Motion', (tester) async {
      await tester.pumpWidget(line());
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpAndSettle(); // times out if the swing never sleeps
      await tester.pumpWidget(const SizedBox());

      await tester.pumpWidget(line(wind: 40, still: true));
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a swipe or a tap brings the next piece forward', (tester) async {
      final focus = <int>[];
      await tester.pumpWidget(line(onFocus: focus.add));
      await tester.pumpAndSettle();
      await tester.fling(find.text('a0'), const Offset(-120, 0), 600);
      await tester.pumpAndSettle();
      expect(focus, [1]);
      await tester.tapAt(tester.getCenter(find.byType(Clothesline)) + const Offset(170, 0));
      await tester.pumpAndSettle();
      expect(focus, [1, 2]);
    });

    for (final still in [false, true]) {
      testWidgets('a new outfit replaces the old one${still ? ' without moving' : ''}', (tester) async {
        var key = 'a', front = 0;
        late StateSetter set;
        await tester.pumpWidget(StatefulBuilder(builder: (_, s) {
          set = s;
          return line(key: key, still: still, onFocus: (i) => s(() => front = i));
        }));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 5));
        await tester.fling(find.text('a0'), const Offset(-120, 0), 600);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        expect(front, 1);
        set(() => key = 'b');
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.text('a0'), findsNothing);
        expect(find.text('b0'), findsOneWidget);
        expect(front, 0);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('the outfit pieces fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final piece = {'name': 'Burgundy cable-knit sweater', 'category': 'Hoodie - Casual'};
    await tester.pumpWidget(_app(MediaQuery(
      data: const MediaQueryData(size: Size(320, 1400), textScaler: TextScaler.linear(2)),
      child: ListView(children: [
        const HangingWordmark(),
        const RevealWords('Dress for the weather you’ll actually get.', style: TextStyle(fontSize: 32)),
        WhyTiles(weather: _weather(rain: 70), feels: 11, celsius: true),
        Center(child: SizedBox(width: 180, height: 250, child: GarmentCard(item: piece))),
      ]),
    )));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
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

  group('glass controls', () {
    Widget segments({required bool value, required ValueChanged<bool> onChanged}) => _app(Center(
          child: SizedBox(
            width: 300,
            child: AppSegmented<bool>(segments: const {true: 'Ideas', false: 'My clothes'}, value: value, onChanged: onChanged),
          ),
        ));

    for (final still in [false, true]) {
      testWidgets('the lens can be tapped or slid to a tab${still ? ' under Reduce Motion' : ''}', (tester) async {
        final picked = <NavTab>[];
        await tester.pumpWidget(_app(
          StatefulBuilder(
            builder: (_, set) => ClotheslyBottomNav(
              activeTab: picked.lastOrNull ?? NavTab.home,
              onTap: (t) => set(() => picked.add(t)),
            ),
          ),
          still: still,
        ));
        await tester.tap(find.text('Forecast'));
        await tester.pumpAndSettle();
        expect(picked, [NavTab.forecast]);
        final finger = await tester.startGesture(tester.getCenter(find.text('Forecast')));
        await finger.moveTo(tester.getCenter(find.text('Wardrobe')));
        await tester.pump();
        await finger.moveTo(tester.getCenter(find.text('Profile')) + const Offset(200, 0)); // past the end
        await tester.pump();
        expect(picked, [NavTab.forecast], reason: 'nothing changes until the finger lifts');
        await finger.up();
        await tester.pumpAndSettle();
        expect(picked, [NavTab.forecast, NavTab.profile]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a refused change leaves the lens where the choice is', (tester) async {
      var asked = 0;
      await tester.pumpWidget(segments(value: true, onChanged: (_) => asked++));
      await tester.drag(find.text('Ideas'), const Offset(150, 0));
      await tester.pumpAndSettle();
      expect(asked, 1);
      await tester.tap(find.text('Ideas'));
      expect(asked, 1);
      await tester.drag(find.text('Ideas'), const Offset(150, 0));
      expect(asked, 2);
    });

    testWidgets('segments announce which one is chosen', (tester) async {
      await tester.pumpWidget(segments(value: false, onChanged: (_) {}));
      expect(tester.getSemantics(find.bySemanticsLabel('My clothes')), isSemantics(isButton: true, isSelected: true));
      expect(tester.getSemantics(find.bySemanticsLabel('Ideas')), isSemantics(isButton: true, isSelected: false));
    });

    testWidgets('the slider follows the finger, stops at its ends and saves once', (tester) async {
      var value = 0.5;
      final saved = <double>[];
      await tester.pumpWidget(_app(StatefulBuilder(
        builder: (_, set) => AppSlider(
          semanticLabel: 'Warmth',
          value: value,
          onChanged: (v) => set(() => value = v),
          onChangeEnd: saved.add,
        ),
      )));
      await tester.tap(find.byType(AppSlider));
      await tester.pumpAndSettle();
      expect(value, 0.5, reason: 'a tap must not move it');
      expect(saved, isEmpty);
      await tester.drag(find.byType(AppSlider), const Offset(2000, 0));
      await tester.pumpAndSettle();
      expect(value, 1);
      expect(saved, [1.0]);
      tester.semantics.decrease(find.semantics.byLabel('Warmth'));
      expect(value, closeTo(0.9, 1e-9));
      expect(saved, hasLength(2));
    });

    testWidgets('an alert answers with the action, or nothing', (tester) async {
      final answers = <bool?>[];
      await tester.pumpWidget(_app(Builder(
        builder: (context) => AppButton(
          label: 'Ask',
          onPressed: () async => answers.add(await showAppAlert<bool>(
            context,
            title: 'Remove it?',
            message: 'It will be gone.',
            actions: const [GlassAction('Remove', true, destructive: true)],
          )),
        ),
      )));
      Future<void> answer(Future<void> Function() how) async {
        await tester.tap(find.text('Ask'));
        await tester.pumpAndSettle();
        await how();
        await tester.pumpAndSettle();
      }

      await answer(() => tester.tap(find.text('Remove')));
      await answer(() => tester.tap(find.text('Cancel')));
      await answer(() => tester.tapAt(const Offset(4, 590)));
      expect(answers, [true, null, null]);
    });

    testWidgets('an alert fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(_app(Builder(
        builder: (context) => GestureDetector(
          onTap: () => showAppAlert<bool>(
            context,
            message: 'Lay the piece flat or hang it up, in daylight, and fill the frame.',
            actions: const [GlassAction('Take a photo', true), GlassAction('Choose from your photos', false)],
          ),
          child: const Text('Ask'),
        ),
      )));
      await tester.tap(find.text('Ask'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsNothing);
    });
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
