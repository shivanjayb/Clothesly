import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/own_photos.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';

/// Two phones, two accounts and a bad day: random changes, lost connections
/// and answers, full disks, the app closed at any write, people signing in and
/// out, and the newest migrations arriving in the middle. In the end nothing
/// may be lost, doubled, or shown to someone else.
///
/// `SEED=17 flutter test test/two_phones_test.dart` plays one of them and
/// prints what happened; `SEEDS=500` plays more.
void main() {
  _Net server = _Net();
  setUpAll(() => FakeAccount.connect(() => server));
  final one = int.tryParse(Platform.environment['SEED'] ?? ''), many = int.tryParse(Platform.environment['SEEDS'] ?? '') ?? 60;
  final from = one ?? int.tryParse(Platform.environment['FROM'] ?? '') ?? 0;
  for (var seed = from; seed < from + (one == null ? many : 1); seed++) {
    test('a bad day, number $seed', () async {
      final day = _Day(seed, server = _Net());
      try {
        await day.play();
      } catch (_) {
        printOnFailure(day.log.join('\n'));
        rethrow;
      }
      if (one != null) printOnFailure('');
    });
  }
}

/// What a phone keeps. It can be full, and the app can be closed at any write.
class _Disk extends MapBase<String, Uint8List> {
  final Map<String, Uint8List> _files;
  _Disk([Map<String, Uint8List>? files]) : _files = {...?files};
  int? writesLeft; // until the app is closed
  bool full = false;
  bool get dead => writesLeft == -1;

  void _write() {
    if (writesLeft == 0) writesLeft = -1;
    if (dead) throw StateError('the app was closed');
    if (writesLeft case final left?) writesLeft = left - 1;
  }

  @override
  void operator []=(String key, Uint8List value) {
    _write();
    if (full) throw const FileSystemException('No space left on device');
    _files[key] = value;
  }

  @override
  Uint8List? remove(Object? key) {
    if (!_files.containsKey(key)) return null;
    _write();
    return _files.remove(key);
  }

  @override
  void clear() => throw UnsupportedError('');
  @override
  Uint8List? operator [](Object? key) => _files[key];
  @override
  Iterable<String> get keys => [..._files.keys];
}

/// The account, which an app that was closed hears nothing more from.
class _Net extends FakeAccount {
  final notes = <String>[];
  int run = 0; // goes up each time an app is opened
  bool Function() dead = () => false;
  bool closing = false; // what the app that was closed was still about to ask

  /// Photos that stay until the account is deleted, because the answer that names
  /// them got lost: another phone gave them to a piece, and this phone, not knowing
  /// of them, replaced them or deleted the piece. Or this phone took them off a
  /// piece, and another deleted it before this one could ask again.
  final unheard = <String>{};
  final takenOff = <String, Set<String>>{}; // from which piece
  bool Function(String photo) knows = (_) => true;

  @override
  Future<http.Response> answer(http.Request request) async {
    final mine = run;
    if (closing || dead()) throw const SocketException('closed');
    final storage = request.url.path.contains('/storage/');
    final it = '     ${request.method} ${request.url.pathSegments.last} ${request.url.queryParameters['id'] ?? ''} ${storage && request.method == 'POST' ? '' : request.body}';
    final id = request.url.queryParameters['id'];
    if (request.method == 'DELETE') unheard.addAll(takenOff.remove(id) ?? const {});
    final before = {
      if (request.url.pathSegments.last == 'clothes' && request.method != 'GET')
        for (final c in clothes)
          if (id == 'eq.${c['id']}') ?c['image_url'] as String?,
    };
    final unknown = {...before}..removeWhere(knows);
    bool heard = false;
    try {
      final reply = await super.answer(request);
      heard = !dead() && run == mine;
      if (request.method != 'GET') notes.add('$it: ${reply.statusCode}');
      if (run != mine || dead()) throw const SocketException('closed');
      return reply;
    } on SocketException catch (e) {
      if (request.method != 'GET') notes.add('$it: ${e.message}');
      rethrow;
    } finally {
      if (!heard) {
        bool left(String p) => !clothes.any((c) => c['image_url'] == p);
        unheard.addAll(unknown.where(left));
        (takenOff['$id'] ??= {}).addAll(before.where(left));
      }
    }
  }
}

class _Phone {
  _Disk disk = _Disk();
  String? who; // signed in
  bool online = true;
  final undo = <Map<String, dynamic>>[]; // deleted, with Undo still showing

  /// Where a guest's things were going when the app was closed. The rest goes to
  /// the same account: with another, some of them could be asked for in both.
  String? into;
}

class _Day {
  final Random r;
  final _Net server;
  _Day(int seed, this.server) : r = Random(seed) {
    if (seed % 3 == 0) server.hasModel = server.notesEdits = false;
    late = seed % 3 == 0;
  }

  static final jpg = img.encodeJpg(img.Image(width: 4, height: 4));
  static final db = DatabaseService();
  static final auth = Supabase.instance.client.auth;

  late final bool late;
  List<String> get log => server.notes;
  final phones = [_Phone(), _Phone()];
  int hand = 0; // the phone being used
  _Phone get phone => phones[hand];
  int n = 0;

  final live = <String, String>{}; // the id of each piece and look that must be there, and its name
  final maybe = <String>{}; // names: the app was closed while these were saved or deleted
  final madeBy = <String, String?>{}; // name to who was signed in; null is a guest
  final said = <String, Map<int, Set<Object?>>>{}; // "id field" to what each phone said last

  // ─── The phones ────────────────────────────────────────────────────────────

  Future<void> open(int i) async {
    Sync.restart();
    server.run++;
    server.closing = true;
    await pumpEventQueue();
    server.closing = false;
    phone.undo.clear();
    hand = i;
    phone.undo.clear();
    phone.disk = disk.memory = _Disk(phone.disk._files);
    server
      ..dead = (() => (disk.memory! as _Disk).dead)
      ..knows = ((photo) => utf8.decode(phone.disk['account/${photo.split('/').first}.json'] ?? Uint8List(0)).contains(photo))
      ..online = true;
    await session(phone.who);
    server.online = phone.online;
    DatabaseService.start();
    await Sync.current();
  }

  Future<void> session(String? who) async {
    phone.who = who;
    if (who == null) {
      await auth.signOut().onError((_, _) {});
    } else {
      await FakeAccount.signIn(who);
    }
  }

  /// Does [what]. True when it said it worked, false when it said it didn't,
  /// and null when the app was closed before it could say either.
  Future<bool?> go(String what, Future<void> Function() act) async {
    final kill = r.nextInt(12) == 0;
    phone.disk.full = !kill && r.nextInt(25) == 0;
    if (kill) phone.disk.writesLeft = r.nextInt(5);
    final line = '${hand + 1} ${switch (phone.who) { ann => 'ann', ben => 'ben', _ => 'guest' }}${phone.online ? '' : ' offline'}: $what'
        '${kill ? ', closed at write ${phone.disk.writesLeft}' : ''}${phone.disk.full ? ', full' : ''}';
    log.add(line);
    bool worked;
    try {
      await act();
      worked = true;
    } catch (e) {
      log.add('   -> $e');
      worked = false;
    }
    phone.disk.full = false;
    if (kill) {
      final closed = phone.disk.dead;
      if (closed && phone.who != null) phone.into = phone.who;
      await open(hand); // without Undo
      return worked && !closed ? true : null;
    }
    return worked;
  }

  // ─── What people do ────────────────────────────────────────────────────────

  void say(Object? id, String field, Object? value, bool? worked) {
    if (worked == false) return;
    final mine = (said['$id $field'] ??= {})[hand] ??= {};
    if (worked == true) mine.clear();
    if (worked == null && mine.isEmpty) mine.add(#before);
    mine.add(value);
  }

  Future<List<Map<String, dynamic>>> clothes() => db.clothesOnPhone();

  Future<void> add({Map<String, dynamic>? again}) async {
    final name = again?['name'] as String? ?? 'piece ${n++}';
    final photo = again == null && r.nextBool() ? jpg : null;
    if (again == null) madeBy[name] = phone.who;
    final had = {for (final c in await clothes()) c['id']};
    final ok = await go(
        '${again == null ? 'add' : 'undo'} $name${photo == null ? '' : ' with a photo'}',
        () => db.addCloth(
            name: name, category: 'Top - 0', photo: photo, imageUrl: again?['image_url'] as String?, favorite: again?['favorite'] == true, wait: r.nextBool()));
    if (ok == null) maybe.add(name);
    if (ok != true) return;
    final row = (await clothes()).where((c) => c['name'] == name && !had.contains(c['id'])).firstOrNull;
    // With the first answer about the wardrobe still to come, a page shows that and not a list.
    if (row != null) {
      live[row['id'] as String] = name;
    } else {
      expect((await Sync.current()).loaded('clothes'), isFalse, reason: '$name is not shown');
      maybe.add(name);
    }
  }

  Future<void> delete(Map<String, dynamic> p) async {
    final id = p['id'] as String, run = server.run;
    final ok = await go('delete ${p['name']}', () => db.deleteCloth(id));
    if (ok == null) maybe.add(p['name'] as String);
    if (ok == true) {
      live.remove(id);
      unheard(id, p['name'] as String);
      if (run == server.run) phone.undo.add(p); // it goes when the app is closed
    }
  }

  /// The other phone may not know yet that what was just deleted here ever got
  /// to the account. It then sends it again, which brings it back: the account
  /// keeps no list of what was deleted.
  void unheard(String id, String name) {
    final other = utf8.decode(phones[1 - hand].disk['account/${phone.who}.json'] ?? Uint8List(0));
    if (other.split('"queue"').last.contains('"id":"$id"')) maybe.add(name);
  }

  Future<void> change(Map<String, dynamic> p) async {
    Future<void> save({Object? category, Uint8List? photo, bool keep = true}) => db.updateCloth(p,
        name: p['name'] as String, category: '${category ?? p['category']}', weatherTags: const [], photo: photo, imageUrl: keep ? p['image_url'] as String? : null);
    final id = p['id'];
    switch (r.nextInt(5)) {
      case 0 || 1:
        final category = 'Top - ${1 + n++}';
        say(id, 'category', category, await go('make ${p['name']} $category', () => save(category: category)));
      case 2:
        await go('new photo of ${p['name']}', () => save(photo: jpg));
      case 3:
        await go('no photo of ${p['name']}', () => save(keep: false));
      default:
        final heart = p['favorite'] != true;
        say(id, 'favorite', heart, await go('heart ${p['name']} $heart', () => db.setFavorite(id as String, heart)));
    }
  }

  Future<void> look(List<Map<String, dynamic>> all) async {
    final looks = await db.looksOnPhone();
    if (looks.isNotEmpty && r.nextInt(3) == 0) {
      final old = looks[r.nextInt(looks.length)];
      final ok = await go('delete ${old.name}', () => db.deleteLook(old.id));
      if (ok == null) maybe.add(old.name);
      if (ok == true) {
        live.remove(old.id);
        unheard(old.id, old.name);
      }
    } else if (all.isNotEmpty) {
      final name = 'look ${n++}';
      madeBy[name] = phone.who;
      SavedLook? saved;
      final ok = await go('save $name', () async => saved = await db.saveLook(name: name, pieces: all.take(3).toList()));
      if (ok == null) maybe.add(name);
      if (ok == true) live[saved!.id] = name;
    }
  }

  Future<void> aboutMe() async {
    if (phone.who == null) return; // which of a guest's words move in is told in `sync_test.dart`
    final id = phone.who, value = '${n++}';
    switch (r.nextInt(3)) {
      case 0:
        say(id, 'full_name', value, await go('name $value', () => db.updateProfile(fullName: value)));
      case 1:
        say(id, 'location', value, await go('city $value', () => db.updateProfile(location: value)));
      default:
        final key = ['figure', 'hair'][r.nextInt(2)];
        final ok = await go('model $key $value', () => db.saveModel({key: value}));
        if (!late) say(id, 'model $key', value, ok);
    }
  }

  Future<void> leave() async {
    switch (r.nextInt(3)) {
      case 0 when phone.who != null: // the app asks first when something is only on this phone
        if (phone.undo.isNotEmpty) return;
        await Sync.emptyBin();
        final left = await Sync.finish(limit: const Duration(milliseconds: 200));
        if (left.waiting + left.refused > 0) return;
        final who = phone.who!;
        final ok = await go('sign out', AuthService().signOut);
        if (ok == true) expect(phone.disk.keys.where((k) => k.contains(who)), isEmpty, reason: 'left on the phone');
        // A session is forgotten first, so it is over also when the app was closed.
        await session(null);
      case 1 when phone.who != null:
        log.add('${hand + 1}: the session ends');
        phone.undo.clear();
        await session(null);
      default:
        final any = [ann, ann, ann, ben][r.nextInt(4)], who = phone.into ?? any;
        log.add('${hand + 1}: signs in as ${who == ann ? 'ann' : 'ben'}');
        phone.undo.clear();
        await session(who);
        if (await go('move in', db.bringGuestStyle) ?? false) phone.into = null;
    }
    await pumpEventQueue();
  }

  Future<void> step(int i) async {
    final all = await clothes();
    final p = all.isEmpty ? null : all[r.nextInt(all.length)];
    switch (r.nextInt(22)) {
      case 0 || 1 || 2:
        await add();
      case 3 || 4 || 5 || 6 || 7 when p != null:
        await change(p);
      case 8 || 9 when p != null:
        await delete(p);
      case 10 when phone.undo.isNotEmpty:
        final gone = phone.undo.removeLast();
        await (r.nextBool() ? add(again: gone) : go('undo of ${gone['name']} is over', () => OwnPhotos.delete(gone['image_url'] as String?)));
      case 11:
        await look(all);
      case 12 || 13:
        await aboutMe();
      case 14:
        phone.online = server.online = !phone.online;
      case 15:
        server.loseAnswers = 1 + r.nextInt(3);
        log.add('the next ${server.loseAnswers} answers get lost');
      case 16:
        final after = r.nextInt(3), times = 1 + r.nextInt(3), status = [0, 500, 503, 429][r.nextInt(4)];
        var seen = 0;
        log.add('$times requests fail with $status');
        server.refuse = (request, what) {
          if (seen++ < after || seen > after + times) return null;
          return status == 0 ? throw const SocketException('reset') : http.Response('{"message":"later"}', status, request: request);
        };
      case 17:
        log.add('${hand + 1}: closed and opened');
        await open(hand);
      case 18 || 19:
        log.add('the other phone');
        await open(1 - hand);
      case 20:
        await leave();
      default:
        await go('refresh', db.refresh);
    }
    if (late && i == 30) {
      log.add('THE MIGRATIONS');
      server.hasModel = server.notesEdits = true;
      for (final row in [...server.clothes, ...server.tables['profiles']!]) {
        row['edited_at'] = <String, dynamic>{};
      }
      for (final row in server.tables['profiles']!) {
        row['model'] = null;
      }
    }
    if (r.nextInt(3) == 0) await Future<void>.delayed(Duration(milliseconds: r.nextInt(6)));
  }

  Future<void> play() async {
    Sync.patience = Duration(milliseconds: r.nextInt(20));
    phones.first.who = ann;
    await open(1);
    await open(0);
    for (var i = 0; i < 60; i++) {
      await step(i);
    }

    log.add('THE END');
    server
      ..loseAnswers = 0
      ..refuse = null;
    for (var round = 0; round < 3; round++) {
      for (final i in [0, 1]) {
        for (final who in phones[i].into == ben ? [ben, ann] : [ann, ben]) {
          phones[i]
            ..online = true
            ..who = who;
          await open(i);
          await db.bringGuestStyle().onError((_, _) => false); // it may still be ending on the other phone
          await Sync.tryAgain();
          await db.refresh();
          await Sync.finish();
          if (round == 2) await check(who);
        }
      }
    }
    // Everything somewhere, once, and only with its owner.
    final there = [...server.clothes, ...server.looks];
    for (final MapEntry(key: id, value: name) in live.entries) {
      if (!maybe.contains(name)) expect(there.where((r) => r['id'] == id).length, 1, reason: '$name is lost');
    }
    for (final row in there) {
      final name = row['name'] as String;
      if (!maybe.contains(name)) expect(live, contains(row['id']), reason: '$name should not be there');
      expect(madeBy[name], anyOf(isNull, row['user_id']), reason: '$name is someone else’s');
    }
    final names = [for (final r in there) if (!maybe.contains(r['name'])) r['name']];
    expect(names.toSet().length, names.length, reason: 'twice');
    for (final MapEntry(:key, :value) in said.entries) {
      final id = key.split(' ').first, field = key.substring(id.length + 1);
      final row = [...server.clothes, ...server.tables['profiles']!].where((r) => r['id'] == id).firstOrNull;
      if (row == null || maybe.contains(row['name'])) continue;
      final model = {...?row['model'] as Map?};
      final now = field.startsWith('model') ? model[field.split(' ').last] : row[field];
      final any = {for (final v in value.values) ...v};
      if (!any.contains(#before)) expect(any, contains(now), reason: '$key of ${row['name'] ?? row['full_name']}');
    }
    await auth.signOut().onError((_, _) {});
  }

  /// This phone and the account agree about [who].
  Future<void> check(String who) async {
    final it = Sync.state.value;
    expect(it.waiting + it.refused, 0, reason: 'left $it ${await Sync.refusedNames()}');
    String shape(Iterable<Map> rows) => const JsonEncoder.withIndent(' ').convert([
          for (final x in [...rows]..sort((a, b) => '${a['id']}'.compareTo('${b['id']}')))
            {for (final k in ['id', 'name', 'category', 'image_url', 'favorite', 'pieces', 'full_name', 'location', 'model', 'user_id']) if (x[k] != null) k: x[k]},
        ]);
    final mine = server.clothes.where((r) => r['user_id'] == who);
    expect(shape((await Sync.current()).rows('clothes')), shape(mine));
    expect(shape((await Sync.current()).rows('saved_looks')), shape(server.looks.where((r) => r['user_id'] == who)));
    expect(shape((await Sync.current()).rows('profiles')), shape([server.profile(who)]));
    final used = {for (final c in mine) if (c['image_url'] case final String url) url};
    bool counts(String k) => k.startsWith('$who/') && (used.contains(k) || !server.unheard.contains(k));
    expect(server.photos.keys.where(counts).toSet(), used, reason: 'photos in the account');
    expect({for (final k in phone.disk.keys) if (k.startsWith('photos/$who/')) k.substring(7)}, used, reason: 'photos on the phone');
    expect(phone.disk.keys.where((k) => k.contains('guest') && k.startsWith('photos/')), isEmpty, reason: 'a guest’s photos');
  }
}
