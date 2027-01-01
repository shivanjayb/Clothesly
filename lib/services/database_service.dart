import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'body_model.dart';
import 'catalog.dart';
import 'garment_reader_queue.dart' show ScanQueue;
import 'local_store.dart';
import 'outfit_photos.dart';
import 'own_photos.dart';
import 'sample_wardrobe.dart';
import 'style_profile.dart';
import 'sync.dart';

/// The wardrobe, looks and profile of whoever uses the phone. Everything works
/// on the phone first, also offline and for guests; [Sync] keeps the account up
/// to date. A write returns once it is kept on the phone and throws, with
/// nothing changed, when the phone or the account refused it.
class DatabaseService {
  /// True when a real account is signed in; a guest's things stay on the phone.
  static bool get isSignedIn => client.auth.currentUser != null;

  static final client = Supabase.instance.client;

  /// Keeps the phone and the account the same from now on.
  static void start() => Sync.start(first: _moveGuest);

  /// Remembers that someone chose to go on without an account, so the app doesn't
  /// ask them again at every start.
  static Future<void> browse() => LocalStore.write('guest', const <String, Object>{});

  /// Whether someone uses this phone as a guest: they chose to, kept something, or
  /// were adding their first clothes when it closed the app. Not when someone was
  /// just signed out.
  static Future<bool> guestIsHere() async {
    if (isSignedIn) return false;
    final it = await Sync.current();
    return !Sync.state.value.signedOut &&
        (it.rows('clothes').isNotEmpty || it.rows('saved_looks').isNotEmpty || it.rows('profiles').first.length > 1 ||
            await LocalStore.read('guest') != null ||
            await ScanQueue.waiting() > 0 ||
            await LocalStore.read('photo_use') != null); // of `photo_picker.dart`
  }

  /// Fetches what other phones changed. Offline, or when that takes too long,
  /// the phone's copy simply stays as it is.
  Future<void> refresh() async {
    final me = await Sync.current();
    try {
      await Future.wait([for (final table in Sync.tables) me.read(table, fresh: true)]).timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  // ─── Profile Logic ─────────────────────────────────────────────────────────

  /// The user's profile. [fresh] waits for the account's own copy when online.
  Future<Map<String, dynamic>?> getProfile({bool fresh = false}) async {
    await null; // a screen may be asking while it is being built
    _follow();
    final me = await Sync.current();
    try {
      return _placed((await me.read('profiles', fresh: fresh)).firstOrNull);
    } finally {
      _follow();
    }
  }

  static bool _following = false;
  static String? _whose;

  /// Every screen's 3D model follows the profile of whoever uses the phone,
  /// also when another phone changed it, someone else signs in or it is deleted.
  static void _follow() {
    if (!_following) {
      _following = true;
      Sync.changes.addListener(_follow);
    }
    final id = client.auth.currentUser?.id, me = Sync.opened;
    // Not the last person's, however long their own takes.
    if (me != null || _whose != id) BodyModel.current.value = BodyModel.fromRow(me?.rows('profiles').firstOrNull);
    _whose = id;
  }

  /// The model's settings in [row] with [changes] made; null takes one away.
  static Map<String, dynamic> _modelWith(Map<String, dynamic>? row, Map<String, Object?> changes) =>
      <String, dynamic>{...?(row?['model'] as Map?)?.cast<String, dynamic>(), ...changes}..removeWhere((_, v) => v == null);

  /// Saves settings of the 3D model: `figure`, `size`, `skin` and `hair_color`
  /// as `#rrggbb`, `hair`, and `shoulders`, `waist`, `hips` from a body photo.
  /// Throws when nothing was stored.
  Future<void> saveModel(Map<String, Object?> changes) async =>
      _saveProfile({'model': _modelWith(await profileOnPhone(), changes)}, model: changes);

  // The database fills this city in for new accounts; nobody chose it.
  static Map<String, dynamic>? _placed(Map<String, dynamic>? row) =>
      row?['location'] == 'Seattle, WA' ? {...row!, 'location': null} : row;

  /// The same, as the phone has it, without asking the account.
  Future<Map<String, dynamic>?> profileOnPhone() async => _placed((await Sync.current()).rows('profiles').firstOrNull);

  /// Update user profile settings
  Future<void> updateProfile({
    String? fullName,
    double? tempSensitivity,
    String? tempUnit,
    String? location,
  }) =>
      _saveProfile({
        'full_name': ?fullName,
        'temp_sensitivity': ?tempSensitivity,
        'temp_unit': ?tempUnit,
        'location': ?location,
      });

  Future<StyleProfile?> getStyle() async => StyleProfile.fromRow(await getProfile());

  Future<AboutYou> getAbout() async => AboutYou.fromRow(await getProfile());

  /// Moves what a guest kept on this phone to the account just signed in to,
  /// without replacing anything the account has. True when the account ends up
  /// with a style.
  Future<bool> bringGuestStyle() async {
    await _moveGuest();
    return await getStyle() != null;
  }

  static Future<void>? _moving;
  static Future<void> _moveGuest() => _moving ??= _moveGuestOnce().whenComplete(() => _moving = null);

  /// Safe to stop half way and do again: pieces keep the ids they had, and the
  /// guest's copy goes only after the account's list of changes has it all.
  /// Throws when the account can't be asked what it has; the guest's copy then
  /// waits for the next time.
  static Future<void> _moveGuestOnce() async {
    final me = await Sync.current();
    if (!isSignedIn) return;
    final from = await Sync.ofGuest();
    final clothes = from.rows('clothes'), looks = from.rows('saved_looks'), about = from.rows('profiles').first;
    if (clothes.isEmpty && looks.isEmpty && about.length < 2) return;

    // An old copy is asked for again: another phone may have filled in what it lacks.
    final asked = me.read('profiles', fresh: true);
    final account = (me.loaded('profiles')
            ? await asked.timeout(const Duration(seconds: 5), onTimeout: () => me.rows('profiles'))
            : await asked)
        .firstOrNull;
    final has = me.loaded('clothes') ? me.rows('clothes') : await me.read('clothes');
    final hasLooks = {for (final l in me.rows('saved_looks')) l['id']};

    String same(Map<String, dynamic> p) => ['${p['name']}'.trim().toLowerCase(), p['category'], p['image_url']].join('\n');
    final known = {for (final p in has) same(p): p['id'] as String};
    final ids = {for (final p in has) p['id']: p['id'] as String};
    final paths = <String, String>{};
    String? moved(Object? url) => url is String ? paths[url] ?? url : null;

    try {
      final ops = <Map<String, dynamic>>[], plain = <Map<String, dynamic>>[];
      for (final piece in clothes) {
        final id = piece['id'] as String;
        if (ids.containsKey(id)) continue; // moved the last time
        if (known[same(piece)] case final twin?) {
          ids[id] = twin; // such as a sample piece both have
          continue;
        }
        ids[id] = id;
        final url = piece['image_url'] as String?;
        // Sent together, a heart that only some of them mention would be null for the rest.
        final row = {...piece, 'user_id': me.id, 'favorite': piece['favorite'] == true};
        if (!OwnPhotos.isOwn(url)) {
          plain.add(row);
          continue;
        }
        final photo = await OwnPhotos.onPhone(url!);
        final path = photo == null ? null : await OwnPhotos.save(me.id, photo);
        if (path != null) paths[url] = path;
        final group = Sync.newId();
        ops.addAll([
          if (path != null) Sync.addPhoto(path)..['g'] = group,
          Sync.add('clothes', [{...row, 'image_url': path}])..['g'] = group,
        ]);
      }
      if (plain.isNotEmpty) ops.add(Sync.add('clothes', plain)..['g'] = Sync.newId());
      for (final look in looks) {
        if (hasLooks.contains(look['id'])) continue;
        ops.add(Sync.add('saved_looks', [
          {
            ...look,
            'user_id': me.id,
            'pieces': [
              for (final p in look['pieces'] as List) {...p as Map, 'id': ids[p['id']] ?? p['id'], 'image_url': moved(p['image_url'])},
            ],
          },
        ])
          ..['g'] = Sync.newId());
      }

      final style = StyleProfile.fromRow(about);
      bool blank(String column) => '${account?[column] ?? ''}'.trim().isEmpty;
      // What an account says of skin and shape stands; the guest's own would hide it.
      final model = {
        for (final MapEntry(:key, :value) in ((about['model'] as Map?) ?? const {}).entries)
          if (StyleProfile.fromRow(account) == null || !const {'skin', 'shoulders', 'waist', 'hips'}.contains(key)) key: value,
      };
      // Units and warmth always have a value, so only a new account takes them over.
      final isNew = has.isEmpty && StyleProfile.fromRow(account) == null && AboutYou.fromRow({...?account, 'full_name': null}).isEmpty;
      final bring = {
        if (StyleProfile.fromRow(account) == null) ...?style?.toRow(),
        if (account?['model'] == null && model.isNotEmpty) 'model': model,
        for (final MapEntry(:key, :value) in AboutYou.fromRow(about).toRow().entries)
          if (value != null && blank(key)) key: value,
        if (about['location'] != null && (blank('location') || account!['location'] == 'Seattle, WA')) 'location': about['location'],
        if (isNew) ...{'temp_unit': ?about['temp_unit'], 'temp_sensitivity': ?about['temp_sensitivity']},
      };
      if (bring.isNotEmpty) ops.add(Sync.edit('profiles', me.id, bring)..['g'] = Sync.newId());
      await me.change(ops, wait: false);
    } catch (_) {
      // It is all tried again later; until then no second copy of each photo.
      for (final path in paths.values) {
        await OwnPhotos.forgetFile(path).catchError((_) {});
      }
      rethrow;
    }
    // They signed out meanwhile, which took the account's list with it. When the
    // session only ended, that list stays: a second one would go to whoever is next.
    if (me.isForgotten) return;
    await Sync.forget(Sync.guest); // so it can't follow the next person who signs in here
  }

  /// Saves the style words (never a photo); null forgets them. Throws when
  /// nothing was stored.
  Future<void> saveStyle(StyleProfile? style) async {
    final now = await profileOnPhone(), columns = style?.toRow() ?? StyleProfile.emptyRow;
    // What a photo said goes when they say something else, or want it forgotten.
    final gone = {
      if (style == null || columns['skin_depth'] != now?['skin_depth'] || columns['undertone'] != now?['undertone']) 'skin': null,
      if (style == null || columns['body_shape'] != now?['body_shape']) ...{'shoulders': null, 'waist': null, 'hips': null},
    };
    final model = _modelWith(now, gone);
    // Before the account was read once, nobody knows whether it has any of these.
    final unknown = gone.isNotEmpty && !(await Sync.current()).loaded('profiles');
    await _saveProfile({
      ...columns,
      if (unknown || model.length != ((now?['model'] as Map?)?.length ?? 0)) 'model': model,
    }, model: gone);
  }

  /// Saves what someone says about themselves; parts left out are cleared.
  /// Throws when nothing was stored.
  Future<void> saveAbout(AboutYou about) async {
    final now = await profileOnPhone(), before = AboutYou.fromRow(now);
    // Clothes that only went by the old gender go by the new one.
    final follow = before.gender != about.gender && now?['wears'] == before.wears.name;
    await _saveProfile({
      ...about.toRow(),
      if (follow) 'wears': AboutYou(gender: about.gender, figure: before.figure).wears.name,
    });
  }

  /// [model] says which of the 3D model's settings changed.
  Future<void> _saveProfile(Map<String, dynamic> columns, {Map<String, Object?>? model}) async {
    final me = await Sync.current();
    final now = me.loaded('profiles') ? me.rows('profiles').firstOrNull : null;
    final set = {
      for (final MapEntry(:key, :value) in columns.entries)
        if (now == null || !now.containsKey(key) || (value is Map ? !mapEquals(now[key] as Map?, value) : now[key] != value)) key: value,
    };
    if (set.isNotEmpty) await me.change([Sync.edit('profiles', me.id, set, model: set.containsKey('model') ? model : null)]);
    _follow();
  }

  // ─── Clothes Logic ─────────────────────────────────────────────────────────

  /// All clothes of the current user, newest first. [fresh] waits for the
  /// account's own copy when online; otherwise `Sync.changes` tells when it had
  /// something else.
  Future<List<Map<String, dynamic>>> getClothes({bool fresh = false}) async =>
      _pieces(await (await Sync.current()).read('clothes', fresh: fresh));

  /// The same, as the phone has it, without asking the account.
  Future<List<Map<String, dynamic>>> clothesOnPhone() async => _pieces((await Sync.current()).rows('clothes'));

  static List<Map<String, dynamic>> _pieces(List<Map<String, dynamic>> rows) =>
      [for (final row in rows) {...row, 'favorite': row['favorite'] == true}];

  /// Throws when nothing was stored.
  Future<void> setFavorite(String id, bool favorite) async {
    final me = await Sync.current();
    await _must(me, 'clothes', id);
    await me.change([Sync.edit('clothes', id, {'favorite': favorite})]);
  }

  /// Add a new clothing item. [photo] is the person's own, from `OwnPhotos.shrink`.
  /// Without [wait] it doesn't stay for the account's answer, for adding many.
  /// [id] is a random UUID, for a caller who has to know the piece again.
  Future<void> addCloth({
    String? id,
    required String name,
    required String category,
    Uint8List? photo,
    String? imageUrl,
    String? imageCredit,
    String? imageSource,
    List<String> weatherTags = const [],
    bool favorite = false,
    bool wait = true,
  }) async {
    final me = await Sync.current();
    // Undo brings a photo back that another phone may have deleted from the account meanwhile.
    final again = OwnPhotos.isOwn(imageUrl) && await OwnPhotos.onPhone(imageUrl!) != null;
    await _withPhoto(
      me,
      photo,
      (path) => [
        if (path == null && again) Sync.addPhoto(imageUrl),
        Sync.add('clothes', [
          {
            ..._new(me),
            'id': ?id,
            'name': name,
            'category': category,
            'image_url': path ?? imageUrl,
            'image_credit': ?imageCredit,
            'image_source': ?imageSource,
            'weather_tags': weatherTags,
            if (favorite) 'favorite': true,
          },
        ]),
      ],
      wait: wait,
    );
  }

  /// Named and dated here, so it can be sent again without a second copy, and
  /// stays in the order it was made in.
  static Map<String, dynamic> _new(Sync me, [int older = 0]) => {
        'id': Sync.newId(),
        'user_id': me.id,
        'created_at': DateTime.now().toUtc().subtract(Duration(milliseconds: older)).toIso8601String(),
      };

  /// Changes a piece. The picture becomes [photo] when there is one, and
  /// otherwise exactly what the image arguments say, null meaning none.
  /// Throws when nothing was stored.
  Future<void> updateCloth(
    Map<String, dynamic> item, {
    required String name,
    required String category,
    required List<String> weatherTags,
    Uint8List? photo,
    String? imageUrl,
    String? imageCredit,
    String? imageSource,
  }) async {
    final me = await Sync.current();
    final id = item['id'] as String, before = item['image_url'] as String?;
    await _must(me, 'clothes', id);
    await _withPhoto(me, photo, (path) {
      final wanted = {
        'name': name,
        'category': category,
        'image_url': path ?? imageUrl,
        'image_credit': path == null ? imageCredit : null,
        'image_source': path == null ? imageSource : null,
        'weather_tags': weatherTags,
      };
      // Only what was changed here, so another phone's changes to the rest stay.
      final set = {
        for (final MapEntry(:key, :value) in wanted.entries)
          if ('$value' != '${item[key] ?? (key == 'weather_tags' ? const [] : null)}') key: value,
      };
      // A picture and its credit go together, also when another phone changed them.
      if (set.containsKey('image_url')) {
        for (final key in const ['image_credit', 'image_source']) {
          set[key] = wanted[key];
        }
      }
      return [
        if (set.isNotEmpty) Sync.edit('clothes', id, set),
        if (set.containsKey('image_url') && OwnPhotos.isOwn(before)) Sync.removePhoto(before!),
      ];
    });
  }

  /// Keeps [photo] on the phone first, so a piece never points at a missing
  /// file, and takes it back when the piece could not be stored.
  Future<void> _withPhoto(Sync me, Uint8List? photo, List<Map<String, dynamic>> Function(String? path) changes, {bool wait = true}) async {
    final path = photo == null ? null : await OwnPhotos.save(me.id, photo);
    try {
      await me.change([if (path != null) Sync.addPhoto(path), ...changes(path)], wait: wait);
    } catch (_) {
      if (path != null) OwnPhotos.forgetFile(path).ignore();
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> _must(Sync me, String table, String id) async {
    Map<String, dynamic>? find(List<Map<String, dynamic>> rows) => rows.where((r) => r['id'] == id).firstOrNull;
    return find(me.rows(table)) ?? find(await me.read(table)) ?? (throw StateError('no such row'));
  }

  /// Delete a clothing item. Its own photo stays until `OwnPhotos.delete`, so
  /// that Undo can bring the piece back whole.
  Future<void> deleteCloth(String id) async {
    final me = await Sync.current();
    final photo = me.rows('clothes').where((r) => r['id'] == id).firstOrNull?['image_url'] as String?;
    await me.change([
      {...Sync.remove('clothes', id), if (OwnPhotos.isOwn(photo)) 'bin': photo},
    ]);
  }

  /// Adds the sample wardrobe in one insert. Returns how many pieces it added.
  Future<int> seedWardrobe() async {
    final me = await Sync.current();
    final profile = await getProfile();
    final wears = StyleProfile.fromRow(profile)?.wears ?? AboutYou.fromRow(profile).wears;
    final rows = [
      for (final (i, (:piece, :photo)) in sampleWardrobe(await PhotoLibrary.load(), wears).indexed)
        {
          ..._new(me, i),
          'name': piece.name,
          'category': piece.category,
          'image_url': photo?.url,
          'image_credit': photo?.credit,
          'image_source': photo?.source,
          'weather_tags': Catalog.weatherTagsFor(piece.category.split(' - ').first),
        },
    ];
    await me.change([Sync.add('clothes', rows)]);
    return rows.length;
  }

  // ─── Saved Looks ───────────────────────────────────────────────────────────

  /// Looks someone kept, newest first.
  Future<List<SavedLook>> getLooks({bool fresh = false}) async =>
      (await (await Sync.current()).read('saved_looks', fresh: fresh)).map(SavedLook.fromRow).toList();

  /// The same, as the phone has them, without asking the account.
  Future<List<SavedLook>> looksOnPhone() async => (await Sync.current()).rows('saved_looks').map(SavedLook.fromRow).toList();

  Future<SavedLook> saveLook({
    required String name,
    String? occasion,
    required List<Map<String, dynamic>> pieces,
  }) async {
    // The database's own limits, checked here because it may be asked much later.
    if (name.trim().isEmpty || name.trim().length > 80 || pieces.isEmpty || pieces.length > 12) {
      throw ArgumentError('not a look');
    }
    final me = await Sync.current();
    final row = {
      ..._new(me),
      'name': name.trim(),
      'occasion': occasion,
      'pieces': pieces.map(SavedLook.copyOf).toList(),
    };
    await me.change([Sync.add('saved_looks', [row])]);
    return SavedLook.fromRow(row);
  }

  /// Throws when there was nothing to delete.
  Future<void> deleteLook(String id) async {
    final me = await Sync.current();
    await _must(me, 'saved_looks', id);
    await me.change([Sync.remove('saved_looks', id)]);
  }
}

/// An outfit someone kept. It holds a copy of each piece, so it stays whole
/// when a piece leaves the wardrobe; only the person's own photo of that piece
/// goes, because deleting a piece deletes its photo.
class SavedLook {
  final String id, name;
  final String? occasion;
  final List<Map<String, dynamic>> pieces;
  final DateTime createdAt;
  const SavedLook({required this.id, required this.name, this.occasion, required this.pieces, required this.createdAt});

  factory SavedLook.fromRow(Map<String, dynamic> row) => SavedLook(
        id: row['id'] as String,
        name: row['name'] as String,
        occasion: row['occasion'] as String?,
        pieces: [for (final p in row['pieces'] as List) Map<String, dynamic>.from(p as Map)],
        createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
      );

  /// What is worn, in words: a look or a piece met again says it is kept already.
  static String wearing(Iterable<Map<String, dynamic>> pieces) => pieces.map((p) => '${Catalog.typeOf(p)} ${p['name']}').join(', ');

  /// Its clothes, to tell it from the other looks kept for the same occasion.
  /// Null when their names are longer than a look's may be.
  static String? nameFor(List<Map<String, dynamic>> pieces) {
    final body = [for (final p in pieces) if (Catalog.wornOrder(p) < 2) '${p['name']}'];
    return [body.join(', '), ...body, '${pieces.first['name']}'].where((n) => n.isNotEmpty && n.length <= 80).firstOrNull;
  }

  static Map<String, dynamic> copyOf(Map<String, dynamic> piece) => {
        for (final key in const ['id', 'name', 'category', 'image_url', 'image_credit', 'image_source']) key: piece[key],
      };
}
