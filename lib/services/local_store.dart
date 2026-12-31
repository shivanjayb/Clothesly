import 'dart:convert';
import 'dart:typed_data';

import 'local_store_web.dart' if (dart.library.io) 'local_store_io.dart' as disk;

/// Small documents kept on this phone, so the app also works offline. Each is
/// one JSON value under a name such as `clothes/<user id>`.
///
/// Reading never throws: a missing or damaged document is null. Writing throws
/// when the phone couldn't store it, so nobody is told it was saved.
class LocalStore {
  static Future<Object?> read(String name) async {
    try {
      final text = await disk.readText(name);
      return text == null ? null : jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String name, Object? value) => disk.writeText(name, jsonEncode(value));

  static Future<void> delete(String name) => disk.deleteText(name);

  // Files, such as photos, by the same rules. Their names carry an extension.

  static Future<Uint8List?> readBytes(String name) async {
    try {
      return await disk.readBytes(name);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> hasBytes(String name) => disk.hasBytes(name);

  static Future<void> writeBytes(String name, Uint8List bytes) => disk.writeBytes(name, bytes);

  static Future<void> deleteBytes(String name) => disk.deleteBytes(name);

  static Future<List<String>> filesIn(String folder) => disk.filesIn(folder);

  /// Whether [name] was ever written, also when it can't be read any more.
  static Future<bool> has(String name) => disk.hasBytes('$name.json');

  /// Deletes everything kept under [folder].
  static Future<void> deleteFolder(String folder) => disk.deleteFolder(folder);
}
