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

  test('Google Play offers it to devices that cannot tell where they are', () {
    expect(manifest, contains('<uses-feature android:name="android.hardware.location" android:required="false" />'));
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

  test('release builds are shrunk, except for what is found by name', () {
    final gradle = read('build.gradle.kts');
    expect(gradle, contains('isMinifyEnabled = true')); // Google Play wants less than 10 MB of code
    expect(gradle, contains('"proguard-rules.pro"'));
    expect(gradle, contains('isShrinkResources = false'));
    final rules = read('proguard-rules.pro');
    final own = RegExp(r'namespace = "(.+)"').firstMatch(gradle)![1];
    // Without these, photo reading breaks, and only in release builds. check_android.py looks into the build itself.
    for (final package in [own, 'io.flutter', 'com.google', 'org.tensorflow.lite', 'com.github.dart_lang', 'androidx.work', 'androidx.room']) {
      expect(rules, contains('\n-keep class $package.** { *; }\n'));
    }
  });

  test('the store page fits what Google Play allows', () {
    const longest = {'title': 30, 'short-description': 80, 'full-description': 4000, 'whats-new': 500};
    for (final MapEntry(key: name, value: most) in longest.entries) {
      final text = File('store/play/$name.txt').readAsStringSync().trim();
      expect(text.length, inInclusiveRange(1, most), reason: name);
      expect(text, isNot(matches(RegExp(r'\b(AI|best|free|#1)\b', caseSensitive: false))), reason: name);
    }
    (int, int, int) png(String path) {
      final d = File('store/play/$path').readAsBytesSync().buffer.asByteData();
      return (d.getUint32(16), d.getUint32(20), d.getUint8(25)); // width, height, kind of color
    }

    const noAlpha = 2;
    expect(png('feature-graphic.png'), (1024, 500, noAlpha));
    expect(png('icon-512.png').$1, 512);
    final phone = Directory('store/play/phone').listSync().whereType<File>().toList();
    expect(phone.length, inInclusiveRange(2, 8));
    for (final file in phone) {
      expect(png('phone/${file.uri.pathSegments.last}'), (1080, 2400, noAlpha));
      expect(file.lengthSync(), lessThan(8 * 1024 * 1024));
    }
  });
}
