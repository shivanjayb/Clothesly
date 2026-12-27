import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What Google Play and the privacy policy count on. Easy to undo by accident,
/// and nobody would notice until a review or a leak.
void main() {
  String read(String path) => File('android/app/$path').readAsStringSync();
  final manifest = read('src/main/AndroidManifest.xml');

  test('asks for nothing the app does not use', () {
    final asked = [
      for (final m in RegExp(r'<uses-permission android:name="android\.permission\.(\w+)"([^>]*)>').allMatches(manifest))
        if (!m[2]!.contains('tools:node="remove"')) m[1],
    ];
    expect(asked, ['INTERNET', 'ACCESS_COARSE_LOCATION', 'POST_NOTIFICATIONS', 'RECEIVE_BOOT_COMPLETED']);
  });

  test('nothing private leaves in a backup or a move to a new phone', () {
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_none"'));
    expect(manifest, contains('android:fullBackupContent="@xml/backup_none"'));
    final rules = read('src/main/res/xml/data_extraction_none.xml');
    for (final way in ['cloud-backup', 'device-transfer']) {
      final part = rules.split('<$way>')[1].split('</$way>')[0];
      for (final place in ['root', 'file', 'database', 'sharedpref', 'external']) {
        expect(part, contains('<exclude domain="$place" path="." />'));
      }
    }
  });

  test('talks over https only', () {
    expect(manifest, contains('android:networkSecurityConfig="@xml/https_only"'));
    expect(read('src/main/res/xml/https_only.xml'), contains('cleartextTrafficPermitted="false"'));
  });

  test('release builds are not shrunk, which would break photo reading', () {
    final gradle = read('build.gradle.kts');
    expect(gradle, contains('isMinifyEnabled = false'));
    expect(gradle, contains('isShrinkResources = false'));
  });
}
