import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:shivanjay/screens/piece_screen.dart' show Closet;
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/own_photos.dart';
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
  Future<Map<String, dynamic>> piece(String name) async => (await db.clothesOnPhone()).singleWhere((c) => c['name'] == name);
  Future<void> add(String name, {Uint8List? photo}) => db.addCloth(name: name, category: 'Top - Casual', photo: photo);
  Future<void> rename(Map<String, dynamic> item, String name) =>
      db.updateCloth(item, name: name, category: item['category'] as String, weatherTags: const [], imageUrl: item['image_url'] as String?);
  Future<void> signedIn() async {
    await FakeAccount.signIn();
    await db.getClothes();
    await db.getLooks();
    await db.getProfile();
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  /// Puts the store on a real folder, each step [slow]er than the network.
  Directory realPhone({Duration slow = Duration.zero}) {
    final folder = Directory.systemTemp.createTempSync('phone');
    final before = disk.storeFolder;
    disk.storeFolder = () async {
      if (slow > Duration.zero) await Future<void>.delayed(slow);
      return folder;
    };
    addTearDown(() {
      disk.storeFolder = before;
      folder.deleteSync(recursive: true);
    });
    Sync.restart();
    return folder;
  }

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

  test('signing out on purpose is not being signed out', () async {
    realPhone();
    await signedIn();
    DatabaseService.start();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await AuthService().signOut();
    await Sync.current();
    expect(Sync.state.value.signedOut, isFalse);
  });

  test('a later edit survives when the phone stores slowly', () async {
    server.add('Coat', id: 'c');
    realPhone(slow: const Duration(milliseconds: 60));
    await signedIn();
    server.log.clear();
    unawaited(db.getClothes()); // something is under way
    final first = rename(await piece('Coat'), 'One');
    await until(() => server.changes.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final second = rename({...await piece('One')}, 'Two');
    await Future.wait([first, second]);
    await Sync.tryAgain();
    expect(await names(), ['Two']);
    expect(server.clothes.single['name'], 'Two');
  });

  test('two saves on a full phone: neither shows', () async {
    final full = Directory.systemTemp.createTempSync('full');
    File('${full.path}/store').writeAsStringSync('in the way');
    final before = disk.storeFolder;
    disk.storeFolder = () async => full;
    addTearDown(() => disk.storeFolder = before);
    Sync.restart();
    await Future.wait([for (final n in ['a', 'b', 'c']) expectLater(add(n), throwsA(anything))]);
    expect(await names(), isEmpty);
  });

  test('reading for someone who just left ends', () async {
    await FakeAccount.signIn();
    final me = await Sync.current();
    await FakeAccount.signIn(ben);
    await Sync.current();
    await expectLater(me.read('clothes').timeout(const Duration(seconds: 1)), throwsA(isA<StateError>()));
  });

  test('both phones offline: the later edit wins, not the later to connect', () async {
    final row = server.add('Coat', id: 'c');
    await signedIn();
    await offlineEdit(const Duration(hours: 1), () => rename({...row}, 'Mine, newer'));
    // The other phone made its edit before that, but was offline too and only connects now.
    final mine = (await LocalStore.read('account/$ann'))!;
    await _asAnotherPhone(() async {
      await signedIn();
      await offlineEdit(const Duration(hours: 3), () => rename({...row}, 'Theirs, older'));
      await Sync.tryAgain();
    });
    expect(row['name'], 'Theirs, older');
    await LocalStore.write('account/$ann', mine);
    await Sync.tryAgain();
    expect(row['name'], 'Mine, newer');
  });

  test('a refused edit does not hold back or take along other fields', () async {
    await signedIn();
    server.online = false;
    await db.updateProfile(fullName: 'Bad');
    server
      ..online = true
      ..refuse = (request, what) =>
          what == 'PATCH profiles' && request.body.contains('Bad') ? http.Response('{"code":"23514","message":"no"}', 400, request: request) : null;
    await Sync.tryAgain();
    expect(Sync.state.value.refused, 1);
    await db.updateProfile(location: 'Oslo');
    await Sync.finish();
    expect(server.profile()['location'], 'Oslo');
    await Sync.discardRefused();
    expect((await db.getProfile())!['location'], 'Oslo');
  });

  test('a photo that lost to a later one is not left behind', () async {
    final row = server.add('Coat', id: 'c');
    await signedIn();
    await offlineEdit(const Duration(hours: 2),
        () => db.updateCloth({...row}, name: 'Coat', category: 'Top - Casual', weatherTags: const [], photo: jpg));
    server.edit(row, {'image_url': 'https://x/1.jpg'}, at: DateTime.now().subtract(const Duration(hours: 1)));
    await Sync.tryAgain();
    expect(row['image_url'], 'https://x/1.jpg');
    expect(server.photos, isEmpty);
    expect(disk.memory!.keys.where((k) => k.startsWith('photos/')), isEmpty);
  });

  test('an own photo never keeps the credit of a library photo', () async {
    final row = server.add('Coat', id: 'c');
    await signedIn();
    server.online = false;
    await db.updateCloth({...row}, name: 'Coat', category: 'Top - Casual', weatherTags: const [], photo: jpg);
    server.edit(row, {'image_url': 'https://x/1.jpg', 'image_credit': 'Joe', 'image_source': 'https://x'});
    server.online = true;
    await Sync.tryAgain();
    expect(row['image_url'], startsWith(ann));
    expect((row['image_credit'], row['image_source']), (null, null));
  });

  test('a wardrobe that failed to load shows once the account is reached', () async {
    server.add('Coat', id: 'c');
    await FakeAccount.signIn();
    server.online = false;
    final closet = Closet();
    addTearDown(closet.dispose);
    await closet.load();
    expect(closet.loadError, isNotNull);
    server.online = true;
    await Sync.now();
    await until(() => closet.pieces.isNotEmpty);
    expect(closet.loadError, isNull);
  });

  test('a picture still loading at sign-out does not land on the phone', () async {
    final path = '$ann/x.jpg';
    server
      ..photos[path] = jpg
      ..add('Coat', id: 'c', photo: path);
    await signedIn();
    server.delay = const Duration(milliseconds: 80);
    final it = OwnPhotos.source(path);
    final shown = it.files!.getSingleFile(it.url).then<Object?>((f) => f, onError: (e) => e);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    server.online = false;
    await AuthService().signOut();
    await shown;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(disk.memory!.keys.where((k) => k.contains(ann)), isEmpty);
  });

  test('moving in that fails leaves no copies of photos', () async {
    await add('Navy Tee', photo: jpg);
    await signedIn();
    final me = await Sync.current();
    await me.pause();
    final keys = disk.memory!.keys.toSet();
    final broken = _Full(disk.memory!);
    disk.memory = broken;
    await expectLater(db.bringGuestStyle(), throwsA(anything));
    expect(disk.memory!.keys.toSet().difference(keys), isEmpty);
    broken.full = false;
    me.resume();
    await db.bringGuestStyle();
    await Sync.tryAgain();
    expect(server.photos.length, 1);
  });

  test('a guest with one favorite brings the whole wardrobe', () async {
    await add('Navy Tee');
    await add('Coat');
    await db.setFavorite((await piece('Coat'))['id'] as String, true);
    await FakeAccount.signIn();
    await db.bringGuestStyle();
    await Sync.finish();
    expect(Sync.state.value.refused, 0);
    expect(server.clothes.length, 2);
  });

  group('more than a thousand pieces and looks:', () {
    const many = 2345; // a page ends in the middle, and one of the server's own does too
    String id(int i) => i.toRadixString(16).padLeft(36, '0');
    void fill() {
      for (var i = 0; i < many; i++) {
        server.add('Piece $i', id: id(i));
        server.looks.add({'id': id(i), 'user_id': ann, 'name': 'Look $i', 'pieces': const <Object>[], 'created_at': '2026-12-01T10:00:00Z'});
      }
    }

    test('all of them show, newest first', () async {
      fill();
      await signedIn();
      expect(await names(), [for (var i = many - 1; i >= 0; i--) 'Piece $i']);
      expect({for (final l in await db.looksOnPhone()) l.name}.length, many);
      server.clothes.removeRange(500, many); // exactly one page
      await db.refresh();
      expect((await names()).length, 500);
    });

    test('a read that stops half way changes nothing', () async {
      fill();
      final own = '$ann/x.jpg';
      server.clothes.last['image_url'] = own;
      server.photos[own] = jpg;
      await FakeAccount.signIn();
      var reads = 0;
      server.refuse = (_, what) => what == 'GET clothes' && ++reads == 3 ? throw const SocketException('gone') : null;
      await expectLater(db.getClothes(), throwsA(anything)); // never "here are your first thousand"
      server.refuse = null;
      await db.getClothes(fresh: true);
      await OwnPhotos.bring(own);
      server.add('New', id: id(many));
      reads = 0;
      server.refuse = (_, what) => what == 'GET clothes' && ++reads == 3 ? http.Response('{"code":"57014","message":"timeout"}', 500) : null;
      await db.refresh();
      expect((await names()).length, many);
      expect(await OwnPhotos.isHere(own), isTrue);
    });

    test('nothing goes missing while another phone adds and deletes', () async {
      fill();
      await signedIn();
      var reads = 0;
      server.refuse = (_, what) {
        if (what == 'GET clothes' && ++reads == 2) server.clothes.removeRange(0, 40);
        if (what == 'GET clothes' && reads == 3) server.add('First of all', id: '0');
        return null;
      };
      await db.refresh();
      expect({...await names()}.containsAll([for (var i = 40; i < many; i++) 'Piece $i']), isTrue);
    });
  });

  group('a session that ends between two requests:', () {
    // The next request then goes out as nobody's, and nobody has any clothes.
    Future<void> soonOver() => Supabase.instance.client.auth.recoverSession(jsonEncode(FakeAccount.session(ann, left: const Duration(seconds: 32))));
    bool over() => Supabase.instance.client.auth.currentSession?.isExpired ?? true;

    test('an edit is not taken for one of a deleted piece', () async {
      server.add('Coat', id: 'c');
      await signedIn();
      server.online = false;
      await db.updateCloth(await piece('Coat'), name: 'Coat', category: 'Top - Casual', weatherTags: const [], imageUrl: 'https://x/1.jpg');
      server.online = true;
      await soonOver();
      server
        ..sessionEnded = true
        ..delay = const Duration(milliseconds: 2100) // the first answer comes when the session is just over
        ..refuse = (_, _) {
          server.delay = Duration.zero;
          return null;
        };
      await Sync.tryAgain();
      expect(server.clothes.single['image_url'], isNull);
      server
        ..sessionEnded = false
        ..refuse = null;
      await FakeAccount.signIn();
      expect((await piece('Coat'))['image_url'], 'https://x/1.jpg');
      await Sync.tryAgain();
      expect(server.clothes.single['image_url'], 'https://x/1.jpg');
    });

    test('an empty answer is not an empty wardrobe', () async {
      server.add('Coat', id: 'c');
      await signedIn();
      final me = await Sync.current();
      server
        ..sessionEnded = true
        ..refuse = (request, what) {
          if (what != 'GET clothes' || over()) return null;
          Supabase.instance.client.auth.signOut().ignore();
          return http.Response('[]', 200, request: request, headers: {'content-type': 'application/json'});
        };
      await me.read('clothes', fresh: true);
      expect(me.rows('clothes').map((r) => r['name']), ['Coat']);
    });
  });

  test('a guest’s clothes aren’t lost when they sign in and out at once', () async {
    addTearDown(Sync.restart); // or later tests would move guests in by themselves
    for (var wait = 0; wait < 160; wait += 8) {
      server = FakeAccount()..delay = const Duration(milliseconds: 4);
      realPhone(slow: const Duration(milliseconds: 4));
      DatabaseService.start();
      await add('Coat', photo: jpg);
      await add('Hat');
      await FakeAccount.signIn();
      db.bringGuestStyle().ignore();
      final left = await Sync.finish();
      expect(left.waiting + left.refused, 0);
      await Future<void>.delayed(Duration(milliseconds: wait)); // they read the question
      await AuthService().signOut();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect({...await names(), for (final c in server.clothes) c['name']}, {'Coat', 'Hat'}, reason: 'after $wait ms');
    }
  });

  test('a guest’s clothes stay on the phone when they sign out as these move in', () async {
    realPhone(slow: const Duration(milliseconds: 4));
    await add('Coat', photo: jpg);
    await FakeAccount.signIn();
    Future<void>? leaving;
    void leave() {
      if (Sync.opened?.id == ann && Sync.opened!.rows('clothes').isNotEmpty) leaving ??= AuthService().signOut();
    }

    Sync.changes.addListener(leave);
    await db.bringGuestStyle().onError((_, _) => false);
    Sync.changes.removeListener(leave);
    await leaving!;
    expect([...await names(), for (final c in server.clothes) c['name']], ['Coat']);
    expect(await OwnPhotos.onPhone((await piece('Coat'))['image_url'] as String), isNotNull);
  });

  test('a guest’s clothes go to one account when another signs in right after', () async {
    realPhone(slow: const Duration(milliseconds: 4));
    await add('Coat', photo: jpg);
    await FakeAccount.signIn();
    Future<void>? next;
    void other() { // the moment the first account's list has it
      if (Sync.opened?.id == ann && Sync.opened!.rows('clothes').isNotEmpty) next ??= FakeAccount.signIn(ben);
    }

    Sync.changes.addListener(other);
    await db.bringGuestStyle().onError((_, _) => false);
    Sync.changes.removeListener(other);
    await next!;
    for (final who in [ben, ann]) {
      await FakeAccount.signIn(who);
      await db.bringGuestStyle();
      await Sync.finish();
      await Sync.finish(); // photos nobody uses go last
    }
    expect(server.clothes.single['user_id'], ann);
    expect(server.photos.keys, [server.clothes.single['image_url']]);
  });

  for (final ended in [false, true]) {
    test('weeks offline, and the session ${ended ? 'can’t be renewed' : 'is renewed'}: nothing is lost', () async {
      final auth = Supabase.instance.client.auth;
      server
        ..add('Coat', id: 'c')
        ..add('Hat', id: 'h');
      await signedIn();
      server.online = false;
      await rename(await piece('Coat'), 'Blue coat');
      await add('Tee', photo: jpg);
      await db.deleteCloth('h');
      Sync.restart();
      // Opened again after its hour was long over, still offline.
      await auth.recoverSession(jsonEncode(FakeAccount.session(ann, left: const Duration(days: -40)))).then<void>((_) {}, onError: (_) {});
      if (auth.currentUser != null) expect((await names()).toSet(), {'Blue coat', 'Tee'});
      server
        ..online = true
        ..sessionEnded = ended;
      await db.getClothes().onError((_, _) => const []);
      await Sync.tryAgain().onError((_, _) {});
      if (ended) {
        expect({for (final c in server.clothes) c['name']}, {'Coat', 'Hat'});
        server.sessionEnded = false;
      }
      await FakeAccount.signIn();
      await db.getClothes();
      await Sync.tryAgain();
      expect((await names()).toSet(), {'Blue coat', 'Tee'});
      expect({for (final c in server.clothes) c['name']}, {'Blue coat', 'Tee'});
      expect(server.photos, hasLength(1));
    });
  }

  group('a phone whose clock was years', () {
    for (final (wrong, by) in [('behind', const Duration(days: 4000)), ('ahead', const Duration(days: -4000))]) {
      test('$wrong while it was offline still sends everything', () async {
        server.add('Coat', id: 'c', photo: '$ann/coat.jpg');
        server.add('Hat', id: 'h');
        server.photos['$ann/coat.jpg'] = jpg;
        await signedIn();
        await offlineEdit(by, () async {
          await rename(await piece('Coat'), 'Blue coat');
          await db.updateCloth(await piece('Hat'), name: 'Hat', category: 'Accessory - Casual', weatherTags: const [], photo: jpg);
          await add('Tee', photo: jpg);
          await db.saveModel({'hair': 'long'});
        });
        // Meanwhile on the other phone, which knows what day it is.
        server.edit(server.clothes.first, {'category': 'Outerwear - Formal'});
        await Sync.tryAgain();
        expect({for (final c in server.clothes) c['name']}, {'Blue coat', 'Hat', 'Tee'});
        expect(server.clothes.first['category'], 'Outerwear - Formal');
        expect(server.clothes[1]['category'], 'Accessory - Casual');
        expect(server.photos.keys.toSet(), {for (final c in server.clothes) c['image_url']});
        expect(server.profile()['model'], containsPair('hair', 'long'));
        expect(Sync.state.value.waiting + Sync.state.value.refused, 0);
        // The clock is right again, and its next edits count as new ones.
        for (final c in server.clothes) {
          for (final time in (c['edited_at'] as Map).values) {
            expect(DateTime.parse('$time').isAfter(DateTime.now().add(const Duration(minutes: 1))), isFalse);
          }
        }
        await rename(await piece('Blue coat'), 'Coat');
        expect(server.clothes.first['name'], 'Coat');
      });
    }

    test('ahead when the account began to fail doesn’t hold back the rest for years', () async {
      server.add('Coat', id: 'c');
      await signedIn();
      server.refuse = (request, what) => what == 'PATCH clothes' && request.body.contains('Broken') ? http.Response('{}', 500, request: request) : null;
      await rename(await piece('Coat'), 'Broken');
      final doc = (await LocalStore.read('account/$ann') as Map).cast<String, dynamic>();
      ((doc['queue'] as List).single as Map)
        ..['tries'] = 100
        ..['since'] = DateTime.now().add(const Duration(days: 4000)).toIso8601String();
      Sync.restart();
      await LocalStore.write('account/$ann', doc);
      await Sync.current();
      add('Tee').ignore();
      await until(() => server.clothes.any((c) => c['name'] == 'Tee'));
      expect(Sync.state.value.refused, 1);
    });
  });

  group('the photo of a deleted piece', () {
    Future<Map<String, dynamic>> deleted() async {
      await signedIn();
      await add('Coat', photo: jpg);
      final coat = await piece('Coat');
      await db.deleteCloth(coat['id'] as String);
      return coat;
    }

    test('still goes when the phone was full as Undo ended', () async {
      final coat = await deleted();
      final full = _Full(disk.memory!);
      disk.memory = full;
      await expectLater(OwnPhotos.delete(coat['image_url'] as String), throwsA(anything));
      Sync.restart();
      await Sync.current(); // full, also when the app opens again
      full.full = false;
      await add('Hat');
      Sync.restart();
      await Sync.tryAgain();
      expect(server.photos, isEmpty);
    });

    test('goes before they sign out', () async {
      await deleted();
      expect(server.photos, hasLength(1));
      await AuthService().signOut();
      expect(server.photos, isEmpty);
      await FakeAccount.signIn();
    });

    test('stays when another phone brought the piece back meanwhile', () async {
      final coat = await deleted(), url = coat['image_url'] as String;
      server.add('Coat', id: 'back', photo: url); // it had deleted the piece too, and pressed Undo
      await OwnPhotos.delete(url);
      await Sync.tryAgain();
      expect(server.photos.keys, [url]);
      expect(Sync.state.value.waiting, 0);
    });

    test('goes too when another phone deleted the piece before this one could take it off', () async {
      await signedIn();
      await add('Coat', photo: jpg);
      final coat = await piece('Coat');
      server.online = false;
      await db.updateCloth(coat, name: 'Coat', category: 'Top - Casual', weatherTags: const []);
      server
        ..online = true
        ..clothes.clear();
      await Sync.tryAgain();
      expect(server.photos, isEmpty);
    });

    test('goes when it was replaced offline first, and the answer gets lost', () async {
      await signedIn();
      await add('Coat', photo: jpg);
      final coat = await piece('Coat');
      server.online = false;
      await db.updateCloth(coat, name: 'Coat', category: 'Top - Casual', weatherTags: const [], photo: jpg);
      final now = await piece('Coat');
      await db.deleteCloth(now['id'] as String);
      await OwnPhotos.delete(now['image_url'] as String);
      server
        ..online = true
        ..refuse = (request, what) {
          if (what != 'DELETE clothes' || server.clothes.isEmpty) return null;
          server.clothes.clear();
          throw const SocketException('connection reset');
        };
      await Sync.tryAgain();
      await Sync.tryAgain();
      expect(server.clothes, isEmpty);
      expect(server.photos, isEmpty);
    });

    test('comes back with Undo, also when another phone deleted it from the account', () async {
      final coat = await deleted();
      server.photos.clear();
      await db.addCloth(name: 'Coat', category: 'Top - Casual', imageUrl: coat['image_url'] as String);
      await Sync.tryAgain();
      expect(server.photos.keys, [coat['image_url']]);
    });
  });

  group('closed between keeping a photo and its piece:', () {
    for (final guest in [true, false]) {
      test('the photo goes the next time, ${guest ? 'of a guest' : 'signed in'}', () async {
        if (!guest) await signedIn();
        await add('Coat', photo: jpg);
        await pumpEventQueue();
        final kept = (await piece('Coat'))['image_url'] as String, me = kept.split('/').first;
        await LocalStore.writeBytes('photos/$me/left.jpg', jpg);
        Sync.restart();
        await Sync.current();
        expect(disk.memory!.keys.where((k) => k.startsWith('photos/')), ['photos/$kept']);
        // With the list of pieces damaged, nobody knows whose photo it is.
        await LocalStore.writeBytes('photos/$me/other.jpg', jpg);
        disk.memory!['account/$me.json'] = Uint8List(3);
        Sync.restart();
        await Sync.current();
        expect(await OwnPhotos.isHere('$me/other.jpg'), isTrue);
      });
    }

    test('on a real disk', () async {
      final folder = realPhone();
      await add('Coat', photo: jpg);
      File('${folder.path}/store/photos/guest/left.jpg').writeAsBytesSync(jpg);
      File('${folder.path}/store/photos/guest/half.jpg.part').writeAsBytesSync([1]);
      Sync.restart();
      final kept = (await piece('Coat'))['image_url'] as String;
      expect([for (final f in Directory('${folder.path}/store/photos/guest').listSync()) f.uri.pathSegments.last], [kept.split('/').last]);
    });
  });

  test('closed while signing out: nothing old is sent again at the next sign-in', () async {
    await signedIn();
    server.online = false;
    await add('Coat');
    final old = disk.memory!['account/$ann.json']!;
    server.online = true;
    await Sync.tryAgain();
    disk.memory!['account/$ann-copy.json'] = old; // the copy can be one step behind
    server.clothes.clear(); // deleted on another phone
    final phone = disk.memory = _Closing(disk.memory!, 2);
    await AuthService().signOut().onError((_, _) {});
    Sync.restart();
    disk.memory = {...phone};
    await signedIn();
    await Sync.tryAgain();
    expect(server.clothes, isEmpty);
  });

  test('the forecast of where one person was is not for the next', () async {
    await FakeAccount.signIn();
    await Sync.current();
    await LocalStore.write('forecast', {'key': 'Oslo'});
    await FakeAccount.signIn(ben); // her session ended by itself
    await Sync.current();
    expect(await LocalStore.read('forecast'), isNull);
  });

  test('a photo another phone took of a piece deleted here goes too', () async {
    final row = server.add('Coat', id: 'c');
    await signedIn();
    server.photos['$ann/theirs.jpg'] = jpg;
    server.edit(row, {'image_url': '$ann/theirs.jpg'});
    await db.deleteCloth('c');
    await Sync.finish();
    expect(server.photos, isEmpty);
  });

  test('a photo another phone took goes when this phone takes a later one', () async {
    final row = server.add('Coat', id: 'c');
    await signedIn();
    final seen = {...row};
    server.photos['$ann/theirs.jpg'] = jpg;
    server.edit(row, {'image_url': '$ann/theirs.jpg'});
    await db.updateCloth(seen, name: 'Coat', category: 'Top - Casual', weatherTags: const [], photo: jpg);
    await Sync.finish();
    expect(server.photos.keys, [row['image_url']]);
  });

  test('a photo deleted on another phone leaves this one too', () async {
    final path = '$ann/x.jpg';
    server
      ..photos[path] = jpg
      ..add('Coat', id: 'c', photo: path);
    await signedIn();
    await OwnPhotos.bring(path);
    await until(() => disk.memory!.containsKey('photos/$path'));
    server
      ..clothes.clear()
      ..photos.clear();
    await db.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(disk.memory!.keys.where((k) => k.startsWith('photos/')), isEmpty);
  });

  test('an expired token said in storage words', () async {
    await signedIn();
    var refused = 0;
    server.refuse = (request, what) => what == 'POST photo' && refused++ == 0
        ? http.Response('{"statusCode":"403","error":"Unauthorized","message":"\\"exp\\" claim timestamp check failed"}', 400, request: request)
        : null;
    await add('Navy Tee', photo: jpg);
    await Sync.finish();
    expect(server.clothes.length, 1);
  });
}

/// Runs [body] on a phone of its own, and leaves an empty one.
Future<void> _asAnotherPhone(Future<void> Function() body) async {
  Sync.restart();
  disk.memory = {};
  await body();
  Sync.restart();
  disk.memory = {};
}

/// The phone's files, with no room for the account's own.
class _Full extends MapBase<String, Uint8List> {
  final Map<String, Uint8List> files;
  bool full = true;
  _Full(this.files);

  @override
  Uint8List? operator [](Object? key) => files[key];
  @override
  void operator []=(String key, Uint8List value) {
    if (full && key == 'account/$ann.json') throw const FileSystemException('no room');
    files[key] = value;
  }

  @override
  void clear() => files.clear();
  @override
  Iterable<String> get keys => files.keys;
  @override
  Uint8List? remove(Object? key) => files.remove(key);
}

/// A phone on which the app is closed after [left] deletions.
class _Closing extends MapBase<String, Uint8List> {
  final Map<String, Uint8List> all;
  int left;
  _Closing(this.all, this.left);

  @override
  Iterable<String> get keys => [...all.keys];
  @override
  Uint8List? operator [](Object? key) => all[key];
  @override
  void operator []=(String key, Uint8List value) => left > 0 ? all[key] = value : throw StateError('closed');
  @override
  Uint8List? remove(Object? key) => left-- > 0 ? all.remove(key) : throw StateError('closed');
  @override
  void clear() => throw UnsupportedError('');
}
