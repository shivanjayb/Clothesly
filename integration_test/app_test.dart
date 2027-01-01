import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shivanjay/main.dart' as app;
import 'package:shivanjay/screens/ideas_screen.dart' show LookPicture;
import 'package:shivanjay/services/garment_kinds.dart';
import 'package:shivanjay/services/garment_reader_phone.dart';
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/photo_analysis.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/garment.dart';
import 'package:shivanjay/widgets/ui.dart';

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

  Future<void> waitGone(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 240 && finder.evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(finder, findsNothing);
  }

  /// Saving shows at once and reaches the account a moment later.
  Future<void> waitUntil(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 240 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(done(), isTrue);
  }

  /// Goes back a page and waits for the slide to end, or the next tap misses.
  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Back').last);
    await tester.pump(const Duration(seconds: 2));
  }

  /// Types into the only field, then puts the phone's own keyboard away.
  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    for (var i = 0; i < 40 && tester.view.viewInsets.bottom == 0; i++) {
      await tester.pump(const Duration(milliseconds: 250)); // slow to open on an emulator; may never open on a simulator
    }
    FocusManager.instance.primaryFocus?.unfocus();
    for (var i = 0; i < 80 && tester.view.viewInsets.bottom > 0; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Try again'), findsNothing);
    if (_shots.isEmpty) return;
    final [host, port] = _shots.split(':');
    final socket = await Socket.connect(host, int.parse(port));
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
    // The same photo has to give the same answer every time. On the iPhone
    // simulator Vision finds a different face each time, so there the app has to
    // refuse it; `.github/scripts/photos` runs the same Swift code on a Mac.
    final readings = <FaceReading>[];
    for (var i = 0; i < 6; i++) {
      try {
        readings.add(await reader.face(portrait));
      } on PhotoProblem catch (e) {
        if (!Platform.isIOS || e.cause != 'unsteady') rethrow;
      }
    }
    expect(readings.toSet().length, lessThanOrEqualTo(1), reason: '$readings');
    if (!Platform.isIOS) expect(readings, hasLength(6));
    debugPrint('READ face: $readings');
    final standing = await photo('photo-1733043014211-8d699f6a82b1');
    if (Platform.isIOS) {
      await expectLater(reader.body(standing), throwsA(isA<PhotoProblem>())); // the simulator can't, so the app says so
    } else {
      final body = await reader.body(standing).onError<PhotoProblem>((e, _) => fail('$e (${e.cause})'));
      final p = body.proportions;
      debugPrint('READ body: ${body.shape.name}, ${p.shoulders}, ${p.waist}, ${p.hips}');
    }
    // A photo with nobody in it is refused, never guessed at.
    await expectLater(reader.face(await photo('photo-1542272604-787c3835535d')), throwsA(isA<PhotoProblem>()));
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('the phone finds the clothes in a photo by itself', (tester) async {
    final reader = PhoneGarmentReader();
    expect(reader.supported, Platform.isAndroid); // on an iPhone people say what each piece is
    if (!reader.supported) return;

    // Each model runs and answers in the shape `GarmentFinder` counts on, also
    // after the memory was freed. A wrong name says so instead of closing the app.
    const models = MethodChannel('clothesly/garments');
    final sizes = {
      'wear': (256 * 256 * 3, 256 * 256 * 6),
      'pose': (256 * 256 * 3, 39 * 5 + 1),
      'touch': (512 * 512 * 4, 512 * 512),
      'kind': (224 * 224 * 3, garmentKinds.length + garmentColours.length),
    };
    for (var i = 0; i < 2; i++) {
      for (final MapEntry(key: model, value: (into, out)) in sizes.entries) {
        final answer = await models.invokeMethod<Float32List>('run', {'model': model, 'input': Float32List(into)});
        expect(answer, hasLength(out), reason: model);
        expect(answer!.every((v) => v.isFinite), isTrue, reason: model);
      }
      await models.invokeMethod<void>('rest');
    }
    await expectLater(
        models.invokeMethod<Float32List>('run', {'model': 'none', 'input': Float32List(1)}), throwsA(isA<PlatformException>()));

    Future<void> finds(String photo, String type) async {
      final reply = await http.get(Uri.parse('https://images.unsplash.com/$photo&fm=jpg'));
      expect(reply.statusCode, 200);
      final clock = Stopwatch()..start();
      final found = await reader.read(reply.bodyBytes).onError<PhotoProblem>((e, _) => fail('$e (${e.cause})'));
      debugPrint('READ clothes in ${clock.elapsedMilliseconds} ms, ${ProcessInfo.currentRss >> 20} MB: '
          '${[for (final f in found) '${f.name} ${f.sure.toStringAsFixed(2)}']}');
      expect(found.map((f) => f.type), [type]);
    }

    await finds('photo-1542272604-787c3835535d?w=1600&q=88', 'Pants'); // lying flat
    await finds('photo-1733043014211-8d699f6a82b1?h=1600&q=80', 'Dress'); // worn by someone
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('every tab works on the device, and it can find your city', (tester) async {
    // An iPhone's log only counts errors, so say each one where it is read.
    final record = FlutterError.onError;
    FlutterError.onError = (details) {
      record?.call(details);
      if (_shots.isEmpty) return;
      final [host, port] = _shots.split(':');
      unawaited(Socket.connect(host, int.parse(port)).then((socket) async {
        socket.write('error ${base64Encode(utf8.encode('$details'))}\n');
        await socket.flush();
        socket.destroy();
      }).catchError((_) {}));
    };
    addTearDown(() => FlutterError.onError = record);
    // A new emulator needs a while for its first position; phones have one ready.
    for (var i = 0; i < 6; i++) {
      try {
        await LocationService.locate();
        break;
      } on TimeoutException {
        debugPrint('No position yet');
      }
    }
    final jeans = await http.get(Uri.parse('https://images.unsplash.com/photo-1542272604-787c3835535d?w=3000&q=90&fm=jpg'));
    expect(jeans.statusCode, 200);
    HttpOverrides.global = await SampleBackend.start();
    await app.main();

    // The phone's own position wins over the saved city, Portland.
    await waitFor(tester, find.textContaining('Seattle'));
    await waitFor(tester, find.bySemanticsLabel(RegExp('^A model wearing')));
    await shot(tester, 'today');

    // The bar floats over the end of the page, so bring things well above it.
    Future<void> show(Finder finder) async {
      await waitFor(tester, finder);
      await Scrollable.ensureVisible(tester.element(finder.first), alignment: 0.4);
      await tester.pump(const Duration(milliseconds: 600));
    }

    await tester.drag(find.bySemanticsLabel(RegExp('^A model wearing')), const Offset(150, 0));
    await shot(tester, 'turned');
    await show(find.text('Another outfit', skipOffstage: false)); // just under the edge of some phones
    await tester.tap(find.text('Another outfit'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.bySemanticsLabel('Save this look'));
    await waitFor(tester, find.bySemanticsLabel('Remove from saved looks'));
    await waitUntil(tester, () => SampleBackend.looks.length == 1);
    await shot(tester, 'another');

    // The looks that come with the app: open one, keep it, and leave with the phone's own back.
    final more = find.text('More looks to try');
    await show(more);
    await tester.tap(more);
    await waitFor(tester, find.byType(LookPicture));
    await shot(tester, 'ideas');
    await tester.tap(find.byType(LookPicture).first);
    final keep = find.text('Save look');
    await waitFor(tester, keep);
    await tester.pump(const Duration(seconds: 1)); // the sheet has come up
    await tester.ensureVisible(keep);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(keep);
    await waitFor(tester, find.text('Saved'));
    await waitUntil(tester, () => SampleBackend.looks.length == 2);
    await shot(tester, 'idea');
    await tester.binding.handlePopRoute();
    await waitGone(tester, find.text('Saved'));
    await back(tester);
    await waitFor(tester, more);

    final wedding = find.text('Wedding');
    await tester.ensureVisible(wedding);
    await tester.tap(wedding);
    await shot(tester, 'wedding');

    await open(tester, 'Forecast');
    await waitFor(tester, find.textContaining('Seattle'));
    await shot(tester, 'forecast');

    // Slide the pill there instead of tapping, and look at it on the way.
    Offset tab(String label) =>
        tester.getCenter(find.descendant(of: find.byType(ClotheslyBottomNav), matching: find.text(label)));
    final finger = await tester.startGesture(tab('Forecast'));
    await finger.moveTo(Offset.lerp(tab('Forecast'), tab('Wardrobe'), 0.3)!);
    await finger.moveTo(Offset.lerp(tab('Forecast'), tab('Wardrobe'), 0.6)!);
    await shot(tester, 'pill');
    await finger.up();
    await waitFor(tester, find.text('Everything you own'));
    await shot(tester, 'wardrobe');

    // A photo of your own: shrunk on the phone, uploaded, and shown again.
    ImagePickerPlatform.instance = _Library(jeans.bodyBytes);
    Future<void> press(String label) async {
      final button = find.text(label).last;
      await tester.ensureVisible(button);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 600));
    }

    await tester.tap(find.bySemanticsLabel('Add a piece').first);
    await waitFor(tester, find.text('Add one by hand'));
    await press('Add one by hand');
    await waitFor(tester, find.text('Add a photo'));
    await press('Add a photo');
    await waitFor(tester, find.text('Take a photo'));
    await shot(tester, 'alert');
    await press('Choose from your photos');
    await waitFor(tester, find.text('Use another photo'));
    await type(tester, 'My blue jeans');
    await press('Pants');
    await tester.ensureVisible(find.text('Use another photo'));
    await shot(tester, 'addpiece');
    await press('Add to wardrobe');
    await waitFor(tester, find.text('Added to your wardrobe'));
    await waitUntil(tester, () => SampleBackend.photos.isNotEmpty);
    final photo = SampleBackend.photos.values.single;
    debugPrint('Photo: ${jeans.bodyBytes.length ~/ 1024} KB became ${photo.length ~/ 1024} KB');
    expect(photo.length, lessThan(300 * 1024));

    // The closing sheet still shows the same card.
    await waitGone(tester, find.text('Add to wardrobe'));
    await show(find.byType(ChoiceRow));
    final pants = find.widgetWithText(ChoicePill, 'Pants');
    await tester.drag(find.byType(ChoiceRow), const Offset(-250, 0));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(pants);
    final piece = find.widgetWithText(GarmentCard, 'My blue jeans');
    await waitFor(tester, piece);
    await tester.pump(const Duration(seconds: 1)); // the cards arrive and settle
    await show(piece);
    await tester.tap(piece);
    await waitFor(tester, find.text('Edit'));
    await shot(tester, 'piece');
    await press('Edit');
    await waitFor(tester, find.text('Save changes'));
    await type(tester, 'Weekend jeans');
    await press('Save changes');
    await waitFor(tester, find.text('Changes saved'));
    await waitGone(tester, find.text('Save changes'));
    await back(tester);
    await waitFor(tester, find.widgetWithText(GarmentCard, 'Weekend jeans'));

    // Everything of one type on the rail, and the outfit kept earlier.
    // To the top without a pull: no finger pulls a page down by a whole screen,
    // and iPhone's pull to refresh fails a debug check when one does.
    final page = find.descendant(of: find.byType(CustomScrollView).last, matching: find.byType(Scrollable)).first;
    tester.state<ScrollableState>(page).position.jumpTo(0);
    await tester.pump(const Duration(seconds: 2));
    final rail = find.bySemanticsLabel(RegExp('Opens the rail'));
    await show(rail);
    await tester.tap(rail.first);
    await waitFor(tester, find.text('See this piece'));
    await shot(tester, 'rail');
    await back(tester);
    await waitGone(tester, find.text('See this piece'));
    await show(find.text('Saved looks'));
    await tester.tap(find.text('Saved looks'));
    final looks = find.text('Outfits you kept, ready to wear again.');
    await waitFor(tester, looks);
    await shot(tester, 'looks');
    await back(tester);
    await waitGone(tester, looks);

    await open(tester, 'Profile');
    await waitFor(tester, find.text('About you'));
    // Further down than the page has built yet.
    Future<void> scrollTo(Finder finder) async {
      for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
        await tester.dragFrom(tester.view.physicalSize.center(Offset.zero) / tester.view.devicePixelRatio, const Offset(0, -200));
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.ensureVisible(finder);
    }

    await scrollTo(find.text('Colors to wear'));
    await shot(tester, 'style');

    // The 3D model: another skin color shows on it, and is kept.
    await scrollTo(find.text('Your model'));
    await show(find.text('Your model'));
    await tester.tap(find.text('Your model'));
    await waitFor(tester, find.text('Make it look like you'));
    await tester.tap(find.text('Show outfit'));
    await show(find.bySemanticsLabel('Deep, cool'));
    await tester.tap(find.bySemanticsLabel('Deep, cool'));
    await shot(tester, 'model');
    await press('Save my model');
    await waitGone(tester, find.text('Make it look like you'));
    await waitUntil(tester, () => (SampleBackend.profile['model'] as Map?)?['skin'] != null);
    expect(SampleBackend.profile['skin_depth'], 'deep');
    final locate = find.text('Use my current location');
    await scrollTo(locate);
    await shot(tester, 'profile');
    // Asks the phone itself; the sample server says the coordinates are Seattle.
    await tester.tap(locate);
    await waitFor(tester, find.widgetWithText(TextField, 'Seattle'));
    await shot(tester, 'located');

    final delete = find.text('Delete account');
    await scrollTo(delete);
    // Clear of the tab bar, which floats over the end of the page.
    await tester.dragFrom(tester.view.physicalSize.center(Offset.zero) / tester.view.devicePixelRatio, const Offset(0, -400));
    await shot(tester, 'account');
    await tester.tap(find.text('Licenses'));
    await waitFor(tester, find.byType(LicensePage));
    await tester.pump(const Duration(seconds: 2)); // the page slides in and its list is read
    await scrollTo(find.text('Clothes models'));
    await shot(tester, 'licenses');
    await tester.binding.handlePopRoute();
    await waitGone(tester, find.byType(LicensePage));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(delete);
    await waitFor(tester, find.text('Delete my account'));
    await shot(tester, 'deletion');
    await tester.tap(find.text('Delete my account'));
    await waitFor(tester, find.text('Create an account'));
    expect(SampleBackend.accountDeleted, isTrue);
  });
}

/// Stands in for the phone's photo library, which a test can't tap.
class _Library extends ImagePickerPlatform {
  final Uint8List photo;
  _Library(this.photo);

  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async {
    final file = File('${Directory.systemTemp.path}/picked.jpg');
    await file.writeAsBytes(photo);
    return XFile(file.path);
  }
}
