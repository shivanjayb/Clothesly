import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;

void main() {
  late Directory folder;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('store');
    disk.storeFolder = () async => folder;
  });
  tearDown(() => folder.delete(recursive: true));

  test('keeps a document, and the last write wins', () async {
    expect(await LocalStore.read('clothes/me'), isNull);
    await Future.wait([for (var i = 0; i < 20; i++) LocalStore.write('clothes/me', {'n': i})]);
    expect(await LocalStore.read('clothes/me'), {'n': 19});
    await LocalStore.delete('clothes/me');
    expect(await LocalStore.read('clothes/me'), isNull);
  });

  test('a damaged document reads as none', () async {
    await File('${folder.path}/store/x.json').create(recursive: true).then((f) => f.writeAsString('{"half'));
    expect(await LocalStore.read('x'), isNull);
  });
}
