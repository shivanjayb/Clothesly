import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/services/database_service.dart';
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
  img.fillRect(p, x1: 20, y1: 60, x2: 40, y2: 95, color: img.ColorRgb8(b, g + 40, r - 30));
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

/// Answers when the test says so.
class SlowReader implements GarmentReader {
  Completer<List<FoundPiece>>? answer;
  @override
  bool get supported => true;
  @override
  Future<List<FoundPiece>> read(Uint8List file) => (answer = Completer()).future;
}

Future<void> signIn(String id) {
  final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return Supabase.instance.client.auth.recoverSession(jsonEncode({
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': id, 'exp': expires})}.x',
    'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': expires, //
    'user': {
      'id': id, 'aud': 'authenticated', 'email': '$id@example.com', 'created_at': '2026-01-01T00:00:00Z',
      'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
    },
  }));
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
    expect(await q.saveAll(), (added: 1, failed: 1));
    expect(q.pieces.single.problem, isNotNull);
    expect(await ScanQueue.waiting(), 1);
    refuse = false;
    expect(await q.saveAll(), (added: 1, failed: 0));
    expect(saved, hasLength(2));
    expect(q.isEmpty, isTrue);
    expect(await ScanQueue.waiting(), 0);
  });

  test('keeps every piece that couldn’t be saved', () async {
    final q = ScanQueue(reader: reader(), save: (_) async => throw StateError('full'));
    await q.add([red]);
    await done(q);
    expect(await q.saveAll(), (added: 0, failed: 2));
    expect(q.pieces, hasLength(2));
  });

  test('a piece without a name isn’t added', () async {
    final q = ScanQueue(reader: FakeReader({}, supported: false), save: (_) async {});
    await q.add([red]);
    await done(q);
    expect(q.pieces.single.name, isEmpty);
    expect(await q.saveAll(), (added: 0, failed: 1));
  });

  test('a color that could be two counts toward asking, also after the app was closed', () async {
    final q = ScanQueue(reader: FakeReader({red: [
      FoundPiece(photo: red, type: 'Pants', kind: 'jeans', colour: 'Navy', maybe: const ['Navy', 'Black'], sure: 0.95),
      FoundPiece(photo: red, type: 'Hoodie', kind: 'hoodie', colour: 'Red', maybe: const ['Red', 'Coral'], sure: 0.5),
    ]}));
    await q.add([red]);
    await done(q);
    expect(q.pieces.map((p) => (p.unsure, p.unsureKind, p.unsureColour)), [(true, false, true), (true, true, true)]);

    final again = ScanQueue(reader: FakeReader({}));
    await again.load();
    expect(again.pieces.first.maybe, ['Navy', 'Black']);
    await again.sayColour(again.pieces.first, 'Black');
    await again.sayColour(again.pieces.last, 'Red');
    expect(again.pieces.map((p) => (p.name, p.unsure)), [('Black jeans', false), ('Red hoodie', true)]);
    expect(ScanPiece.fromJson({...again.pieces.first.toJson()..remove('maybe')}, red)!.maybe, isEmpty, reason: 'kept by an older version');
  });

  test('one piece is cut into two, with the white trimmed off', () async {
    final q = ScanQueue(reader: FakeReader({red: [piece('dress', 'Dress', 'Red')]}));
    await q.add([red]);
    await done(q);
    await q.split(q.pieces.single, 0.5);
    expect(q.pieces.map((p) => p.type), ['Top', 'Pants']);
    expect(q.pieces.map((p) => p.unsure), [true, true]); // what each half is, is only a guess
    expect(q.pieces.map((p) => p.colour), ['Red', 'Cobalt']); // each half is read by itself
    final (top, bottom) = (img.decodeJpg(q.pieces[0].photo)!, img.decodeJpg(q.pieces[1].photo)!);
    expect(top.width, inInclusiveRange(38, 48));
    expect(bottom.width, inInclusiveRange(18, 28));
    expect(await ScanQueue.waiting(), 2);
  });

  test('closed just after a piece was added: it isn’t added twice', () async {
    final q = ScanQueue(reader: reader());
    await q.add([red]);
    await done(q);
    await q.change(q.pieces.first);
    final before = await LocalStore.read('scan/list');
    expect(await q.saveAll(), (added: 2, failed: 0));
    final wardrobe = await DatabaseService().clothesOnPhone();
    expect(wardrobe.map((c) => c['name']).toSet(), {'Red t-shirt', 'Navy jeans'});
    // As it was before the list knew.
    await LocalStore.write('scan/list', before);
    for (final p in (before! as Map)['pieces'] as List) {
      await LocalStore.writeBytes('scan/${(p as Map)['id']}.jpg', red);
    }
    expect(await ScanQueue.waiting(), 0);
    final again = ScanQueue(reader: reader());
    await again.load();
    expect(again.isEmpty, isTrue);
  });

  group('nothing is lost', () {
    test('when the phone had no room for the pictures at first', () async {
      final q = ScanQueue(reader: reader());
      disk.storeFolder = () async => throw const FileSystemException('No space left on device');
      await q.add([red]);
      await done(q);
      expect(q.full, isTrue);
      disk.storeFolder = () async => folder; // room again
      await q.change(q.pieces.first);
      expect(q.full, isFalse); // the screen now offers to keep them

      final later = ScanQueue(reader: reader());
      await later.load();
      expect(later.pieces, hasLength(2));
    });

    test('when someone scans while the person before them is signed out', () async {
      await LocalStore.writeBytes('scan/a.jpg', red);
      await LocalStore.write('scan/list', {
        'who': 'someone', 'pieces': <Object>[], 'photos': [{'id': 'a', 'problem': 'Too dark.'}], //
      });
      Future<void> stillTheirs() async {
        final theirs = await LocalStore.read('scan/theirs') as Map?;
        expect(theirs?['who'], 'someone');
        expect(await LocalStore.readBytes('scan/a.jpg'), red);
      }

      final q = ScanQueue(reader: reader());
      await q.load();
      await q.add([red]);
      await done(q);
      expect(q.pieces, hasLength(2));
      await stillTheirs();
      await q.clear();
      expect(await ScanQueue.waiting(), 0);
      await stillTheirs();
    });

    test('when they sign in again: theirs and what was scanned meanwhile', () async {
      addTearDown(() => Supabase.instance.client.auth.signOut(scope: SignOutScope.local).onError((_, _) {}));
      Future<void> list(String name, String? who, String id) async {
        await LocalStore.writeBytes('scan/$id.jpg', red);
        await LocalStore.write('scan/$name', {
          'who': who, 'pieces': <Object>[], 'photos': [{'id': id, 'problem': 'Too dark.'}], //
        });
      }

      await list('theirs', 'me', 'a');
      await list('list', null, 'b');
      await signIn('me');
      expect(await ScanQueue.waiting(), 2);
      final q = ScanQueue(reader: reader());
      await q.load();
      expect(q.photos.map((p) => p.id), unorderedEquals(['a', 'b']));
      expect((await LocalStore.read('scan/list') as Map)['photos'], hasLength(2));
      expect(await LocalStore.read('scan/theirs'), isNull);

      // Another person's goes, pictures too.
      await list('theirs', 'me', 'a');
      await LocalStore.delete('scan/list');
      await signIn('you');
      expect(await ScanQueue.waiting(), 0);
      expect(await LocalStore.readBytes('scan/a.jpg'), isNull);
      expect(await LocalStore.read('scan/theirs'), isNull);
    });

    test('when a photo fails after the page was left and opened again', () async {
      final late = SlowReader(), q = ScanQueue(reader: late);
      await q.add([red]);
      while (late.answer == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      q.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final again = ScanQueue(reader: reader());
      await again.load();
      await done(again);
      expect(again.pieces, hasLength(2));
      late.answer!.completeError(const PhotoProblem('Too dark.'));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final later = ScanQueue(reader: reader());
      await later.load();
      expect(later.pieces, hasLength(2));
      expect(later.photos, isEmpty);
    });
  });
}
