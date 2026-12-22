import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shivanjay/services/own_photos.dart';
import 'package:shivanjay/services/photo_analysis.dart';

void main() {
  testWidgets('a photo is shrunk, turned upright, and loses its place', (tester) async {
    await tester.runAsync(() async {
      // Taken sideways: red on the left of the file is the top of the piece.
      final photo = img.Image(width: 2400, height: 1800);
      img.fill(photo, color: img.ColorRgb8(30, 60, 200));
      img.fillRect(photo, x1: 0, y1: 0, x2: 1199, y2: 1799, color: img.ColorRgb8(200, 30, 30));
      photo.exif.imageIfd.orientation = 6;
      photo.exif.imageIfd['Make'] = 'SecretCamera';
      final file = img.encodeJpg(photo);
      expect(latin1.decode(file), contains('SecretCamera'));

      final small = await OwnPhotos.shrink(file);
      final out = img.decodeJpg(small)!;
      expect((out.width, out.height), (675, 900));
      expect(out.getPixel(300, 100).r, greaterThan(150));
      expect(out.getPixel(300, 800).b, greaterThan(150));
      expect(out.exif.isEmpty, isTrue);
      expect(latin1.decode(small), isNot(contains('SecretCamera')));
    });
  });

  testWidgets('see-through parts turn white, small photos stay their size', (tester) async {
    await tester.runAsync(() async {
      final cutOut = img.Image(width: 80, height: 60, numChannels: 4); // fully transparent
      final out = img.decodeJpg(await OwnPhotos.shrink(img.encodePng(cutOut)))!;
      expect((out.width, out.height), (80, 60));
      expect(out.getPixel(40, 30).r, greaterThan(250));
    });
  });

  testWidgets('a file that is not a photo is refused', (tester) async {
    await tester.runAsync(() async {
      await expectLater(OwnPhotos.shrink(Uint8List.fromList(utf8.encode('hello'))), throwsA(isA<PhotoProblem>()));
    });
  });

  test('only paths are own photos', () {
    expect(OwnPhotos.isOwn('some-id/abc.jpg'), isTrue);
    expect(OwnPhotos.isOwn('https://images.unsplash.com/x'), isFalse);
    expect(OwnPhotos.isOwn(''), isFalse);
    expect(OwnPhotos.isOwn(null), isFalse);
    expect(OwnPhotos.source('https://a/b').files, isNull);
  });
}
