import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

Future<String?> readText(String name) async => (await _prefs).getString('store/$name');

Future<void> writeText(String name, String text) async {
  if (!await (await _prefs).setString('store/$name', text)) throw StateError('not stored');
}

Future<void> deleteText(String name) async => (await _prefs).remove('store/$name');

Future<bool> hasText(String name) async => (await _prefs).containsKey('store/$name');

// A browser has room for a few photos only, so the app keeps just the ones that
// wait to be uploaded.
Future<Uint8List?> readBytes(String name) async {
  final text = await readText(name);
  return text == null ? null : base64Decode(text);
}

Future<bool> hasBytes(String name) => hasText(name);

Future<void> writeBytes(String name, Uint8List bytes) => writeText(name, base64Encode(bytes));

Future<void> deleteBytes(String name) => deleteText(name);

Future<List<String>> filesIn(String folder) async => [
      for (final key in (await _prefs).getKeys()) if (key.startsWith('store/$folder/')) key.substring('store/$folder/'.length),
    ];

Future<void> deleteFolder(String folder) async {
  final prefs = await _prefs;
  for (final key in prefs.getKeys().where((k) => k.startsWith('store/$folder/')).toList()) {
    await prefs.remove(key);
  }
}
