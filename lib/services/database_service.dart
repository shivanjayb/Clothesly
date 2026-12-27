import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'body_model.dart';
import 'catalog.dart';
import 'local_store.dart';
import 'outfit_photos.dart';
import 'own_photos.dart';
import 'sample_wardrobe.dart';
import 'style_profile.dart';

/// Thrown when a write needs an account but nobody is signed in.
class NotSignedInException implements Exception {
  const NotSignedInException();
  @override
  String toString() => 'Sign in to save your changes.';
}

class DatabaseService {
  /// True when a real account is signed in (guests can browse but not save).
  static bool get isSignedIn => client.auth.currentUser != null;

  static final client = Supabase.instance.client;

  // ─── Profile Logic ─────────────────────────────────────────────────────────

  /// A guest's own settings, kept in memory until the app closes.
  static final _guest = <String, dynamic>{};

  /// Fetch user profile
  Future<Map<String, dynamic>?> getProfile() async {
    final user = client.auth.currentUser;
    if (user == null) {
      await null; // a screen may be asking while it is being built
      return _show({..._guest}, null);
    }
    if (_seen.$1 != user.id) {
      await null;
      _show(null, user.id); // not the last person's model, however long this takes
    }

    final saves = _saves;
    final response = await client
        .from('profiles')
        .select()
        .eq('id', user.id)
        .maybeSingle();
    final model = response == null ? null : response['model'] ?? await LocalStore.read('model/${user.id}');
    final row = response == null
        ? null
        : {
            ...response,
            // The database fills this in for new accounts; nobody chose it.
            if (response['location'] == 'Seattle, WA') 'location': null,
            if (model is Map) 'model': model,
          };
    // Something saved in the meantime is newer than this answer.
    return saves == _saves ? _show(row, user.id) : row;
  }

  static (String?, Map<String, dynamic>?) _seen = (null, null);
  static int _saves = 0;

  /// The profile as last read or saved, if that was this person's.
  static Map<String, dynamic>? get _row => _seen.$1 == client.auth.currentUser?.id ? _seen.$2 : null;

  /// Every screen's 3D model follows the profile of [user], unless they have
  /// left by the time it is here.
  static Map<String, dynamic>? _show(Map<String, dynamic>? row, String? user) {
    if (user != client.auth.currentUser?.id) return row;
    _seen = (user, row);
    BodyModel.current.value = BodyModel.fromRow(row);
    return row;
  }

  /// The model's settings with [changes] made; null takes one away.
  Map<String, dynamic> _modelWith(Map<String, Object?> changes) =>
      <String, dynamic>{...?(_row?['model'] as Map?)?.cast<String, dynamic>(), ...changes}..removeWhere((_, v) => v == null);

  /// Saves settings of the 3D model: `figure`, `size`, `skin` and `hair_color`
  /// as `#rrggbb`, `hair`, and `shoulders`, `waist`, `hips` from a body photo.
  /// Throws when nothing was stored.
  Future<void> saveModel(Map<String, Object?> changes) async {
    await getProfile(); // another phone may have changed it
    await _saveProfile({'model': _modelWith(changes)});
  }

  /// Update user profile settings
  Future<void> updateProfile({
    String? fullName,
    double? tempSensitivity,
    String? tempUnit,
    String? location,
  }) async {
    final updates = {
      if (fullName != null) 'full_name': fullName,
      if (tempSensitivity != null) 'temp_sensitivity': tempSensitivity,
      if (tempUnit != null) 'temp_unit': tempUnit,
      if (location != null) 'location': location,
      'updated_at': DateTime.now().toIso8601String(),
    };

    final user = client.auth.currentUser;
    if (user == null) return _guest.addAll(updates);
    await client.from('profiles').update(updates).eq('id', user.id);
  }

  Future<StyleProfile?> getStyle() async => StyleProfile.fromRow(await getProfile());

  Future<AboutYou> getAbout() async => AboutYou.fromRow(await getProfile());

  /// Moves the style and details given as a guest to the account just signed in
  /// to, without replacing anything the account has. True when the account ends
  /// up with a style.
  Future<bool> bringGuestStyle() async {
    final account = await getProfile();
    final style = StyleProfile.fromRow(_guest);
    final hasStyle = StyleProfile.fromRow(account) != null;
    // What an account says of skin and shape stands; the guest's own would hide it.
    final model = {
      for (final MapEntry(:key, :value) in ((_guest['model'] as Map?) ?? const {}).entries)
        if (!hasStyle || !const {'skin', 'shoulders', 'waist', 'hips'}.contains(key)) key: value,
    };
    final bring = {
      if (!hasStyle) ...?style?.toRow(),
      if (account?['model'] == null && model.isNotEmpty) 'model': model,
      for (final MapEntry(:key, :value) in AboutYou.fromRow(_guest).toRow().entries)
        if (value != null && '${account?[key] ?? ''}'.trim().isEmpty) key: value,
    };
    if (bring.isNotEmpty) await _saveProfile(bring);
    _guest.clear(); // so it can't follow the next person who signs in here
    return hasStyle || style != null;
  }

  /// Saves the style words (never a photo); null forgets them. Throws when
  /// nothing was stored.
  Future<void> saveStyle(StyleProfile? style) async {
    await getProfile(); // another phone may have changed it
    final columns = style?.toRow() ?? StyleProfile.emptyRow;
    // What a photo said goes when they say something else, or want it forgotten.
    final model = _modelWith({
      if (style == null || columns['skin_depth'] != _row?['skin_depth'] || columns['undertone'] != _row?['undertone']) 'skin': null,
      if (style == null || columns['body_shape'] != _row?['body_shape']) ...{'shoulders': null, 'waist': null, 'hips': null},
    });
    await _saveProfile({...columns, if (model.length != ((_row?['model'] as Map?)?.length ?? 0)) 'model': model});
  }

  /// Saves what someone says about themselves; parts left out are cleared.
  /// Throws when nothing was stored.
  Future<void> saveAbout(AboutYou about) => _saveProfile(about.toRow());

  Future<void> _saveProfile(Map<String, dynamic> columns) async {
    final user = client.auth.currentUser;
    if (user == null) {
      _guest.addAll(columns);
      _show({..._guest}, null);
      return;
    }
    Future<void> send(Map<String, dynamic> columns) async {
      final saved = await client
          .from('profiles')
          .update({...columns, 'updated_at': DateTime.now().toIso8601String()})
          .eq('id', user.id)
          .select('id');
      if (saved.isEmpty) throw StateError('no profile row');
    }

    try {
      await send(columns);
      if (columns.containsKey('model')) await LocalStore.delete('model/${user.id}').catchError((_) {});
    } on PostgrestException catch (e) {
      // A database from before there were models: keep it on this phone.
      if (!columns.containsKey('model') || !(e.code == 'PGRST204' || e.code == '42703')) rethrow;
      await LocalStore.write('model/${user.id}', columns['model']);
      if (columns.length > 1) await send({...columns}..remove('model'));
    }
    _saves++;
    _show({...?_row, ...columns}, user.id);
  }

  // ─── Clothes Logic ─────────────────────────────────────────────────────────

  /// Fetch all clothes for the current user
  Future<List<Map<String, dynamic>>> getClothes() async {
    final user = client.auth.currentUser;
    if (user == null) return [];

    final response = await client
        .from('clothes')
        .select()
        .eq('user_id', user.id)
        .order('created_at', ascending: false);
    
    return [for (final row in response) {...row, 'favorite': row['favorite'] == true}];
  }

  /// Throws when nothing was stored.
  Future<void> setFavorite(String id, bool favorite) async {
    if (client.auth.currentUser == null) throw const NotSignedInException();
    final saved = await client.from('clothes').update({'favorite': favorite}).eq('id', id).select('id');
    if (saved.isEmpty) throw StateError('no such piece');
  }

  /// Add a new clothing item. [photo] is the person's own, from `OwnPhotos.shrink`.
  Future<void> addCloth({
    required String name,
    required String category,
    Uint8List? photo,
    String? imageUrl,
    String? imageCredit,
    String? imageSource,
    List<String> weatherTags = const [],
    bool favorite = false,
  }) async {
    final user = client.auth.currentUser;
    if (user == null) throw const NotSignedInException();

    await _withPhoto(
      user.id,
      photo,
      (path) => client.from('clothes').insert({
        'user_id': user.id,
        'name': name,
        'category': category,
        'image_url': path ?? imageUrl,
        'image_credit': ?imageCredit,
        'image_source': ?imageSource,
        'weather_tags': weatherTags,
        if (favorite) 'favorite': true,
      }),
    );
  }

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
    final user = client.auth.currentUser;
    if (user == null) throw const NotSignedInException();

    final before = item['image_url'] as String?;
    await _withPhoto(user.id, photo, (path) async {
      final saved = await client
          .from('clothes')
          .update({
            'name': name,
            'category': category,
            'image_url': path ?? imageUrl,
            'image_credit': path == null ? imageCredit : null,
            'image_source': path == null ? imageSource : null,
            'weather_tags': weatherTags,
          })
          .eq('id', item['id'] as String)
          .select('id');
      if (saved.isEmpty) throw StateError('no such piece');
    });
    if (photo != null || imageUrl != before) OwnPhotos.delete(before).ignore();
  }

  /// Uploads [photo] first, so a piece never points at a missing file. If the
  /// database refuses the write the photo is taken back; if there was no answer
  /// it stays, because the write may have worked.
  Future<void> _withPhoto(String userId, Uint8List? photo, Future<void> Function(String? path) write) async {
    final path = photo == null ? null : await OwnPhotos.save(userId, photo);
    try {
      await write(path);
    } catch (e) {
      if (e is PostgrestException || e is StateError) OwnPhotos.delete(path).ignore();
      rethrow;
    }
  }

  /// Delete a clothing item. Its own photo stays until `OwnPhotos.delete`, so
  /// that Undo can bring the piece back whole.
  Future<void> deleteCloth(String id) async {
    if (client.auth.currentUser == null) throw const NotSignedInException();
    await client.from('clothes').delete().eq('id', id);
  }

  /// Adds the sample wardrobe in one insert. Returns how many pieces it added.
  Future<int> seedWardrobe() async {
    final user = client.auth.currentUser;
    if (user == null) throw const NotSignedInException();
    final profile = await getProfile();
    final wears = StyleProfile.fromRow(profile)?.wears ?? AboutYou.fromRow(profile).gender?.wears ?? Wears.both;
    final rows = [
      for (final (:piece, :photo) in sampleWardrobe(await PhotoLibrary.load(), wears))
        {
          'user_id': user.id,
          'name': piece.name,
          'category': piece.category,
          'image_url': photo?.url,
          'image_credit': photo?.credit,
          'image_source': photo?.source,
          'weather_tags': Catalog.weatherTagsFor(piece.category.split(' - ').first),
        },
    ];
    await client.from('clothes').insert(rows);
    return rows.length;
  }

  // ─── Saved Looks ───────────────────────────────────────────────────────────

  /// Looks someone kept, newest first.
  Future<List<SavedLook>> getLooks() async {
    final user = client.auth.currentUser;
    if (user == null) return [];
    final rows = await client.from('saved_looks').select().eq('user_id', user.id).order('created_at', ascending: false);
    return rows.map(SavedLook.fromRow).toList();
  }

  Future<SavedLook> saveLook({
    required String name,
    String? occasion,
    required List<Map<String, dynamic>> pieces,
  }) async {
    final user = client.auth.currentUser;
    if (user == null) throw const NotSignedInException();
    final row = await client
        .from('saved_looks')
        .insert({
          'user_id': user.id,
          'name': name.trim(),
          'occasion': occasion,
          'pieces': pieces.map(SavedLook.copyOf).toList(),
        })
        .select()
        .single();
    return SavedLook.fromRow(row);
  }

  /// Throws when there was nothing to delete.
  Future<void> deleteLook(String id) async {
    if (client.auth.currentUser == null) throw const NotSignedInException();
    final gone = await client.from('saved_looks').delete().eq('id', id).select('id');
    if (gone.isEmpty) throw StateError('no such look');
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

  static Map<String, dynamic> copyOf(Map<String, dynamic> piece) => {
        for (final key in const ['id', 'name', 'category', 'image_url', 'image_credit', 'image_source']) key: piece[key],
      };
}
