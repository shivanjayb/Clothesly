import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

/// Where documents go; tests point this at a folder of their own.
Future<Directory> Function() storeFolder = getApplicationSupportDirectory;

/// Kept here instead of on the disk while tests haven't chosen a folder, because
/// the disk never answers inside a widget test.
@visibleForTesting
Map<String, Uint8List>? memory;
Map<String, Uint8List>? get _memory => storeFolder == getApplicationSupportDirectory ? memory : null;

final _last = <String, Future<void>>{};

Future<String> _path(String name) async {
  assert(!name.contains('..'));
  return '${(await storeFolder()).path}/store/$name';
}

Future<String?> readText(String name) async {
  final bytes = await readBytes('$name.json');
  return bytes == null ? null : utf8.decode(bytes);
}

Future<void> writeText(String name, String text) => writeBytes('$name.json', utf8.encode(text));

Future<void> deleteText(String name) => deleteBytes('$name.json');

Future<Uint8List?> readBytes(String name) async {
  if (_memory case final memory?) return memory[name];
  await _last[name]?.catchError((_) {});
  final file = File(await _path(name));
  return await file.exists() ? file.readAsBytes() : null;
}

Future<bool> hasText(String name) => hasBytes('$name.json');

Future<bool> hasBytes(String name) async => _memory?.containsKey(name) ?? File(await _path(name)).exists();

/// One write at a time for each document, and never half a file.
Future<void> writeBytes(String name, Uint8List bytes) async {
  if (_memory case final memory?) {
    memory[name] = bytes;
    return;
  }
  return _after(name, () async {
    final path = await _path(name);
    final part = File('$path.part');
    await part.parent.create(recursive: true);
    try {
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(path);
    } catch (_) {
      await part.delete().then<void>((_) {}, onError: (_) {}); // or a full phone would only get fuller
      rethrow;
    }
  });
}

Future<void> deleteBytes(String name) async {
  if (_memory case final memory?) {
    memory.remove(name);
    return;
  }
  return _after(name, () async {
    final file = File(await _path(name));
    if (await file.exists()) await file.delete();
  });
}

/// The names of the files in [folder] itself, without its path.
Future<List<String>> filesIn(String folder) async {
  if (_memory case final memory?) {
    return [for (final name in memory.keys) if (name.startsWith('$folder/')) name.substring(folder.length + 1)];
  }
  final all = Directory(await _path(folder));
  return [if (await all.exists()) await for (final f in all.list()) if (f is File) f.uri.pathSegments.last];
}

Future<void> deleteFolder(String folder) async {
  if (_memory case final memory?) return memory.removeWhere((name, _) => name.startsWith('$folder/'));
  // What is still being written into it has to be there to be deleted.
  await Future.wait([for (final MapEntry(:key, :value) in _last.entries) if (key.startsWith('$folder/')) value.catchError((_) {})]);
  final all = Directory(await _path(folder));
  if (await all.exists()) await all.delete(recursive: true);
}

Future<void> _after(String name, Future<void> Function() work) {
  final turn = (_last[name] ?? Future.value()).catchError((_) {}).then((_) => work());
  _last[name] = turn;
  return turn.whenComplete(() {
    if (identical(_last[name], turn)) _last.remove(name);
  });
}
