import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/photo_analysis.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/style_rules.dart';

void main() {
  group('whose model it is', () {
    Figure figure(Map<String, dynamic> row) => BodyModel.fromRow(row).figure;

    test('starts from the answers, and what was chosen wins', () {
      expect(BodyModel.fromRow(null), const BodyModel());
      expect(figure({'gender': 'woman'}), Figure.woman);
      expect(figure({'gender': 'woman', 'wears': 'menswear'}), Figure.woman);
      expect(figure({'gender': 'nonbinary', 'wears': 'womenswear'}), Figure.neutral);
      expect(figure({'wears': 'menswear'}), Figure.man);
      expect(figure({'wears': 'both'}), Figure.neutral);
      expect(figure({'gender': 'woman', 'model': {'figure': 'neutral'}}), Figure.neutral);
    });

    test('takes shape, build and skin from what is known', () {
      final m = BodyModel.fromRow({
        'wears': 'both', 'body_shape': 'triangle', 'skin_depth': 'deep', 'undertone': 'warm', 'height_cm': 170, 'weight_kg': 65, //
      });
      expect((m.shape, m.skin, m.proportions), (BodyShape.triangle, BodyModel.skinTones[3][2], Proportions.of(BodyShape.triangle)));
      expect(m.size, closeTo(0, 0.01));
    });

    test('survives a damaged row', () {
      final m = BodyModel.fromRow({
        'model': {'figure': 'giant', 'size': 'big', 'skin': 'red', 'hair': 3, 'shoulders': 9, 'waist': double.nan, 'hips': 1},
      });
      expect(m, const BodyModel());
      expect(BodyModel.fromRow({'model': 'x'}), const BodyModel());
      expect(BodyModel.fromRow({'model': {'size': 40}}).size, 1.5);
    });

    test('build goes from slim to broad and stays in reach', () {
      expect(BodyModel.sizeOf(null, 60), isNull);
      expect(BodyModel.sizeOf(170, null), isNull);
      final sizes = [for (final kg in [30.0, 50.0, 65.0, 80.0, 95.0, 200.0]) BodyModel.sizeOf(170, kg)!];
      expect(sizes, [...sizes]..sort());
      expect((sizes.first, sizes.last), (-1, 1.5));
    });

    test('colors survive being words', () {
      for (final c in BodyModel.skinTones.expand((r) => r)) {
        expect(BodyModel.colorFrom(BodyModel.hex(c)), c);
      }
      expect(BodyModel.colorFrom('#12345'), isNull);
      expect(BodyModel.colorFrom(null), isNull);
    });
  });

  group('skin colour', () {
    test('each swatch reads as the words it stands for', () {
      for (final (d, row) in BodyModel.skinTones.indexed) {
        for (final (u, c) in row.indexed) {
          int part(double v) => (v * 255).round();
          final (l, a, b) = rgbToLab(part(c.r), part(c.g), part(c.b));
          final read = skinFromLab(l, a, b);
          expect((read.depth, read.undertone), (SkinDepth.values[d], Undertone.values[u]), reason: BodyModel.hex(c));
        }
      }
    });

    test('a photo gives nearly the colour it shows', () {
      for (final (l, a, b) in [(75.0, 12.0, 18.0), (55.0, 15.0, 22.0), (35.0, 13.0, 16.0)]) {
        final c = skinToneOf(l, a, b);
        final (l2, a2, b2) = rgbToLab((c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round());
        expect([l2, a2, b2], [closeTo(l, 1), closeTo(a, 1), closeTo(b, 1)]);
      }
    });

    test('colored light never makes blue, green or glowing skin', () {
      for (final (l, a, b) in [(60.0, -20.0, 10.0), (60.0, 5.0, -40.0), (60.0, 70.0, 60.0), (13.0, 0.0, 0.0), (93.0, 0.0, 60.0)]) {
        final hsv = HSVColor.fromColor(skinToneOf(l, a, b));
        expect(hsv.hue, inInclusiveRange(5, 45), reason: '$l $a $b');
        expect(hsv.saturation, inInclusiveRange(0.08, 0.75), reason: '$l $a $b');
      }
    });

    test('the palette uses it', () {
      StyleProfile p(Color? skin) => StyleProfile(depth: SkinDepth.medium, undertone: Undertone.neutral, skin: skin);
      expect(Palette.of(p(const Color(0xFFE0BFA5)))!.wear, isNot(Palette.of(p(const Color(0xFF9C7050)))!.wear));
    });
  });

  test('a body photo moves the model toward what was measured, within reason', () {
    final wide = proportionsOf((shoulders: .30, waist: .32, hips: .30)), narrow = proportionsOf((shoulders: .30, waist: .18, hips: .30));
    expect(wide.waist, greaterThan(1.25));
    expect(narrow.waist, lessThan(0.95));
    expect(proportionsOf((shoulders: .26, waist: .24, hips: .32)).hips, greaterThan(1.08));
    expect(proportionsOf((shoulders: .36, waist: .25, hips: .27)).shoulders, greaterThan(1.08));
    final odd = proportionsOf((shoulders: .01, waist: .9, hips: .01));
    expect([odd.shoulders, odd.waist, odd.hips], everyElement(inInclusiveRange(0.85, 1.4)));
  });

  group('bending', () {
    final outlines = (jsonDecode(File('assets/showroom/showroom.json').readAsStringSync()) as Map)['outlines'] as Map<String, dynamic>;

    test('every body, build and angle keeps left of right: nothing folds over or tears', () {
      for (final f in Figure.values) {
        final rows = Outline.listFrom(outlines[f.prefix] as List);
        expect(rows.length, greaterThan(30));
        for (final shape in BodyShape.values) {
          for (final size in [-1.0, -0.4, 0.0, 0.6, 1.5]) {
            final bend = Bend.of(rows, Proportions.of(shape), size)!;
            expect(bend.most, lessThan(0.16));
            for (var a = 0.0; a < 2 * pi; a += pi / 18) {
              final (:from, :to) = bend.points(a, x0: 0, floor: 0, scale: 1);
              for (var i = 0; i < to.length; i += 2) {
                expect(to[i].isFinite && to[i + 1] == from[i + 1], isTrue);
                if (i ~/ 2 % Bend.across == 0) continue;
                final gap = to[i] - to[i - 2], was = from[i] - from[i - 2];
                expect(was, greaterThan(0), reason: '$f $shape $size $a');
                expect(gap, greaterThan(0), reason: '$f $shape $size $a, ${i ~/ 2 ~/ Bend.across}');
              }
            }
          }
        }
      }
    });

    test('straight seams stay smooth: triangles hardly differ from the curve between their corners', () {
      for (final f in Figure.values) {
        final bend = Bend.of(Outline.listFrom(outlines[f.prefix] as List), Proportions.of(BodyShape.oval), 1.5)!;
        final to = bend.points(0, x0: 0, floor: 0, scale: 1).to;
        for (var row = 8; row < 34; row++) { // from the knees to the chest
          final a = row * Bend.across + Bend.across ~/ 2 - 1;
          double x(int v) => to[v * 2];
          // On the shared side of two triangles, how far a point is from the middle of all four corners.
          final off = ((x(a + 1) + x(a + Bend.across)) / 2 - (x(a) + x(a + 1) + x(a + Bend.across) + x(a + Bend.across + 1)) / 4).abs();
          expect(off, lessThan(.003), reason: '$f row $row'); // metres
        }
      }
    });

    test('an outline is bent just as the picture in it is', () {
      final bend = Bend.of(Outline.listFrom(outlines['w_'] as List), Proportions.of(BodyShape.oval), 1.5)!;
      final (:from, :to) = bend.points(.7, x0: 100, floor: 900, scale: 500);
      final corners = [for (var row = 1; row < 36; row += 7) for (var k = 0; k < Bend.across; k += 4) (row * Bend.across + k) * 2];
      final bent = bend.bent([for (final v in corners) Offset(from[v], from[v + 1])], .7, x0: 100, floor: 900, scale: 500);
      for (final (i, v) in corners.indexed) {
        expect((bent[i] - Offset(to[v], to[v + 1])).distance, lessThan(.01));
      }
    });

    test('the plain model is left as it was drawn', () {
      final rows = Outline.listFrom(outlines['on_'] as List);
      expect(Bend.of(rows, const Proportions(), 0), isNull);
      expect(Bend.of(null, Proportions.of(BodyShape.oval), 1), isNull);
    });
  });
}
