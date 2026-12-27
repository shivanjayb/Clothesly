import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/sync.dart';

/// Every test starts on a phone with nothing kept on it. Documents are kept in
/// memory, because files are never read while a widget test holds the clock.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUpAll(() {
    final folder = Directory.systemTemp.createTempSync('clothesly').path;
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => folder);
  });
  setUp(() {
    disk.memory = {};
    Sync.restart();
  });
  await testMain();
}
