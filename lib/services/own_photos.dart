import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local_store.dart';
import 'photo_analysis.dart' show PixelPhoto;
import 'sync.dart';

/// Photos people take of their own clothes, in a private folder of their own.
///
/// A piece's `image_url` is either a web link (a library photo) or, for these,
/// the path of the file: `<user id>/<random>.jpg`. A file never changes once
/// saved, so the phone downloads it once.
///
/// A photo is kept on the phone first, and `Sync` uploads it when it can. The
/// phone keeps its own file after that, so photos also show offline.
class OwnPhotos {
  static const _bucket = 'clothes';
  static const _year = Duration(days: 365);
  static final _files = CacheManager(Config('ownPhotos', stalePeriod: _year, maxNrOfCacheObjects: 100, fileService: _Files()));

  static SupabaseClient get _client => Supabase.instance.client;

  static String _file(String path) => 'photos/$path';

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

  /// Keeps a photo made by [shrink] on this phone and returns its path for
  /// `image_url`. Throws when the phone couldn't store it.
  static Future<String> save(String userId, Uint8List jpg) async {
    final path = '$userId/${Sync.newId().replaceAll('-', '')}.jpg';
    await LocalStore.writeBytes(_file(path), jpg);
    return path;
  }

  static bool _isJpeg(Uint8List? file) => file != null && file.length > 2 && file[0] == 0xFF && file[1] == 0xD8;

  /// Sends the phone's file to the account. False when there is no good file.
  static Future<bool> upload(String path) async {
    final jpg = await LocalStore.readBytes(_file(path));
    if (!_isJpeg(jpg)) return false;
    try {
      await _client.storage.from(_bucket).uploadBinary(
            path,
            jpg!,
            fileOptions: FileOptions(contentType: 'image/jpeg', cacheControl: '${_year.inSeconds}'),
          );
    } on StorageException catch (e) {
      // It arrived earlier; only the answer was lost.
      if (e.statusCode != '409' && e.error != 'Duplicate') rethrow;
    }
    if (kIsWeb) await LocalStore.deleteBytes(_file(path));
    return true;
  }

  static Future<bool> isHere(String path) => LocalStore.hasBytes(_file(path));

  /// Fetches a photo from the account and keeps it on this phone.
  static Future<Uint8List> bring(String path) async {
    final jpg = await _client.storage.from(_bucket).download(path);
    if (!_isJpeg(jpg)) throw StorageException('not a photo', statusCode: '404');
    // They signed out while it was on its way, and their photos left the phone.
    if (!path.startsWith('${_client.auth.currentUser?.id}/')) throw StorageException('signed out', statusCode: '404');
    if (!kIsWeb) LocalStore.writeBytes(_file(path), jpg).ignore(); // it is shown either way
    return jpg;
  }

  /// The phone's own file of a photo, or null.
  static Future<Uint8List?> onPhone(String path) async {
    final jpg = await LocalStore.readBytes(_file(path));
    return _isJpeg(jpg) ? jpg : null;
  }

  /// Deletes the file behind a piece that no longer uses it: here at once or
  /// when back online, and in the account. Library photos are only links, so
  /// there is nothing to delete.
  static Future<void> delete(String? imageUrl) async {
    if (!isOwn(imageUrl)) return;
    final me = await Sync.current();
    if (imageUrl!.startsWith('${me.id}/')) await me.change([Sync.removePhoto(imageUrl)], wait: false);
  }

  /// Deletes a photo from the account, then from this phone.
  static Future<void> remove(String path) async {
    await _client.storage.from(_bucket).remove([path]);
    await forgetFile(path);
  }

  static Future<void> forgetFile(String path) async {
    await LocalStore.deleteBytes(_file(path));
    _files.removeFile(source(path).url).ignore();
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

  /// Deletes [userId]'s photos on this phone that aren't in [used]. The app can
  /// be closed after a photo was kept and before its piece was.
  static Future<void> forgetOthers(String userId, Set<String> used) async {
    for (final name in await LocalStore.filesIn('photos/$userId')) {
      if (!used.contains('$userId/$name')) await forgetFile('$userId/$name');
    }
  }

  /// Clears [userId]'s photos from this phone, or everybody's.
  static Future<void> forgetFolder([String? userId]) async {
    await LocalStore.deleteFolder(userId == null ? 'photos' : 'photos/$userId');
    _files.emptyCache().ignore();
  }
}

/// The phone's own file when there is one; otherwise asks the account for it,
/// as the person who is signed in.
class _Files extends FileService {
  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    final path = url.split('/${OwnPhotos._bucket}/').last;
    try {
      return _File(await OwnPhotos.onPhone(path) ?? await OwnPhotos.bring(path));
    } on StorageException {
      return _File(Uint8List(0), statusCode: 404);
    }
  }
}

class _File implements FileServiceResponse {
  final Uint8List bytes;
  @override
  final int statusCode;
  _File(this.bytes, {this.statusCode = 200});

  @override
  Stream<List<int>> get content => Stream.value(bytes);
  @override
  int get contentLength => bytes.length;
  @override
  DateTime get validTill => DateTime.now().add(OwnPhotos._year);
  @override
  String? get eTag => null;
  @override
  String get fileExtension => '.jpg';
}
