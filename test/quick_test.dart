import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shivanjay/main.dart';
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/widgets/garment3d.dart';

import 'whole_app.dart';

/// What keeps the app quick and small, with 300 pieces in the wardrobe. It
/// counts work instead of measuring time, which differs between machines.
void main() {
  final photo = img.encodeJpg(img.fill(img.Image(width: 675, height: 900), color: img.ColorRgb8(40, 60, 120)));
  Future<http.Response> internet(http.Request r) async => r.url.host == 'photos.test'
      ? http.Response.bytes(photo, 200, headers: {'content-type': 'image/jpeg', 'cache-control': 'max-age=9999'})
      : await sampleInternet(r);

  setUpAll(startWholeApp);
  setUp(() async {
    moreClothes = 294;
    await signInSample();
    LocationService.forget();
  });
  tearDown(() => photosOfClothes = false);

  Future<void> settle(WidgetTester tester, [int times = 30]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void test(String name, Future<void> Function(WidgetTester) body) => testWidgets(
        name,
        (tester) => http.runWithClient(() async {
          tester.view
            ..physicalSize = const Size(824, 1830)
            ..devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(const ClotheslyApp());
          await settle(tester);
          await body(tester);
          await settle(tester, 10); // a picture left half read would hold up the next test's
          await tester.pumpWidget(const SizedBox());
          for (var i = 0; i < 100; i++) {
            await tester.pump(const Duration(milliseconds: 200)); // the photo cache tidies up later
          }
        }, () => MockClient(internet)),
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );

  Future<void> open(WidgetTester tester, String tab) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$tab')).last);
    await settle(tester);
  }

  ScrollPosition page(WidgetTester tester) => tester
      .state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last)
      .position;

  test('Today rests when nothing moves on the screen', (tester) async {
    for (var i = 0; i < 500; i++) {
      await tester.pump(const Duration(milliseconds: 16)); // the clothes further down stop swinging
    }
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    // Down the page rain and wind move again.
    await tester.scrollUntilVisible(find.text('Rain today'), 300,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await tester.pump();
    await tester.pump();
    expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
  });

  test('scrolling a long wardrobe does not build its cards again', (tester) async {
    await open(tester, 'Wardrobe');
    var builds = 0, steps = 0;
    debugOnRebuildDirtyWidget = (_, _) => builds++;
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final p = page(tester);
    for (; steps < 200; steps++) {
      p.jumpTo(p.pixels + 60);
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    expect(p.pixels, greaterThan(8000));
    expect(builds / steps, lessThan(80), reason: 'a card is about 40 widgets; nearly 600 a step means all are built again');
  });

  test('photos take no more memory than their cards show, and stay in sight while one grows', (tester) async {
    photosOfClothes = true;
    await open(tester, 'Wardrobe');
    page(tester).jumpTo(1500);
    await settle(tester);
    final shown = tester.widgetList<RawImage>(find.byType(RawImage)).map((w) => w.image).nonNulls.where((i) => i.width * 4 == i.height * 3 || i.height > i.width);
    expect(shown, isNotEmpty);
    for (final image in shown) {
      expect(image.width, lessThan(675)); // the size of the file
      expect(image.width, greaterThanOrEqualTo(320)); // the card's own pixels: sharp
    }

    // A piece comes closer when its page opens. In one test with the above: the
    // photo cache only answers in the first test that asks it.
    Widget piece(double size) => Scaffold(
          body: Center(
            child: SizedBox.square(
              dimension: size,
              child: const Hero(
                tag: 'piece',
                child: GarmentView(item: {'name': 'Yellow Umbrella', 'category': 'Accessory', 'image_url': 'https://photos.test/closer.jpg'}),
              ),
            ),
          ),
        );
    await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: piece(200)));
    await settle(tester);
    bool seen() => find.byType(RawImage).evaluate().any((e) =>
        (e.widget as RawImage).image != null && (e.findAncestorWidgetOfExactType<FadeTransition>()?.opacity.value ?? 1) > 0.9);
    expect(seen(), isTrue);
    tester.state<NavigatorState>(find.byType(Navigator)).push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => piece(390)));
    var blank = 0;
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 16));
      if (!seen()) blank++;
    }
    expect(blank, 0);
  });

  test('a phone short of memory gets most of the 3D pictures back', (tester) async {
    tester.view
      ..physicalSize = const Size(1236, 2745)
      ..devicePixelRatio = 3;
    var held = 0;
    ui.Image.onCreate = (i) => held += i.width * i.height * 4;
    ui.Image.onDispose = (i) => held -= i.width * i.height * 4;
    addTearDown(() => ui.Image.onCreate = ui.Image.onDispose = null);
    // All the way round, so that every side of the model has been shown.
    final finger = await tester.startGesture(const Offset(270, 300));
    for (var i = 0; i < 60; i++) {
      await finger.moveBy(const Offset(12, 0));
      await settle(tester, 2);
    }
    await finger.up();
    await settle(tester);
    final before = held;
    tester.binding.handleMemoryPressure();
    expect(before - held, greaterThan(10 << 20));
    await settle(tester, 4);
    expect(tester.takeException(), isNull);
  });

  test('Reduce Motion: nothing moves by itself, on any tab', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    for (final tab in ['Today', 'Forecast', 'Wardrobe', 'Profile']) {
      await open(tester, tab);
      final p = page(tester);
      for (final part in [0, 0.3, 0.6, 1]) {
        p.jumpTo(p.maxScrollExtent * part);
        await settle(tester, 6);
        expect(SchedulerBinding.instance.transientCallbackCount, 0, reason: '$tab at $part');
      }
    }
  });
}
