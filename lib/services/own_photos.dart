import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'photo_analysis.dart' show PixelPhoto;

/// Photos people take of their own clothes, in a private folder of their own.
///
/// A piece's `image_url` is either a web link (a library photo) or, for these,
/// the path of the file: `<user id>/<random>.jpg`. A file never changes once
/// saved, so the phone downloads it once.
class OwnPhotos {
  static const _bucket = 'clothes';
  static const _year = Duration(days: 365);
  static final _files = CacheManager(Config('ownPhotos', stalePeriod: _year, maxNrOfCacheObjects: 600, fileService: _SignedIn()));

  static SupabaseClient get _client => Supabase.instance.client;

  static bool isOwn(String? imageUrl) => imageUrl != null && imageUrl.isNotEmpty && !imageUrl.startsWith('http');

  /// Where to load a piece's picture from, and the cache that may ask for it.
  static ({String url, CacheManager? files}) source(String imageUrl) => isOwn(imageUrl)
      ? (url: '${_client.storage.url}/object/authenticated/$_bucket/$imageUrl', files: _files)
      : (url: imageUrl, files: null);

  /// A small, upright copy without the place or camera details phones add.
  /// Throws `PhotoProblem` when the file isn't a photo.
  static Future<Uint8List> shrink(Uint8List file) async => compute(_encode, await PixelPhoto.decode(file, longest: 900));

  static Uint8List _encode(PixelPhoto photo) {
    final rgba = photo.rgba;
    // See-through parts turn white; the pixels already have their alpha applied.
    for (var i = 0; i < rgba.length; i += 4) {
      final gap = 255 - rgba[i + 3];
      if (gap == 0) continue;
      for (var c = i; c < i + 3; c++) {
        rgba[c] = min(255, rgba[c] + gap);
      }
    }
    final image = img.Image.fromBytes(width: photo.width, height: photo.height, bytes: rgba.buffer, numChannels: 4);
    return img.encodeJpg(image, quality: 80, chroma: img.JpegChroma.yuv420);
  }

  /// Uploads a photo made by [shrink] and returns its path for `image_url`.
  static Future<String> save(String userId, Uint8List jpg) async {
    final random = Random.secure();
    final name = [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    final path = '$userId/$name.jpg';
    await _client.storage.from(_bucket).uploadBinary(
          path,
          jpg,
          fileOptions: FileOptions(contentType: 'image/jpeg', cacheControl: '${_year.inSeconds}'),
        );
    try {
      await _files.putFile(source(path).url, jpg, maxAge: _year, fileExtension: 'jpg');
    } catch (_) {
      // It will be downloaded when it's shown.
    }
    return path;
  }

  /// Deletes the file behind a piece that no longer uses it. Library photos are
  /// only links, so there is nothing to delete.
  static Future<void> delete(String? imageUrl) async {
    if (!isOwn(imageUrl)) return;
    await _client.storage.from(_bucket).remove([imageUrl!]);
    await _files.removeFile(source(imageUrl).url);
  }

  /// Deletes every photo the person saved, a page at a time. Throws when some stay.
  static Future<void> deleteAll(String userId) async {
    final folder = _client.storage.from(_bucket);
    while (true) {
      final page = await folder.list(path: userId, searchOptions: const SearchOptions(limit: 100));
      if (page.isEmpty) return;
      final gone = await folder.remove([for (final file in page) '$userId/${file.name}']);
      if (gone.isEmpty) throw StateError('photos were not deleted');
    }
  }

  /// Clears the copies on this phone, for signing out.
  static Future<void> forget() => _files.emptyCache();
}

/// Asks for a photo as the person who is signed in.
class _SignedIn extends HttpFileService {
  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    final client = OwnPhotos._client;
    if (client.auth.currentSession?.isExpired ?? false) await client.auth.refreshSession();
    return super.get(url, headers: {
      ...?headers,
      ...client.storage.headers,
      'Authorization': 'Bearer ${client.auth.currentSession?.accessToken}',
    });
  }
}
