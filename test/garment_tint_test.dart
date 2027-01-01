import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/color_harmony.dart';
import 'package:shivanjay/services/garment_reader_find.dart' show labGap;
import 'package:shivanjay/services/photo_analysis.dart' show rgbToLab;
import 'package:shivanjay/widgets/garment.dart';

/// A tiny copy of a piece: [cloth] in the middle, [around] at the sides.
PhotoColour _photo(int cloth, {int around = 0xFFFFFF}) {
  final rgba = ByteData(24 * 30 * 4);
  for (var i = 0; i < 24 * 30; i++) {
    final x = i % 24;
    rgba.setUint32(i * 4, (x > 5 && x < 18 ? cloth : around) << 8 | 0xFF);
  }
  return PhotoColour.of(rgba, 24);
}

double _gap(Color a, Color b) {
  (double, double, double) lab(Color c) => rgbToLab((c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round());
  return labGap(lab(a), lab(b), light: 1);
}

void main() {
  Color tint(String name, [PhotoColour? photo]) => GarmentTint.tint(name, 'Top', photo);

  test('a name that is nearly right gives nearly the same 3D color', () {
    // Both names fit this dark red about as well.
    final photo = _photo(0x6E2028);
    expect(_gap(tint('Red shirt'), tint('Burgundy shirt')), greaterThan(25), reason: 'by name alone');
    expect(_gap(tint('Red shirt', photo), tint('Burgundy shirt', photo)), lessThan(15));
  });

  test('a color someone put right wins over the photo', () {
    final photo = _photo(0x23262F); // very dark
    for (final name in ['Red shirt', 'Yellow shirt', 'White shirt']) {
      expect(tint(name, photo), swatchIn(name)!.color, reason: name);
    }
  });

  test('dark denim stays dark denim, never a brighter blue than the photo or the name', () {
    double strength(Color c) {
      final (_, a, b) = rgbToLab((c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round());
      return sqrt(a * a + b * b);
    }

    const cloth = 0x1E4463; // an ordinary pair of dark jeans
    for (final name in ['Navy jeans', 'Blue jeans', 'Denim jacket']) {
      final most = max(strength(const Color(0xFF000000 | cloth)), strength(swatchIn(name.toLowerCase())!.color));
      expect(strength(tint(name, _photo(cloth))), lessThan(most + 1), reason: name);
    }
  });

  test('black and white keep the folds of the 3D clothes visible', () {
    expect(_gap(tint('Black shirt', _photo(0x050505)), swatchIn('black')!.color), lessThan(6));
    expect(_gap(tint('White shirt', _photo(0xF0F0F0)), swatchIn('white')!.color), lessThan(6));
  });

  test('a photo with a room around the piece doesn’t change what the name says', () {
    expect(tint('Red shirt', _photo(0x6E2028, around: 0x8A8378)), swatchIn('red')!.color);
    expect(tint('Red shirt'), swatchIn('red')!.color);
  });

  test('without a color in the name the photo says it', () {
    expect(_gap(tint('Shirt', _photo(0xB03030)), const Color(0xFFB03030)), lessThan(3));
  });
}
