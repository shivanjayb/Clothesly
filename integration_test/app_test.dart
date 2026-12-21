import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shivanjay/main.dart' as app;
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/clothesline.dart';

import 'sample_backend.dart';

/// Opens the real app on a real Android or iOS device and visits every tab.
/// `.github/scripts/drive.sh` takes a picture of the device at each SHOT line.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  // The window never settles, so wait for things to appear instead.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 240 && finder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(finder, findsWidgets);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pump(const Duration(seconds: 4));
    debugPrint('SHOT $name');
    await tester.pump(const Duration(seconds: 6));
  }

  Future<void> open(WidgetTester tester, String tab) =>
      tester.tap(find.descendant(of: find.byType(ClotheslyBottomNav), matching: find.text(tab)));

  testWidgets('every tab works on the device, and it can find your city', (tester) async {
    HttpOverrides.global = await SampleBackend.start();
    await app.main();

    await waitFor(tester, find.text('Another outfit'));
    await waitFor(tester, find.textContaining('Portland'));
    await shot(tester, 'today');

    await tester.tap(find.text('Another outfit'));
    await shot(tester, 'another');

    await open(tester, 'Forecast');
    await waitFor(tester, find.textContaining('Portland'));
    await shot(tester, 'forecast');

    await open(tester, 'Wardrobe');
    await waitFor(tester, find.byType(HangingRow));
    await shot(tester, 'wardrobe');

    await open(tester, 'Profile');
    final locate = find.text('Use my current location');
    await waitFor(tester, locate);
    await tester.ensureVisible(locate);
    await shot(tester, 'profile');
    // Asks the phone itself; the sample server says the coordinates are Seattle.
    await tester.tap(locate);
    await waitFor(tester, find.widgetWithText(TextField, 'Seattle'));
    await shot(tester, 'located');
  });
}
