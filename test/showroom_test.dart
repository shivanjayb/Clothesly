import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/sample_wardrobe.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/wear_tips.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/body_figures.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/controls.dart';
import 'package:shivanjay/widgets/garment.dart';
import 'package:shivanjay/widgets/garment3d.dart';
import 'package:shivanjay/widgets/hour_line.dart';
import 'package:shivanjay/widgets/hour_timeline.dart';
import 'package:shivanjay/widgets/links.dart';
import 'package:shivanjay/widgets/motion.dart';
import 'package:shivanjay/widgets/rail.dart';
import 'package:shivanjay/widgets/showroom.dart';
import 'package:shivanjay/widgets/style_card.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:shivanjay/widgets/weather_tiles.dart';

DailyForecast _day(double hi, String condition) =>
    DailyForecast(day: 'Today', maxTemp: hi, minTemp: hi - 6, condition: condition);

WeatherData _weather({double rain = 0, double snow = 0, String condition = 'Overcast', double? wind, double? humidity, double? uv, int? aqi}) =>
    WeatherData(
      temp: 11,
      condition: condition,
      description: '',
      cityName: 'Portland',
      rainChance: rain,
      snowChance: snow,
      windKmh: wind,
      humidity: humidity,
      uv: uv,
      aqi: aqi,
      hourly: [
        HourlyForecast(time: '9 AM', temp: 10, condition: 'Mist'),
        HourlyForecast(time: '12 PM', temp: 13, condition: 'Clear'),
      ],
      daily: [_day(14, condition)],
    );

Map<String, dynamic> _piece(String name, String category) => {'id': name, 'name': name, 'category': category};

Widget _app(Widget child, {bool still = false}) => MaterialApp(
      theme: AppTheme.theme,
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: c!,
      ),
      home: Scaffold(body: child),
    );

/// Runs frames until nothing asks for one, or until [seconds] have gone by.
Future<void> _rest(WidgetTester tester, {int seconds = 12}) async {
  await tester.pump();
  for (var i = 0; i < seconds * 60 && tester.binding.transientCallbackCount > 0; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
}

int _moving(WidgetTester tester) => tester.binding.transientCallbackCount;

void _smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

double _contrastOf(double a, double b) => (max(a, b) + 0.05) / (min(a, b) + 0.05);
double _contrast(Color a, Color b) => _contrastOf(a.computeLuminance(), b.computeLuminance());

void _readable(String name, Color text, Color behind, [double least = 4.5]) =>
    expect(_contrast(text, behind), greaterThanOrEqualTo(least), reason: name);

void main() {
  // The real font: the test one is far wider and would overflow where the app doesn't.
  setUpAll(() async {
    final font = FontLoader(AppText.family);
    for (final weight in [400, 500, 600, 700, 800]) {
      font.addFont(rootBundle.load('assets/fonts/HankenGrotesk-$weight.ttf'));
    }
    await font.load();
  });

  // First, because the pictures are read only once, and a test that ends halfway would leave them unread.
  testWidgets('a garment is drawn in its own color', (tester) async {
    final spot = GlobalKey();
    await tester.pumpWidget(_app(Center(
      child: RepaintBoundary(
        key: spot,
        child: SizedBox(width: 180, height: 220, child: GarmentView(item: _piece('Red tee', 'T-shirt - Casual'))),
      ),
    )));
    Future<Color> middle() async {
      final image = await (spot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final data = (await image.toByteData())!;
      final at = (image.height ~/ 2 * image.width + image.width ~/ 2) * 4;
      return Color.fromARGB(data.getUint8(at + 3), data.getUint8(at), data.getUint8(at + 1), data.getUint8(at + 2));
    }

    var color = const Color(0x00000000);
    for (var i = 0; i < 100 && color.a < 1; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30))); // files load outside the test's clock
      await tester.pump(const Duration(milliseconds: 30));
      color = (await tester.runAsync(middle))!;
    }
    expect(color.a, 1);
    expect(HSVColor.fromColor(color).saturation, greaterThan(0.4));
    expect(color.r, greaterThan(max(color.g, color.b)));
  });

  testWidgets('the model keeps its outfit until the pictures of the next are there', (tester) async {
    final spot = GlobalKey(), turn = ValueNotifier(0.0);
    addTearDown(turn.dispose);
    Future<List<int>> wearing(List<Map<String, dynamic>> items) async {
      await tester.pumpWidget(_app(Center(
        child: RepaintBoundary(key: spot, child: SizedBox(width: 180, height: 360, child: DressedModel(key: ValueKey(items.length), items: items, turn: turn))),
      )));
      final image = await tester.runAsync(() => (spot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage());
      return (await tester.runAsync(image!.toByteData))!.buffer.asUint8List();
    }

    Future<List<int>> loaded(List<Map<String, dynamic>> items) async {
      var shows = await wearing(items);
      for (var same = 0, i = 0; same < 6 && i < 200; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        final now = await wearing(items);
        same = listEquals(now, shows) ? same + 1 : 0;
        shows = now;
      }
      return shows;
    }

    final jeans = _piece('Blue Jeans', 'Pants - Casual'), tee = _piece('Red Tee', 'T-shirt - Casual');
    final before = await loaded([tee, jeans]);
    final next = [_piece('Green Dress', 'Dress - Casual'), _piece('Black Blazer', 'Outerwear - Formal'), _piece('Black Heels', 'Shoes - Formal')];
    expect(listEquals(await wearing(next), before), isTrue, reason: 'nothing of the new outfit is there yet');
    expect(listEquals(await loaded(next), before), isFalse);
  });

  group('text and icons can be read', () {
    // Frosted white over the darkest thing that scrolls under it.
    final frosted = Color.alphaBlend(AppColors.surfaceDense, AppColors.railShade);
    final surfaces = {
      'the wall': AppColors.canvas,
      'a card': AppColors.surface,
      'a sheet': AppColors.solid,
      'a well': AppColors.surfaceMuted,
      'a frosted pill': frosted,
    };

    for (final MapEntry(key: where, value: behind) in surfaces.entries) {
      test('on $where', () {
        for (final (name, color) in [
          ('ink', AppColors.ink),
          ('inkSecondary', AppColors.inkSecondary),
          ('inkTertiary', AppColors.inkTertiary),
          ('accent', AppColors.accent),
          ('danger', AppColors.danger),
          ('success', AppColors.success),
        ]) {
          _readable('$name on $where', color, behind);
        }
        for (final (name, color) in [('cold', AppColors.cold), ('warm', AppColors.warm)]) {
          _readable('$name icon on $where', color, behind, 3);
        }
      });
    }

    test('on buttons, messages and the collapsed title bar', () {
      _readable('primary button', AppColors.onInk, AppColors.ink);
      _readable('done button', AppColors.onInk, AppColors.accent);
      for (final (where, behind) in [('a card', AppColors.surface), ('the wall', AppColors.canvas), ('frost', frosted)]) {
        _readable('destructive on $where', AppColors.danger, Color.alphaBlend(AppColors.dangerSoft, behind));
        if (where != 'frost') {
          _readable('success message on $where', AppColors.success, Color.alphaBlend(AppColors.accentSoft, behind));
        }
        _readable('selected text on $where', AppColors.ink, Color.alphaBlend(AppColors.accentSoft, behind));
      }
      _readable('snackbar', AppColors.onInk, AppColors.ink);
      _readable('snackbar action', AppTheme.theme.snackBarTheme.actionTextColor!, AppTheme.theme.snackBarTheme.backgroundColor!);
      _readable('title bar', AppColors.ink, Color.alphaBlend(AppColors.canvas.withValues(alpha: 0.82), AppColors.railShade));
    });

    test('on the rain tile, where its two waves cross', () {
      final far = AppColors.water.withValues(alpha: AppColors.water.a * 0.6);
      final wet = Color.alphaBlend(far, Color.alphaBlend(AppColors.water, AppColors.surface));
      _readable('ink', AppColors.ink, wet);
      _readable('inkSecondary', AppColors.inkSecondary, wet);
    });

    test('in black on the wall picture, whatever the weather', () async {
      for (final kind in SceneKind.values) {
        final light = Daylight.of(kind);
        final file = File('assets/showroom/room_${light.sun ? 'sun' : 'soft'}.webp').readAsBytesSync();
        final codec = await ui.instantiateImageCodec(file, targetWidth: 64);
        final image = (await codec.getNextFrame()).image;
        final data = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
        var darkest = 1.0;
        for (var i = 0; i < image.width * (image.height * 0.8).floor() * 4; i += 4) {
          final wall = Color.fromARGB(
            data.getUint8(i + 3),
            (data.getUint8(i) * light.tint.r).round(),
            (data.getUint8(i + 1) * light.tint.g).round(),
            (data.getUint8(i + 2) * light.tint.b).round(),
          );
          darkest = min(darkest, Color.alphaBlend(wall, AppColors.canvas).computeLuminance());
        }
        expect(_contrastOf(AppColors.ink.computeLuminance(), darkest), greaterThanOrEqualTo(4.5), reason: kind.name);
      }
    });
  });

  test('weather descriptions map to daylight', () {
    expect(sceneFor('Thundery outbreaks possible'), SceneKind.storm);
    expect(sceneFor('Patchy light rain with thunder'), SceneKind.storm);
    expect(sceneFor('Light sleet'), SceneKind.snow);
    expect(sceneFor('Patchy light drizzle'), SceneKind.rain);
    expect(sceneFor('Partly cloudy'), SceneKind.cloudy);
    expect(sceneFor('Sunny'), SceneKind.clear);
    expect([for (final k in SceneKind.values) if (Daylight.of(k).sun) k], [SceneKind.clear]);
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

  test('advice follows temperature and rain', () {
    expect(wearTip(_day(5, 'Clear')).text, contains('Warm coat'));
    expect(wearTip(_day(30, 'Clear')).text, contains('Breathable'));
    // At 30 degrees a rain jacket is hotter than the rain is wet.
    expect(wearTip(_day(30, 'Light rain')).text, contains('dry fast'));
    expect(wearTip(_day(20, 'Light rain')).text, contains('Waterproof'));
    expect(wearTip(_day(14, 'Overcast'), rainChance: 70).text, contains('Waterproof'));
    expect(todayHeadline(_weather(rain: 70)), endsWith('Up to 70% chance of rain.'));
    expect(todayHeadline(_weather(rain: 10)), isNot(contains('rain')));
    expect(todayHeadline(_weather(rain: 10, snow: 60)), endsWith('Up to 60% chance of snow.'));
  });

  test('the headline fits every plan, and the jacket weather between a coat and none', () {
    for (var t = -20; t < 27; t++) {
      for (final sky in ['Clear', 'Light rain']) {
        expect(wearTip(_day(t.toDouble(), sky)).text, isNot(matches(RegExp(r'\btee\b|hoodie|knit'))), reason: 'a wedding at $t');
        expect(wearTip(_day(t.toDouble(), sky), training: true).text, isNot(contains('coat')), reason: 'a workout at $t');
      }
    }
    expect(wearTip(_day(7, 'Clear')).text, isNot(contains('Warm coat')));
    expect(wearTip(_day(-3, 'Snow'), snowChance: 90, training: true).text, 'Warm layers and shoes with grip');
    // A wool coat is fine in the snow, and nobody trains in a rain jacket when it is mild.
    expect(wearTip(_day(-3, 'Snow'), snowChance: 90).text, 'Warm coat and shoes with grip');
    expect(wearTip(_day(16, 'Light rain'), training: true).text, isNot(contains('Waterproof')));
    expect(wearTip(_day(8, 'Light rain'), training: true).text, contains('Waterproof'));
  });

  test('the timeline starts with the measured weather, then real forecast hours', () {
    final t = _weather().timeline;
    expect([for (final h in t) h.time], ['Now', '12 PM']);
    expect(t.first.temp, 11);
    expect(t.first.condition, 'Overcast');
  });

  group('the showroom', () {
    testWidgets('taps reach what hangs on the wall, and nothing moves by itself', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_app(Showroom(
        child: RoomStage(height: 400, child: Center(child: AppButton(label: 'Go', expand: false, onPressed: () => taps++))),
      )));
      await tester.tap(find.text('Go'));
      expect(taps, 1);
      await _rest(tester);
      expect(_moving(tester), 0);
    });

    testWidgets('the daylight follows the weather', (tester) async {
      addTearDown(() => WindowWeather.kind.value = SceneKind.cloudy);
      String wall() => ((tester.widget<Image>(find.byType(Image)).image) as AssetImage).assetName;
      for (final still in [false, true]) {
        await tester.pumpWidget(_app(const RoomStage(height: 400, child: SizedBox()), still: still));
        WindowWeather.show('Sunny');
        await _rest(tester);
        expect(wall(), 'assets/showroom/room_sun.webp');
        WindowWeather.show('Heavy rain');
        await tester.pump();
        if (!still) expect(find.byType(Image), findsNWidgets(2), reason: 'one fades into the other');
        await _rest(tester);
        expect(wall(), 'assets/showroom/room_soft.webp');
        expect(tester.widget<Image>(find.byType(Image)).color, Daylight.of(SceneKind.rain).tint);
      }
    });

    testWidgets('the wall runs on to both edges of a wide window', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(const ContentWidth(child: RoomStage(height: 400, child: SizedBox.expand()))));
      expect(tester.getRect(find.byType(Image)), const Rect.fromLTRB(0, 200, 1200, 600));
    });
  });

  group('the rail', () {
    final turns = <int, ValueListenable<double>>{};
    final front = <int>{};

    Widget rail({Object key = 'a', int count = 3, double wind = 0, ValueChanged<int>? onFocus, bool still = false}) => _app(
          Rail(
            lineKey: key,
            count: count,
            height: 300,
            pieceWidth: 180,
            wind: wind,
            onFocus: onFocus,
            builder: (_, i, turn, focused, forward) {
              turns[i] = turn;
              focused ? front.add(i) : front.remove(i);
              return GestureDetector(onTap: forward, child: ColoredBox(color: Colors.white, child: Text('$key$i')));
            },
          ),
          still: still,
        );

    setUp(() {
      turns.clear();
      front.clear();
    });

    testWidgets('rolls in, comes to rest and sleeps', (tester) async {
      await tester.pumpWidget(rail());
      await tester.pump(const Duration(milliseconds: 100));
      expect(_moving(tester), greaterThan(0));
      await _rest(tester);
      expect(_moving(tester), 0);
      expect(tester.getTopLeft(find.text('a0')).dx, closeTo(400 - 90, 1), reason: 'the front piece is in the middle');
    });

    testWidgets('the wind keeps it stirring until it drops', (tester) async {
      await tester.pumpWidget(rail(wind: 40));
      await _rest(tester);
      expect(_moving(tester), greaterThan(0));
      final before = tester.getTopLeft(find.text('a0'));
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.getTopLeft(find.text('a0')), isNot(before));
      await tester.pumpWidget(rail());
      await _rest(tester);
      expect(_moving(tester), 0);
    });

    testWidgets('the front piece faces you and its neighbors look towards it', (tester) async {
      await tester.pumpWidget(rail());
      await _rest(tester);
      expect(front, {0});
      expect([for (var i = 0; i < 3; i++) turns[i]!.value], [0, -Rail.aside, -Rail.aside]);
      await tester.tapAt(tester.getCenter(find.byType(Rail)) + const Offset(150, 0));
      await _rest(tester);
      expect(front, {1});
      expect(turns[0]!.value, closeTo(Rail.aside, 1e-3));
      expect(turns[1]!.value, closeTo(0, 1e-3));
      expect(turns[2]!.value, closeTo(-Rail.aside, 1e-3));
    });

    testWidgets('a swipe or a tap brings the next piece forward', (tester) async {
      final focus = <int>[];
      await tester.pumpWidget(rail(onFocus: focus.add));
      await _rest(tester);
      await tester.fling(find.text('a0'), const Offset(-120, 0), 600);
      await _rest(tester);
      expect(focus, [1]);
      await tester.tapAt(tester.getCenter(find.byType(Rail)) + const Offset(150, 0));
      await _rest(tester);
      expect(focus, [1, 2]);
      await tester.fling(find.byType(Rail), const Offset(-120, 0), 600); // nothing after the last one
      await _rest(tester);
      expect(focus, [1, 2]);
      expect(turns[2]!.value, closeTo(0, 1e-3));
      expect(_moving(tester), 0);
    });

    testWidgets('a long slow pull can pass several pieces', (tester) async {
      final focus = <int>[];
      await tester.pumpWidget(rail(count: 5, onFocus: focus.add));
      await _rest(tester);
      await tester.timedDrag(find.byType(Rail), const Offset(-350, 0), const Duration(seconds: 2));
      await _rest(tester);
      expect(focus, [1, 2, 3]);
      expect(turns[3]!.value, closeTo(0, 1e-3));
    });

    testWidgets('Reduce Motion puts everything in its place at once', (tester) async {
      final focus = <int>[];
      await tester.pumpWidget(rail(wind: 40, still: true, onFocus: focus.add));
      expect(tester.getTopLeft(find.text('a0')).dx, closeTo(400 - 90, 0.01));
      await tester.pump();
      expect(_moving(tester), 0);
      await tester.tapAt(tester.getCenter(find.byType(Rail)) + const Offset(150, 0));
      await tester.pump();
      expect(focus, [1]);
      expect(turns[1]!.value, 0);
      expect(_moving(tester), 0);
    });

    for (final still in [false, true]) {
      testWidgets('a new outfit replaces the old one${still ? ' without moving' : ''}', (tester) async {
        var key = 'a', at = 0;
        late StateSetter set;
        await tester.pumpWidget(StatefulBuilder(builder: (_, s) {
          set = s;
          return rail(key: key, count: key == 'a' ? 3 : 4, still: still, onFocus: (i) => s(() => at = i));
        }));
        await _rest(tester);
        await tester.fling(find.text('a0'), const Offset(-120, 0), 600);
        await _rest(tester);
        expect(at, 1);
        set(() => key = 'b');
        await tester.pump();
        if (!still) {
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('a0'), findsOneWidget, reason: 'the old outfit is still leaving');
          expect(find.text('b0'), findsNothing);
        }
        await tester.pump();
        await _rest(tester);
        expect(find.text('a0'), findsNothing);
        for (var i = 0; i < 4; i++) {
          expect(find.text('b$i'), findsOneWidget);
        }
        expect(at, 0);
        expect(turns[0]!.value, 0);
        expect(_moving(tester), 0);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('an outfit that changes twice in a hurry ends on the last one', (tester) async {
      await tester.pumpWidget(rail());
      await _rest(tester);
      await tester.pumpWidget(rail(key: 'b'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpWidget(rail(key: 'c', count: 2));
      await _rest(tester);
      expect(find.text('b0'), findsNothing);
      expect(find.text('c0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one piece alone cannot be swiped away', (tester) async {
      await tester.pumpWidget(rail(count: 1));
      await _rest(tester);
      await tester.fling(find.text('a0'), const Offset(-120, 0), 600);
      await _rest(tester);
      expect(turns[0]!.value, 0);
      expect(tester.getTopLeft(find.text('a0')).dx, closeTo(400 - 90, 1));
    });
  });

  group('a long rail', () {
    const piece = Size(120, 160);
    final turns = <int, ValueListenable<double>>{};
    Widget row({bool still = false, int count = 40}) => _app(
          Align(
            alignment: Alignment.topCenter,
            child: RailRow(
              count: count,
              piece: piece,
              builder: (_, i, turn) {
                turns[i] = turn;
                return Text('p$i');
              },
            ),
          ),
          still: still,
        );
    setUp(turns.clear);

    testWidgets('settles, twists while it is pulled along, and settles again', (tester) async {
      await tester.pumpWidget(row());
      expect(tester.getSize(find.byType(RailRow)).height, RailRow.heightFor(piece));
      expect(find.text('p30'), findsNothing, reason: 'pieces are only made when they come by');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 30));
      expect(turns[0]!.value, isNot(RailRow.rest));
      await _rest(tester);
      expect(_moving(tester), 0);
      expect(turns[0]!.value, closeTo(RailRow.rest, 0.01));

      await tester.fling(find.byType(RailRow), const Offset(-300, 0), 1500);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      expect(turns[3]!.value, isNot(closeTo(RailRow.rest, 0.05)));
      await _rest(tester, seconds: 20);
      expect(find.text('p0'), findsNothing);
      expect(_moving(tester), 0);
      expect(turns[3]!.value, closeTo(RailRow.rest, 0.01));
    });

    testWidgets('holds still under Reduce Motion', (tester) async {
      await tester.pumpWidget(row(still: true));
      await tester.pump();
      expect(_moving(tester), 0);
      expect(turns[0]!.value, RailRow.rest);
    });

    testWidgets('takes pieces away and gets new ones', (tester) async {
      await tester.pumpWidget(row(count: 2));
      await _rest(tester);
      await tester.pumpWidget(row(count: 5));
      await tester.pump();
      expect(find.text('p4'), findsOneWidget);
      await tester.pumpWidget(row(count: 1));
      await tester.pump();
      expect(find.text('p1'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the wordmark', () {
    Swing swing(WidgetTester tester) {
      final paint = find.descendant(of: find.byType(HangingWordmark), matching: find.byType(CustomPaint));
      return (tester.widget<CustomPaint>(paint).painter as dynamic).swing as Swing;
    }

    testWidgets('is read as one word, hangs in a breeze and swings when brushed', (tester) async {
      await tester.pumpWidget(_app(const Align(alignment: Alignment.topCenter, child: HangingWordmark())));
      expect(tester.getSemantics(find.byType(HangingWordmark)), isSemantics(label: 'Clothesly', isHeader: true));
      await _rest(tester);
      expect(_moving(tester), greaterThan(0));
      double most() => [for (var i = 0; i < 9; i++) swing(tester).angle(i).abs()].reduce(max);
      expect(most(), lessThan(0.05));
      final finger = await tester.startGesture(const Offset(300, 50));
      for (var x = 300.0; x < 500; x += 20) {
        await finger.moveTo(Offset(x, 50));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(most(), greaterThan(0.05));
    });

    testWidgets('hangs straight under Reduce Motion', (tester) async {
      await tester.pumpWidget(_app(const HangingWordmark(), still: true));
      await tester.pump();
      expect(_moving(tester), 0);
      expect([for (var i = 0; i < 9; i++) swing(tester).angle(i)], everyElement(0));
    });
  });

  group('turning a model', () {
    testWidgets('it takes the short way round', (tester) async {
      for (final (from, to, end) in [(6.0, 0.0, 2 * pi), (0.3, 2 * pi - 0.3, -0.3), (0.0, pi / 2, pi / 2), (-7.0, 0.0, -2 * pi)]) {
        final turn = TurnController(tester, from: from)..turnTo(to);
        var far = 0.0;
        turn.addListener(() => far = max(far, (turn.value - from).abs()));
        await _rest(tester);
        expect(turn.value, closeTo(end, 0.01), reason: '$from to $to');
        expect(far, lessThan(pi));
        expect(_moving(tester), 0);
        turn.dispose();
      }
    });

    testWidgets('under Reduce Motion it is there at once and never spins', (tester) async {
      final turn = TurnController(tester, from: 6)..still = true;
      addTearDown(turn.dispose);
      turn.turnTo(0);
      expect(turn.value, closeTo(2 * pi, 1e-9));
      turn.fling(3000);
      await tester.pump();
      expect(_moving(tester), 0);
      expect(turn.value, closeTo(2 * pi, 1e-9));
    });

    testWidgets('it follows a finger, spins on when let go, and stops when touched', (tester) async {
      final turn = TurnController(tester);
      addTearDown(turn.dispose);
      turn.drag(100);
      expect(turn.value, greaterThan(0.5));
      final let = turn.value;
      turn.fling(20); // too slow to count
      expect(_moving(tester), 0);
      turn.fling(1500);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(turn.value, greaterThan(let + 0.5));
      turn.drag(0);
      final held = turn.value;
      await tester.pump(const Duration(milliseconds: 100));
      expect(turn.value, held);
      turn.fling(-1500);
      await _rest(tester);
      expect(turn.value, lessThan(held));
      expect(_moving(tester), 0);
    });

    testWidgets('it knows which side shows', (tester) async {
      final turn = TurnController(tester);
      addTearDown(turn.dispose);
      for (final (angle, side) in [(0.0, 'F'), (pi / 2, 'S'), (pi, 'B'), (-pi / 2, 'S'), (2 * pi, 'F')]) {
        turn.value = angle;
        expect(turn.side, side);
      }
    });
  });

  group('which model a piece gets', () {
    test('every sample piece', () {
      const M = GarmentModel.values;
      expect(M, hasLength(25));
      expect({for (final p in samplePieces) p.name: GarmentModel.of(p.name, Catalog.typeOf({'category': p.category}))}, {
        'Classic White T-shirt': GarmentModel.tee,
        'Teal T-shirt': GarmentModel.tee,
        'Navy Knit Sweater': GarmentModel.sweater,
        'Cream Hoodie': GarmentModel.hoodie,
        'Blue Jeans': GarmentModel.trousers,
        'White Sneakers': GarmentModel.sneaker,
        'Running Shoes': GarmentModel.sneaker,
        'Leather Boots': GarmentModel.boot,
        'Black Umbrella': null,
        'Sunglasses': null,
        'Camel Wool Scarf': GarmentModel.scarf,
        'White Linen Shirt': GarmentModel.shirt,
        'Navy Polo Shirt': GarmentModel.polo,
        'Powder Blue Oxford Shirt': GarmentModel.shirt,
        'Black Training T-shirt': GarmentModel.tee,
        'Denim Jacket': GarmentModel.denim,
        'Black Bomber Jacket': GarmentModel.zipup,
        'Navy Blazer': GarmentModel.blazer,
        'Stone Chinos': GarmentModel.trousers,
        'Charcoal Tailored Trousers': GarmentModel.trousers,
        'Stone Cotton Shorts': GarmentModel.shorts,
        'Black Training Shorts': GarmentModel.shorts,
        'Black Oxford Shoes': null,
        'Leather Sandals': GarmentModel.sandal,
        'Cream Silk Blouse': GarmentModel.shirt,
        'Black Running Jacket': GarmentModel.zipup,
        'Camel Wool Coat': GarmentModel.coat,
        'Black Tailored Trousers': GarmentModel.trousers,
        'Sage Linen Trousers': GarmentModel.trousers,
        'Black Running Tights': GarmentModel.trousers,
        'White Cotton Shorts': GarmentModel.shorts,
        'Navy Midi Dress': GarmentModel.dress,
        'Coral Cotton Dress': GarmentModel.dress,
        'Black Heels': GarmentModel.pump,
      });
    });

    test('every type in the catalog, when the name says no more', () {
      expect({for (final t in Catalog.types) t: GarmentModel.of(t, t)}, {
        'Top': GarmentModel.shirt,
        'T-shirt': GarmentModel.tee,
        'Hoodie': GarmentModel.hoodie,
        'Outerwear': GarmentModel.zipup,
        'Pants': GarmentModel.trousers,
        'Dress': GarmentModel.dress,
        'Traditional': null,
        'Shoes': GarmentModel.sneaker,
        'Accessory': null,
      });
    });

    test('on a shelf a shoe has a model only when there is one like it', () {
      for (final MapEntry(key: model, value: names) in {
        GarmentModel.sneaker: ['White Sneakers', 'canvas sneakers', 'slip-on canvas shoes', 'trail running shoes', 'Shoes'],
        GarmentModel.boot: ['Boots', 'Black Boots', 'Chelsea boots', 'suede ankle boots', 'heeled ankle boots', 'rubber-soled dress boots', 'Brown booties'],
        GarmentModel.tallboot: ['knee-high boots', 'tall leather boots', 'rain boots', 'Riding boots', 'Green wellies'],
        GarmentModel.loafer: ['Loafers', 'penny loafers', 'suede driving shoes'],
        GarmentModel.flat: ['ballet flats', 'Black flats'],
        GarmentModel.pump: ['Black Heels', 'block heels', 'kitten heels', 'heeled shoes', 'Red pumps'],
        GarmentModel.sandal: ['sandals', 'leather sandals', 'gold sandals', 'Black slides'],
        null: [
          'lace-up boots', 'desert boots', 'combat boots', 'hiking boots', 'snow boots', 'charro boots', 'huaso boots', 'Mongolian gutal boots', //
          'Thigh-high boots', 'Cowboy boots', 'tassel loafers', 'black Oxford shoes', 'monk-strap shoes', 'boat shoes', 'High heels', 'slingback heels',
          'heeled sandals', 'wedge sandals', 'strappy flat sandals', 'sport sandals', 'Kolhapuri chappals', 'Omani leather sandals', 'Mary Jane flats',
          'pointed flats', 'Punjabi jutti', 'mojari shoes', 'espadrilles', 'velvet slippers', 'leather clogs', 'zori sandals', 'geta sandals',
        ],
      }.entries) {
        for (final name in names) {
          expect(GarmentModel.of(name, 'Shoes'), model, reason: name);
        }
      }
    });

    test('only a plain flared skirt hangs as the model of one', () {
      for (final name in ['skirt', 'Velvet midi skirt', 'A-line wool skirt', 'corduroy skirt', 'Tartan skirt']) {
        expect(GarmentModel.of(name, 'Pants'), GarmentModel.skirt, reason: name);
      }
      for (final name in ['denim skirt', 'satin slip skirt', 'pencil skirt', 'linen wrap skirt', 'Pleated midi skirt', 'tiered maxi skirt', 'leather-look skirt', 'tulle skirt', 'sequin skirt', 'tennis skirt', 'Mini skirt', 'Kilt']) {
        expect(GarmentModel.of(name, 'Pants'), isNull, reason: name);
      }
      expect(GarmentModel.of('batik sarong skirt', 'Traditional'), isNull);
      expect(GarmentModel.of('plakhta skirt', 'Traditional'), isNull);
    });

    test('words inside other words do not count', () {
      for (final (name, type, model) in [
        ('Herringbone Blazer', 'Outerwear', GarmentModel.blazer), // ring
        ('Spring Jacket', 'Outerwear', GarmentModel.zipup),
        ('Button-down Shirt', 'Top', GarmentModel.shirt), // down
        ('White button down', 'Top', GarmentModel.shirt),
        ('Baggy Jeans', 'Pants', GarmentModel.trousers), // bag
        ('Paperbag Trousers', 'Pants', GarmentModel.trousers),
        ('Bootcut Jeans', 'Pants', GarmentModel.trousers), // boot
        ('Tie-dye T-shirt', 'T-shirt', GarmentModel.tee), // tie
        ('Belted Coat', 'Outerwear', GarmentModel.coat), // belt
        ('Cap Sleeve T-shirt', 'T-shirt', GarmentModel.tee), // cap
        ('Grey Waistcoat', 'Top', null), // coat
        ('Pleated Skirt', 'Pants', null), // the model of a skirt has no pleats
        ('Down Jacket', 'Outerwear', GarmentModel.jacket),
        ('Baseball Cap', 'Accessory', GarmentModel.cap),
        ('Raincoat', 'Outerwear', GarmentModel.coat),
        ('Suit Jacket', 'Outerwear', GarmentModel.blazer),
        ('Track suit jacket', 'Outerwear', GarmentModel.zipup),
        ('Burgundy Sweater', 'Hoodie', GarmentModel.sweater), // what it is called wins
        ('Knit Hoodie', 'Hoodie', GarmentModel.hoodie),
        for (final small in ['Pearl earrings', 'Gold ring', 'Bow tie', 'Leather belt', 'Handbag', 'Tote bags', 'Wool socks', 'N95 mask',
            'Temple jewelry', 'Wristwatch', 'Leather gloves', 'Wool beanie'])
          (small, 'Accessory', null),
      ]) {
        expect(GarmentModel.of(name, type), model, reason: name);
      }
    });
  });

  group('the model’s pictures', () {
    final pieces = (jsonDecode(File('assets/showroom/showroom.json').readAsStringSync()) as Map)['pieces'] as Map<String, dynamic>;

    test('there is a full turn of every kind the app asks for', () {
      final wanted = {
        for (final m in GarmentModel.values) m.name,
        for (final f in Figure.values) ...[
          for (final h in f.hair)
            if (h.kind != null) '${f.prefix}${h.kind}',
          for (final w in [
          'body', 'tee', 'shirt', 'sweater', 'hoodie', 'jacket', 'zipup', 'denim', 'blazer', 'coat', 'dress', 'kurta', 'trousers', 'shorts', 'skirt', 'sneaker', //
          'slacks', 'sandal', 'flat', 'loafer', 'pump', 'arch', 'boot', 'tallboot',
          ])
            '${f.prefix}$w',
        ],
      };
      expect(wanted.difference(pieces.keys.toSet()), isEmpty);
    });

    test('each one listed is really in its file', () {
      for (final MapEntry(key: kind, value: piece) in pieces.entries) {
        final file = File('assets/showroom/$kind.bin').readAsBytesSync();
        expect(piece['steps'], hasLength(24), reason: kind);
        for (final step in piece['steps'] as List) {
          for (final List layer in (step as Map).values) {
            final [int at, int length, ...] = layer;
            expect(at + length, lessThanOrEqualTo(file.length), reason: kind);
            expect(ascii.decode(file.sublist(at, at + 4)), 'RIFF', reason: kind);
          }
        }
      }
    });
  });

  group('the dressed model', () {
    final tee = _piece('White T-shirt', 'T-shirt - Casual'), oxford = _piece('Blue Oxford Shirt', 'Top - Formal');
    final jeans = _piece('Blue Jeans', 'Pants - Casual'), shorts = _piece('Stone Shorts', 'Pants - Casual');
    final denim = _piece('Denim Jacket', 'Outerwear - Casual'), coat = _piece('Camel Coat', 'Outerwear - Formal');
    final boots = _piece('Leather Boots', 'Shoes - Casual');
    final sneakers = _piece('White Sneakers', 'Shoes - Casual');

    List<String> layers(WidgetTester tester) {
      final paint = find.descendant(of: find.byType(DressedModel), matching: find.byType(CustomPaint));
      return [for (final part in (tester.widget<CustomPaint>(paint).painter as dynamic).parts) part.kind as String];
    }

    test('wears one piece in each place, the first one named', () {
      expect(DressedModel.worn([oxford, tee, jeans, shorts, denim, coat, sneakers, boots]), [oxford, jeans, denim, sneakers]);
      expect(DressedModel.worn([boots]), [boots]);
      expect(DressedModel.worn([]), isEmpty);
    });

    test('leaves out what it has no pictures of', () {
      expect(
        DressedModel.worn([
          _piece('Black Umbrella', 'Accessory'), _piece('Silk Saree', 'Traditional'), //
          _piece('Wool Scarf', 'Accessory'), _piece('Baseball Cap', 'Accessory'), {'id': 'x', 'name': null, 'category': null},
        ]),
        isEmpty,
      );
    });

    testWidgets('a salwar suit has its trousers, and a robe that would end at the knee is not worn', (tester) async {
      await tester.pumpWidget(_app(DressedModel(items: [_piece('Burgundy velvet salwar suit', 'Traditional')])));
      expect(layers(tester), ['on_body', 'on_slacks', 'on_kurta']);
      await tester.pumpWidget(_app(DressedModel(items: [_piece('Cream shalwar kameez', 'Traditional'), jeans])));
      expect(layers(tester), ['on_body', 'on_slacks', 'on_kurta'], reason: 'one pair of trousers');
      for (final robe in ['White thobe', 'Moroccan kaftan', 'Cream silk jubba', 'White agbada']) {
        expect(DressedModel.worn([_piece(robe, 'Traditional')]), isEmpty, reason: robe);
      }
    });

    testWidgets('puts outerwear over the shirt, whatever order they come in', (tester) async {
      await tester.pumpWidget(_app(DressedModel(items: [coat, sneakers, oxford, jeans])));
      expect(layers(tester), ['on_body', 'on_sneaker', 'on_trousers', 'on_shirt', 'on_coat']);
      await tester.pumpWidget(_app(DressedModel(items: [denim, _piece('Cream Hoodie', 'Hoodie - Casual')])));
      expect(layers(tester), ['on_body', 'on_hoodie', 'on_denim']);
    });

    testWidgets('only a padded jacket is quilted', (tester) async {
      for (final (name, kind) in [
        ('Varsity Jacket', 'on_zipup'), ('Black Bomber Jacket', 'on_zipup'), ('Navy Rain Jacket', 'on_zipup'), ('Leather Jacket', 'on_zipup'), //
        ('Denim Jacket', 'on_denim'), ('Olive Puffer Jacket', 'on_jacket'), ('Quilted Jacket', 'on_jacket'),
      ]) {
        await tester.pumpWidget(_app(DressedModel(items: [_piece(name, 'Outerwear - Casual'), jeans, tee])));
        expect(layers(tester), ['on_body', 'on_slacks', 'on_tee', kind], reason: name);
      }
    });

    testWidgets('stands in the kind of shoes the look has', (tester) async {
      for (final MapEntry(key: kind, value: names) in {
        'sneaker': ['White Sneakers', 'Leather sneakers', 'Slip-on canvas shoes', 'Waterproof walking shoes', 'Trail running shoes', 'Shoes'],
        'sandal': ['Leather Sandals', 'Gold sandals', 'Black slides', 'Flip-flops', 'Kolhapuri chappals', 'Wedge sandals', 'Strappy flat sandals'],
        'flat': ['Ballet flats', 'Pointed flats', 'Mary Jane flats', 'Punjabi jutti', 'Embroidered juttis', 'Mojari shoes', 'Espadrilles'],
        'loafer': ['Black Oxford Shoes', 'Penny loafers', 'Derby shoes', 'Brogues', 'Monk-strap shoes'],
        'boot': ['Leather Boots', 'Heeled ankle boots', 'Flat dress boots', 'Chelsea boots', 'Combat boots', 'Hiking boots', 'Snow boots', 'Walking boots', 'Rubber-soled dress boots', 'Tall ankle boots', 'Booties'],
        'tallboot': ['Knee-high boots', 'Tall leather boots', 'Rain boots', 'Mongolian gutal boots', 'Boots, knee-high', 'Wellies'],
        'pump': ['Black Heels', 'Block heels', 'Heeled shoes', 'Red pumps', 'Nude stilettos', 'Slingback heels'],
      }.entries) {
        for (final name in names) {
          await tester.pumpWidget(_app(DressedModel(items: [_piece(name, 'Shoes - Casual'), jeans])));
          expect(
            layers(tester),
            // A heel bends the foot, and only a sneaker has trousers that open over it.
            [if (kind == 'pump') 'on_arch', 'on_body', 'on_$kind', kind == 'sneaker' ? 'on_trousers' : 'on_slacks'],
            reason: name,
          );
        }
      }
      await tester.pumpWidget(_app(DressedModel(items: [_piece('Brown shoes', 'Shoes - Formal')])));
      expect(layers(tester), ['on_body', 'on_loafer']);
    });

    testWidgets('is the person’s own model, and changes when that does', (tester) async {
      addTearDown(() => BodyModel.current.value = const BodyModel());
      final skirt = _piece('Pleated Skirt', 'Pants - Casual');
      await tester.pumpWidget(_app(DressedModel(items: [skirt, tee])));
      BodyModel.current.value = const BodyModel(figure: Figure.woman, hair: Hair.long);
      await tester.pump();
      expect(layers(tester), ['w_body', 'w_skirt', 'w_tee', 'w_long']);
      BodyModel.current.value = const BodyModel(figure: Figure.man, hair: Hair.long); // there is no such hair for him
      await tester.pump();
      expect(layers(tester), ['m_body', 'm_skirt', 'm_tee', 'm_short']);
      // One shown on another model stays on it.
      await tester.pumpWidget(_app(DressedModel(items: [tee], who: const BodyModel())));
      expect(layers(tester), ['on_body', 'on_tee']);
    });
  });

  group('a garment', () {
    testWidgets('without a model hangs as a picture, turned or not', (tester) async {
      final turn = ValueNotifier(-0.62);
      addTearDown(turn.dispose);
      final umbrella = _piece('Black Umbrella', 'Accessory');
      for (final view in [GarmentView(item: umbrella), GarmentView(item: umbrella, turn: turn)]) {
        await tester.pumpWidget(_app(Center(child: SizedBox(width: 180, height: 260, child: view))));
        expect(tester.widget<GarmentPicture>(find.byType(GarmentPicture)).name, 'Black Umbrella');
        expect(tester.getRect(find.byType(GarmentPicture)).height, lessThan(260));
      }
      final wide = tester.getRect(find.byType(GarmentPicture)).width;
      turn.value = 0;
      await tester.pump();
      expect(tester.getRect(find.byType(GarmentPicture)).width, greaterThan(wide), reason: 'it faces you now');
    });

    testWidgets('with a model hangs as that model', (tester) async {
      await tester.pumpWidget(_app(GarmentView(item: _piece('Navy tee', 'T-shirt - Casual'))));
      expect(find.byType(GarmentPicture), findsNothing);
    });

    testWidgets('on a card says its name and what it is', (tester) async {
      Widget card({bool compact = false, Uint8List? photo}) => _app(Center(
            child: SizedBox(
              width: 180,
              height: 250,
              child: GarmentCard(
                item: _piece('Navy Knit Sweater', 'Top - Minimalist'),
                badge: const Icon(CupertinoIcons.heart),
                compact: compact,
                photo: photo,
              ),
            ),
          ));
      await tester.pumpWidget(card());
      expect(find.text('Navy Knit Sweater'), findsOneWidget);
      expect(find.text('Top'), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.heart), findsOneWidget);
      expect(find.byType(GarmentView), findsOneWidget);
      await tester.pumpWidget(card(compact: true));
      expect(find.text('Top'), findsNothing);
      final dot = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
      await tester.pumpWidget(card(photo: dot));
      expect(find.byType(GarmentView), findsNothing, reason: 'their own photo comes first');
      expect(find.byType(Image), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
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

  group('why this outfit', () {
    testWidgets('only shows what is known', (tester) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> show(WeatherData w) async {
        await tester.pumpWidget(_app(SingleChildScrollView(child: WhyTiles(weather: w, feels: 11, celsius: true))));
        await _rest(tester, seconds: 1);
      }

      await show(_weather(rain: 70));
      expect(find.text('70%'), findsOneWidget);
      expect(find.text('Today runs from 8° to 14°'), findsOneWidget);
      for (final missing in ['Wind', 'Humidity', 'UV today', 'Air quality index']) {
        expect(find.text(missing), findsNothing);
      }
      expect(find.textContaining('Open-Meteo'), findsNothing);

      await show(_weather(rain: 10, wind: 20, humidity: 71, uv: 6, aqi: 42));
      for (final figure in ['10%', '20 km/h', '71%', '6', '42']) {
        expect(find.text(figure), findsOneWidget);
      }
      expect(find.textContaining('Open-Meteo'), findsOneWidget);
    });

    testWidgets('holds still under Reduce Motion', (tester) async {
      await tester.pumpWidget(_app(
        SingleChildScrollView(child: WhyTiles(weather: _weather(rain: 70, wind: 20), feels: 11, celsius: true)),
        still: true,
      ));
      await tester.pump();
      expect(_moving(tester), 0);
      expect(find.text('70%'), findsOneWidget);
    });
  });

  group('controls', () {
    Widget segments({required bool value, required ValueChanged<bool> onChanged}) => _app(Center(
          child: SizedBox(
            width: 300,
            child: AppSegmented<bool>(segments: const {true: 'Ideas', false: 'My clothes'}, value: value, onChanged: onChanged),
          ),
        ));

    for (final still in [false, true]) {
      testWidgets('the tab pill can be tapped or slid to a tab${still ? ' under Reduce Motion' : ''}', (tester) async {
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
        await _rest(tester);
        expect(picked, [NavTab.forecast]);
        expect(tester.getSemantics(find.bySemanticsLabel('Forecast')), isSemantics(isButton: true, isSelected: true));
        expect(tester.getSemantics(find.bySemanticsLabel('Today')), isSemantics(isButton: true, isSelected: false));
        await tester.tap(find.text('Forecast'));
        expect(picked, [NavTab.forecast], reason: 'it is already there');
        final finger = await tester.startGesture(tester.getCenter(find.text('Forecast')));
        await finger.moveTo(tester.getCenter(find.text('Wardrobe')));
        await tester.pump();
        await finger.moveTo(tester.getCenter(find.text('Profile')) + const Offset(200, 0)); // past the end
        await tester.pump();
        expect(picked, [NavTab.forecast], reason: 'nothing changes until the finger lifts');
        await finger.up();
        await _rest(tester);
        expect(picked, [NavTab.forecast, NavTab.profile]);
        expect(_moving(tester), 0);
        expect(tester.takeException(), isNull);
      });
    }

    /// The middle of the pill as it is painted, across the selector.
    double pillAt(WidgetTester tester) {
      double? at;
      expect(
        find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_PillPainter'),
        paints
          ..something((method, args) {
            if (method != #drawRRect) return false;
            at = (args[0] as RRect).center.dx;
            return true;
          }),
      );
      return at!;
    }

    for (final still in [false, true]) {
      testWidgets('the painted pill goes where the choice went${still ? ', at once under Reduce Motion' : ''}', (tester) async {
        const third = 80.0; // 240 wide, no inset
        Widget selector(int at) => _app(
              Center(
                child: SizedBox(
                  width: 3 * third,
                  child: PillSelector(
                    labels: const ['a', 'b', 'c'],
                    index: at,
                    inset: 0,
                    onChanged: (_) {},
                    surface: (row) => row,
                    builder: (_, i, active) => const SizedBox(height: 48),
                  ),
                ),
              ),
              still: still,
            );
        Widget bar(NavTab tab) => _app(ClotheslyBottomNav(activeTab: tab, onTap: (_) {}), still: still);

        await tester.pumpWidget(selector(0));
        expect(pillAt(tester), closeTo(third / 2, 0.5));
        await tester.pumpWidget(selector(2));
        if (still) {
          expect(_moving(tester), 0);
        } else {
          await tester.pump(const Duration(milliseconds: 60));
          await tester.pump(const Duration(milliseconds: 60));
          expect(pillAt(tester), inExclusiveRange(third / 2 + 5, 2.5 * third - 5), reason: 'it travels');
          await _rest(tester);
        }
        expect(pillAt(tester), closeTo(2.5 * third, 0.5));

        await tester.pumpWidget(bar(NavTab.home));
        final from = pillAt(tester);
        await tester.pumpWidget(bar(NavTab.profile));
        if (!still) await _rest(tester);
        final apart = tester.getCenter(find.text('Profile')).dx - tester.getCenter(find.text('Today')).dx;
        expect(pillAt(tester) - from, closeTo(apart, 0.5));
      });

      testWidgets('an error appears and goes away under its field${still ? ' under Reduce Motion' : ''}', (tester) async {
        final email = TextEditingController();
        addTearDown(email.dispose);
        Widget field(String? error) => _app(
              SingleChildScrollView(child: AppTextField(label: 'Email', controller: email, error: error)),
              still: still,
            );
        await tester.pumpWidget(field(null));
        final plain = tester.getSize(find.byType(AppTextField)).height;
        await tester.pumpWidget(field('Enter your email'));
        if (still) {
          expect(_moving(tester), 0);
        } else {
          await _rest(tester);
        }
        expect(tester.takeException(), isNull);
        expect(find.text('Enter your email'), findsOneWidget);
        expect(tester.getSize(find.byType(AppTextField)).height, greaterThan(plain + 10));
        expect(tester.getTopLeft(find.text('Enter your email')).dy, greaterThan(tester.getBottomLeft(find.byType(TextField)).dy));
        await tester.pumpWidget(field(null));
        await _rest(tester);
        expect(find.text('Enter your email'), findsNothing);
        expect(tester.getSize(find.byType(AppTextField)).height, plain);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the choice under a sliding pill lights up as it passes', (tester) async {
      var at = 0;
      await tester.pumpWidget(_app(Center(
        child: SizedBox(
          width: 300,
          child: StatefulBuilder(
            builder: (_, set) => PillSelector(
              labels: const ['a', 'b', 'c'],
              index: at,
              onChanged: (i) => set(() => at = i),
              surface: (row) => row,
              builder: (_, i, active) => SizedBox(height: 48, child: Text('$i${active ? ' on' : ''}')),
            ),
          ),
        ),
      )));
      expect(find.text('0 on'), findsOneWidget);
      final finger = await tester.startGesture(tester.getCenter(find.byType(PillSelector)) - const Offset(100, 0));
      await finger.moveBy(const Offset(50, 0));
      await finger.moveBy(const Offset(50, 0));
      await tester.pump();
      expect(find.text('1 on'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(at, 0);
      await finger.moveBy(const Offset(-100, 0));
      await finger.up();
      await _rest(tester);
      expect(at, 0, reason: 'it was slid back');
      expect(find.text('0 on'), findsOneWidget);
      await tester.tap(find.text('2'));
      await _rest(tester);
      expect(at, 2);
      expect(find.text('2 on'), findsOneWidget);
    });

    testWidgets('a refused change leaves the pill where the choice is', (tester) async {
      var asked = 0;
      await tester.pumpWidget(segments(value: true, onChanged: (_) => asked++));
      await tester.drag(find.text('Ideas'), const Offset(150, 0));
      await _rest(tester);
      expect(asked, 1);
      await tester.tap(find.text('Ideas'));
      expect(asked, 1);
      await tester.drag(find.text('Ideas'), const Offset(150, 0));
      expect(asked, 2);
      await _rest(tester);
    });

    testWidgets('segments announce which one is chosen', (tester) async {
      await tester.pumpWidget(segments(value: false, onChanged: (_) {}));
      expect(tester.getSemantics(find.bySemanticsLabel('My clothes')), isSemantics(isButton: true, isSelected: true));
      expect(tester.getSemantics(find.bySemanticsLabel('Ideas')), isSemantics(isButton: true, isSelected: false));
    });

    testWidgets('things to tap are at least 44 high', (tester) async {
      await tester.pumpWidget(_app(Column(children: [
        AppSegmented<bool>(segments: const {true: 'Ideas', false: 'My clothes'}, value: true, onChanged: (_) {}),
        AppSlider(value: 0.5, onChanged: (_) {}, semanticLabel: 'Warmth'),
        ChoicePill(label: 'Office', selected: false, onTap: () {}),
        HintPill('Turn it', onTap: () {}),
        IconCircleButton(icon: CupertinoIcons.heart, onPressed: () {}, semanticLabel: 'Favorite'),
        const CreditLink('Photo by someone', url: 'https://example.com'),
        ClotheslyBottomNav(activeTab: NavTab.home, onTap: (_) {}),
      ])));
      for (final type in [AppSegmented<bool>, AppSlider, ChoicePill, HintPill, IconCircleButton, CreditLink, ClotheslyBottomNav]) {
        expect(tester.getSize(find.byType(type)).height, greaterThanOrEqualTo(44), reason: '$type');
      }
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
      await _rest(tester);
      expect(value, 0.5, reason: 'a tap must not move it');
      expect(saved, isEmpty);
      await tester.drag(find.byType(AppSlider), const Offset(2000, 0));
      await _rest(tester);
      expect(value, 1);
      expect(saved, [1.0]);
      tester.semantics.decrease(find.semantics.byLabel('Warmth'));
      expect(value, closeTo(0.9, 1e-9));
      expect(saved, hasLength(2));
      await tester.pump();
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
            actions: const [AlertAction('Remove', true, destructive: true)],
          )),
        ),
      )));
      Future<void> answer(Future<void> Function() how) async {
        await tester.tap(find.text('Ask'));
        await _rest(tester);
        expect(find.text('Remove it?'), findsOneWidget);
        await how();
        await _rest(tester);
        expect(find.text('Remove it?'), findsNothing);
      }

      await answer(() => tester.tap(find.text('Remove')));
      await answer(() => tester.tap(find.text('Cancel')));
      await answer(() => tester.tapAt(const Offset(4, 590)));
      expect(answers, [true, null, null]);
    });

    testWidgets('a button says when it is busy and cannot be pressed twice', (tester) async {
      var presses = 0;
      await tester.pumpWidget(_app(AppButton(label: 'Save', loading: true, onPressed: () => presses++)));
      await tester.tap(find.byType(AppButton));
      expect(presses, 0);
      expect(find.bySemanticsLabel('Save, in progress'), findsOneWidget);
      await tester.pumpWidget(_app(AppButton(label: 'Saved', variant: ButtonVariant.done, onPressed: () => presses++)));
      await _rest(tester);
      await tester.tap(find.byType(AppButton));
      expect(presses, 1);
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('on a 320 by 568 phone with large text', () {
    final long = _piece('Burgundy cable-knit turtleneck sweater', 'Top - Minimalist');
    final umbrella = _piece('Compact black travel umbrella', 'Accessory');
    final weather = _weather(rain: 70, wind: 32, humidity: 80, uv: 7, aqi: 130);
    const style = StyleProfile(
      face: FaceShape.oval, depth: SkinDepth.deep, undertone: Undertone.warm, body: BodyShape.hourglass, wears: Wears.both, //
    );
    void nothing() {}

    /// Things that scroll with a page.
    final parts = <String, Widget Function()>{
      'Rail': () => Rail(
            lineKey: 1,
            count: 3,
            height: 300,
            pieceWidth: 190,
            wind: 20,
            builder: (_, i, turn, _, _) => i == 1 ? GarmentCard(item: long) : GarmentView(item: i == 0 ? long : umbrella, turn: turn),
          ),
      'RailRow': () => RailRow(
            count: 6,
            piece: const Size(130, 170),
            builder: (_, i, turn) => GarmentView(item: i.isEven ? long : umbrella, turn: turn),
          ),
      'HangingWordmark': () => const HangingWordmark(),
      'RoomStage': () => const RoomStage(height: 200, child: Center(child: Heading('On the wall'))),
      'GarmentCard': () => Row(children: [
            for (final compact in [false, true])
              Expanded(
                child: SizedBox(
                  height: 240,
                  child: GarmentCard(item: long, compact: compact, badge: const Icon(CupertinoIcons.heart_fill, size: 18)),
                ),
              ),
          ]),
      'DressedModel': () => SizedBox(height: 300, child: DressedModel(items: [long, umbrella])),
      'AppSegmented': () =>
          AppSegmented<int>(segments: const {0: 'Ideas', 1: 'My clothes', 2: 'Favorites'}, value: 1, onChanged: (_) {}),
      'AppSlider': () => AppSlider(value: 0.4, onChanged: (_) {}, semanticLabel: 'Warmth'),
      'HourTimeline': () => HourTimeline(labels: const ['Now', '12 PM', '3 PM'], value: 1, onChanged: (_) {}),
      'HourLine': () => HourLine(hours: weather.timeline, celsius: false),
      'WhyTiles': () => WhyTiles(weather: weather, feels: 7, celsius: false),
      'StyleCard': () => const StyleCard(style),
      'BodyShapePicker': () => BodyShapePicker(value: BodyShape.hourglass, onChanged: (_) {}),
      'RevealWords and CountTo': () => Column(children: [
            RevealWords('Dress for the weather you’ll actually get.', style: AppText.display()),
            CountTo(100, format: (v) => '${v.round()} km/h', style: AppText.figure()),
          ]),
      'Heading': () => const Heading(
            'Comfortable all day, whatever the weather',
            eyebrow: 'Recommendations',
            text: 'Picked from your own wardrobe for today’s forecast.',
          ),
      'AppButton': () => Column(children: [
            for (final v in ButtonVariant.values)
              AppButton(label: 'Choose from your photos', icon: CupertinoIcons.photo, variant: v, onPressed: nothing),
            const AppButton(label: 'Saving', loading: true, onPressed: null),
            AppButton(label: 'Set up my wardrobe', expand: false, onPressed: nothing),
          ]),
      'round buttons, dots and avatar': () => Column(children: [
            IconCircleButton(icon: CupertinoIcons.heart_fill, selected: true, onPressed: nothing, semanticLabel: 'Favorite'),
            IconCircleButton(icon: CupertinoIcons.add, filled: true, onPressed: nothing, semanticLabel: 'Add'),
            const PageDots(count: 12, index: 3),
            const InitialsAvatar(name: 'Wilhelmina Montgomery'),
            const SkeletonBox(height: 40),
          ]),
      'HintPill': () => Column(children: [
            const HintPill('Swipe to see the rest of the outfit', icon: CupertinoIcons.hand_draw, count: '12'),
            HintPill('See every favorite piece', trailing: CupertinoIcons.chevron_right, count: '128', onTap: nothing),
          ]),
      'SectionHeader': () => SectionHeader('Recommendations', action: 'Forecast', onAction: nothing),
      'InsetGroup': () => InsetGroup(
            header: 'Measurements and preferences',
            footer: 'Only you can see this.',
            children: [
              ListRow(
                leading: const IconTile(CupertinoIcons.thermometer),
                title: 'Temperature sensitivity',
                subtitle: 'Runs cold most of the time',
                trailing: AppSwitch(value: true, onChanged: (_) {}),
              ),
              ListRow(title: 'Notifications', trailing: const Text('Fahrenheit'), onTap: nothing),
            ],
          ),
      'ChoiceRow': () => ChoiceRow(
            options: [for (final o in Occasion.values) o.label],
            value: Occasion.values.first.label,
            onChanged: (_) {},
            semanticLabel: 'Dress for',
          ),
      'AppTextField': () => AppTextField(
            label: 'Email address',
            controller: TextEditingController(text: 'someone.with.a.long.name@example.com'),
            obscure: true,
            showVisibilityToggle: true,
            error: 'That doesn’t look like an email address.',
          ),
      'messages': () => Column(children: [
            const FormMessage('We couldn’t save that. Check your connection.'),
            const FormMessage('Saved.', isError: false),
            ErrorState(title: 'Weather unavailable', message: 'Check your connection and try again.', onRetry: nothing),
            EmptyState(
              icon: CupertinoIcons.square_grid_2x2,
              title: 'Nothing on the rail yet',
              message: 'Add a few pieces.',
              actionLabel: 'Load a sample wardrobe',
              onAction: nothing,
              secondaryLabel: 'Add a piece yourself',
              onSecondary: nothing,
            ),
          ]),
      'links': () => Column(children: [
            TextLink('Create an account instead', onTap: nothing),
            const CreditLink('Air quality by Open-Meteo, from Copernicus Atmosphere data', url: 'https://open-meteo.com/'),
          ]),
    };

    for (final MapEntry(key: name, value: part) in parts.entries) {
      testWidgets('$name fits', (tester) async {
        _smallPhone(tester);
        await tester.pumpWidget(_app(SingleChildScrollView(padding: const EdgeInsets.symmetric(horizontal: Space.gutter), child: part())));
        await _rest(tester, seconds: 2);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the tab bar fits', (tester) async {
      _smallPhone(tester);
      await tester.pumpWidget(_app(Align(
        alignment: Alignment.bottomCenter,
        child: ClotheslyBottomNav(activeTab: NavTab.wardrobe, onTap: (_) {}),
      )));
      expect(tester.takeException(), isNull);
      for (final tab in ['Today', 'Forecast', 'Wardrobe', 'Profile']) {
        final words = tester.renderObject<RenderParagraph>(find.text(tab));
        expect(words.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(words.size.width + 0.5), reason: '$tab is cut off');
      }
    });

    testWidgets('a page with a large title fits, and its bar appears on scrolling', (tester) async {
      _smallPhone(tester);
      await tester.pumpWidget(_app(LargeTitlePage(
        title: 'Wardrobe',
        subtitle: '24 pieces',
        actions: [IconCircleButton(icon: CupertinoIcons.add, onPressed: () {}, semanticLabel: 'Add')],
        slivers: const [SliverToBoxAdapter(child: SizedBox(height: 1200))],
      )));
      await _rest(tester);
      double bar() => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).last).opacity;
      expect(bar(), 0);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await _rest(tester);
      expect(bar(), 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a sheet fits', (tester) async {
      _smallPhone(tester);
      await tester.pumpWidget(_app(Builder(
        builder: (context) => GestureDetector(
          onTap: () => showAppSheet<void>(
            context,
            builder: (_) => SingleChildScrollView(child: Column(children: [for (var i = 0; i < 20; i++) ListRow(title: 'Row $i')])),
          ),
          child: const Text('Open'),
        ),
      )));
      await tester.tap(find.text('Open'));
      await _rest(tester);
      expect(find.text('Row 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an alert fits, and Cancel can be reached', (tester) async {
      _smallPhone(tester);
      await tester.pumpWidget(_app(Builder(
        builder: (context) => GestureDetector(
          onTap: () => showAppAlert<bool>(
            context,
            message: 'Lay the piece flat or hang it up, in daylight, and fill the frame.',
            actions: const [AlertAction('Take a photo', true), AlertAction('Choose from your photos', false)],
          ),
          child: const Text('Ask'),
        ),
      )));
      await tester.tap(find.text('Ask'));
      await _rest(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Cancel'));
      await _rest(tester);
      await tester.tap(find.text('Cancel'));
      await _rest(tester);
      expect(find.text('Cancel'), findsNothing);
    });
  });
}
