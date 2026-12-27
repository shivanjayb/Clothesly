import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where documents go; tests point this at a folder of their own.
Future<Directory> Function() storeFolder = getApplicationSupportDirectory;

final _last = <String, Future<void>>{};

Future<File> _file(String name) async {
  assert(!name.contains('..'));
  return File('${(await storeFolder()).path}/store/$name.json');
}

Future<String?> readText(String name) async {
  await _last[name]?.catchError((_) {});
  final file = await _file(name);
  return await file.exists() ? file.readAsString() : null;
}

/// One write at a time for each document, and never half a file.
Future<void> writeText(String name, String text) => _after(name, () async {
      final file = await _file(name);
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsString(text, flush: true);
      await part.rename(file.path);
    });

Future<void> deleteText(String name) => _after(name, () async {
      final file = await _file(name);
      if (await file.exists()) await file.delete();
    });

Future<void> _after(String name, Future<void> Function() work) =>
    _last[name] = (_last[name] ?? Future.value()).catchError((_) {}).then((_) => work());
