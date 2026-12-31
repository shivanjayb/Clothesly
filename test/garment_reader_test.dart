import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/garment_kinds.dart';
import 'package:shivanjay/services/garment_reader_find.dart';
import 'package:shivanjay/services/garment_reader_queue.dart';
import 'package:shivanjay/services/photo_analysis.dart' show PixelPhoto;

/// Stands in for the models on drawings of flat colors: a tap takes everything
/// of the color it lands on, and a color says what the thing is.
class _Models {
  final Map<String, List<(String, int, int, int)>> looks;
  final ran = <String>[];
  _Models(this.looks);

  Future<Float32List> call(String model, Float32List input) async {
    ran.add(model);
    switch (model) {
      case 'wear': // nobody in it
        final out = Float32List(256 * 256 * 6);
        for (var i = 0; i < out.length; i += 6) {
          out[i] = 1;
        }
        return out;
      case 'touch':
        var (x, y, n) = (0, 0, 0);
        for (var i = 0; i < 512 * 512; i++) {
          if (input[i * 4 + 3] == 1) (x, y, n) = (x + i % 512, y + i ~/ 512, n + 1);
        }
        final at = ((y ~/ n) * 512 + x ~/ n) * 4;
        final out = Float32List(512 * 512);
        for (var i = 0; i < out.length; i++) {
          final far = [for (var c = 0; c < 3; c++) (input[i * 4 + c] - input[at + c]).abs()].reduce((a, b) => a + b);
          out[i] = far < 0.2 ? 1 : 0;
        }
        return out;
      case 'kind':
        // A color in the upper half of the cut-out.
        final i = (45 * 224 + 112) * 3;
        var (name, least) = ('', double.infinity);
        for (final e in looks.entries) {
          for (final (_, r, g, b) in e.value) {
            final d = (input[i] - r).abs() + (input[i + 1] - g).abs() + (input[i + 2] - b).abs();
            if (d < least) (name, least) = (e.key, d);
          }
        }
        return Float32List.fromList([for (final k in garmentKinds) k.name == name ? 10 : 0, for (final _ in garmentColours) 0]);
    }
    throw StateError(model);
  }
}

const _floor = (205, 196, 180), _red = (190, 30, 40), _navy = (28, 38, 78), _black = (22, 22, 24);

PixelPhoto _photo(List<((int, int, int), int, int, int, int)> things) {
  final p = img.Image(width: 400, height: 500, numChannels: 4);
  img.fill(p, color: img.ColorRgba8(_floor.$1, _floor.$2, _floor.$3, 255));
  for (final (c, x, y, w, h) in things) {
    img.fillRect(p, x1: x, y1: y, x2: x + w - 1, y2: y + h - 1, color: img.ColorRgba8(c.$1, c.$2, c.$3, 255));
  }
  return PixelPhoto(p.getBytes(order: img.ChannelOrder.rgba), p.width, p.height);
}

void main() {
  final nothing = garmentKinds.firstWhere((k) => !k.isClothing && k.name != 'outfit').name;
  _Models models() => _Models({
        't-shirt': [('', _red.$1, _red.$2, _red.$3)],
        'jeans': [('', _navy.$1, _navy.$2, _navy.$3)],
        'sneakers': [('', _black.$1, _black.$2, _black.$3)],
        nothing: [('', _floor.$1, _floor.$2, _floor.$3), ('', 255, 255, 255)],
      });

  test('every kind has a type and style the app knows', () {
    for (final k in garmentKinds.where((k) => k.isClothing)) {
      expect(Catalog.types, contains(k.type), reason: k.name);
      expect(Catalog.styles, contains(k.style), reason: k.name);
    }
    for (final type in Catalog.types) {
      expect(kindsOf(type), isNotEmpty, reason: type);
    }
    for (final name in ['t-shirt', 'jeans', 'sneakers']) {
      expect(garmentKinds.where((k) => k.name == name), isNotEmpty, reason: name);
    }
    expect(colourNames.toSet(), hasLength(colourNames.length));
  });

  test('the model has a mark for every color the app names', () {
    expect(garmentColours.map((c) => c.name).toSet(), colourNames.toSet());
    expect(garmentColours, hasLength(colourNames.length));
    expect(garmentColours.every((c) => c.looksLike.isNotEmpty), isTrue);
  });

  test('a clear color gets one name, a close one the few it could be', () {
    List<Lab> cloth(double l, double a, double b) => List.filled(50, (l, a, b));
    List<double> marks(String name) => [for (final c in garmentColours) c.name == name ? 4 : 0];
    expect(coloursLike(cloth(40, 45, 22)), ['Red']);
    expect(coloursLike(cloth(68, 2, 50)), ['Yellow']);
    expect(coloursLike(const []), isEmpty);

    final dark = coloursLike(cloth(24, 1, -4)); // between black, charcoal and navy
    expect(dark.length, inInclusiveRange(2, 3));
    expect(['Black', 'Charcoal', 'Navy'], containsAll(dark));
    // What the picture looks like to the model settles it.
    for (final name in ['Navy', 'Black']) {
      expect(coloursLike(cloth(24, 1, -4), marks(name)).first, name);
    }
  });

  test('two pieces apart are two finds, each cut out on white and named by its color', () async {
    final found = await GarmentFinder(models().call, _photo([(_red, 40, 60, 140, 160), (_navy, 230, 200, 120, 240)])).find();
    expect(found.map((f) => (f.type, f.kind)), unorderedEquals([('T-shirt', 't-shirt'), ('Pants', 'jeans')]));
    for (final f in found) {
      expect(f.sure, greaterThan(0.8));
      expect(f.colour, isNotNull, reason: f.kind);
      final cut = img.decodeJpg(f.photo)!;
      final corner = cut.getPixel(0, 0);
      expect([corner.r, corner.g, corner.b], everyElement(greaterThan(225)), reason: 'white around it');
      final mid = cut.getPixel(cut.width ~/ 2, cut.height ~/ 2);
      final want = f.type == 'T-shirt' ? _red : _navy;
      expect((mid.r - want.$1).abs() + (mid.g - want.$2).abs() + (mid.b - want.$3).abs(), lessThan(40));
    }
    final shirt = found.firstWhere((f) => f.type == 'T-shirt');
    expect(shirt.colour!.toLowerCase(), anyOf(contains('red'), contains('burgundy'), contains('crimson')));
  });

  test('two shoes side by side are one pair', () async {
    final found = await GarmentFinder(models().call, _photo([(_black, 90, 200, 80, 150), (_black, 230, 200, 80, 150)])).find();
    expect(found.map((f) => f.type), ['Shoes']);
  });

  test('a print is part of the shirt it is on', () async {
    final found = await GarmentFinder(models().call, _photo([(_red, 80, 80, 240, 320), (_navy, 160, 200, 70, 70)])).find();
    expect(found.map((f) => f.type), ['T-shirt']);
  });

  test('an empty floor has no clothes', () async {
    expect(await GarmentFinder(models().call, _photo([])).find(), isEmpty);
  });
}
