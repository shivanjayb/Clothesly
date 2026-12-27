import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';

/// The 3D model's settings on their way between phones and accounts.
void main() {
  late FakeAccount server;
  final db = DatabaseService();
  const calm = (waiting: 0, refused: 0, failing: false, signedOut: false);
  const warm = StyleProfile(depth: SkinDepth.brown, undertone: Undertone.warm, body: BodyShape.oval);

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

  Object? there([String who = ann]) => server.profile(who)['model'];
  Future<Object?> here() async => (await db.profileOnPhone())!['model'];
  Future<void> signedIn([String who = ann]) async {
    await FakeAccount.signIn(who);
    await db.refresh();
  }

  /// From another phone, [ago].
  void elsewhere(Map<String, dynamic> model, [Duration ago = Duration.zero]) =>
      server.edit(server.profile(), {'model': model}, at: DateTime.now().subtract(ago));

  /// What was saved without a connection, as if that was [ago].
  Future<void> offlineEdit(Duration ago, Future<void> Function() edits) async {
    server.online = false;
    await edits();
    final doc = (await LocalStore.read('account/$ann') as Map).cast<String, dynamic>();
    for (final change in doc['queue'] as List) {
      (change as Map)['at'] = DateTime.now().subtract(ago).toUtc().toIso8601String();
    }
    Sync.restart();
    await LocalStore.write('account/$ann', doc);
    server.online = true;
  }

  test('saved offline, through a restart, then sent', () async {
    await signedIn();
    server.online = false;
    await db.saveStyle(warm);
    await db.saveModel({'figure': 'woman', 'skin': '#96674d', 'waist': 1.2});
    await db.saveModel({'hair': 'none'});
    Sync.restart();
    await db.getProfile();
    expect(BodyModel.current.value.figure, Figure.woman);
    server.online = true;
    await Sync.tryAgain();
    expect(there(), {'figure': 'woman', 'skin': '#96674d', 'waist': 1.2, 'hair': 'none'});
    expect(server.profile()['skin_depth'], 'brown');
    expect(Sync.state.value, calm);
  });

  group('two phones:', () {
    test('hair here and a figure there are both kept', () async {
      elsewhere({'figure': 'man', 'hair': 'short'});
      await signedIn();
      elsewhere({'figure': 'woman', 'hair': 'short'});
      await db.saveModel({'hair': 'none'});
      expect(there(), {'figure': 'woman', 'hair': 'none'});
      expect(await here(), {'figure': 'woman', 'hair': 'none'});
      expect(BodyModel.current.value.figure, Figure.woman);
    });

    test('also when this one was offline, whichever was later', () async {
      for (final ago in const [Duration(hours: 1), Duration(hours: 3)]) {
        elsewhere({'figure': 'man', 'hair': 'short', 'skin': '#96674d'}, const Duration(hours: 9));
        await signedIn();
        await offlineEdit(const Duration(hours: 2), () => db.saveModel({'hair': 'none', 'skin': null}));
        elsewhere({'figure': 'woman', 'hair': 'short', 'skin': '#96674d'}, ago);
        await Sync.tryAgain();
        expect(there(), {'figure': 'woman', 'hair': 'none'});
      }
    });

    test('for one setting the later one wins', () async {
      elsewhere({'figure': 'man', 'hair': 'short'}, const Duration(hours: 9));
      await signedIn();
      await offlineEdit(const Duration(hours: 2), () => db.saveModel({'hair': 'none', 'size': 0.5}));
      elsewhere({'figure': 'man', 'hair': 'long'}, const Duration(hours: 1));
      await Sync.tryAgain();
      expect(there(), {'figure': 'man', 'hair': 'long', 'size': 0.5});
      await offlineEdit(const Duration(hours: 2), () => db.saveModel({'hair': 'none'}));
      elsewhere({'figure': 'man', 'hair': 'bun', 'size': 0.5}, const Duration(hours: 3));
      await Sync.tryAgain();
      expect(there(), {'figure': 'man', 'hair': 'none', 'size': 0.5});
    });

    test('several saves offline count as one', () async {
      elsewhere({'figure': 'man', 'hair': 'short'});
      await signedIn();
      server.online = false;
      await db.saveModel({'hair': 'none'});
      await db.saveModel({'size': 0.5});
      elsewhere({'figure': 'woman', 'hair': 'short'});
      server.online = true;
      await Sync.tryAgain();
      expect(there(), {'figure': 'woman', 'hair': 'none', 'size': 0.5});
    });

    test('closed just after a save: an older one never comes back with the next', () async {
      elsewhere({'figure': 'man'});
      await signedIn();
      server.online = false;
      final queue = <Object?>[];
      Map<String, dynamic>? doc;
      for (final hair in ['short', 'none']) {
        await db.saveModel({'hair': hair});
        doc = (await LocalStore.read('account/$ann') as Map).cast<String, dynamic>();
        queue.add((doc['queue'] as List).last);
      }
      Sync.restart(); // before the first was taken off the list on the disk
      await LocalStore.write('account/$ann', {...doc!, 'queue': queue});
      await db.saveModel({'size': 0.5});
      server.online = true;
      await Sync.tryAgain();
      expect(there(), {'figure': 'man', 'hair': 'none', 'size': 0.5});
    });

    test('saved while the one before is on its way', () async {
      elsewhere({'figure': 'man'});
      await signedIn();
      elsewhere({'figure': 'man', 'size': 0.5});
      server.gate = Completer();
      final first = db.saveModel({'hair': 'none'});
      await first; // stopped waiting
      final second = db.saveModel({'hair_color': '#111111'});
      server.gate!.complete();
      await second;
      await Sync.tryAgain();
      expect(there(), {'figure': 'man', 'size': 0.5, 'hair': 'none', 'hair_color': '#111111'});
    });
  });

  group('before the account was ever read,', () {
    test('a save adds to what it has', () async {
      elsewhere({'figure': 'woman', 'hair': 'none'});
      await FakeAccount.signIn();
      server.online = false;
      await db.saveStyle(warm);
      await db.saveModel({'skin': '#96674d'});
      server.online = true;
      await Sync.tryAgain();
      expect(there(), {'figure': 'woman', 'hair': 'none', 'skin': '#96674d'});
      expect(await here(), there());
    });

    test('a new style still takes the old photo’s skin away', () async {
      elsewhere({'figure': 'woman', 'skin': '#ffffff', 'waist': 1.3});
      await FakeAccount.signIn();
      server.delay = const Duration(milliseconds: 40);
      await db.saveStyle(warm); // while it is being read for the first time
      server.delay = Duration.zero;
      await Sync.tryAgain();
      expect(there(), {'figure': 'woman'});
    });

    test('a model saved with no connection is kept', () async {
      await FakeAccount.signIn();
      server.online = false;
      await db.saveModel({'figure': 'woman'});
      server.online = true;
      await Sync.tryAgain();
      expect(there(), {'figure': 'woman'});
    });
  });

  group('a database without the column:', () {
    setUp(() => server.hasModel = false);

    test('a lost connection half way doesn’t get the rest refused', () async {
      await signedIn();
      await db.saveModel({'figure': 'man', 'skin': '#96674d'});
      var patches = 0;
      server.refuse = (request, what) {
        if (what == 'PATCH profiles' && ++patches == 2) throw http.ClientException('connection reset');
        return null;
      };
      await db.saveStyle(warm); // words and model together
      server.refuse = null;
      await Sync.tryAgain();
      expect(Sync.state.value, calm);
      expect(server.profile()['skin_depth'], 'brown');
      expect(await here(), {'figure': 'man'});
    });

    test('it arrives while a save waits', () async {
      await signedIn();
      await db.saveModel({'figure': 'man'});
      server.online = false;
      await db.saveModel({'hair': 'none'});
      server
        ..online = true
        ..hasModel = true
        ..profile()['model'] = null;
      await Sync.tryAgain();
      await Sync.tryAgain();
      expect(there(), {'figure': 'man', 'hair': 'none'});
      expect(Sync.state.value, calm);
    });

    test('it arrives, and another phone was first', () async {
      await signedIn();
      await db.saveModel({'figure': 'man'});
      server.hasModel = true;
      elsewhere({'figure': 'woman'});
      await db.refresh();
      expect(await here(), {'figure': 'woman'});
      expect((await db.profileOnPhone())!.containsKey('model_only_here'), isFalse);
      await db.saveModel({'hair': 'none'});
      expect(there(), {'figure': 'woman', 'hair': 'none'});
    });

    test('the next person never gets it', () async {
      await signedIn();
      await db.saveModel({'figure': 'man'});
      await AuthService().signOut();
      server.hasModel = true;
      for (final who in [ben, ann]) {
        server.profile(who)['model'] = null;
        await signedIn(who);
        await Sync.finish();
        expect(there(who), isNull);
        expect(BodyModel.current.value, const BodyModel());
        await AuthService().signOut();
      }
    });
  });

  test('refused later: shown once, and discarding brings the old one back', () async {
    elsewhere({'figure': 'woman'});
    await signedIn();
    server.online = false;
    await db.saveModel({'figure': 'man'});
    server
      ..online = true
      ..refuse = (request, what) => what == 'PATCH profiles' ? http.Response('{"code":"23514","message":"check"}', 400, request: request) : null;
    await Sync.tryAgain();
    expect(Sync.state.value.refused, 1);
    expect(await Sync.refusedNames(), [Sync.settings]);
    await Sync.discardRefused();
    await pumpEventQueue();
    expect(BodyModel.current.value.figure, Figure.woman);
    expect(Sync.state.value.refused, 0);
  });

  test('signing out while a save is out: nothing comes back', () async {
    await signedIn();
    server.gate = Completer();
    final saving = db.saveModel({'figure': 'woman'}).onError((_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final leaving = AuthService().signOut();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    server.gate!.complete();
    server.gate = null;
    await Future.wait([saving, leaving]);
    await pumpEventQueue();
    expect(BodyModel.current.value, const BodyModel());
    expect(await LocalStore.read('account/$ann'), isNull);
    expect(await LocalStore.read('account/last'), isNull);
    expect(await db.profileOnPhone(), {'id': 'guest'});
  });

  test('a guest’s model never covers what another phone gave the account meanwhile', () async {
    await signedIn();
    await Supabase.instance.client.auth.signOut(); // ended by itself, so the copy stays
    await db.saveModel({'figure': 'man'});
    elsewhere({'figure': 'woman'});
    await FakeAccount.signIn();
    await db.bringGuestStyle();
    await Sync.tryAgain();
    expect(there(), {'figure': 'woman'});
  });

  testWidgets('asking for the profile while a screen is being built moves nothing under it', (tester) async {
    await tester.runAsync(() async {
      await signedIn();
      await db.saveModel({'figure': 'woman'});
      BodyModel.current.value = const BodyModel();
      await FakeAccount.signIn(ben); // and nobody asked anything since
    });
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Column(children: [
        ValueListenableBuilder(valueListenable: BodyModel.current, builder: (_, m, _) => Text(m.figure.name)),
        ValueListenableBuilder(valueListenable: Sync.state, builder: (_, s, _) => Text('$s')),
        ValueListenableBuilder(valueListenable: Sync.changes, builder: (_, n, _) => Text('$n')),
        Builder(builder: (_) {
          db.getProfile().ignore();
          return const SizedBox();
        }),
      ]),
    ));
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
