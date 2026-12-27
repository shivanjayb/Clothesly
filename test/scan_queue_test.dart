import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/services/database_service.dart' show NotSignedInException;
import 'package:shivanjay/services/garment_reader.dart';
import 'package:shivanjay/services/garment_reader_queue.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/photo_analysis.dart' show PhotoProblem;
import 'package:supabase_flutter/supabase_flutter.dart';

Uint8List drawing(int r, int g, int b) {
  final p = img.Image(width: 60, height: 100);
  img.fill(p, color: img.ColorRgb8(255, 255, 255));
  img.fillRect(p, x1: 10, y1: 5, x2: 50, y2: 40, color: img.ColorRgb8(r, g, b));
  img.fillRect(p, x1: 20, y1: 60, x2: 40, y2: 95, color: img.ColorRgb8(b, g, r));
  return img.encodeJpg(p, quality: 95);
}

/// Answers by the first byte's place in [answers]; what it throws is thrown.
class FakeReader implements GarmentReader {
  final Map<Uint8List, Object> answers;
  int asked = 0;
  @override
  final bool supported;
  FakeReader(this.answers, {this.supported = true});
  @override
  Future<List<FoundPiece>> read(Uint8List file) async {
    asked++;
    final a = answers.entries.where((e) => e.key.length == file.length && e.key.indexed.every((b) => file[b.$1] == b.$2)).first.value;
    if (a is List<FoundPiece>) return a;
    throw a;
  }
}

void main() {
  late Directory folder;
  final red = drawing(200, 20, 30), blue = drawing(20, 40, 160), blank = drawing(255, 255, 255);
  FoundPiece piece(String kind, String type, String? colour, [double sure = 0.95]) =>
      FoundPiece(photo: red, type: type, kind: kind, colour: colour, sure: sure);

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    return Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('scan');
    disk.storeFolder = () async => folder;
  });
  tearDown(() => folder.delete(recursive: true));

  Future<void> done(ScanQueue q) async {
    while (q.reading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }

  FakeReader reader() => FakeReader({
        red: [piece('t-shirt', 'T-shirt', 'Red'), piece('jeans', 'Pants', 'Navy', 0.6)],
        blue: const PhotoProblem('Too dark.'),
        blank: const <FoundPiece>[],
      });

  test('photos become pieces, and one that fails stays to try again', () async {
    final q = ScanQueue(reader: reader());
    await q.add([red, blue, blank]);
    await done(q);
    expect(q.pieces.map((p) => p.name), ['Red t-shirt', 'Navy jeans']);
    expect(q.pieces.map((p) => p.unsure), [false, true]);
    expect(q.problems.map((p) => p.problem), ['Too dark.', 'We found no clothes in this photo.']);
    expect((q.read, q.asked), (3, 3));

    final own = await q.byHand(q.problems.first);
    expect(own!.name, isEmpty);
    expect(q.pieces, hasLength(3));
    expect(q.problems, hasLength(1));
  });

  test('what isn’t added yet is there again after the app was closed', () async {
    final q = ScanQueue(reader: reader());
    await q.add([red, blue]);
    await done(q);
    q.pieces.first
      ..ownName = 'Lucky tee'
      ..style = 'Sporty';
    await q.change(q.pieces.first);
    expect(await ScanQueue.waiting(), 3);

    final later = ScanQueue(reader: reader());
    await later.load();
    await done(later);
    expect(later.pieces.map((p) => (p.name, p.style)), [('Lucky tee', 'Sporty'), ('Navy jeans', q.pieces.last.style)]);
    expect(later.pieces.first.photo, red);
    expect(later.problems.single.problem, 'Too dark.');

    await later.clear();
    expect(await ScanQueue.waiting(), 0);
    expect(Directory('${folder.path}/store/scan').existsSync(), isFalse);
  });

  test('a photo that closed the app isn’t read again unasked', () async {
    await LocalStore.writeBytes('scan/a.jpg', red);
    await LocalStore.write('scan/list', {
      'who': null, 'pieces': <Object>[], 'photos': [{'id': 'a', 'problem': null, 'trying': true}], //
    });
    final r = reader(), q = ScanQueue(reader: r);
    await q.load();
    await done(q);
    expect(r.asked, 0);
    expect(q.problems.single.problem, contains('closed'));
    q.retry(q.problems.single);
    await done(q);
    expect(q.pieces, hasLength(2));
  });

  test('another person’s scan isn’t shown', () async {
    await LocalStore.writeBytes('scan/a.jpg', red);
    await LocalStore.write('scan/list', {
      'who': 'someone', 'pieces': <Object>[], 'photos': [{'id': 'a', 'problem': null}], //
    });
    expect(await ScanQueue.waiting(), 0);
    final q = ScanQueue(reader: reader());
    await q.load();
    expect(q.isEmpty, isTrue);
  });

  test('only what was saved leaves the list', () async {
    final saved = <String>[];
    var refuse = true;
    final q = ScanQueue(
      reader: reader(),
      save: (p) async {
        if (refuse && p.type == 'Pants') throw const SocketException('offline');
        saved.add('${p.name}, ${p.type} - ${p.style}');
      },
    );
    await q.add([red]);
    await done(q);
    expect(await q.saveAll(), (added: 1, failed: 1, signIn: false));
    expect(q.pieces.single.problem, isNotNull);
    expect(await ScanQueue.waiting(), 1);
    refuse = false;
    expect(await q.saveAll(), (added: 1, failed: 0, signIn: false));
    expect(saved, hasLength(2));
    expect(q.isEmpty, isTrue);
    expect(await ScanQueue.waiting(), 0);
  });

  test('says when an account is needed, and keeps every piece', () async {
    final q = ScanQueue(reader: reader(), save: (_) async => throw const NotSignedInException());
    await q.add([red]);
    await done(q);
    expect(await q.saveAll(), (added: 0, failed: 2, signIn: true));
    expect(q.pieces, hasLength(2));
  });

  test('a piece without a name isn’t added', () async {
    final q = ScanQueue(reader: FakeReader({}, supported: false), save: (_) async {});
    await q.add([red]);
    await done(q);
    expect(q.pieces.single.name, isEmpty);
    expect(await q.saveAll(), (added: 0, failed: 1, signIn: false));
  });

  test('one piece is cut into two, with the white trimmed off', () async {
    final q = ScanQueue(reader: FakeReader({red: [piece('dress', 'Dress', 'Red')]}));
    await q.add([red]);
    await done(q);
    await q.split(q.pieces.single, 0.5);
    expect(q.pieces.map((p) => p.type), ['Top', 'Pants']);
    expect(q.pieces.every((p) => p.unsure || p.sure >= 0.8), isTrue);
    final (top, bottom) = (img.decodeJpg(q.pieces[0].photo)!, img.decodeJpg(q.pieces[1].photo)!);
    expect(top.width, inInclusiveRange(38, 48));
    expect(bottom.width, inInclusiveRange(18, 28));
    expect(await ScanQueue.waiting(), 2);
  });
}
