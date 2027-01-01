import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueNotifier, immutable, visibleForTesting;

import 'style_profile.dart';

/// Which 3D model wears the clothes.
enum Figure {
  woman('Woman', 'w_'),
  man('Man', 'm_'),
  neutral('Neutral', 'on_');

  final String label;
  final String prefix; // of its pictures in assets/showroom: `w_shirt.bin`
  const Figure(this.label, this.prefix);

  /// The clothes to start from, for someone who gave no gender.
  Wears? get wears => switch (this) {
        Figure.woman => Wears.womenswear,
        Figure.man => Wears.menswear,
        Figure.neutral => null,
      };

  /// The hair there are pictures of; the first is what it starts with.
  List<Hair> get hair => switch (this) {
        Figure.woman => const [Hair.tied, Hair.long, Hair.none],
        Figure.man => const [Hair.short, Hair.none],
        Figure.neutral => const [Hair.none],
      };
}

enum Hair {
  tied('Tied back', 'hair'),
  long('Long', 'long'),
  short('Short', 'short'),
  none('None', null);

  final String label;
  final String? kind; // its pictures, after the figure's prefix
  const Hair(this.label, this.kind);
}

/// How wide shoulders, waist and hips are next to the plain model's: 1 is the same.
@immutable
class Proportions {
  final double shoulders, waist, hips;
  const Proportions([this.shoulders = 1, this.waist = 1, this.hips = 1]);

  static Proportions of(BodyShape? shape) => switch (shape) {
        null || BodyShape.rectangle => const Proportions(1, 1.14, 0.98),
        BodyShape.triangle => const Proportions(0.94, 1.07, 1.16),
        BodyShape.invertedTriangle => const Proportions(1.15, 1.07, 0.90),
        BodyShape.hourglass => const Proportions(1.06, 0.90, 1.10),
        BodyShape.oval => const Proportions(1.02, 1.36, 1.07),
      };

  @override
  bool operator ==(Object other) =>
      other is Proportions && other.shoulders == shoulders && other.waist == waist && other.hips == hips;
  @override
  int get hashCode => Object.hash(shoulders, waist, hips);
}

/// The model someone's clothes are shown on. Only words and numbers, and only
/// ever used to draw it.
@immutable
class BodyModel {
  final Figure figure;
  final BodyShape? shape;
  final Proportions? measured; // from a body photo; the shape's own when null
  final double size; // -1 slim, 0 in the middle, 1 broad
  final Color? skin; // null: the plain stone of a shop mannequin
  final Hair? hair; // null: what the figure starts with
  final Color hairColor;
  const BodyModel({
    this.figure = Figure.neutral,
    this.shape,
    this.measured,
    this.size = 0,
    this.skin,
    this.hair,
    this.hairColor = brownHair,
  });

  static const brownHair = Color(0xFF3B2A22);
  static const stone = Color(0xFFD6CEC1);

  /// The one model every screen shows.
  static final current = ValueNotifier<BodyModel>(const BodyModel());

  Hair get wornHair => figure.hair.contains(hair) ? hair! : figure.hair.first;
  Proportions get proportions => measured ?? Proportions.of(shape);

  /// Reads a `profiles` row: what was chosen on "Your model", and for the rest
  /// what the other answers say.
  factory BodyModel.fromRow(Map<String, dynamic>? row) {
    final m = row?['model'] is Map ? row!['model'] as Map : const {};
    final style = StyleProfile.fromRow(row), about = AboutYou.fromRow(row);
    double? number(Object? v, double least, double most) =>
        v is num && v.isFinite ? v.toDouble().clamp(least, most).toDouble() : null;
    final (s, w, h) = (number(m['shoulders'], .8, 1.4), number(m['waist'], .8, 1.4), number(m['hips'], .8, 1.4));
    return BodyModel(
      figure: Figure.values.asNameMap()[m['figure']] ??
          switch ((about.gender, style?.wears)) {
            (Gender.woman, _) || (null, Wears.womenswear) => Figure.woman,
            (Gender.man, _) || (null, Wears.menswear) => Figure.man,
            _ => Figure.neutral,
          },
      shape: style?.body,
      measured: s == null || w == null || h == null ? null : Proportions(s, w, h),
      size: number(m['size'], -1, 1.5) ?? sizeOf(about.heightCm, about.weightKg) ?? 0,
      skin: colorFrom(m['skin']) ?? skinFor(style?.depth, style?.undertone),
      hair: Hair.values.asNameMap()[m['hair']],
      hairColor: colorFrom(m['hair_color']) ?? brownHair,
    );
  }

  /// Slim to broad from height and weight; null when either wasn't said.
  static double? sizeOf(double? heightCm, double? weightKg) {
    if (heightCm == null || weightKg == null || heightCm < 90 || weightKg < 25) return null;
    final build = weightKg / pow(heightCm / 100, 2);
    return (build < 22.5 ? (build - 22.5) / 5 : (build - 22.5) / 10).clamp(-1, 1.5).toDouble();
  }

  /// A skin colour for the words, when no photo gave one.
  static Color? skinFor(SkinDepth? depth, Undertone? undertone) =>
      depth == null ? null : skinTones[depth.index][(undertone ?? Undertone.neutral).index];

  /// Light to deep, and in each cool, neutral, warm.
  static const skinTones = [
    [Color(0xFFF0C6B7), Color(0xFFEDC7B4), Color(0xFFE9C9B1)],
    [Color(0xFFC8917E), Color(0xFFC49378), Color(0xFFBF9674)],
    [Color(0xFF9A6553), Color(0xFF96674D), Color(0xFF916A49)],
    [Color(0xFF5C3B30), Color(0xFF593D2D), Color(0xFF563E2A)],
  ];

  static const hairColors = [
    (Color(0xFF1F1B1B), 'Black'),
    (brownHair, 'Dark brown'),
    (Color(0xFF6B452E), 'Brown'),
    (Color(0xFFB98C55), 'Blond'),
    (Color(0xFF99492B), 'Red'),
    (Color(0xFFB9B6B1), 'Gray'),
  ];

  static Color? colorFrom(Object? hex) {
    final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch('$hex');
    return m == null ? null : Color(0xFF000000 | int.parse(m[1]!, radix: 16));
  }

  static String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  @override
  bool operator ==(Object other) =>
      other is BodyModel &&
      other.figure == figure &&
      other.shape == shape &&
      other.measured == measured &&
      other.size == size &&
      other.skin == skin &&
      other.hair == hair &&
      other.hairColor == hairColor;
  @override
  int get hashCode => Object.hash(figure, shape, measured, size, skin, hair, hairColor);
}

// ─── Bending ──────────────────────────────────────────────────────────────────

/// How wide and deep a figure is at one height, in metres. The front is negative.
class Outline {
  final double z, half, front, back, armIn, armOut; // the arm is 0, 0 where there is none
  const Outline(this.z, this.half, this.front, this.back, this.armIn, this.armOut);

  static List<Outline> listFrom(List<Object?> rows) => [
        for (final r in rows)
          if ((r as List).cast<num>() case [final z, final h, final f, final b, final i, final o])
            Outline(z.toDouble(), h.toDouble(), f.toDouble(), b.toDouble(), i.toDouble(), o.toDouble()),
      ];
}

/// Bends the pictures of a figure, and of everything it wears, to a body.
///
/// All of it goes through the same curve, so clothes and body always line up:
/// inside the trunk and legs a picture is made wider or narrower, height by
/// height; the arms move out with it and keep their own thickness. How far is
/// worked out in plan (width, and depth at the front and back) and then seen
/// from the angle the model is turned to.
class Bend {
  final List<Outline> _rows;
  final List<double> _half, _front, _back, _arm; // after bending; _arm: how far it moves out
  final double _thick; // the arm's own thickness

  /// Where the arm is at each height. The outline's joints end at the wrist;
  /// the hand goes on down from there, and below it there is less and less arm.
  late final _armAt = () {
    final low = _rows.firstWhere((r) => r.armOut > 0, orElse: () => const Outline(0, 0, 0, 0, .24, .27));
    return [
      for (final r in _rows)
        (
          from: (r.armOut > 0 ? r.armIn : low.armIn) - (r.z < .95 ? .016 : 0), // thumbs
          to: r.armOut > 0 ? r.armOut : low.armOut,
          there: r.armOut > 0 || r.z > low.z ? 1.0 : (1 - (low.z - .04 - r.z) / .16).clamp(0.0, 1.0),
        ),
    ];
  }();

  Bend._(this._rows, this._half, this._front, this._back, this._arm, this._thick);

  /// Null when the figure is fine as it is.
  static Bend? of(List<Outline>? rows, Proportions p, double size) {
    if (rows == null || rows.length < 3 || p == const Proportions() && size == 0) return null;
    final up = max(size, 0.0), down = max(-size, 0.0);
    double at(double z, List<(double, double)> knots) {
      if (z <= knots.first.$1) return knots.first.$2;
      for (var i = 1; i < knots.length; i++) {
        final (z0, v0) = knots[i - 1];
        final (z1, v1) = knots[i];
        if (z <= z1) {
          final t = (z - z0) / (z1 - z0);
          return v0 + (v1 - v0) * t * t * (3 - 2 * t);
        }
      }
      return knots.last.$2;
    }

    // How much of each part there is at a height, feet to head.
    final hips = p.hips - 1, waist = p.waist - 1, shoulders = p.shoulders - 1;
    double wide(double z) =>
        1 +
        at(z, [(0.10, 0), (0.50, hips * .35), (0.72, hips * .8), (0.90, hips), (1.13, waist), (1.33, shoulders * .8), (1.42, shoulders), (1.50, 0)]) +
        up * at(z, const [(0.08, 0), (0.30, .07), (0.50, .07), (0.74, .14), (0.92, .15), (1.13, .27), (1.30, .13), (1.42, .07), (1.53, .16), (1.60, .05), (1.80, .02)]) -
        down * at(z, const [(0.08, 0), (0.30, .07), (0.50, .06), (0.74, .11), (0.92, .08), (1.13, .08), (1.30, .07), (1.42, .05), (1.53, .06), (1.60, .02), (1.80, 0)]);
    final belly = max(waist - .14, 0.0);
    double front(double z) =>
        1 +
        belly * at(z, const [(0.80, 0), (0.95, .9), (1.10, 1.7), (1.25, .9), (1.40, 0)]) +
        up * at(z, const [(0.08, 0), (0.30, .07), (0.74, .12), (0.92, .24), (1.10, .42), (1.30, .16), (1.42, .05), (1.53, .10), (1.62, 0)]) -
        down * at(z, const [(0.08, 0), (0.30, .06), (0.74, .10), (0.92, .10), (1.10, .10), (1.30, .08), (1.42, .03), (1.55, 0)]);
    double back(double z) =>
        1 +
        hips * at(z, const [(0.60, 0), (0.88, .9), (1.10, 0)]) +
        up * at(z, const [(0.08, 0), (0.30, .10), (0.74, .15), (0.90, .20), (1.10, .22), (1.30, .16), (1.42, .10), (1.53, .10), (1.62, 0)]) -
        down * at(z, const [(0.08, 0), (0.30, .08), (0.74, .10), (0.90, .10), (1.10, .05), (1.42, .05), (1.55, 0)]);

    final half = [for (final r in rows) r.half * wide(r.z)];
    // Outside the trunk the arm hangs from the shoulder's new place in one
    // gentle line: out past whatever is widest, then straight down.
    const top = 1.42, hand = 0.72;
    double shift(int i) => half[i] - rows[i].half;
    var start = 0;
    for (final (i, r) in rows.indexed) {
      if ((r.z - top).abs() < (rows[start].z - top).abs()) start = i;
    }
    final from = shift(start);
    final line = <Offset>[Offset(0, from)]; // how far below the shoulder, how far out
    void add(Offset p) {
      while (line.length > 1) {
        final a = line[line.length - 2], b = line.last;
        if ((b.dy - a.dy) * (p.dx - a.dx) > (p.dy - a.dy) * (b.dx - a.dx)) break;
        line.removeLast();
      }
      line.add(p);
    }

    var most = from - .012;
    for (final (i, r) in rows.indexed.toList().reversed) {
      if (r.z < hand || r.z > top - .12) continue;
      final out = shift(i) - max(r.armIn - r.half, 0.0) * .4; // some of the room there is may go
      most = max(most, out);
      add(Offset(top - r.z, out));
    }
    add(Offset(top - hand, most));
    final hang = [for (final o in line) (o.dx, o.dy)];
    double straight(double down) {
      for (var i = 1; i < hang.length; i++) {
        final (d0, v0) = hang[i - 1];
        final (d1, v1) = hang[i];
        if (down <= d1) return v0 + (v1 - v0) * (down - d0) / (d1 - d0);
      }
      return hang.last.$2;
    }

    // Above it, sleeves go at least as far as the shoulder under them, or they leave a step there.
    double arm(int i, double z) => z > top
        ? max(from * (1 - (z - top) / .12).clamp(0, 1), shift(i))
        : [for (final d in const [-.12, -.06, 0, .06, .12]) straight((top - z + d).clamp(0, top - hand))].reduce((a, b) => a + b) / 5;
    return Bend._(
      rows,
      half,
      [for (final r in rows) r.front * (r.front < 0 ? front(r.z) : 1)],
      [for (final r in rows) r.back * (r.back > 0 ? back(r.z) : 1)],
      [for (final (i, r) in rows.indexed) arm(i, r.z)],
      1 + up * .16 - down * .10,
    );
  }

  /// Points in a row: the ten that are worked out and some between them. A
  /// triangle can't follow a curve, so with wide ones a straight seam zigzags.
  static const across = 8 * _beside + _within + 1, _beside = 3, _within = 8;

  /// The furthest anything can move sideways, in metres.
  double get most => [
        for (final (i, r) in _rows.indexed) ...[
          (_half[i] - r.half).abs(), (_front[i] - r.front).abs(), (_back[i] - r.back).abs(), _arm[i].abs() + .02, //
        ],
      ].reduce(max);

  /// Triangles that carry pixels of the unbent picture to where they go when
  /// the model is turned by [angle]. [x0], [floor] and [scale] place the model:
  /// its middle, height 0 and pixels to the metre. Give the result the colour to
  /// dye the picture with, by [BlendMode.modulate]: phones (Impeller) ignore a
  /// paint's colour filter on triangles.
  Vertices Function(Color) mesh(double angle, {required double x0, required double floor, required double scale}) {
    final (:from, :to) = points(angle, x0: x0, floor: floor, scale: scale);
    final rows = _rows.length + 2;
    final corners = Uint16List((rows - 1) * (across - 1) * 6);
    var n = 0;
    for (var row = 0; row < rows - 1; row++) {
      for (var k = 0; k < across - 1; k++) {
        final a = row * across + k, b = a + across;
        for (final v in [a, a + 1, b, a + 1, b + 1, b]) {
          corners[n++] = v;
        }
      }
    }
    return (dye) => Vertices.raw(
          VertexMode.triangles,
          to,
          textureCoordinates: from,
          indices: corners,
          colors: Int32List(to.length ~/ 2)..fillRange(0, to.length ~/ 2, dye.toARGB32()),
        );
  }

  /// Where points of the unbent picture go: what [mesh] does to its pixels.
  List<Offset> bent(List<Offset> points, double angle, {required double x0, required double floor, required double scale}) {
    final (:from, :to) = this.points(angle, x0: x0, floor: floor, scale: scale);
    double along(int row, double x) {
      final first = row * across * 2;
      var k = first + 2;
      while (k < first + (across - 1) * 2 && from[k] < x) {
        k += 2;
      }
      return to[k - 2] + (to[k] - to[k - 2]) * (x - from[k - 2]) / (from[k] - from[k - 2]);
    }

    return [
      for (final p in points)
        () {
          var row = 0;
          while (row < _rows.length && from[(row + 1) * across * 2 + 1] > p.dy) {
            row++;
          }
          final low = from[row * across * 2 + 1], high = from[(row + 1) * across * 2 + 1];
          return Offset(lerpDouble(along(row, p.dx), along(row + 1, p.dx), (low - p.dy) / (low - high))!, p.dy);
        }(),
    ];
  }

  /// The corners of those triangles, [across] in a row from the feet up.
  @visibleForTesting
  ({Float32List from, Float32List to}) points(double angle, {required double x0, required double floor, required double scale}) {
    final c = cos(angle), s = sin(angle), sideways = c.abs();
    final rows = _rows.length + 2;
    final from = Float32List(rows * across * 2), to = Float32List(rows * across * 2);
    for (var row = 0; row < rows; row++) {
      final i = (row - 1).clamp(0, _rows.length - 1), r = _rows[i];
      // The first and last rows carry on to the edges of the picture.
      final y = row == 0 ? floor + scale : (row == rows - 1 ? floor - scale * 2.4 : floor - r.z * scale);
      (double, double) seen(double half, double front, double back) {
        final deep = (back - front) / 2, middle = -(front + back) / 2 * s;
        final h = sqrt(pow(half * c, 2) + pow(deep * s, 2));
        return (middle - h, middle + h);
      }

      final (l, right) = seen(r.half, r.front, r.back);
      final (l2, r2) = seen(_half[i], _front[i], _back[i]);
      final arm = _armAt[i], there = arm.there * sideways; // where there is no arm, things move with the body alone
      final inner = max(max(arm.from, r.half + .004) * sideways, .02), outer = max(inner + .02, arm.to * sideways);
      final grown = (arm.to - max(arm.from, r.half)).clamp(0, .10) * (_thick - 1) * there;
      final xs = <double>[], goes = <double>[];
      void put(double x, double moved) {
        xs.add(x);
        goes.add(x + moved);
      }

      // The left, from the outside in; then the right the other way.
      final bodyL = l - l2, bodyR = r2 - right;
      // An arm seen in front of the body goes with the body; one beside it has its own way to go.
      double beside(double edge) => arm.there * ((inner - edge) / .03).clamp(0, 1);
      final inL = min(-inner, l - .006), inR = max(inner, right + .006);
      final out = _arm[i] * sideways;
      final outL = bodyL + max(out - bodyL, (inL - l) * .8) * beside(-l);
      final outR = bodyR + max(out - bodyR, (right - inR) * .8) * beside(right);
      final farL = min(-outer, inL - .02), farR = max(outer, inR + .02);
      put(-.62, -outL - grown);
      put(farL, -outL - grown);
      put(inL, -outL);
      // Loose clothes stay with the body for part of the way to the arm.
      put(l + (inL - l) * .6, -bodyL);
      put(l, -bodyL);
      put(right, bodyR);
      put(right + (inR - right) * .6, bodyR);
      put(inR, outR);
      put(farR, outR + grown);
      put(.62, outR + grown);
      // Going out from the body, things may come closer together but never cross.
      const mid = 5;
      for (var k = mid + 1; k < xs.length; k++) {
        goes[k] = max(goes[k], goes[k - 1] + (xs[k] - xs[k - 1]) * .2);
      }
      for (var k = mid - 2; k >= 0; k--) {
        goes[k] = min(goes[k], goes[k + 1] - (xs[k + 1] - xs[k]) * .2);
      }
      var at = row * across * 2;
      void point(double x, double gone) {
        from[at] = x0 + x * scale;
        to[at] = x0 + gone * scale;
        from[at + 1] = to[at + 1] = y;
        at += 2;
      }

      point(xs.first, goes.first);
      for (var k = 1; k < xs.length; k++) {
        final parts = k == mid ? _within : _beside;
        for (var j = 1; j <= parts; j++) {
          point(xs[k - 1] + (xs[k] - xs[k - 1]) * j / parts, goes[k - 1] + (goes[k] - goes[k - 1]) * j / parts);
        }
      }
    }
    return (from: from, to: to);
  }
}
