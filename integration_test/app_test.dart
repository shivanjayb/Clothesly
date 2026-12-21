import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:shivanjay/main.dart' as app;
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/photo_analysis.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/clothesline.dart';

import 'sample_backend.dart';

/// host:port of `.github/scripts/drive.py`, which photographs the whole device,
/// system bars included, each time a screen is ready.
const _shots = String.fromEnvironment('SHOTS');

/// Opens the real app on a real Android or iOS device and visits every tab.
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
    expect(find.text('Try again'), findsNothing);
    if (_shots.isEmpty) return;
    final [host, port] = _shots.split(':');
    // The emulator's network drops for a moment now and then. Only asking for the
    // picture is tried again; what the app shows was checked above.
    Socket? socket;
    for (var tries = 1; socket == null; tries++) {
      try {
        socket = await Socket.connect(host, int.parse(port));
      } on SocketException {
        if (tries == 10) rethrow;
        await tester.pump(const Duration(seconds: 1));
      }
    }
    socket.write('$name\n');
    var done = false;
    unawaited(socket.drain<void>().then((_) => done = true)); // closes once the picture is taken
    while (!done) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    socket.destroy();
  }

  Future<void> open(WidgetTester tester, String tab) =>
      tester.tap(find.descendant(of: find.byType(ClotheslyBottomNav), matching: find.text(tab)));

  // Runs first, while the real internet is still there to fetch two photos from
  // the app's own library. This is the only check of the Kotlin and Swift code.
  // A testWidgets because only those report a failure to `flutter drive`.
  testWidgets('the phone reads a face and a body photo by itself', (tester) async {
    Future<Uint8List> photo(String id) async {
      final reply = await http.get(Uri.parse('https://images.unsplash.com/$id?h=1600&q=80&fm=jpg'));
      expect(reply.statusCode, 200);
      return reply.bodyBytes;
    }

    final reader = PhotoAnalysis();
    final portrait = await photo('photo-1624835567150-0c530a20d8cc');
    // The same photo has to give the same answer every time. When it doesn't,
    // the lines show whether the pixels or the points moved.
    final lines = <String>[];
    const channel = MethodChannel('clothesly/photo_analysis');
    final readings = <FaceReading>[];
    for (var i = 0; i < 6; i++) {
      final pixels = await PixelPhoto.decode(portrait);
      final found = await channel.invokeMapMethod<Object?, Object?>(
          'face', {'rgba': pixels.rgba, 'width': pixels.width, 'height': pixels.height});
      final points = FacePoints.fromMap(found!);
      lines.add('$i: ${pixels.width}x${pixels.height} pixels ${Object.hashAll(pixels.rgba)}, brow ${points?.browY}, '
          'mouth ${points?.mouthY}, chin ${points?.chinY}, jaw ${points?.widthAt(points.mouthY)}');
      readings.add(await reader.face(portrait));
    }
    final face = readings.first;
    expect(readings, everyElement(face), reason: '${lines.join('\n')}\n$readings');
    debugPrint('READ face: ${face.shape.name}, ${face.depth.name}, ${face.undertone.name}');
    final standing = await photo('photo-1733043014211-8d699f6a82b1');
    final body = await reader.body(standing).onError<PhotoProblem>((e, _) => fail('$e (${e.cause})'));
    debugPrint('READ body: ${body.name}');
    // A photo with nobody in it is refused, never guessed at.
    await expectLater(reader.face(await photo('photo-1542272604-787c3835535d')), throwsA(isA<PhotoProblem>()));
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('every tab works on the device, and it can find your city', (tester) async {
    // A new emulator needs a while for its first position; phones have one ready.
    for (var i = 0; i < 6; i++) {
      try {
        await LocationService.locate();
        break;
      } on TimeoutException {
        debugPrint('No position yet');
      }
    }
    HttpOverrides.global = await SampleBackend.start();
    await app.main();

    // The phone's own position wins over the saved city, Portland.
    await waitFor(tester, find.textContaining('Seattle'));
    await waitFor(tester, find.text('Another outfit'));
    await shot(tester, 'today');

    await tester.tap(find.text('Another outfit'));
    await shot(tester, 'another');

    final wedding = find.text('Wedding');
    await tester.ensureVisible(wedding);
    await tester.tap(wedding);
    await shot(tester, 'wedding');

    await open(tester, 'Forecast');
    await waitFor(tester, find.textContaining('Seattle'));
    await shot(tester, 'forecast');

    await open(tester, 'Wardrobe');
    await waitFor(tester, find.byType(HangingRow));
    await shot(tester, 'wardrobe');

    await open(tester, 'Profile');
    await waitFor(tester, find.text('Colors to wear'));
    await shot(tester, 'style');
    final locate = find.text('Use my current location');
    // It's further down than the page has built yet.
    for (var i = 0; i < 20 && locate.evaluate().isEmpty; i++) {
      await tester.dragFrom(tester.view.physicalSize.center(Offset.zero) / tester.view.devicePixelRatio, const Offset(0, -200));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.ensureVisible(locate);
    await shot(tester, 'profile');
    // Asks the phone itself; the sample server says the coordinates are Seattle.
    await tester.tap(locate);
    await waitFor(tester, find.widgetWithText(TextField, 'Seattle'));
    await shot(tester, 'located');
  });
}
