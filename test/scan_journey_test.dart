import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shivanjay/screens/about_you_screen.dart';
import 'package:shivanjay/screens/lost_photo.dart';
import 'package:shivanjay/screens/profile_screen.dart';
import 'package:shivanjay/screens/scan_screen.dart';
import 'package:shivanjay/screens/style_setup_screen.dart';
import 'package:shivanjay/screens/wardrobe_screen.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/color_harmony.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/garment_kinds.dart';
import 'package:shivanjay/services/garment_reader.dart';
import 'package:shivanjay/services/garment_reader_queue.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/own_photos.dart';
import 'package:shivanjay/services/photo_analysis.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/garment3d.dart';
import 'package:shivanjay/widgets/reminder_card.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';

/// A cut-out: [w] by [h] of cloth in the middle of a little white.
Uint8List cutOut(int w, int h) {
  final p = img.Image(width: w + 12, height: h + 12);
  img.fill(p, color: img.ColorRgb8(255, 255, 255));
  img.fillRect(p, x1: 6, y1: 6, x2: w + 5, y2: h + 5, color: img.ColorRgb8(30, 40, 90));
  return img.encodeJpg(p, quality: 95);
}

final _photo = cutOut(30, 40);

class _Broken extends XFile {
  _Broken() : super('/nowhere/photo.jpg');
  @override
  Future<Uint8List> readAsBytes() async => throw const FileSystemException('gone');
}

class _Phone extends ImagePickerPlatform {
  List<XFile> library = [];
  LostDataResponse lost = LostDataResponse.empty();

  @override
  Future<List<XFile>> getMultiImageWithOptions({MultiImagePickerOptions options = const MultiImagePickerOptions()}) async => library;

  @override
  Future<LostDataResponse> getLostData() async {
    final now = lost;
    lost = LostDataResponse.empty();
    return now;
  }

  /// Android closed the app while the camera was open for [use].
  Future<void> lose(String use, {String? piece}) async {
    final file = XFile.fromData(_photo, name: 'p.jpg');
    lost = LostDataResponse(file: file, files: [file], type: RetrieveType.image);
    await LocalStore.write('photo_use', {'use': use, 'piece': piece});
  }
}

class _Reader implements GarmentReader {
  @override
  bool get supported => true;
  @override
  Future<List<FoundPiece>> read(Uint8List file) async =>
      [FoundPiece(photo: file, type: 'Pants', kind: 'jeans', colour: 'Navy', sure: 0.95)];
}

/// Clothes from photos and answers from the questions, through all the parts
/// they pass: the phone, an account, and the screens that show them.
void main() {
  late FakeAccount account;
  late _Phone phone;

  setUpAll(() => FakeAccount.connect(() => account));
  setUp(() async {
    account = FakeAccount();
    ImagePickerPlatform.instance = phone = _Phone();
    await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    Sync.patience = const Duration(milliseconds: 200);
  });

  Future<void> wait(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(WidgetTester tester, Widget Function(BuildContext) home) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Builder(builder: home)));
    await wait(tester);
  }

  Future<void> press(WidgetTester tester, Finder it) async {
    if (it.evaluate().isEmpty) await tester.scrollUntilVisible(it, 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(it.last);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(it.last);
    await wait(tester);
  }

  Widget opener(Future<void> Function(BuildContext) open) =>
      Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => open(context), child: const Text('Open'))));

  /// Ends every timer the account's side may still have.
  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 3));
  }

  Future<void> read(ScanQueue q) async {
    while (q.reading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  group('a guest’s scan', () {
    test('waits through signing in, and then goes into the account whole', () async {
      final guest = ScanQueue(reader: _Reader());
      await guest.add([_photo, _photo]); // the same photo, chosen twice
      await read(guest);
      guest.pieces.last
        ..type = 'Top'
        ..kind = 'shirt'
        ..colour = 'Red';
      await guest.change(guest.pieces.last);
      guest.dispose();

      await FakeAccount.signIn();
      expect(await scansWaiting(), 2);
      final mine = ScanQueue(reader: _Reader());
      await mine.load();
      expect((await mine.saveAll()).added, 2);
      await Sync.finish();

      expect(account.clothes.map((c) => (c['name'], c['category'])), [('Navy jeans', 'Pants - Casual'), ('Red shirt', 'Top - Casual')]);
      final photos = {for (final c in account.clothes) c['image_url'] as String};
      expect(photos, hasLength(2), reason: 'deleting one piece must not take the other’s picture');
      expect(account.photos.keys.toSet(), photos);
      expect(await scansWaiting(), 0);

      final here = await DatabaseService().clothesOnPhone();
      for (final piece in here) {
        expect(await OwnPhotos.onPhone(piece['image_url'] as String), isNotNull);
      }
    });

    test('saves offline without waiting for anyone, and goes up later', () async {
      await FakeAccount.signIn();
      await DatabaseService().getClothes();
      account.online = false;
      final q = ScanQueue(reader: _Reader());
      await q.add([_photo]);
      await read(q);
      expect((await q.saveAll()).added, 1);
      expect((await DatabaseService().clothesOnPhone()).single['name'], 'Navy jeans');
      account.online = true;
      await Sync.finish();
      expect(account.clothes.single['name'], 'Navy jeans');
      expect(account.photos, hasLength(1));
    });

    test('many pieces don’t wait for the account one after another', () async {
      await FakeAccount.signIn();
      await DatabaseService().getClothes();
      account.delay = const Duration(milliseconds: 60);
      final q = ScanQueue(reader: _Reader());
      await q.add([for (var i = 0; i < 12; i++) _photo]);
      await read(q);
      final watch = Stopwatch()..start();
      expect((await q.saveAll()).added, 12);
      expect(watch.elapsedMilliseconds, lessThan(1000), reason: '12 photos and 12 rows take 1.4 seconds to send');
      await Sync.finish();
      expect(account.clothes, hasLength(12));
    });
  });

  test('a long piece is still whole on a card', () async {
    final q = ScanQueue(reader: _Reader());
    for (final (w, h) in [(150, 420), (420, 120)]) {
      await q.add([cutOut(w, h)]);
      await read(q);
      expect((await q.saveAll()).added, 1);
      final url = (await DatabaseService().clothesOnPhone()).first['image_url'] as String;
      final saved = img.decodeJpg((await OwnPhotos.onPhone(url))!)!;
      // Cards show the middle of a picture, from 4 by 5 up to nearly square.
      for (final shape in [0.8, 0.92]) {
        final wide = saved.width / saved.height > shape;
        final (seenW, seenH) = wide ? (saved.height * shape, saved.height * 1.0) : (saved.width * 1.0, saved.width / shape);
        var (l, t, r, b) = (saved.width, saved.height, 0, 0);
        for (final p in saved) {
          if (p.r > 150) continue;
          (l, t) = (p.x < l ? p.x : l, p.y < t ? p.y : t);
          (r, b) = (p.x > r ? p.x : r, p.y > b ? p.y : b);
        }
        expect(l, greaterThan((saved.width - seenW) / 2), reason: '$w by $h, left');
        expect(r, lessThan((saved.width + seenW) / 2), reason: '$w by $h, right');
        expect(t, greaterThan((saved.height - seenH) / 2), reason: '$w by $h, top');
        expect(b, lessThan((saved.height + seenH) / 2), reason: '$w by $h, bottom');
        expect((r - l) / (b - t), closeTo(w / h, 0.05), reason: 'not stretched');
      }
    }
  });

  test('every name the scan can give is read back as that color, and never gets the wrong model', () {
    for (final k in garmentKinds.where((k) => k.isClothing)) {
      for (final c in colourNames) {
        final name = '$c ${k.name}', read = swatchIn(name)?.name;
        final denim = k.name.contains('denim') || k.name == 'jeans' || k.name.contains('leather');
        if (!denim || colourNames.indexOf(c) < 21) expect(read, c.toLowerCase(), reason: name);
      }
      final model = GarmentModel.of(k.name, k.type);
      if (k.type == 'Shoes') {
        expect(model, switch (k.name) {
          'sneakers' || 'running shoes' => GarmentModel.sneaker, 'loafers' => GarmentModel.loafer, 'heels' => GarmentModel.pump, //
          'boots' => GarmentModel.boot, 'sandals' => GarmentModel.sandal,
          _ => null,
        }, reason: k.name);
      }
      if (k.type == 'Accessory') expect(model, anyOf(isNull, GarmentModel.cap, GarmentModel.scarf), reason: k.name);
      if (k.type == 'Pants') expect(model, k.name == 'skirt' ? GarmentModel.skirt : anyOf(GarmentModel.trousers, GarmentModel.shorts), reason: k.name);
    }
  });

  testWidgets('a chosen photo that can’t be opened is mentioned', (tester) async {
    phone.library = [XFile.fromData(_photo, name: 'a.jpg'), _Broken(), XFile.fromData(_photo, name: 'b.jpg')];
    await show(tester, (_) => ScanScreen(queue: ScanQueue(reader: _Reader(), save: (_) async {})));
    await press(tester, find.text('Choose from your photos'));
    expect(find.text('Add 2 pieces'), findsOneWidget);
    expect(find.text('1 photo couldn’t be opened. Try choosing it again.'), findsOneWidget);

    phone.library = [_Broken(), _Broken()];
    await press(tester, find.text('Choose more'));
    expect(find.text('2 photos couldn’t be opened. Try choosing them again.'), findsOneWidget);
    expect(find.text('Add 2 pieces'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a brought-back photo of a piece waits for the wardrobe instead of making a second piece', (tester) async {
    account.add('Blue oxford', id: 'ox');
    await FakeAccount.signIn();
    account.online = false; // and this phone has never seen the wardrobe
    await phone.lose('piece', piece: 'ox');
    await show(tester, (_) => opener(bringBackPhoto));
    await tester.tap(find.text('Open'));
    await wait(tester, 60);
    expect(find.text('Add a piece'), findsNothing);
    expect(find.text('Your wardrobe didn’t load'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await wait(tester, 60);
    expect(find.text('Your wardrobe didn’t load'), findsOneWidget);

    account.online = true;
    await tester.tap(find.text('Try again'));
    await wait(tester, 60);
    expect(find.text('Edit piece'), findsOneWidget);
    expect(find.widgetWithText(AppTextField, 'Blue oxford'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a brought-back scan that is kept for later is offered in the wardrobe behind it', (tester) async {
    await DatabaseService().addCloth(name: 'White tee', category: 'T-shirt - Casual');
    await phone.lose('scan');
    await show(tester, (_) => Scaffold(body: Stack(children: [WardrobeScreen(onNavTap: (_) {}), opener(bringBackPhoto)])));
    expect(find.text('Finish your scan'), findsNothing);
    await tester.tap(find.text('Open'));
    await wait(tester, 20);
    await tester.tap(find.bySemanticsLabel('Back'));
    await wait(tester);
    await tester.tap(find.text('Keep for later'));
    await wait(tester);
    expect(await scansWaiting(), 1);
    expect(find.text('Finish your scan', skipOffstage: false), findsOneWidget);
    await end(tester);
  });

  Future<void> leaveScan() async {
    final q = ScanQueue(reader: _Reader());
    await q.add([_photo]);
    await read(q);
    q.dispose();
  }

  testWidgets('deleting everything on the phone takes the waiting scan and the reminder too', (tester) async {
    const channel = MethodChannel('clothesly/reminder');
    int? minutes = 7 * 60;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'turnOff') minutes = null;
      return call.method == 'status' ? {'minutes': minutes, 'allowed': true} : null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.runAsync(leaveScan);
    expect(await scansWaiting(), 1);
    await show(tester, (_) => Scaffold(body: ProfileScreen(onNavTap: (_) {})));
    await press(tester, find.text('Delete everything on this phone'));
    await press(tester, find.text('Delete everything'));
    expect(await scansWaiting(), 0);
    expect(minutes, isNull);
    await tester.dragUntilVisible(find.byType(ReminderCard), find.byType(Scrollable).first, const Offset(0, 200));
    await wait(tester);
    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isFalse);
    await end(tester);
  });

  testWidgets('signing out says what is lost with a scan that waits', (tester) async {
    await FakeAccount.signIn();
    await tester.runAsync(leaveScan);
    await show(tester, (_) => Scaffold(body: ProfileScreen(onNavTap: (_) {})));
    await press(tester, find.text('Sign out'));
    expect(find.textContaining('Your scan isn’t finished'), findsOneWidget);
    expect(find.text('You can sign back in at any time.'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await end(tester);
  });

  testWidgets('going back a question after the photos keeps what they said', (tester) async {
    await show(tester, (_) => AboutYouScreen(onDone: (_) {}));
    for (var i = 0; i < 6; i++) {
      await press(tester, find.text('Continue'));
    }
    expect(find.byType(StyleSetupScreen), findsOneWidget);
    // As the photos would have it.
    if (find.text('Choose yourself instead').evaluate().isNotEmpty) await press(tester, find.text('Choose yourself instead'));
    await press(tester, find.widgetWithText(ChoicePill, 'Brown'));
    await press(tester, find.widgetWithText(ChoicePill, 'Warm'));
    await press(tester, find.text('Womenswear'));
    await press(tester, find.text('Save my style'));
    await DatabaseService().saveModel({'skin': '#805a40'});
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.bySemanticsLabel('Back').last);
      await wait(tester);
    }
    expect(find.text('Which shape is closest to yours?'), findsOneWidget);
    await press(tester, find.text('Hourglass'));
    await press(tester, find.text('Continue'));
    await press(tester, find.text('Save my style'));

    final style = await DatabaseService().getStyle();
    expect((style!.depth, style.undertone, style.body, style.wears), (SkinDepth.brown, Undertone.warm, BodyShape.hourglass, Wears.womenswear));
    expect(BodyModel.current.value.skin, const Color(0xFF805A40));
    expect(BodyModel.current.value.shape, BodyShape.hourglass);
    await end(tester);
  });

  testWidgets('a brought-back face photo keeps the cuts that go with the gender', (tester) async {
    await DatabaseService().saveAbout(const AboutYou(gender: Gender.woman));
    await phone.lose('face');
    await show(tester, (_) => opener(bringBackPhoto));
    await tester.tap(find.text('Open'));
    await wait(tester);
    expect(tester.widget<ChoicePill>(find.widgetWithText(ChoicePill, 'Womenswear')).selected, isTrue);
    await end(tester);
  });

  testWidgets('a face and a body photo change the model at once, and only as words and numbers', (tester) async {
    // A face in one skin color, and a body that is wide at the hips, as the phone's own reader reports them.
    List<double> dots(List<(int, int)> at) => [for (final (x, y) in at) ...[x.toDouble(), y.toDouble()]];
    final face = {
      'count': 1,
      'contour': dots([(20, 30), (22, 70), (35, 95), (50, 100), (65, 95), (78, 70), (80, 30), (50, 10)]),
      'leftBrow': dots([(28, 34), (34, 32), (42, 34)]),
      'rightBrow': dots([(58, 34), (66, 32), (72, 34)]),
      'leftEye': dots([(30, 42), (35, 40), (40, 42)]),
      'rightEye': dots([(60, 42), (65, 40), (70, 42)]),
      'lips': dots([(40, 78), (50, 75), (60, 78)]),
    };
    final mask = Uint8List(100 * 100);
    for (var y = 0; y < 100; y++) {
      final half = y < 40 ? 14 : (y < 52 ? 11 : 18);
      mask.fillRange(y * 100 + 50 - half, y * 100 + 50 + half, 255);
    }
    final body = {
      'leftShoulder': [.38, .2], 'rightShoulder': [.62, .2], 'leftHip': [.42, .6], 'rightHip': [.58, .6], //
      'arms': <double>[], 'mask': mask, 'maskWidth': 100, 'maskHeight': 100,
    };
    const channel = MethodChannel('clothesly/photo_analysis');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async => call.method == 'face' ? face : body);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final picture = img.Image(width: 100, height: 100);
    img.fill(picture, color: img.ColorRgb8(0x80, 0x5A, 0x40));

    final before = BodyModel.current.value;
    for (final use in ['face', 'body']) {
      final file = XFile.fromData(img.encodePng(picture), name: 'p.png');
      phone.lost = LostDataResponse(file: file, files: [file], type: RetrieveType.image);
      await LocalStore.write('photo_use', {'use': use, 'piece': null});
      await show(tester, (_) => opener(bringBackPhoto));
      await tester.tap(find.text('Open'));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await press(tester, find.text('Save my style'));
      final now = BodyModel.current.value, skin = now.skin!;
      expect(skin, isNot(before.skin), reason: use);
      final (l, _, _) = rgbToLab((skin.r * 255).round(), (skin.g * 255).round(), (skin.b * 255).round());
      final (l0, _, _) = rgbToLab(0x80, 0x5A, 0x40);
      expect(l, closeTo(l0, 2), reason: use);
      if (use == 'body') {
        expect(now.shape, BodyShape.triangle);
        expect(now.proportions.hips, greaterThan(now.proportions.shoulders));
      }
      await tester.pumpWidget(const SizedBox());
    }
    final row = await DatabaseService().getProfile();
    expect((row!['model'] as Map).keys, unorderedEquals(['skin', 'shoulders', 'waist', 'hips']));
    await end(tester);
  });
}
