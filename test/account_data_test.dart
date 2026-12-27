import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store_io.dart' show storeFolder;
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A database with one profile and one piece of clothing in it.
class _Server {
  Map<String, dynamic>? profile = {'id': 'me', 'full_name': 'Account Name', 'gender': null};
  final clothes = <Map<String, dynamic>>[
    {'id': 'a', 'name': 'White Shirt', 'category': 'Top - Casual', 'favorite': true},
    {'id': 'b', 'name': 'Jeans', 'category': 'Pants - Casual'}, // saved before favorites existed
  ];
  final looks = <Map<String, dynamic>>[];
  bool hasModels = true; // the column for the 3D model has been added
  Completer<void>? slowly; // reading the profile answers once this is done
  var asked = Completer<void>(); // done when that was asked

  Future<http.Response> answer(http.Request request) async {
    http.Response json(Object? body, [int status = 200]) =>
        http.Response(jsonEncode(body), status, request: request, headers: {'content-type': 'application/json'});
    final body = request.body.isEmpty ? null : jsonDecode(request.body);
    final id = request.url.queryParameters['id']?.replaceFirst('eq.', '');
    switch ((request.method, request.url.pathSegments.last)) {
      case ('GET', 'profiles'):
        final answer = json([?profile]);
        if (slowly case final wait?) {
          asked.complete();
          await wait.future;
        }
        return answer;
      case ('PATCH', 'profiles'):
        if (!hasModels && (body as Map).containsKey('model')) {
          return json({'code': 'PGRST204', 'message': "Could not find the 'model' column of 'profiles' in the schema cache"}, 400);
        }
        if (profile == null) return json([]);
        profile!.addAll((body as Map).cast());
        return json([{'id': 'me'}]);
      case ('GET', 'clothes'):
        return json(clothes);
      case ('PATCH', 'clothes'):
        final hit = clothes.where((c) => c['id'] == id).toList();
        for (final c in hit) {
          c.addAll((body as Map).cast());
        }
        return json([for (final c in hit) {'id': c['id']}]);
      case ('POST', 'saved_looks'):
        looks.insert(0, {'id': 'look${looks.length}', 'created_at': '2026-12-26T10:00:00+00:00', ...(body as Map).cast()});
        return request.headers['accept']!.contains('object') ? json(looks.first, 201) : json([looks.first], 201);
      case ('GET', 'saved_looks'):
        return json(looks);
      case ('DELETE', 'saved_looks'):
        final gone = looks.where((l) => l['id'] == id).toList();
        looks.removeWhere(gone.contains);
        return json([for (final l in gone) {'id': l['id']}]);
    }
    return http.Response('', 204, request: request); // signing out
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  final db = DatabaseService();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    return Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      httpClient: MockClient((request) => server.answer(request)),
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });

  Future<void> signIn([String id = 'me']) async {
    final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': id, 'exp': expires})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': expires, //
      'user': {
        'id': id, 'aud': 'authenticated', 'email': 'me@example.com', 'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
      },
    }));
  }

  setUp(() => server = _Server());
  tearDown(() => Supabase.instance.client.auth.signOut());

  const details = AboutYou(name: 'Guest Name', age: 30, gender: Gender.woman, job: 'Teacher', heightCm: 165);

  test('details are saved and read back, and clearing works', () async {
    await signIn();
    await db.saveAbout(details);
    expect((await db.getAbout()).toRow(), details.toRow());
    expect(server.profile!['birth_year'], DateTime.now().year - 30);
    await db.saveAbout(const AboutYou());
    expect((await db.getAbout()).isEmpty, isTrue);
  });

  test('the clothes suggested follow a gender given later, but not over their own choice', () async {
    Future<Wears> after(Wears chosen, {Gender? from, required Gender to}) async {
      server = _Server();
      await Sync.forgetAll();
      await signIn();
      await db.getProfile();
      await db.saveAbout(AboutYou(gender: from));
      await db.saveStyle(StyleProfile(body: BodyShape.oval, wears: chosen));
      await db.saveAbout(AboutYou(gender: to));
      return (await db.getStyle())!.wears;
    }

    expect(await after(Wears.both, to: Gender.woman), Wears.womenswear);
    expect(await after(Wears.womenswear, from: Gender.woman, to: Gender.man), Wears.menswear);
    expect(await after(Wears.menswear, from: Gender.woman, to: Gender.nonbinary), Wears.menswear);
    expect(await after(Wears.both, from: Gender.woman, to: Gender.woman), Wears.both);
  });

  test('a save that stored nothing throws', () async {
    await signIn();
    server.profile = null;
    await expectLater(db.saveAbout(details), throwsStateError);
    await expectLater(db.setFavorite('gone', true), throwsStateError);
    await expectLater(db.deleteLook('gone'), throwsStateError);
  });

  test("a guest's style and details move in without replacing the account's own", () async {
    await db.saveAbout(details);
    await db.saveStyle(const StyleProfile(body: BodyShape.oval));
    expect((await db.getAbout()).job, 'Teacher');
    await signIn();
    expect(await db.bringGuestStyle(), isTrue);
    final about = await db.getAbout();
    expect((about.name, about.gender, about.job, about.age), ('Account Name', Gender.woman, 'Teacher', 30));
    expect((await db.getStyle())!.body, BodyShape.oval);
    // And they don't follow the next person who signs in on this phone.
    await Supabase.instance.client.auth.signOut();
    expect((await db.getAbout()).isEmpty, isTrue);
  });

  test('details move in even when the account already has a style', () async {
    await db.saveAbout(details);
    await signIn();
    server.profile!.addAll(const StyleProfile(body: BodyShape.rectangle, wears: Wears.menswear).toRow());
    expect(await db.bringGuestStyle(), isTrue);
    expect((await db.getStyle())!.body, BodyShape.rectangle);
    expect((await db.getAbout()).job, 'Teacher');
  });

  group('the 3D model', () {
    late Directory folder;
    setUp(() async {
      await Sync.forgetAll();
      folder = Directory.systemTemp.createTempSync('models');
      storeFolder = () async => folder;
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test('is saved with the profile, and every screen’s model follows', () async {
      await signIn();
      await db.saveModel({'figure': 'woman', 'size': 0.5});
      await db.saveModel({'skin': '#96674d'});
      expect(server.profile!['model'], {'figure': 'woman', 'size': 0.5, 'skin': '#96674d'});
      expect(BodyModel.current.value, const BodyModel(figure: Figure.woman, size: 0.5, skin: Color(0xFF96674D)));
      BodyModel.current.value = const BodyModel();
      await db.getProfile();
      expect(BodyModel.current.value.figure, Figure.woman);
    });

    test('stays on the phone while the database has no place for it', () async {
      server.hasModels = false;
      await signIn();
      await db.saveModel({'figure': 'man'});
      expect(server.profile!.containsKey('model'), isFalse);
      BodyModel.current.value = const BodyModel();
      await db.getProfile();
      expect(BodyModel.current.value.figure, Figure.man);
      // Once there is a place, the next save moves it there.
      server.hasModels = true;
      await db.saveModel({'hair': 'none'});
      expect(server.profile!['model'], {'figure': 'man', 'hair': 'none'});
    });

    test('goes to the account by itself once the database has a place for it', () async {
      server.hasModels = false;
      await signIn();
      await db.saveStyle(const StyleProfile(body: BodyShape.oval));
      await db.saveModel({'figure': 'man'});
      expect(Sync.state.value, (waiting: 0, refused: 0, failing: false, signedOut: false)); // nothing for them to worry about
      server.hasModels = true;
      server.profile!['model'] = null;
      await db.getProfile(fresh: true);
      expect(BodyModel.current.value.figure, Figure.man);
      await Sync.finish();
      expect(server.profile!['model'], {'figure': 'man'});
      await db.getProfile(fresh: true);
      expect((await db.getProfile())!.containsKey('model_only_here'), isFalse);
    });

    test('what a photo said goes when they say otherwise, or forget it', () async {
      await signIn();
      const style = StyleProfile(depth: SkinDepth.brown, undertone: Undertone.warm, body: BodyShape.oval);
      await db.saveStyle(style);
      await db.saveModel({'figure': 'woman', 'skin': '#96674d', 'shoulders': 1.0, 'waist': 1.2, 'hips': 1.0});
      await db.saveStyle(style); // nothing new
      expect((server.profile!['model'] as Map).length, 5);
      await db.saveStyle(const StyleProfile(depth: SkinDepth.brown, undertone: Undertone.warm, body: BodyShape.triangle));
      expect(server.profile!['model'], {'figure': 'woman', 'skin': '#96674d'});
      await db.saveStyle(null);
      expect(server.profile!['model'], {'figure': 'woman'});
    });

    test('moves in with a guest, but never over the account’s own', () async {
      await db.saveModel({'figure': 'man'});
      expect(BodyModel.current.value.figure, Figure.man);
      await signIn();
      await db.bringGuestStyle();
      expect(server.profile!['model'], {'figure': 'man'});
      await Supabase.instance.client.auth.signOut();
      await db.getProfile();
      expect(BodyModel.current.value, const BodyModel()); // not the last person's
      await db.saveModel({'figure': 'woman'});
      await signIn();
      await db.bringGuestStyle();
      expect(server.profile!['model'], {'figure': 'man'});
    });

    test('a guest’s skin and sizes never replace what the account says of them', () async {
      await db.saveStyle(const StyleProfile(depth: SkinDepth.deep, undertone: Undertone.warm, body: BodyShape.oval));
      await db.saveModel({'figure': 'man', 'skin': '#563e2a', 'shoulders': 1.0, 'waist': 1.3, 'hips': 1.0});
      await signIn();
      const own = StyleProfile(depth: SkinDepth.light, undertone: Undertone.cool, body: BodyShape.triangle);
      server.profile!.addAll(own.toRow());
      await db.bringGuestStyle();
      expect(server.profile!['model'], {'figure': 'man'});
      expect((await db.getStyle())!.skin, isNull);
      expect(BodyModel.current.value.proportions, Proportions.of(BodyShape.triangle));
    });

    test('an answer that comes after someone left is not shown to the next person', () async {
      await signIn();
      server.profile!['model'] = {'figure': 'woman', 'skin': '#563e2a'};
      server.slowly = Completer();
      final late = db.getProfile();
      await server.asked.future;
      final left = expectLater(late, throwsStateError);
      await Supabase.instance.client.auth.signOut();
      await db.getProfile();
      server.slowly!.complete();
      await left;
      expect(BodyModel.current.value, const BodyModel());
      await db.saveModel({'hair': 'none'});
      expect((await db.getProfile())!['model'], {'hair': 'none'});
    });

    test('nobody sees the last person’s model while their own can’t be read', () async {
      await signIn();
      await db.saveModel({'figure': 'woman', 'size': 1.0});
      await Supabase.instance.client.auth.signOut();
      await signIn('you');
      server.slowly = Completer();
      final failing = db.getProfile();
      await pumpEventQueue();
      expect(BodyModel.current.value, const BodyModel());
      await server.asked.future;
      server.slowly!.completeError(const SocketException('offline'));
      await expectLater(failing, throwsA(anything));
      expect(BodyModel.current.value, const BodyModel());
    });

    test('a slow, older answer doesn’t undo what was just saved', () async {
      await signIn();
      await db.getProfile();
      final slowly = server.slowly = Completer();
      final old = db.getProfile(fresh: true);
      await server.asked.future;
      server.slowly = null;
      await db.saveModel({'figure': 'man'});
      slowly.complete();
      await old;
      expect(BodyModel.current.value.figure, Figure.man);
    });

    test('a save that failed is not claimed', () async {
      await signIn();
      server.profile = null;
      await expectLater(db.saveModel({'figure': 'man'}), throwsStateError);
    });
  });

  test('every piece says whether it is a favorite', () async {
    await signIn();
    expect((await db.getClothes()).map((c) => c['favorite']), [true, false]);
    await db.setFavorite('b', true);
    expect((await db.getClothes()).map((c) => c['favorite']), [true, true]);
  });

  test('a look keeps its own copy of each piece', () async {
    await signIn();
    final saved = await db.saveLook(name: ' Monday ', occasion: 'office', pieces: await db.getClothes());
    expect((saved.name, saved.occasion, saved.pieces.length), ('Monday', 'office', 2));
    expect(saved.pieces.first.keys, ['id', 'name', 'category', 'image_url', 'image_credit', 'image_source']);
    expect((await db.getLooks()).single.id, saved.id);
    await db.deleteLook(saved.id);
    expect(await db.getLooks(), isEmpty);
  });

  test('guests keep looks too, by the same rules', () async {
    expect(await db.getLooks(), isEmpty);
    await expectLater(db.saveLook(name: 'x', pieces: const []), throwsArgumentError);
    await expectLater(db.setFavorite('a', true), throwsStateError);
    await expectLater(db.deleteLook('a'), throwsStateError);
    await db.addCloth(name: 'Navy Tee', category: 'T-shirt - Casual');
    await db.saveLook(name: 'x', pieces: await db.getClothes());
    expect((await db.getLooks()).single.pieces.single['name'], 'Navy Tee');
    expect(server.looks, isEmpty);
  });
}
