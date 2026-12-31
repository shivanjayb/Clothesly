import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local_store.dart';
import 'outfit_catalog.dart' show RecentLooks;
import 'own_photos.dart';
import 'weather_service.dart';

typedef Json = Map<String, dynamic>;

/// How things stand between this phone and the account.
/// [waiting] changes are still to be sent. The server won't accept [refused]
/// of them, so they are only on this phone. [failing]: the last try to reach
/// the account didn't work. [signedOut]: the account's session ended by itself.
typedef SyncState = ({int waiting, int refused, bool failing, bool signedOut});

/// One person's wardrobe, looks and profile on this phone, kept the same as in
/// their account. Reading and writing work offline.
///
/// The phone keeps what the account last said, and a list of changes that
/// haven't reached it. What people see is always the first with the second
/// applied, so taking a change off the list undoes it. Changes are sent in
/// order; one that can't be sent holds back only changes to the same thing.
///
/// Sending a change twice does no harm, because the app can be closed, or the
/// answer lost, after the server has done it: rows and photos are named on the
/// phone, so the second copy is refused as already there.
///
/// When two phones changed the same thing:
/// - Changes are per field. A new name here and a heart there are both kept.
/// - For one field the later edit wins. The database notes when each field
///   changed (`edited_at`); without that column, the edit that arrives last wins.
///   A piece's picture and its credit count as one field; each setting of the
///   3D model counts as its own.
/// - Deleting wins over editing.
///
/// Without an account the id is [guest], and the phone's copy is all there is.
class Sync {
  static const guest = 'guest';
  static const settings = 'Your settings'; // the name of a change to the profile
  static const tables = ['clothes', 'saved_looks', 'profiles'];

  /// Moves when something people see may have changed.
  static final changes = ValueNotifier<int>(0);
  static final state = ValueNotifier<SyncState>(_calm);
  static const SyncState _calm = (waiting: 0, refused: 0, failing: false, signedOut: false);

  /// How long saving waits for the account's answer before going on without it.
  @visibleForTesting
  static Duration patience = const Duration(milliseconds: 1500);
  @visibleForTesting
  static Duration rowLimit = const Duration(seconds: 20);
  static const _photoLimit = Duration(seconds: 90);
  static const _enough = 8; // tries, over ten minutes, for a change the server keeps failing on

  static SupabaseClient get _client => Supabase.instance.client;
  static Sync? _now;

  final String id;
  Sync._(this.id) : _before = _forgotten[id] ?? 0;

  static final _forgotten = <String, int>{}; // how often each one's things were deleted here
  final int _before;

  /// Whether everything of theirs was deleted from this phone since this was opened.
  bool get isForgotten => _before != (_forgotten[id] ?? 0);

  late final Future<void> _opened = _open();
  bool _isOpen = false; // widget tests can't wait again for something that ended outside their clock
  final _base = <String, List<Json>>{}; // a table is missing until it was loaded once
  final _queue = <Json>[];
  final _bin = <String>{}; // photos of deleted pieces, while Undo can still need them
  final _unsaved = Set<Json>.identity(); // on the list, but not stored on the phone yet, so not to be sent
  final _asked = <String, Completer<void>>{}; // who waits for a group of changes
  final _reading = <String, Completer<void>>{};
  final _photosSeen = <String>{};
  bool _closed = false, _paused = false, _lost = false, _renewed = false;
  int _failures = 0;
  Json? _sending;
  Future<void>? _running, _storing;
  Timer? _timer;

  bool get _isGuest => id == guest;

  /// The person using the phone now.
  static Future<Sync> current() async {
    final id = _client.auth.currentUser?.id ?? guest;
    var me = _now;
    if (me == null || me.id != id) {
      me?._close();
      me = _now = Sync._(id);
    }
    if (!me._isOpen) await me._opened;
    return me;
  }

  /// The same, when it was already read from the phone.
  static Sync? get opened => switch (_now) {
        final me? when me._isOpen && me.id == (_client.auth.currentUser?.id ?? guest) => me,
        _ => null,
      };

  /// What a guest left on the phone, also while someone is signed in.
  static Future<Sync> ofGuest() async {
    if (_now?._isGuest ?? false) return current();
    final it = Sync._(guest);
    await it._opened;
    return it;
  }

  // ─── Changes ───────────────────────────────────────────────────────────────

  static Json add(String table, List<Json> rows) => {'do': 'add', 'in': table, 'id': rows.first['id'], 'rows': rows};
  /// [model] says which settings of the 3D model in [set] are new; null took one away.
  static Json edit(String table, String id, Json set, {Json? model}) =>
      {'do': 'edit', 'in': table, 'id': id, 'set': set, 'model': ?model};
  static Json remove(String table, String id) => {'do': 'remove', 'in': table, 'id': id};
  static Json addPhoto(String path) => {'do': 'photo', 'in': 'photos', 'id': path};
  static Json removePhoto(String path) => {'do': 'unphoto', 'in': 'photos', 'id': path};

  static final _random = Random.secure();

  /// A random UUID.
  static String newId() {
    final b = [for (var i = 0; i < 16; i++) _random.nextInt(256)];
    b[6] = b[6] & 0x0f | 0x40;
    b[8] = b[8] & 0x3f | 0x80;
    final hex = [for (final v in b) v.toRadixString(16).padLeft(2, '0')].join();
    return [hex.substring(0, 8), hex.substring(8, 12), hex.substring(12, 16), hex.substring(16, 20), hex.substring(20)].join('-');
  }

  /// The rows of [table] as they stand on this phone, newest first.
  List<Json> rows(String table) {
    final rows = [for (final r in _base[table] ?? const <Json>[]) {...r}];
    if (rows.isEmpty && table == 'profiles' && !_base.containsKey(table)) rows.add({'id': id});
    for (final change in _queue) {
      _apply(rows, table, change);
    }
    if (table != 'profiles') {
      final made = {for (final r in rows) r['id']: DateTime.tryParse('${r['created_at']}')};
      // Merge sort, because it leaves rows of the same moment as they were.
      mergeSort(rows, compare: (a, b) => switch ((made[a['id']], made[b['id']])) { (final x?, final y?) => y.compareTo(x), _ => 0 });
    }
    return rows;
  }

  bool loaded(String table) => _isGuest || _base.containsKey(table);

  /// [rows], after asking the account when there is no copy yet or [fresh] is
  /// asked for. With a copy it answers at once, and [changes] tells when the
  /// account had something else. Throws when there is nothing to show.
  Future<List<Json>> read(String table, {bool fresh = false}) async {
    if (!_isGuest) {
      final answer = _load(table);
      if (fresh || !loaded(table)) {
        try {
          await answer;
        } catch (_) {
          if (!loaded(table) && !_queue.any((c) => c['in'] == table)) rethrow;
        }
      }
    }
    return rows(table);
  }

  /// Shows [ops] at once and keeps them on the phone, then waits a moment for
  /// the account. Throws, with nothing changed, when the phone couldn't store
  /// them or the account refused them. Offline they are sent later.
  Future<void> change(List<Json> ops, {bool wait = true}) async {
    if (_closed) throw StateError('someone else is signed in');
    if (ops.isEmpty) return;
    final group = newId(), at = DateTime.now().toUtc().toIso8601String();
    for (final op in ops) {
      op
        ..['g'] ??= group
        ..['at'] = at;
    }
    if (_isGuest) {
      // One after the other, or taking one back would bring back another.
      while (_storing != null) {
        await _storing!.catchError((_) {});
      }
      if (_closed) throw StateError('someone else is signed in');
      return _storing = _changeHere(ops).whenComplete(() => _storing = null);
    }

    final bin = _binOf(ops);
    _queue.addAll(ops);
    _unsaved.addAll(ops);
    ops.forEach(_keepBin);
    _changed();
    try {
      await _save();
    } catch (_) {
      _queue.removeWhere((c) => ops.any((op) => identical(op, c)));
      _bin.addAll(bin);
      _changed();
      rethrow;
    } finally {
      _unsaved.removeAll(ops);
    }
    ops.forEach(_replaceOlder);
    // Or there would be nothing to show it on once it is sent.
    for (final op in ops) {
      if (tables.contains(op['in']) && !loaded(op['in'] as String)) _load(op['in'] as String);
    }
    if (!wait || _failures > 0 || _paused) {
      unawaited(_work());
      return;
    }
    final answer = _asked[group] = Completer<void>();
    unawaited(_work());
    await answer.future.timeout(patience, onTimeout: () => _asked.remove(group));
  }

  Future<void> _changeHere(List<Json> ops) async {
    final before = {for (final MapEntry(:key, :value) in _base.entries) key: [for (final r in value) {...r}]};
    final bin = _binOf(ops);
    for (final op in ops) {
      if (tables.contains(op['in'])) _apply(_base[op['in']] ??= [if (op['in'] == 'profiles') {'id': id}], op['in'] as String, op);
      _keepBin(op);
    }
    _changed();
    try {
      await _save();
    } catch (_) {
      _base
        ..clear()
        ..addAll(before);
      _bin.addAll(bin);
      _changed();
      rethrow;
    }
    for (final op in ops) {
      if (op['do'] == 'unphoto') await OwnPhotos.forgetFile(op['id'] as String);
    }
  }

  static void _apply(List<Json> rows, String table, Json change) {
    if (change['in'] != table) return;
    switch (change['do']) {
      case 'add':
        final added = change['rows'] as List, ids = {for (final r in added) r['id']};
        final known = {for (final r in rows) if (ids.contains(r['id'])) r['id']};
        rows.insertAll(0, [for (final r in added) if (!known.contains(r['id'])) {...r as Map}.cast<String, dynamic>()]);
      case 'edit':
        for (final r in rows) {
          if (r['id'] == change['id']) r.addAll((change['set'] as Map).cast());
        }
      case 'remove':
        rows.removeWhere((r) => r['id'] == change['id']);
    }
  }

  /// Takes back older unsent changes that [op] makes pointless.
  void _replaceOlder(Json op) {
    if (!_queue.any((c) => identical(c, op))) return; // dropped meanwhile: what is left may be newer
    final older = _queue.takeWhile((c) => !identical(c, op)).where((c) => !identical(c, _sending) && c['in'] == op['in']).toList();
    for (final c in older.reversed) {
      final same = c['id'] == op['id'];
      final pointless = switch ((op['do'], c['do'])) {
        ('edit', 'edit') when same => () {
            final set = c['set'] as Map, now = op['set'] as Map;
            if (set['model'] case final Map all when now.containsKey('model')) {
              op['model'] = {...?(c['model'] ?? all) as Map?, ...?op['model'] as Map?};
            }
            now.keys.forEach(set.remove);
            return set.isEmpty;
          }(),
        ('remove', 'edit') => same,
        ('remove', 'add') => same && (c['rows'] as List).length == 1,
        ('unphoto', 'photo') => same,
        _ => false,
      };
      if (!pointless) continue;
      _queue.remove(c);
      _answer(c['g']);
    }
  }

  /// Tells whoever waits for [group], once all of it is done.
  void _answer(Object? group) {
    if (!_queue.any((c) => c['g'] == group)) _asked.remove(group)?.complete();
  }

  /// Remembers a deleted piece's photo until Undo is gone, in case the app is
  /// closed before that.
  void _keepBin(Json op) {
    if (op['do'] == 'unphoto') _bin.remove(op['id']);
    if (op['bin'] case final String path) _bin.add(path);
  }

  /// The photos [ops] take out of the bin, to put back when they couldn't be stored.
  List<String> _binOf(List<Json> ops) => [for (final op in ops) if (op['do'] == 'unphoto' && _bin.contains(op['id'])) op['id'] as String];

  /// Undo is gone, so the photos only it could need go too.
  Future<void> _emptyBin() async {
    final used = {for (final r in rows('clothes')) r['image_url']};
    _bin.removeWhere(used.contains);
    await change([for (final p in _bin) removePhoto(p)], wait: false).catchError((_) {});
  }

  // ─── On the phone ──────────────────────────────────────────────────────────

  String get _name => 'account/$id';

  Future<void> _open() async {
    // The copy is for the day the first file is damaged: a guest has no other.
    final whole = _take(await LocalStore.read(_name)) || !await LocalStore.has(_name) && !await LocalStore.has('$_name-copy');
    if (!whole) _take(await LocalStore.read('$_name-copy'));
    final last = await LocalStore.read('account/last');
    if (_isGuest) {
      _lost = last != null;
    } else if (last != id) {
      if (last != null) {
        await WeatherService.forget(); // it says where the other person was
        await RecentLooks.forget();
      }
      await LocalStore.write('account/last', id).catchError((_) {});
    }
    for (final change in _queue.where((c) => c['held'] == 'busy')) {
      _retry(change);
    }
    await _emptyBin();
    // Not when the file was damaged: a photo may be all that is left of a piece.
    if (whole) {
      final used = {..._photosShown(), ..._bin, for (final r in _base['clothes'] ?? const <Json>[]) '${r['image_url']}', for (final c in _queue) ..._photosOf(c)};
      await OwnPhotos.forgetOthers(id, used).catchError((_) {});
    }
    _isOpen = true;
    _tell();
  }

  bool _take(Object? doc) {
    try {
      final all = doc as Map;
      List<Json> list(Object? rows) => [for (final r in rows as List) (r as Map).cast<String, dynamic>()];
      final base = {for (final t in tables) if ((all['base'] as Map)[t] case final rows?) t: list(rows)};
      final queue = list(all['queue']);
      final bin = (all['bin'] as List).cast<String>().toList();
      if (queue.any((c) => c['do'] is! String || c['id'] is! String || c['g'] is! String)) return false;
      _base.addAll(base);
      _queue.addAll(queue);
      _bin.addAll(bin);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _save() async {
    if (_closed) return;
    Json all() => {'base': _base, 'queue': _queue, 'bin': [..._bin]};
    await LocalStore.write(_name, all());
    if (!_closed) LocalStore.write('$_name-copy', all()).ignore();
  }

  /// After the account did something: if this can't be stored the phone still
  /// has the older copy and simply asks again next time.
  Future<void> _note() async {
    try {
      await _save();
    } catch (_) {}
    _changed();
  }

  void _changed() {
    if (identical(this, _now)) {
      changes.value++;
      _tell();
    }
  }

  void _tell() {
    if (!identical(this, _now)) return;
    final refused = _queue.where((c) => c['held'] != null).map((c) => c['g']).toSet();
    final waiting = _queue.map((c) => c['g']).toSet().difference(refused);
    state.value = (waiting: waiting.length, refused: refused.length, failing: _failures > 0, signedOut: _isGuest && _lost);
  }

  void _close() {
    _closed = true;
    _timer?.cancel();
    _letGo(StateError('someone else is signed in'));
    if (identical(this, _now)) {
      _now = null;
      state.value = _calm;
    }
  }

  void _letGo(Object why) {
    for (final c in _asked.values) {
      c.complete(); // kept on the phone, which is what was promised
    }
    _asked.clear();
    for (final c in _reading.values) {
      c.completeError(why);
    }
    _reading.clear();
  }

  /// Deletes everything [id] has on this phone.
  static Future<void> forget(String id) async {
    _forgotten.update(id, (n) => n + 1, ifAbsent: () => 1);
    if (_now?.id == id) _now!._close();
    if (id != guest) await LocalStore.delete('account/last');
    // The copy first: left alone, it would have changes sent again that were sent long ago.
    await LocalStore.delete('account/$id-copy');
    await LocalStore.delete('account/$id');
    await OwnPhotos.forgetFolder(id);
    if (_now case final me? when me._isGuest && id != guest) {
      // It may have looked before that was gone, and nobody's session just ended by itself.
      if (!me._isOpen) await me._opened;
      me._lost = false;
      me._tell();
    }
    changes.value++;
  }

  /// Deletes everything on this phone, whoever's it is.
  static Future<void> forgetAll() async {
    _now?._close();
    await LocalStore.deleteFolder('account');
    await OwnPhotos.forgetFolder();
    changes.value++;
  }

  /// Starts again from what is on the disk, as after the app was closed.
  @visibleForTesting
  static void restart() {
    _now?._close();
    _timerless();
    changes.value++;
  }

  // ─── With the account ──────────────────────────────────────────────────────

  static AppLifecycleListener? _life;
  static StreamSubscription<AuthState>? _auth;
  static Future<void> Function()? _first;

  /// Sends and fetches when the app opens, when it comes back to the front, and
  /// again after a while when that failed. [first] runs before each round.
  static void start({Future<void> Function()? first}) {
    _first = first;
    _life ??= AppLifecycleListener(onResume: now, onPause: () => _now?._timer?.cancel());
    _auth ??= _client.auth.onAuthStateChange.listen((change) {
      if (change.event == AuthChangeEvent.tokenRefreshed) return;
      if (change.event == AuthChangeEvent.signedOut) {
        WeatherService.forget().ignore();
        RecentLooks.forget().ignore();
      }
      changes.value++;
      now();
    }, onError: (_) {});
    now();
  }

  static void _timerless() {
    _life?.dispose();
    _life = null;
    _auth?.cancel();
    _auth = null;
  }

  static Future<void> now() async {
    final me = await current();
    if (me._isGuest) return;
    try {
      await _first?.call();
    } catch (_) {} // tried again next time
    if (me._closed) return;
    tables.forEach(me._load);
  }

  /// Sends everything again, also what was refused.
  static Future<void> tryAgain() async {
    final me = await current();
    for (final c in me._queue) {
      _retry(c);
    }
    me._tell();
    await now();
    await me._running;
  }

  /// Lets go of the changes the account refused, and of what depends on them.
  static Future<void> discardRefused() async {
    final me = await current();
    final stuck = <Object?>{}, gone = <Json>[];
    for (final c in me._queue) {
      if (c['held'] == null && !_keysOf(c).any(stuck.contains)) continue;
      stuck.addAll(_heldBy(c));
      gone.add(c);
    }
    me._drop(gone);
    await me._note();
    unawaited(me._work());
  }

  /// What the refused changes were about, by name.
  static Future<List<String>> refusedNames() async {
    final me = await current(), clothes = me.rows('clothes');
    String? nameOf(Json c) => switch (c['in']) {
          'profiles' => settings,
          'photos' => clothes.where((r) => r['image_url'] == c['id']).firstOrNull?['name'] as String?,
          final String table => (c['rows'] as List?)?.firstOrNull?['name'] as String? ??
              me.rows(table).where((r) => r['id'] == c['id']).firstOrNull?['name'] as String?,
          _ => null,
        };
    return {for (final c in me._queue) if (c['held'] != null) ?nameOf(c)}.toList();
  }

  /// Tries for a moment to send what is waiting, before signing out.
  static Future<SyncState> finish({Duration limit = const Duration(seconds: 6)}) async {
    final me = await current();
    Future<void> all() async {
      try {
        await _first?.call(); // what a guest left may still be moving in
      } catch (_) {}
      if (me._queue.isNotEmpty) await me._work();
    }

    await all().timeout(limit, onTimeout: () {});
    me._tell();
    final now = state.value, about = me.rows('profiles').firstOrNull;
    // The 3D model too, while the database has no column for it.
    final kept = !me._isGuest && about?[_modelHere] == true && about?['model'] != null ? 1 : 0;
    return (waiting: now.waiting + kept, refused: now.refused, failing: now.failing, signedOut: now.signedOut);
  }

  /// Before signing out: nobody else could delete these photos from the account.
  static Future<void> emptyBin() async {
    final me = await current();
    if (me._bin.isEmpty) return;
    await me._emptyBin();
    await finish(limit: const Duration(seconds: 3));
  }

  /// Stops sending, and comes back once nothing is under way.
  Future<void> pause() async {
    _paused = true;
    _timer?.cancel();
    await _running;
  }

  void resume() {
    _paused = false;
    unawaited(_work());
  }

  Future<void> _load(String table) {
    if (_closed) return Future<void>.error(StateError('someone else is signed in'))..ignore();
    final asked = _reading.putIfAbsent(table, Completer<void>.new).future..ignore();
    unawaited(_work());
    return asked;
  }

  Future<void> _work() =>
      _closed || _paused || _isGuest ? Future.value() : _running ??= _loop();

  /// Does one thing at a time, so an answer never describes an older moment
  /// than a change that was already sent.
  Future<void> _loop() async {
    await null; // so `_running` is set before this can end
    _timer?.cancel();
    _renewed = false;
    try {
      while (!_closed && !_paused) {
        final first = _reading.keys.where((t) => !_base.containsKey(t)).firstOrNull; // somebody has nothing to look at
        final change = first == null ? _next() : null;
        final table = first ?? (change == null ? _reading.keys.firstOrNull : null);
        final photo = change == null && table == null && _life != null ? await _missingPhoto() : null;
        if (change == null && table == null && photo == null) {
          if (_next() != null || _reading.isNotEmpty) continue; // asked for while looking for photos
          break;
        }
        try {
          await _ready();
          if (change != null) await _send(change);
          if (table != null) {
            try {
              await _fetch(table);
            } catch (e) {
              if (_aboutToken(e) || _judge(e) == _Answer.none) rethrow;
              _reading.remove(table)?.completeError(e); // changes can still be sent
            }
          }
          if (photo != null) await _bring(photo);
          _failures = 0;
          _renewed = false;
        } catch (e) {
          if (_closed) return;
          if (!_aboutToken(e) || _renewed) rethrow;
          _renewed = true;
          await _client.auth.refreshSession().timeout(rowLimit);
        }
      }
    } catch (e) {
      if (_closed) return;
      _failures++;
      _letGo(e);
      if (_life != null) {
        _timer = Timer(Duration(seconds: min(300, 1 << min(_failures, 9))), () => tables.forEach(_load));
      }
    } finally {
      _running = null;
      _tell();
    }
  }

  /// Requests without a valid session count as nobody's: the database then says
  /// a row isn't there, which must not look like it was deleted.
  Future<void> _ready() async {
    final session = _client.auth.currentSession;
    if (session == null || session.user.id != id) throw StateError('signed out');
    if (session.isExpired) await _client.auth.refreshSession().timeout(rowLimit);
    _stillThem();
  }

  /// Also after an answer: when the session ended just before the request, it
  /// was nobody's.
  void _stillThem() {
    if (_client.auth.currentUser?.id != id) throw StateError('signed out');
  }

  /// The next change to send: the oldest that doesn't depend on a refused one.
  Json? _next() {
    final stuck = <Object?>{};
    for (final c in _queue) {
      if (c['held'] == null && !_unsaved.contains(c) && !_keysOf(c).any(stuck.contains)) return c;
      stuck.addAll(_heldBy(c));
    }
    return null;
  }

  /// What has to wait while [c] can't be sent. Later edits of the same thing
  /// don't: they are about other fields, or they would have replaced it.
  static Set<Object?> _heldBy(Json c) => c['do'] == 'edit' ? {c['g'], ..._photosOf(c)} : _keysOf(c);

  static Set<Object?> _keysOf(Json c) => {
        c['g'],
        if (c['rows'] case final List rows) for (final r in rows) r['id'] else c['id'],
        ..._photosOf(c),
      };

  static List<String> _photosOf(Json c) => [
        for (final url in [
          if (c['in'] == 'photos') c['id'],
          if (c['in'] == 'clothes') ...[
            for (final r in c['rows'] as List? ?? const []) r['image_url'],
            (c['set'] as Map?)?['image_url'],
          ],
        ])
          if (url is String && OwnPhotos.isOwn(url)) url,
      ];

  Future<void> _send(Json change) async {
    _sending = change;
    try {
      try {
        await _ask(change);
      } finally {
        _stillThem(); // or a piece nobody may see would count as deleted
      }
    } catch (e) {
      if (_closed) return;
      if (_aboutToken(e)) rethrow;
      if (e is _Gone && change['in'] != 'profiles') {
        // Deleted on another phone, and deleting wins.
        final answer = _asked.remove(change['g']);
        _base[change['in']]?.removeWhere((r) => r['id'] == change['id']);
        _drop([
          for (final c in _queue)
            if (c['g'] == change['g'] && c['do'] != 'unphoto' || c['id'] == change['id'] && c['in'] == change['in']) c,
        ]);
        await _note();
        answer?.completeError(StateError('no longer there'));
        return;
      }
      switch (_judge(e)) {
        case _Answer.none:
          rethrow;
        case _Answer.busy:
          // The server's own trouble: later, but not for ever.
          final tries = change['tries'] = ((change['tries'] as int?) ?? 0) + 1;
          final since = DateTime.parse(change['since'] ??= DateTime.now().toIso8601String());
          if (tries < _enough || DateTime.now().difference(since).inMinutes.abs() < 10) {
            _save().ignore();
            rethrow;
          }
          change['held'] = 'busy';
          await _note();
        case _Answer.no:
          if (_asked.remove(change['g']) case final answer?) {
            _drop([for (final c in _queue) if (c['g'] == change['g']) c]);
            await _note();
            answer.completeError(e is _Gone ? StateError('no such row') : e);
          } else {
            change['held'] = 'refused';
            await _note();
          }
      }
      return;
    } finally {
      _sending = null;
    }
    if (_closed) return;
    _queue.remove(change);
    if (_base[change['in']] case final rows?) _apply(rows, change['in'] as String, change);
    await _note();
    _answer(change['g']);
  }

  Future<void> _ask(Json change) async {
    final table = '${change['in']}', row = change['id'] as String;
    switch (change['do']) {
      case 'photo':
        if (await OwnPhotos.upload(row).timeout(_photoLimit)) return;
        // The file is damaged or gone from the phone, so the piece goes without it.
        for (final c in _queue) {
          for (final Map r in [...?c['rows'] as List?, ?c['set'] as Map?]) {
            if (r['image_url'] == row) r['image_url'] = null;
          }
        }
        for (final r in _base['clothes'] ?? const <Json>[]) {
          if (r['image_url'] == row) r['image_url'] = null;
        }
      case 'unphoto':
        // Undo on another phone may have brought its piece back meanwhile. Pieces
        // that are deleted here, or get another picture, don't count.
        final used = await _client.from('clothes').select('id').eq('image_url', row).retry(enabled: false).timeout(rowLimit);
        bool leaves(Object? piece) => _queue.any((c) => c['id'] == piece && (c['do'] == 'remove' || c['set'] is Map && (c['set'] as Map).containsKey('image_url')));
        if (used.any((r) => !leaves(r['id']))) return;
        await OwnPhotos.remove(row).timeout(_photoLimit);
      case 'add':
        try {
          final rows = [for (final r in change['rows'] as List) (r as Map).cast<String, dynamic>()];
          await _client.from(table).insert(rows.length == 1 ? rows.single : rows).select('id').timeout(rowLimit);
        } on PostgrestException catch (e) {
          if (e.code != '23505') rethrow; // it arrived earlier; only the answer was lost
        }
      case 'edit':
        final set = <String, dynamic>{...change['set'] as Map}..remove(_modelHere);
        final settings = set.containsKey('model') ? change['model'] as Map? : null;
        final made = DateTime.parse(change['at'] as String);
        Map? edited; // when each field was, as the account knows it
        String? lost; // our picture, when theirs is the later one
        String? theirs; // the picture there now, which another phone may have taken
        final old = DateTime.now().difference(made).inSeconds.abs() > 60;
        if (old || settings != null || set.containsKey('image_url')) {
          final now = await _client.from(table).select().eq('id', row).retry(enabled: false).maybeSingle().timeout(rowLimit);
          if (now == null) throw const _Gone();
          theirs = now['image_url'] as String?;
          if (now['edited_at'] case final Map times when old) edited = times;
          final rows = _base[table] ?? const <Json>[];
          final at = rows.indexWhere((r) => r['id'] == row);
          bool later(String field) => at >= 0 && (DateTime.tryParse('${edited?[field]}')?.isAfter(made) ?? false);
          if (now['model'] case final Map all when settings != null) {
            final before = at < 0 ? null : rows[at]['model'] as Map?;
            set['model'] = <String, dynamic>{
              ...all,
              for (final MapEntry(:key, :value) in settings.entries)
                if (!later('model') || all[key] == before?[key]) key: value,
            }..removeWhere((_, v) => v == null);
          }
          // Changed since, and not by this phone: that edit is the later one.
          if (edited != null && at >= 0) {
            set.removeWhere((field, _) =>
                later(field) && (field != 'model' || settings == null) && jsonEncode(now[field]) != jsonEncode(rows[at][field]));
            if (change['set']['image_url'] case final String mine when !set.containsKey('image_url')) {
              set
                ..remove('image_credit')
                ..remove('image_source');
              lost = mine;
            }
          }
          if (old && at >= 0) rows[at] = _withModel(table, now);
          change['set'] = set;
          if (lost != null && OwnPhotos.isOwn(lost)) _dropPhotos({lost});
          if (set.isEmpty) return;
        }
        Future<List<Json>> save() => _client.from(table).update({
              ...set,
              // When it was made, not when it got here, so an even later one still wins.
              if (edited != null) 'edited_at': {...edited, for (final field in set.keys) field: change['at']},
              if (table == 'profiles') 'updated_at': DateTime.now().toUtc().toIso8601String(),
            }).eq('id', row).select('id').timeout(rowLimit);
        List<Json> done;
        try {
          done = await save();
        } on PostgrestException catch (e) {
          if (!set.containsKey('model') || !const {'PGRST204', '42703'}.contains(e.code)) rethrow;
          // A database from before there were models: it stays on this phone until there is a column.
          change['set'] = {...set, _modelHere: true};
          set.remove('model');
          if (set.isEmpty) return;
          done = await save();
        }
        if (done.isEmpty) throw const _Gone();
        if (set.containsKey('image_url')) _leftBehind(theirs);
      case 'remove':
        final gone = await _client.from(table).delete().eq('id', row).select().timeout(rowLimit);
        _leftBehind(gone.firstOrNull?['image_url'] as String?);
    }
  }

  static const _modelHere = 'model_only_here';

  /// [fresh] from the account, with the 3D model's settings when the database
  /// has no column for them yet. Once it has, they are sent.
  Json _withModel(String table, Json fresh) {
    final mine = table == 'profiles' ? _base[table]?.firstOrNull : null;
    if (mine?[_modelHere] != true) return fresh;
    if (!fresh.containsKey('model')) return {...fresh, 'model': mine!['model'], _modelHere: true};
    if (fresh['model'] == null && !_queue.any((c) => c['in'] == table && (c['set'] as Map).containsKey('model'))) {
      _queue.add(edit(table, id, {'model': mine!['model']})
        ..['g'] = newId()
        ..['at'] = DateTime.now().toUtc().toIso8601String());
    }
    return fresh;
  }

  /// Takes [changes] off the list, with the photos only they needed.
  void _drop(List<Json> changes) {
    _queue.removeWhere((c) => changes.any((gone) => identical(gone, c)));
    _dropPhotos({for (final c in changes) if (c['do'] != 'unphoto') ..._photosOf(c)});
  }

  /// Deletes those of [photos] that nothing uses any more.
  void _dropPhotos(Set<String> photos) {
    final used = {
      for (final r in rows('clothes')) r['image_url'],
      for (final r in _base['clothes'] ?? const <Json>[]) r['image_url'],
      for (final c in _queue) if (c['do'] == 'unphoto') c['id'],
    };
    final at = DateTime.now().toUtc().toIso8601String();
    _queue.addAll([for (final p in photos.difference(used)) removePhoto(p)..['g'] = newId()..['at'] = at]);
  }

  /// Deletes a photo from another phone that this one's change took the place of.
  void _leftBehind(String? photo) {
    if (!OwnPhotos.isOwn(photo) || _bin.contains(photo)) return;
    if (rows('clothes').any((r) => r['image_url'] == photo) || _queue.any((c) => c['do'] == 'unphoto' && c['id'] == photo)) return;
    _queue.add(removePhoto(photo!)
      ..['g'] = newId()
      ..['at'] = DateTime.now().toUtc().toIso8601String());
  }

  Set<String> _photosShown() => {for (final r in rows('clothes')) if (r['image_url'] case final String url when OwnPhotos.isOwn(url)) url};

  Future<void> _fetch(String table) async {
    final ask = _client.from(table).select();
    final fresh = table == 'profiles'
        ? [if (await ask.eq('id', id).retry(enabled: false).maybeSingle().timeout(rowLimit) case final row?) _withModel(table, row)]
        : await _all(table);
    if (_closed) return;
    _stillThem();
    final answer = _reading.remove(table);
    if (jsonEncode(fresh) != jsonEncode(_base[table])) {
      final before = _photosShown();
      _base[table] = [...fresh];
      await _note();
      // Another phone deleted these.
      for (final photo in before.difference({..._photosShown(), ..._bin, for (final c in _queue) ..._photosOf(c)})) {
        await OwnPhotos.forgetFile(photo).catchError((_) {});
      }
    }
    answer?.complete();
  }

  /// Every row of [table], as the server gives at most a thousand at a time.
  /// Each page starts after the last id and not at a number, so a row another
  /// phone adds or deletes meanwhile moves none of the others past us.
  Future<List<Json>> _all(String table) async {
    const page = 500;
    final rows = <Json>[];
    while (true) {
      if (rows.isNotEmpty) await _ready();
      final ask = _client.from(table).select().eq('user_id', id);
      final next = await (rows.isEmpty ? ask : ask.gt('id', rows.last['id'] as Object))
          .order('id', ascending: true)
          .limit(page)
          .retry(enabled: false)
          .timeout(rowLimit);
      rows.addAll(next);
      if (next.length < page || _closed) return rows;
    }
  }

  /// A photo of theirs that isn't on this phone yet, so all are there offline.
  Future<String?> _missingPhoto() async {
    if (kIsWeb) return null;
    for (final r in rows('clothes')) {
      final url = r['image_url'];
      if (url is! String || !url.startsWith('$id/') || !_photosSeen.add(url)) continue;
      if (!await OwnPhotos.isHere(url)) return url;
    }
    return null;
  }

  Future<void> _bring(String path) async {
    try {
      await OwnPhotos.bring(path).timeout(_photoLimit);
      if (_closed) await OwnPhotos.forgetFile(path);
    } catch (e) {
      if (_judge(e) == _Answer.none) rethrow; // the rest of them can wait too
    }
  }

  static void _retry(Json change) => change
    ..remove('held')
    ..remove('tries')
    ..remove('since');

  // ─── What an error means ───────────────────────────────────────────────────

  static bool _aboutToken(Object e) => switch (e) {
        PostgrestException(:final code) => const {'PGRST301', 'PGRST302', 'PGRST303', '401'}.contains(code),
        StorageException(:final statusCode, :final message) =>
          statusCode == '401' || RegExp('jwt|token|"exp"', caseSensitive: false).hasMatch(message),
        _ => false,
      };

  static _Answer _judge(Object e) {
    if (e is _Gone) return _Answer.no;
    final code = switch (e) {
      PostgrestException(:final code) => code ?? '',
      StorageException(:final statusCode) => statusCode ?? '',
      _ => null,
    };
    if (code == null) return _Answer.none; // offline, too slow, or an answer nobody can read
    final status = code.length == 3 ? int.tryParse(code) : null;
    if (status != null) return status >= 500 || const {408, 425, 429}.contains(status) ? _Answer.busy : _Answer.no;
    // Database codes for "not now": lost connections, full, locked, shutting down.
    if (RegExp(r'^(08|40|53|57|58|XX|55P03|PGRST0)').hasMatch(code) || code.isEmpty) return _Answer.busy;
    return _Answer.no;
  }
}

enum _Answer { no, busy, none }

/// The row to change isn't in the account.
class _Gone implements Exception {
  const _Gone();
}
