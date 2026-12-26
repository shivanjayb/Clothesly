import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'catalog.dart';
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
    if (user == null) return {..._guest};

    final response = await client
        .from('profiles')
        .select()
        .eq('id', user.id)
        .maybeSingle();
    // The database fills this in for new accounts; nobody chose it.
    if (response?['location'] == 'Seattle, WA') return {...response!, 'location': null};
    return response;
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

  /// Moves a style made as a guest to the account just signed in to, unless the
  /// account has its own. True when the account ends up with one.
  Future<bool> bringGuestStyle() async {
    if (await getStyle() != null) return true;
    final mine = StyleProfile.fromRow(_guest);
    if (mine == null) return false;
    await saveStyle(mine);
    _guest.clear();
    return true;
  }

  /// Saves the style words (never a photo); null forgets them. Throws when
  /// nothing was stored.
  Future<void> saveStyle(StyleProfile? style) async {
    final user = client.auth.currentUser;
    if (user == null) return _guest.addAll(style?.toRow() ?? StyleProfile.emptyRow);
    final saved = await client
        .from('profiles')
        .update({...(style?.toRow() ?? StyleProfile.emptyRow), 'updated_at': DateTime.now().toIso8601String()})
        .eq('id', user.id)
        .select('id');
    if (saved.isEmpty) throw StateError('no profile row');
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
    
    return List<Map<String, dynamic>>.from(response);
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
    final wears = (await getStyle())?.wears ?? Wears.both;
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
}
