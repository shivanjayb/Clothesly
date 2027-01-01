import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/garment_reader.dart';
import 'package:shivanjay/services/garment_reader_queue.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/local_store_web.dart' as web;
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/own_photos.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';
import 'saved_forecast_test.dart' show forecastAnswer;

/// Whatever one file on the phone turns into, the app opens and the clothes
/// are there.
void main() {
  late FakeAccount server;
  final db = DatabaseService();
  final jpg = img.encodeJpg(img.Image(width: 8, height: 8));
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (_) async => 0); // off
    return FakeAccount.connect(() => server);
  });

  /// Everything a start of the app reads.
  Future<List<String>> open() async {
    Sync.restart();
    RecentLooks.reopen();
    DatabaseService.start();
    await DatabaseService.guestIsHere();
    final profile = await db.getProfile();
    StyleProfile.fromRow(profile);
    AboutYou.fromRow(profile);
    BodyModel.fromRow(profile);
    await db.getLooks();
    final scan = ScanQueue(reader: _NoReader());
    await scan.load();
    scan.dispose();
    (await RecentLooks.load()).daysSince('look', DateTime.now());
    try {
      await http.runWithClient(() => WeatherService().getLocalWeather('Oslo'), () => MockClient((_) async => throw http.ClientException('offline')));
    } on WeatherException {
      // said in words
    }
    await OutfitCatalog.refresh(_NoTables());
    final clothes = await db.getClothes();
    for (final c in clothes) {
      if (OwnPhotos.isOwn(c['image_url'] as String?)) await OwnPhotos.onPhone(c['image_url'] as String);
    }
    return [for (final c in clothes) c['name'] as String]..sort();
  }

  for (final signedIn in [true, false]) {
    test('every file, one at a time, ${signedIn ? 'signed in' : 'as a guest'}', () async {
      server = FakeAccount();
      if (signedIn) await FakeAccount.signIn();
      addTearDown(() => Supabase.instance.client.auth.signOut().onError((_, _) {}));
      await db.getClothes();
      await db.getLooks();
      await db.getProfile();
      await db.addCloth(name: 'Coat', category: 'Top - Casual', photo: jpg);
      server.online = false;
      await db.addCloth(name: 'Hat', category: 'Accessory - Casual');
      await db.saveLook(name: 'Monday', pieces: await db.getClothes());
      await db.saveModel({'figure': 'woman', 'skin': '#96674d', 'waist': 1.1});
      await LocalStore.write('scan/list', {
        'who': signedIn ? ann : null,
        'pieces': [{'id': 'p', 'type': 'T-shirt', 'style': 'Casual', 'kind': 't-shirt', 'colour': 'Navy', 'name': null, 'sure': 0.5, 'checked': false}],
        'photos': [{'id': 'q', 'problem': 'Too dark.'}],
      });
      for (final id in ['p', 'q']) {
        await LocalStore.writeBytes('scan/$id.jpg', jpg);
      }
      await LocalStore.write('photo_use', {'use': 'face', 'piece': null});
      await LocalStore.write('catalog-checked', 5);
      await LocalStore.write('recent-looks', {'look': [RecentLooks.dayOf(DateTime.now())]});
      await http.runWithClient(() => WeatherService().getLocalWeather('Oslo'),
          () => MockClient((r) async => http.Response(r.url.host == 'wttr.in' ? forecastAnswer(now: 10) : '{}', 200)));
      await pumpEventQueue();
      final whole = {...disk.memory!};
      expect(whole.keys, containsAll(['forecast.json', 'account/${signedIn ? ann : 'guest'}-copy.json', 'scan/list.json', 'recent-looks.json']));
      expect(await open(), ['Coat', 'Hat']);

      for (final name in whole.keys) {
        final bytes = whole[name]!;
        for (final (what, bad) in [
          ('gone', null),
          ('empty', Uint8List(0)),
          ('half of it', Uint8List.sublistView(bytes, 0, bytes.length ~/ 2)),
          ('zeros', Uint8List(bytes.length)),
          for (final other in ['null', '7', '"x"', '[]', '{}', '[{}]']) (other, utf8.encode(other)),
        ]) {
          disk.memory = {...whole, name: ?bad};
          if (bad == null) disk.memory!.remove(name);
          expect(await open().timeout(const Duration(seconds: 5)), ['Coat', 'Hat'], reason: '$name: $what');
        }
      }
    });
  }

  test('a browser also knows that it kept a document', () async {
    await web.writeText('account/guest', 'half of i');
    expect(await web.hasText('account/guest'), isTrue);
    await web.deleteText('account/guest');
    expect(await web.hasText('account/guest'), isFalse);
  });
}

class _NoReader implements GarmentReader {
  @override
  bool get supported => true;
  @override
  Future<List<FoundPiece>> read(Uint8List file) async => const [];
}

class _NoTables implements CatalogSource {
  @override
  Future<int?> version() async => null;
  @override
  Future<List<Map<String, dynamic>>> garments() async => const [];
  @override
  Future<List<Map<String, dynamic>>> outfits() async => const [];
}
