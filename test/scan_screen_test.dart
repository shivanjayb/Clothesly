import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/screens/scan_screen.dart';
import 'package:shivanjay/services/garment_reader.dart';
import 'package:shivanjay/services/garment_reader_queue.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/photo_analysis.dart' show PhotoProblem;
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/photo_picker.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _photo = () {
  final p = img.Image(width: 30, height: 40);
  img.fill(p, color: img.ColorRgb8(30, 40, 80));
  return img.encodeJpg(p);
}();

/// Hands out [shots] one by one, then the person goes back.
class _Camera extends ImagePickerPlatform {
  int shots;
  bool denied = false;
  LostDataResponse lost = LostDataResponse.empty();
  String? noted; // what the app wrote down before it opened
  _Camera(this.shots);

  XFile get _file => XFile.fromData(_photo, name: 'p.jpg');

  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async {
    noted = '${await LocalStore.read('photo_use')}';
    if (denied) throw PlatformException(code: 'camera_access_denied');
    return shots-- > 0 ? _file : null;
  }

  @override
  Future<List<XFile>> getMultiImageWithOptions({MultiImagePickerOptions options = const MultiImagePickerOptions()}) async =>
      [for (; shots > 0; shots--) _file];

  @override
  Future<LostDataResponse> getLostData() async => lost;
}

class _Reader implements GarmentReader {
  final List<Object> answers;
  Completer<void>? wait;
  _Reader(this.answers);
  @override
  bool supported = true;
  @override
  Future<List<FoundPiece>> read(Uint8List file) async {
    await wait?.future;
    final a = answers.removeAt(0);
    return a is List<FoundPiece> ? a : throw a;
  }
}

void main() {
  FoundPiece piece(String kind, String type, String colour, [double sure = 0.95, List<String> maybe = const []]) =>
      FoundPiece(photo: _photo, type: type, kind: kind, colour: colour, maybe: maybe, sure: sure);

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    return Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });
  setUp(() => disk.memory = {});
  tearDown(() => disk.memory = null);

  Future<void> wait(WidgetTester tester, [int frames = 10]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  int? result;
  Future<void> show(WidgetTester tester, ScanQueue queue, {double text = 1, Size size = const Size(390, 844)}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    result = null;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await Navigator.of(context).push<int>(CupertinoPageRoute(builder: (_) => ScanScreen(queue: queue))),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await wait(tester);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    if (what.evaluate().isEmpty) await tester.scrollUntilVisible(what, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(what);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(what);
    await wait(tester);
  }

  testWidgets('photos one after another, checked, changed and added together', (tester) async {
    ImagePickerPlatform.instance = _Camera(3);
    final saved = <String>[];
    var refuse = true;
    final reader = _Reader([
      [piece('t-shirt', 'T-shirt', 'White')],
      [piece('jeans', 'Pants', 'Navy', 0.6), piece('sneakers', 'Shoes', 'White')],
      const PhotoProblem('That photo is too dark.'),
    ])..wait = Completer();
    await show(tester, ScanQueue(reader: reader, save: (p) async {
      if (refuse && p.type == 'Shoes') throw Exception('no');
      saved.add('${p.name} | ${p.type} - ${p.style}');
    }));
    expect(find.text('Photograph your clothes'), findsOneWidget);
    await tap(tester, find.text('Take photos'));
    expect((ImagePickerPlatform.instance as _Camera).noted, contains('scan'));
    expect(find.text('Reading photo 1 of 3'), findsOneWidget);
    reader.wait!.complete();
    await wait(tester);

    expect(find.text('Check what we found'), findsOneWidget);
    expect(find.text('That photo is too dark.'), findsOneWidget);
    expect(find.text('White t-shirt'), findsOneWidget);
    expect(find.text('Not sure. Is this right?'), findsOneWidget);
    expect(find.text('Add 3 pieces'), findsOneWidget);

    // It was a skirt, and black.
    await tap(tester, find.text('Navy jeans'));
    await tap(tester, find.widgetWithText(ChoicePill, 'Chinos'));
    await tap(tester, find.widgetWithText(ChoicePill, 'Black'));
    await tap(tester, find.text('That’s right'));
    expect(find.text('Black chinos'), findsOneWidget);
    expect(find.text('Not sure. Is this right?'), findsNothing);

    // Removed by mistake.
    await tap(tester, find.bySemanticsLabel('Remove White t-shirt'));
    expect(find.text('Add 2 pieces'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await wait(tester);
    expect(find.text('Add 3 pieces'), findsOneWidget);

    await tester.tap(find.text('Add 3 pieces'));
    await wait(tester);
    expect(saved, hasLength(2));
    expect(find.text('2 pieces added. 1 piece couldn’t be added. Look below, then try again.'), findsOneWidget);
    expect(find.text('White sneakers'), findsOneWidget);

    await tap(tester, find.bySemanticsLabel('Remove this photo'));
    refuse = false;
    await tester.tap(find.text('Add 1 piece'));
    await wait(tester);
    expect(find.text('Open'), findsOneWidget);
    expect(result, 3);
    expect(saved.last, startsWith('White sneakers | Shoes'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a color that could be two or three is asked for, one tap each', (tester) async {
    ImagePickerPlatform.instance = _Camera(1);
    final queue = ScanQueue(reader: _Reader([
      [
        piece('jeans', 'Pants', 'Navy', 0.95, ['Navy', 'Black', 'Charcoal']),
        piece('hoodie', 'Hoodie', 'Red', 0.5, ['Red', 'Coral']),
        piece('t-shirt', 'T-shirt', 'White'),
      ],
    ]));
    await show(tester, queue);
    await tap(tester, find.text('Choose from your photos'));
    expect(find.textContaining('2 need a closer look.'), findsOneWidget);
    expect(find.text('Which color is it?'), findsNWidgets(2));
    expect(find.text('Not sure. Is this right?'), findsOneWidget, reason: 'the jeans are only unsure in color');
    for (final pill in find.byType(ChoicePill).evaluate()) {
      expect(pill.size!.height, greaterThanOrEqualTo(44));
      expect(find.descendant(of: find.byWidget(pill.widget), matching: find.byType(ColourDot)), findsOneWidget);
    }

    await tap(tester, find.widgetWithText(ChoicePill, 'Black'));
    expect(find.text('Black jeans'), findsOneWidget);
    expect(find.textContaining('One needs a closer look.'), findsOneWidget);

    // The color is settled, what it is isn't.
    await tap(tester, find.widgetWithText(ChoicePill, 'Red'));
    expect(find.text('Which color is it?'), findsNothing);
    expect(find.text('Not sure. Is this right?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sheet of a piece offers the close colors first', (tester) async {
    ImagePickerPlatform.instance = _Camera(1);
    await show(tester, ScanQueue(reader: _Reader([[piece('jeans', 'Pants', 'Navy', 0.95, ['Navy', 'Black'])]])));
    await tap(tester, find.text('Choose from your photos'));
    await tap(tester, find.text('Navy jeans'));
    final sheet = find.byType(SingleChildScrollView);
    final close = find.descendant(of: sheet, matching: find.byWidgetPredicate((w) => w is ChoicePill && w.dot != null));
    expect(tester.widgetList<ChoicePill>(close).map((p) => (p.label, p.selected)), [('Navy', true), ('Black', false)]);
    await tap(tester, close.last);
    expect(tester.widgetList<ChoicePill>(close).map((p) => p.selected), [false, true], reason: 'they stay, to change it again');
    await tap(tester, find.text('That’s right'));
    expect(find.text('Black jeans'), findsOneWidget);
    expect(find.text('Which color is it?'), findsNothing);
    expect(find.text('Tap a piece to change anything that isn’t right.'), findsOneWidget);
  });

  testWidgets('leaving asks first, and what is kept is there next time', (tester) async {
    ImagePickerPlatform.instance = _Camera(1);
    ScanQueue queue() => ScanQueue(reader: _Reader([[piece('t-shirt', 'T-shirt', 'White')]]));
    await show(tester, queue());
    await tap(tester, find.text('Choose from your photos'));
    expect(find.text('Add 1 piece'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back'));
    await wait(tester);
    expect(find.text('1 piece isn’t in your wardrobe yet.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await wait(tester);
    expect(find.text('Add 1 piece'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back'));
    await wait(tester);
    await tester.tap(find.text('Keep for later'));
    await wait(tester);
    expect(find.text('Open'), findsOneWidget);
    expect(await ScanQueue.waiting(), 1);

    await show(tester, queue());
    expect(find.text('White t-shirt'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back'));
    await wait(tester);
    await tester.tap(find.text('Throw them away'));
    await wait(tester);
    expect(find.text('Open'), findsOneWidget);
    expect(await ScanQueue.waiting(), 0);
    expect(disk.memory!.keys.where((k) => k.startsWith('scan/')), isEmpty);
  });

  testWidgets('a piece that couldn’t be saved waits, and nobody is asked to sign in', (tester) async {
    ImagePickerPlatform.instance = _Camera(1);
    await show(tester, ScanQueue(reader: _Reader([[piece('t-shirt', 'T-shirt', 'White')]]), save: (_) async => throw StateError('full')));
    expect(find.text('Sign in'), findsNothing);
    await tap(tester, find.text('Choose from your photos'));
    expect(find.text('Sign in'), findsNothing);
    await tester.tap(find.text('Add 1 piece'));
    await wait(tester);
    expect(find.text('1 piece couldn’t be added. Look below, then try again.'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('White t-shirt'), findsOneWidget);
  });

  testWidgets('Undo goes away with the page, as it could bring nothing back', (tester) async {
    ImagePickerPlatform.instance = _Camera(1);
    await show(tester, ScanQueue(reader: _Reader([[piece('t-shirt', 'T-shirt', 'White')]])));
    await tap(tester, find.text('Choose from your photos'));
    await tap(tester, find.bySemanticsLabel('Remove White t-shirt'));
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back'));
    await wait(tester);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a camera that isn’t allowed says so', (tester) async {
    ImagePickerPlatform.instance = _Camera(0)..denied = true;
    await show(tester, ScanQueue(reader: _Reader([])));
    await tap(tester, find.text('Take photos'));
    expect(find.textContaining('Allow it in Settings'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    ImagePickerPlatform.instance = _Camera(2);
    await show(
      tester,
      ScanQueue(reader: _Reader([
        [piece('embroidered kurta', 'Traditional', 'Burgundy', 0.4, ['Burgundy', 'Powder blue', 'Chocolate'])],
        const PhotoProblem('We found no clothes in this photo.'),
      ])),
      text: 2,
      size: const Size(320, 568),
    );
    await tap(tester, find.text('Choose from your photos'));
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Burgundy embroidered kurta'));
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('These are two pieces'));
    expect(find.text('Make two pieces'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('a photo taken just before Android closed the app', () {
    Future<void> note(Object? value) => LocalStore.write('photo_use', value);

    test('comes back once, with what it was for', () async {
      ImagePickerPlatform.instance = _Camera(0)..lost = LostDataResponse(file: XFile.fromData(_photo), files: [XFile.fromData(_photo)], type: RetrieveType.image);
      await note({'use': 'piece', 'piece': 's1'});
      final lost = await lostPhotos();
      expect((lost!.use, lost.piece, lost.photos.length), (PhotoUse.piece, 's1', 1));
      expect(await LocalStore.read('photo_use'), isNull);
      expect(await lostPhotos(), isNull, reason: 'nothing says what it was for any more');
    });

    test('is nothing when there is none', () async {
      ImagePickerPlatform.instance = _Camera(0);
      await note({'use': 'scan', 'piece': null});
      expect(await lostPhotos(), isNull);
    });
  });
}
