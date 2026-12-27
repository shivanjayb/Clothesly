import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/own_photos.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';

void main() {
  late FakeAccount server;
  final db = DatabaseService();
  final jpg = img.encodeJpg(img.Image(width: 8, height: 8));

  setUpAll(() => FakeAccount.connect(() => server));
  setUp(() {
    server = FakeAccount();
    Sync.patience = const Duration(milliseconds: 250);
  });
  tearDown(() async {
    server.online = true;
    server.gate = null;
    await Supabase.instance.client.auth.signOut().onError((_, _) {});
  });

  Future<List<String>> names() async => [for (final c in await db.clothesOnPhone()) c['name'] as String];
  Future<Map<String, dynamic>> piece(String name) async =>
      (await db.clothesOnPhone()).singleWhere((c) => c['name'] == name);
  List<String> there([String owner = ann]) => [for (final c in server.clothes) if (c['user_id'] == owner) c['name'] as String];
  Future<void> add(String name, {Uint8List? photo}) => db.addCloth(name: name, category: 'Top - Casual', photo: photo);
  Future<void> rename(Map<String, dynamic> item, String name) =>
      db.updateCloth(item, name: name, category: item['category'] as String, weatherTags: const [], imageUrl: item['image_url'] as String?);

  /// As when the phone closed the app and it is opened again.
  Future<void> reopen() async => Sync.restart();

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  Future<void> signedIn() async {
    await FakeAccount.signIn();
    await db.getClothes();
    await db.getLooks();
    await db.getProfile();
  }

  test('added, edited, hearted and deleted offline, then sent in order', () async {
    server.add('Old Coat', id: 'old');
    await signedIn();
    server.online = false;
    await add('Navy Tee');
    await add('Red Scarf');
    await rename(await piece('Navy Tee'), 'Navy Top');
    await db.setFavorite((await piece('Navy Top'))['id'] as String, true);
    await db.deleteCloth('old');
    await db.saveLook(name: 'Monday', pieces: [await piece('Navy Top')]);
    await db.updateProfile(location: 'Oslo');
    expect(await names(), ['Red Scarf', 'Navy Top']);
    expect((await piece('Navy Top'))['favorite'], isTrue);
    expect(there(), ['Old Coat']);
    expect(Sync.state.value.waiting, greaterThan(0));
    expect(Sync.state.value.failing, isTrue);

    await reopen(); // still there, and still offline
    expect(await names(), ['Red Scarf', 'Navy Top']);
    expect((await db.looksOnPhone()).single.name, 'Monday');
    expect((await db.getProfile())!['location'], 'Oslo');

    server.online = true;
    await Sync.tryAgain();
    expect(there(), ['Navy Top', 'Red Scarf']);
    expect(server.clothes.first['favorite'], isTrue);
    expect(server.looks.single['name'], 'Monday');
    expect(server.profile()['location'], 'Oslo');
    expect(Sync.state.value, (waiting: 0, refused: 0, failing: false, signedOut: false));
    expect(await names(), ['Red Scarf', 'Navy Top']);
  });

  test('a write waits for the answer when online, so a refusal is known at once', () async {
    await signedIn();
    server.refuse = (request, what) => what == 'POST clothes' ? http.Response('{"code":"23514","message":"no"}', 400, request: request) : null;
    await expectLater(add('Bad'), throwsA(isA<PostgrestException>()));
    expect(await names(), isEmpty);
    expect(Sync.state.value.refused, 0);
  });

  test('closed while a change was on its way: it arrives once', () async {
    await signedIn();
    server.gate = Completer(); // the server has it, the answer never comes
    await add('Navy Tee');
    expect(there(), ['Navy Tee']);
    await reopen();
    server.gate!.complete();
    server.gate = null;
    expect(await names(), ['Navy Tee']);
    await Sync.tryAgain();
    expect(there(), ['Navy Tee']);
    expect(server.changes.where((c) => c == 'POST clothes').length, 2); // asked twice, kept once
    expect(Sync.state.value.waiting, 0);
  });

  test('the answer was lost: sending again makes no second copy, of a photo either', () async {
    await signedIn();
    server.loseAnswers = 1; // the photo
    await add('Navy Tee', photo: jpg);
    server.loseAnswers = 1; // the piece
    await Sync.tryAgain();
    await Sync.tryAgain();
    expect(there(), ['Navy Tee']);
    expect(server.photos.keys.single, server.clothes.single['image_url']);
    expect(Sync.state.value.waiting, 0);
  });

  test('a lost answer to an edit, a delete and a sample wardrobe does no harm', () async {
    final row = server.add('Coat', id: 'c');
    server.add('Hat', id: 'h');
    await signedIn();
    server.loseAnswers = 1;
    await db.setFavorite('c', true);
    await Sync.tryAgain();
    expect(row['favorite'], isTrue);
    server.loseAnswers = 1;
    await db.deleteCloth('h');
    await Sync.tryAgain();
    server.loseAnswers = 1;
    final added = await db.seedWardrobe();
    await Sync.tryAgain();
    expect(server.clothes.length, 1 + added);
    expect(Sync.state.value.waiting, 0);
  });

  test('two edits to one piece on this phone: the last one counts', () async {
    server.add('Coat', id: 'c');
    await signedIn();
    server.online = false;
    await rename(await piece('Coat'), 'Blue Coat');
    await rename(await piece('Blue Coat'), 'Navy Coat');
    await db.setFavorite('c', true);
    server.online = true;
    server.log.clear();
    await Sync.tryAgain();
    expect(server.clothes.single, containsPair('name', 'Navy Coat'));
    expect(server.clothes.single['favorite'], isTrue);
    expect(server.changes.length, 2); // the first name was never sent
  });

  group('two phones,', () {
    /// Edits made offline [ago], sent only now.
    Future<void> offlineEdit(Duration ago, Future<void> Function() edits) async {
      server.online = false;
      await edits();
      final me = await Sync.current();
      final doc = (await LocalStore.read('account/${me.id}') as Map).cast<String, dynamic>();
      for (final change in doc['queue'] as List) {
        (change as Map)['at'] = DateTime.now().subtract(ago).toUtc().toIso8601String();
      }
      Sync.restart();
      await LocalStore.write('account/${me.id}', doc);
      server.online = true;
    }

    test('different fields: both edits stay', () async {
      final row = server.add('Coat', id: 'c');
      await signedIn();
      await offlineEdit(const Duration(hours: 2), () => rename({...row}, 'Navy Coat'));
      server.edit(row, {'favorite': true}, at: DateTime.now().subtract(const Duration(hours: 1)));
      await Sync.tryAgain();
      expect((row['name'], row['favorite']), ('Navy Coat', true));
      expect((await piece('Navy Coat'))['favorite'], isTrue);
    });

    test('the same field: the later edit wins, whichever arrives first', () async {
      final row = server.add('Coat', id: 'c');
      await signedIn();
      await offlineEdit(const Duration(hours: 2), () => rename({...row}, 'Mine, older'));
      server.edit(row, {'name': 'Theirs, newer'}, at: DateTime.now().subtract(const Duration(hours: 1)));
      await Sync.tryAgain();
      expect(row['name'], 'Theirs, newer');
      expect(await names(), ['Theirs, newer']);

      await offlineEdit(const Duration(hours: 2), () => rename({...row}, 'Mine, newer'));
      server.edit(row, {'name': 'Theirs, older'}, at: DateTime.now().subtract(const Duration(hours: 3)));
      await Sync.tryAgain();
      expect(row['name'], 'Mine, newer');
    });

    test('without the migration the edit that arrives last wins', () async {
      server.notesEdits = false;
      final row = server.add('Coat', id: 'c');
      await signedIn();
      await offlineEdit(const Duration(hours: 2), () => rename({...row}, 'Mine'));
      server.edit(row, {'name': 'Theirs'});
      await Sync.tryAgain();
      expect(row['name'], 'Mine');
    });

    test('deleted there and edited here: it stays deleted', () async {
      server.add('Coat', id: 'c');
      await signedIn();
      server.online = false;
      await db.setFavorite('c', true);
      server.clothes.clear();
      server.online = true;
      await Sync.tryAgain();
      expect(server.clothes, isEmpty);
      expect(await names(), isEmpty);
      expect(Sync.state.value, (waiting: 0, refused: 0, failing: false, signedOut: false));
    });

    test('edited there and deleted here: it is deleted', () async {
      final row = server.add('Coat', id: 'c');
      await signedIn();
      server.online = false;
      await db.deleteCloth('c');
      server.edit(row, {'name': 'Navy Coat'});
      server.online = true;
      await Sync.tryAgain();
      expect(server.clothes, isEmpty);
      expect(await names(), isEmpty);
    });
  });

  test('what another phone added shows after a refresh, and everyone is told', () async {
    await signedIn();
    var told = 0;
    void count() => told++;
    Sync.changes.addListener(count);
    addTearDown(() => Sync.changes.removeListener(count));
    server.add('From my tablet');
    expect(await names(), isEmpty);
    expect(await db.getClothes(), isEmpty); // the phone's copy, at once
    await until(() => told > 0);
    expect(await names(), ['From my tablet']);
    server.add('Another', id: 'far2');
    expect((await db.getClothes(fresh: true)).length, 2);
  });

  test('a token that ran out is renewed and nothing is lost', () async {
    server.add('Coat', id: 'c');
    await signedIn();
    // The phone thinks the session is good; the server disagrees once.
    var refused = 0;
    server.refuse = (request, what) => what == 'PATCH clothes' && refused++ == 0
        ? http.Response('{"code":"PGRST303","message":"JWT expired"}', 401, request: request)
        : null;
    await db.setFavorite('c', true);
    expect(server.clothes.single['favorite'], isTrue);
    expect(server.log, contains('POST token'));
  });

  test('a session that can’t be renewed keeps what is waiting for the next sign-in', () async {
    server.add('Coat', id: 'c');
    await signedIn();
    server.online = false;
    await db.setFavorite('c', true);
    await add('Navy Tee');
    server
      ..online = true
      ..sessionEnded = true
      ..refuse = (request, what) => what.endsWith('token') ? null : http.Response('{"code":"PGRST303","message":"JWT expired"}', 401, request: request);
    await Sync.tryAgain();
    expect(DatabaseService.isSignedIn, isFalse);
    expect(await names(), isEmpty); // nobody is signed in, so nothing of theirs shows
    expect(Sync.state.value.signedOut, isTrue);

    server
      ..sessionEnded = false
      ..refuse = null;
    await FakeAccount.signIn();
    expect(await names(), ['Navy Tee', 'Coat']);
    await Sync.tryAgain();
    expect(there(), ['Coat', 'Navy Tee']);
    expect(server.clothes.first['favorite'], isTrue);
    expect(Sync.state.value.signedOut, isFalse);
  });

  test('one account never sees another’s things', () async {
    await signedIn();
    server.online = false;
    await add('Ann’s Tee', photo: jpg);
    await AuthService().signOut(); // offline, and she was asked first
    server.online = true;
    expect(disk.memory!.keys.where((k) => k.contains(ann)), isEmpty);

    await FakeAccount.signIn(ben);
    expect(await db.getClothes(), isEmpty);
    await add('Ben’s Tee');
    expect(there(), isEmpty);
    expect(there(ben), ['Ben’s Tee']);
    // Even while Ann's copy is still on the phone, because her session just ended.
    await Supabase.instance.client.auth.signOut();
    await FakeAccount.signIn();
    server.online = false;
    await expectLater(db.getClothes(), throwsA(anything)); // never loaded, and not Ben's
    expect(await names(), isEmpty);
  });

  test('switching accounts while a change is on its way keeps them apart', () async {
    await signedIn();
    server.delay = const Duration(milliseconds: 50);
    final gone = add('Ann’s Tee');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await FakeAccount.signIn(ben);
    expect(await db.getClothes(), isEmpty);
    await gone.onError((_, _) {});
    await add('Ben’s Tee');
    expect(there(ben), ['Ben’s Tee']);
    expect(await names(), ['Ben’s Tee']);
  });

  test('signing out offline forgets everything and doesn’t fail', () async {
    server.add('Coat', id: 'c', photo: '$ann/x.jpg');
    server.photos['$ann/x.jpg'] = jpg;
    await signedIn();
    await OwnPhotos.bring('$ann/x.jpg');
    server.online = false;
    await db.setFavorite('c', true);
    expect((await Sync.finish(limit: const Duration(milliseconds: 300))).waiting, 1);
    await AuthService().signOut();
    expect(DatabaseService.isSignedIn, isFalse);
    expect(disk.memory, isEmpty);
    expect(await names(), isEmpty);
  });

  test('deleting the account clears the phone, and sends nothing after', () async {
    await signedIn();
    await add('Navy Tee', photo: jpg);
    expect(server.photos, isNotEmpty);
    await AuthService().deleteAccount();
    expect(server.photos, isEmpty);
    expect(server.log.last, isNot('POST clothes'));
    expect(disk.memory, isEmpty);
  });

  group('guests', () {
    test('keep a wardrobe, looks and answers on the phone', () async {
      await add('Navy Tee', photo: jpg);
      await db.saveAbout(const AboutYou(job: 'Teacher'));
      await db.setFavorite((await piece('Navy Tee'))['id'] as String, true);
      await db.saveLook(name: 'Monday', pieces: await db.getClothes());
      await reopen();
      final kept = (await db.getClothes()).single;
      expect((kept['name'], kept['favorite']), ('Navy Tee', true));
      expect(await OwnPhotos.onPhone(kept['image_url'] as String), jpg);
      expect((await db.getLooks()).single.name, 'Monday');
      expect((await db.getAbout()).job, 'Teacher');
      expect(server.log, isEmpty);
      expect(await DatabaseService.guestIsHere(), isTrue);
      await db.deleteLook((await db.getLooks()).single.id);
      await db.deleteCloth(kept['id'] as String);
      await OwnPhotos.delete(kept['image_url'] as String);
      expect(await db.getClothes(), isEmpty);
      expect(await OwnPhotos.onPhone(kept['image_url'] as String), isNull);
    });

    test('bring it all into the account, once', () async {
      server.add('Coat', id: 'c');
      await add('Navy Tee', photo: jpg);
      await add('coat'); // she has it already, under the same name and type
      await add('Red Scarf');
      final guest = await db.getClothes();
      await db.saveLook(name: 'Monday', pieces: guest);
      await FakeAccount.signIn();
      await Future.wait([db.bringGuestStyle(), db.bringGuestStyle()]);
      await Sync.tryAgain();
      expect(there()..sort(), ['Coat', 'Navy Tee', 'Red Scarf']);
      final tee = server.clothes.singleWhere((c) => c['name'] == 'Navy Tee');
      expect(tee['image_url'], startsWith('$ann/'));
      expect(server.photos.keys, [tee['image_url']]);
      final pieces = server.looks.single['pieces'] as List;
      expect([for (final Map p in pieces) p['id']], containsAll(['c', tee['id']]));
      expect(pieces.singleWhere((p) => (p as Map)['id'] == tee['id'])['image_url'], tee['image_url']);
      expect(disk.memory!.keys.where((k) => k.contains('guest')), isEmpty);
      await db.bringGuestStyle();
      await Sync.tryAgain();
      expect(server.clothes.length, 3);
    });

    test('closed half way through moving in: no second copies', () async {
      await add('Navy Tee');
      await db.saveLook(name: 'Monday', pieces: await db.getClothes());
      final before = {...disk.memory!};
      await FakeAccount.signIn();
      await db.bringGuestStyle();
      await Sync.tryAgain();
      // The account had it all, but the guest's copy was not cleared yet.
      Sync.restart();
      disk.memory!.addAll(before);
      await db.bringGuestStyle();
      await Sync.tryAgain();
      expect(there(), ['Navy Tee']);
      expect(server.looks.length, 1);
    });

    test('signing in with a bad connection: it moves in later', () async {
      await add('Navy Tee');
      await FakeAccount.signIn();
      server.online = false;
      await expectLater(db.bringGuestStyle(), throwsA(anything));
      expect(disk.memory!.keys, contains('account/guest.json'));
      server.online = true;
      DatabaseService.start(); // as the next time the app opens
      await until(() => there().isNotEmpty);
      expect(there(), ['Navy Tee']);
      expect(await names(), ['Navy Tee']);
    });
  });

  group('refused after it was kept,', () {
    http.Response? no(http.Request request, String what) =>
        what == 'POST clothes' && request.body.contains('Bad') ? http.Response('{"code":"23514","message":"no"}', 400, request: request) : null;

    Future<void> twoOffline() async {
      await signedIn();
      server.online = false;
      await add('Bad');
      await add('Good');
      await db.setFavorite((await piece('Bad'))['id'] as String, true); // depends on it
      server
        ..online = true
        ..refuse = no;
      await Sync.tryAgain();
    }

    test('it is shown, and doesn’t hold up the rest', () async {
      await twoOffline();
      expect(there(), ['Good']);
      expect(await names(), ['Good', 'Bad']);
      expect(Sync.state.value.refused, 1);
      expect(await Sync.refusedNames(), ['Bad']);
      await reopen();
      await db.getClothes();
      expect(Sync.state.value.refused, 1);
    });

    test('trying again works once the reason is gone', () async {
      await twoOffline();
      server.refuse = null;
      await Sync.tryAgain();
      expect(there(), ['Good', 'Bad']);
      expect(server.clothes.last['favorite'], isTrue);
      expect(Sync.state.value.refused, 0);
    });

    test('discarding takes only that back', () async {
      await twoOffline();
      await Sync.discardRefused();
      expect(await names(), ['Good']);
      expect(Sync.state.value, (waiting: 0, refused: 0, failing: false, signedOut: false));
    });

    test('an edit that is discarded goes back to what the account has', () async {
      server.add('Coat', id: 'c');
      await signedIn();
      server.online = false;
      await rename(await piece('Coat'), 'Bad Coat');
      server
        ..online = true
        ..refuse = (request, what) => what == 'PATCH clothes' ? http.Response('{"code":"23514","message":"no"}', 400, request: request) : null;
      await Sync.tryAgain();
      expect(await names(), ['Bad Coat']);
      await Sync.discardRefused();
      expect(await names(), ['Coat']);
    });

    test('a server that is down is not a refusal', () async {
      await signedIn();
      server.refuse = (request, what) => what.startsWith('GET') ? null : http.Response('<html>', 503, request: request);
      await add('Navy Tee');
      await Sync.tryAgain();
      expect(Sync.state.value, (waiting: 1, refused: 0, failing: true, signedOut: false));
      server.refuse = null;
      await Sync.tryAgain();
      expect(there(), ['Navy Tee']);
    });
  });

  group('photos', () {
    test('wait on the phone, then go up before their piece', () async {
      await signedIn();
      server.online = false;
      await add('Navy Tee', photo: jpg);
      final path = (await piece('Navy Tee'))['image_url'] as String;
      final file = await OwnPhotos.source(path).files!.getSingleFile(OwnPhotos.source(path).url);
      expect(await file.readAsBytes(), jpg);
      server.online = true;
      server.log.clear();
      await Sync.tryAgain();
      expect(server.changes, ['POST photo', 'POST clothes']);
      expect(server.photos[path], jpg);
      server.online = false;
      expect(await OwnPhotos.onPhone(path), jpg); // and it stays here
    });

    test('replaced offline: only the new one is left', () async {
      final path = '$ann/first.jpg';
      server
        ..photos[path] = jpg
        ..add('Coat', id: 'c', photo: path);
      await signedIn();
      server.online = false;
      for (var i = 0; i < 2; i++) {
        await db.updateCloth(await piece('Coat'), name: 'Coat', category: 'Top - Casual', weatherTags: const [], photo: jpg);
      }
      server.online = true;
      await Sync.tryAgain();
      expect(server.photos.keys, [server.clothes.single['image_url']]);
      expect(server.photos.keys.single, isNot(path));
    });

    test('a damaged file doesn’t hold up its piece', () async {
      await signedIn();
      server.online = false;
      await add('Navy Tee', photo: jpg);
      final path = (await piece('Navy Tee'))['image_url'] as String;
      disk.memory!['photos/$path'] = Uint8List(0);
      server.online = true;
      await Sync.tryAgain();
      expect(server.clothes.single['image_url'], isNull);
      expect((await piece('Navy Tee'))['image_url'], isNull);
    });

    test('of a deleted piece go once Undo can’t need them, also after a crash', () async {
      await signedIn();
      await add('Navy Tee', photo: jpg);
      await db.deleteCloth((await piece('Navy Tee'))['id'] as String);
      expect(server.photos, isNotEmpty);
      await reopen(); // closed while Undo was showing
      await db.getClothes();
      await Sync.tryAgain();
      expect(server.photos, isEmpty);
      expect(disk.memory!.keys.where((k) => k.startsWith('photos/')), isEmpty);
    });

    test('from another phone are fetched for later', () async {
      final path = '$ann/far.jpg';
      server
        ..photos[path] = jpg
        ..add('Coat', photo: path);
      await FakeAccount.signIn();
      DatabaseService.start();
      await until(() => disk.memory!.containsKey('photos/$path'));
      expect(disk.memory!['photos/$path'], jpg);
    });
  });

  group('damaged files:', () {
    for (final (what, bytes) in [('half a file', utf8.encode('{"base":{"clo')), ('something else', utf8.encode('[1,2]')), ('nothing', <int>[])]) {
      test('$what falls back to the copy', () async {
        await add('Navy Tee');
        await add('Red Scarf');
        await Future<void>.delayed(Duration.zero);
        Sync.restart();
        disk.memory!['account/guest.json'] = Uint8List.fromList(bytes);
        expect(await names(), ['Red Scarf', 'Navy Tee']);
        await add('Hat');
        expect((await names()).length, 3);
      });
    }

    test('both gone: starts empty instead of failing, and the account fills it', () async {
      server.add('Coat', id: 'c');
      await signedIn();
      Sync.restart();
      for (final name in ['account/$ann.json', 'account/$ann-copy.json']) {
        disk.memory![name] = Uint8List.fromList([1, 2, 3]);
      }
      expect((await db.getClothes()).single['name'], 'Coat');
    });

    test('real files: kept through a restart, with a half-written one lying about', () async {
      final folder = Directory.systemTemp.createTempSync('phone');
      final before = disk.storeFolder;
      disk.storeFolder = () async => folder;
      addTearDown(() {
        disk.storeFolder = before;
        folder.deleteSync(recursive: true);
      });
      Sync.restart();
      await add('Navy Tee', photo: jpg);
      final path = (await piece('Navy Tee'))['image_url'] as String;
      await Future.wait([for (var i = 0; i < 20; i++) add('Tee $i')]);
      Sync.restart();
      File('${folder.path}/store/account/guest.json.part').writeAsStringSync('{"ba');
      expect((await names()).length, 21);
      expect(await OwnPhotos.onPhone(path), jpg);
      File('${folder.path}/store/account/guest.json').writeAsStringSync('{"ba');
      Sync.restart();
      expect((await names()).length, 21); // from the copy
      await Sync.forgetAll();
      expect(folder.listSync(recursive: true).whereType<File>(), isEmpty);
      expect(await names(), isEmpty);
    });

    test('a phone with no room left says so and shows nothing as saved', () async {
      final full = Directory.systemTemp.createTempSync('full');
      File('${full.path}/store').writeAsStringSync('in the way'); // so no folder can be made
      final before = disk.storeFolder;
      disk.storeFolder = () async => full;
      addTearDown(() => disk.storeFolder = before);
      Sync.restart();
      await expectLater(add('Navy Tee'), throwsA(anything));
      expect(await names(), isEmpty);
    });
  });

  test('a slow network: saving goes on, and answers don’t undo later changes', () async {
    server.add('Coat', id: 'c');
    await signedIn();
    server.delay = const Duration(milliseconds: 400); // longer than a save waits
    final watch = Stopwatch()..start();
    await db.setFavorite('c', true);
    expect(watch.elapsedMilliseconds, lessThan(390));
    await add('Navy Tee');
    await rename(await piece('Navy Tee'), 'Navy Top');
    final fresh = db.getClothes(fresh: true); // answered after all of these
    await db.deleteCloth('c');
    await fresh;
    expect(await names(), ['Navy Top']);
    server.delay = Duration.zero;
    await Sync.finish();
    expect(there(), ['Navy Top']);
    expect(await names(), ['Navy Top']);
  });

  test('tries by itself: when the app opens, comes back, and after a while', () async {
    await signedIn();
    server.online = false;
    await add('Navy Tee');
    await reopen();
    DatabaseService.start();
    await until(() => Sync.state.value.failing);
    expect(there(), isEmpty);
    server.online = true;
    final binding = TestWidgetsFlutterBinding.instance;
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      binding.handleAppLifecycleStateChanged(s);
    }
    await until(() => there().isNotEmpty);

    server.online = false;
    await add('Red Scarf');
    server.online = true;
    final wait = Stopwatch()..start();
    while (there().length < 2 && wait.elapsed < const Duration(seconds: 6)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(there(), ['Navy Tee', 'Red Scarf']);
  });
}
