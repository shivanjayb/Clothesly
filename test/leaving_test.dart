import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/garment_reader_queue.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';

/// What is left on the phone when someone signs out, deletes their account or
/// deletes everything here; and what a guest finds again.
void main() {
  late FakeAccount server;
  final db = DatabaseService();
  final jpg = img.encodeJpg(img.Image(width: 8, height: 8));
  final today = DateTime.now(), yesterday = today.subtract(const Duration(days: 1));
  final phone = <String>[]; // what the reminder's own code was asked

  setUpAll(() => FakeAccount.connect(() => server));
  setUp(() {
    server = FakeAccount();
    phone.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('clothesly/reminder'), (call) async => phone.add(call.method));
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await Supabase.instance.client.auth.signOut().onError((_, _) {});
  });

  /// Something from every part that keeps anything on the phone.
  Future<RecentLooks> live() async {
    final who = Supabase.instance.client.auth.currentUser?.id;
    await db.addCloth(name: 'Navy Tee', category: 'Top - Casual', photo: jpg);
    await db.saveModel({'figure': 'woman'});
    await LocalStore.write('scan/list', {
      'who': who,
      'pieces': [{'id': 'p', 'type': 'T-shirt', 'style': 'Casual', 'kind': 't-shirt'}],
      'photos': <Object>[],
    });
    await LocalStore.writeBytes('scan/p.jpg', jpg);
    await LocalStore.write('photo_use', {'use': 'face', 'piece': null});
    await LocalStore.write('forecast', {'key': 'Oslo'});
    await DatabaseService.browse();
    await LocalStore.write('catalog', {'version': 2}); // nobody's
    final recent = await RecentLooks.load()..saw('look', yesterday);
    await pumpEventQueue();
    return recent;
  }

  Future<void> nothingLeft(RecentLooks onToday) async {
    await pumpEventQueue();
    expect(disk.memory!.keys, ['catalog.json']);
    expect(phone, contains('turnOff'));
    // Today may still be open with the one it had: it goes on, from nothing.
    expect(onToday.daysSince('look', today), isNull);
    onToday.saw('new', today);
    await pumpEventQueue();
    expect((await LocalStore.read('recent-looks') as Map).keys, ['new']);
    expect((await RecentLooks.load()).daysSince('look', today), isNull);
    expect((await RecentLooks.load()).today('new', today), isTrue);
  }

  test('signing out', () async {
    await FakeAccount.signIn();
    final recent = await live();
    await AuthService().signOut();
    await nothingLeft(recent);
  });

  test('deleting the account', () async {
    await FakeAccount.signIn();
    final recent = await live();
    await AuthService().deleteAccount();
    await nothingLeft(recent);
    expect(jsonEncode([server.tables, server.photos]), isNot(contains(ann)));
  });

  test('an account that couldn’t be deleted keeps everything', () async {
    await FakeAccount.signIn();
    await live();
    final before = disk.memory!.keys.toSet();
    server.online = false;
    await expectLater(AuthService().deleteAccount(), throwsA(anything));
    server.online = true;
    expect(disk.memory!.keys.toSet(), before);
    expect(phone, isEmpty);
  });

  test('a guest deleting everything on the phone', () async {
    final recent = await live();
    await AuthService.forgetPhone();
    await nothingLeft(recent);
    expect(await DatabaseService.guestIsHere(), isFalse);
  });

  test('looks still being read when someone leaves are forgotten too', () async {
    (await RecentLooks.load()).saw('look', yesterday);
    await pumpEventQueue();
    RecentLooks.reopen();
    final reading = RecentLooks.load();
    final gone = RecentLooks.forget();
    expect((await reading).daysSince('look', today), isNull);
    await gone;
    expect(await LocalStore.read('recent-looks'), isNull);
  });

  test('the next person doesn’t get the looks of someone whose session ended by itself', () async {
    await FakeAccount.signIn();
    final recent = await live();
    await FakeAccount.signIn(ben);
    await Sync.current();
    expect(recent.daysSince('look', today), isNull);
    expect(await LocalStore.read('recent-looks'), isNull);
  });

  group('a guest finds again after a restart', () {
    test('everything', () async {
      await live();
      Sync.restart();
      RecentLooks.reopen();
      expect(await DatabaseService.guestIsHere(), isTrue);
      expect((await db.getClothes()).single['name'], 'Navy Tee');
      expect((await db.getProfile())!['model'], {'figure': 'woman'});
      expect(await ScanQueue.waiting(), 1);
      expect((await RecentLooks.load()).daysSince('look', today), 1);
      expect(await LocalStore.read('forecast'), isNotNull);
      expect(phone, isEmpty);
    });

    test('a first scan that isn’t added yet, instead of the sign-in page', () async {
      expect(await DatabaseService.guestIsHere(), isFalse);
      await LocalStore.write('scan/list', {'who': null, 'pieces': <Object>[], 'photos': [{'id': 'p'}]});
      expect(await DatabaseService.guestIsHere(), isTrue);
    });

    test('Today, when they chose to browse and kept nothing yet', () async {
      await DatabaseService.browse();
      expect(await DatabaseService.guestIsHere(), isTrue);
    });

    test('the photo they were taking when Android closed the app', () async {
      await LocalStore.write('photo_use', {'use': 'scan', 'piece': null});
      expect(await DatabaseService.guestIsHere(), isTrue);
    });
  });

  test('what a guest was shown stays with them when they sign in', () async {
    final recent = await live();
    await FakeAccount.signIn();
    await db.bringGuestStyle();
    expect(recent.daysSince('look', today), 1);
    expect(await ScanQueue.waiting(), 1);
    expect(phone, isEmpty);
  });
}
