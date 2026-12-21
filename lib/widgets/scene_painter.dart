import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// What's outside the window: a garden path at dusk, painted once per kind of
/// weather. `sharp` is seen through drops and wiped glass, `fogged` through
/// the condensation.
class SceneImages {
  final ui.Image sharp;
  final ui.Image fogged;
  const SceneImages(this.sharp, this.fogged);

  static const Size size = Size(540, 1170);
  static final _cache = <SceneKind, Future<SceneImages>>{};

  static Future<SceneImages> of(SceneKind kind) => _cache[kind] ??= _render(kind);

  static Future<SceneImages> _render(SceneKind kind) async {
    final sharp = await _record((c) => _Scene(kind).paint(c), 1.6);
    final fogged = await _record((c) {
      final all = Offset.zero & size;
      c.drawImageRect(
        sharp,
        Offset.zero & Size(sharp.width.toDouble(), sharp.height.toDouble()),
        all,
        Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6, tileMode: TileMode.clamp),
      );
      // Condensation scatters light: a thin, even haze over the blur.
      c.drawRect(all, Paint()..color = Sky.of(kind).haze);
    }, 1);
    return SceneImages(sharp, fogged);
  }

  static Future<ui.Image> _record(void Function(Canvas) paint, double scale) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Offset.zero & size * scale)..scale(scale);
    paint(canvas);
    final picture = recorder.endRecording();
    final image = await picture.toImage((size.width * scale).round(), (size.height * scale).round());
    picture.dispose();
    return image;
  }
}

class _Scene {
  final SceneKind kind;
  final Sky sky;
  final Random rng = Random(7); // the same garden every time
  _Scene(this.kind) : sky = Sky.of(kind);

  static const double w = 540, h = 1170;

  double r(double a, double b) => a + rng.nextDouble() * (b - a);

  void paint(Canvas c) {
    c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..shader = sky.gradient.createShader(const Rect.fromLTWH(0, 0, w, h * 0.56)));
    _clouds(c);
    _ridge(c, h * 0.47, 46, Color.lerp(sky.colors.last, sky.foliage, 0.45)!);
    _mist(c, h * 0.42, h * 0.50, 12);
    _ridge(c, h * 0.51, 34, Color.lerp(sky.colors.last, sky.foliage, 0.72)!);
    _mist(c, h * 0.47, h * 0.54, 12);
    _ridge(c, h * 0.555, 12, Color.lerp(sky.foliage, Colors.black, 0.2)!, bottom: h);
    _terraces(c);
    _path(c);
    _house(c, 66, h * 0.565);
    for (final (x, y, s) in [(120.0, h * 0.60, 1.0), (452.0, h * 0.58, 0.8), (22.0, h * 0.66, 1.35), (538.0, h * 0.68, 1.4)]) {
      _tree(c, x, y, s);
    }
    _undergrowth(c);
    _haze(c);
    _dusk(c);
    for (final (x, y, s) in [(196.0, h * 0.60, 0.45), (352.0, h * 0.675, 0.7), (392.0, h * 0.86, 1.1)]) {
      _lamp(c, x, y, s);
    }
    if (kind == SceneKind.snow) _snowfall(c);
  }

  /// Distance softens the far end of the garden.
  void _haze(Canvas c) {
    const band = Rect.fromLTWH(0, h * 0.44, w, h * 0.24);
    c.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.42, 1],
          colors: [sky.mist.withValues(alpha: 0), sky.mist.withValues(alpha: 0.38), sky.mist.withValues(alpha: 0)],
        ).createShader(band),
    );
    _mist(c, h * 0.50, h * 0.60, 10);
  }

  /// Night coming on: the corners and the ground nearest the window are darkest.
  void _dusk(Canvas c) {
    const all = Rect.fromLTWH(0, 0, w, h);
    c.drawRect(
      all,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 0.25, 0.55, 1],
          colors: [Color(0x59000008), Color(0x1A000008), Color(0x1A000008), Color(0x99000008)],
        ).createShader(all),
    );
  }

  void _clouds(Canvas c) {
    // Last light, low on the horizon.
    c.drawOval(
      Rect.fromCenter(center: const Offset(w * 0.74, h * 0.29), width: 440, height: 120),
      Paint()
        ..color = sky.glow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 42),
    );
    final count = kind == SceneKind.clear ? 7 : 26;
    for (var i = 0; i < count; i++) {
      final y = r(0, h * 0.42);
      c.drawOval(
        Rect.fromCenter(center: Offset(r(-40, w + 40), y), width: r(160, 420), height: r(26, 74)),
        Paint()
          ..color = Color.lerp(sky.colors.first, sky.cloud, rng.nextDouble())!.withValues(alpha: 0.42)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
      );
    }
    if (kind == SceneKind.clear) {
      for (var i = 0; i < 90; i++) {
        c.drawCircle(Offset(r(0, w), r(0, h * 0.3)), r(0.4, 1.3), Paint()..color = Colors.white.withValues(alpha: r(0.2, 0.8)));
      }
    }
  }

  void _ridge(Canvas c, double base, double amp, Color color, {double bottom = h * 0.62}) {
    final path = Path()..moveTo(0, bottom);
    final phase = r(0, 6);
    for (var x = 0.0; x <= w; x += 6) {
      final y = base + sin(x * 0.011 + phase) * amp + sin(x * 0.031 + phase * 2) * amp * 0.3 + r(-3, 3);
      path.lineTo(x, y);
    }
    path
      ..lineTo(w, bottom)
      ..close();
    c.drawPath(path, Paint()..color = color);
  }

  /// Low cloud drifting between the hills.
  void _mist(Canvas c, double top, double bottom, int count) {
    for (var i = 0; i < count; i++) {
      c.drawOval(
        Rect.fromCenter(center: Offset(r(-60, w + 60), r(top, bottom)), width: r(180, 460), height: r(14, 46)),
        Paint()
          ..color = sky.mist.withValues(alpha: r(0.10, 0.34))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
      );
    }
  }

  /// Planted steps down the slope either side of the path.
  void _terraces(Canvas c) {
    for (var i = 0; i < 15; i++) {
      final t = i / 15;
      final y = h * 0.57 + t * t * h * 0.36;
      final line = Path()..moveTo(-10, y + 26 + t * 30);
      line.quadraticBezierTo(w * 0.28, y - 22 - t * 26, w * 0.5, y + 14);
      line.quadraticBezierTo(w * 0.78, y - 30 - t * 20, w + 10, y + 20 + t * 26);
      c.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5 + t * 16
          ..color = Color.lerp(sky.foliage, sky.leafLight, 0.42 - t * 0.2)!.withValues(alpha: 0.75),
      );
    }
  }

  void _house(Canvas c, double x, double y) {
    c.drawRect(Rect.fromLTWH(x - 26, y - 22, 52, 30), Paint()..color = const Color(0xFF20180F));
    c.drawPath(
      Path()
        ..moveTo(x - 38, y - 20)
        ..lineTo(x, y - 44)
        ..lineTo(x + 38, y - 20)
        ..close(),
      Paint()..color = Color.lerp(sky.stone, Colors.black, 0.68)!,
    );
    for (final dx in [-15.0, 4.0]) {
      c.drawRect(Rect.fromLTWH(x + dx, y - 14, 10, 12), Paint()..color = sky.lamp);
    }
    c.drawCircle(
      Offset(x, y - 8),
      44,
      Paint()
        ..blendMode = BlendMode.plus
        ..color = sky.lamp.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
  }

  /// Centre of the path and its half width at height [y].
  (double, double) _pathAt(double y) {
    final t = ((y - h * 0.56) / (h * 0.44)).clamp(0.0, 1.0);
    return (w * 0.54 + sin(t * 3.4) * 74 - t * 120, 10 + t * t * 190 + t * 24);
  }

  void _path(Canvas c) {
    for (var y = h * 0.56; y < h; y += 2.5 + (y - h * 0.56) / 60) {
      final (cx, half) = _pathAt(y);
      final t = (y - h * 0.56) / (h * 0.44);
      for (var x = cx - half; x < cx + half; x += 7 + t * 26) {
        c.drawOval(
          Rect.fromCenter(center: Offset(x + r(-3, 3), y), width: 6 + t * 24, height: 2.4 + t * 8),
          Paint()..color = Color.lerp(sky.stone, Colors.black, r(0.05, 0.6))!,
        );
      }
    }
  }

  void _leaf(Canvas c, Offset at, double len, double angle, Color color) {
    c.save();
    c.translate(at.dx, at.dy);
    c.rotate(angle);
    c.drawOval(Rect.fromLTWH(0, -len * 0.16, len, len * 0.32), Paint()..color = color);
    c.restore();
  }

  Color _green([double lift = 0]) =>
      Color.lerp(Color.lerp(Colors.black, sky.foliage, r(0.35, 1))!, sky.leafLight, (rng.nextDouble() * 0.55 + lift).clamp(0, 1))!;

  void _tree(Canvas c, double x, double y, double s) {
    c.drawLine(
      Offset(x, y + 40 * s),
      Offset(x + r(-8, 8) * s, y - 130 * s),
      Paint()
        ..color = Color.lerp(sky.foliage, Colors.black, 0.6)!
        ..strokeWidth = 9 * s,
    );
    // Boughs, back to front, each lit a little from above.
    for (final (bx, by, size) in const [
      (-46.0, -108.0, 46.0), (50.0, -116.0, 44.0), (4.0, -92.0, 40.0), (-34.0, -166.0, 50.0),
      (38.0, -178.0, 48.0), (0.0, -222.0, 44.0), (4.0, -148.0, 46.0), //
    ]) {
      for (var i = 0; i < 260; i++) {
        final a = r(0, 2 * pi), d = pow(rng.nextDouble(), 0.62).toDouble();
        final up = -sin(a) * d;
        _leaf(
          c,
          Offset(x + (bx + cos(a) * d * size * 1.15) * s, y + (by + sin(a) * d * size) * s),
          r(5, 11) * s,
          r(0, 2 * pi),
          _green(-0.32 + up * 0.26),
        );
      }
    }
  }

  void _undergrowth(Canvas c) {
    for (var i = 0; i < 5200; i++) {
      final t = sqrt(i / 5200);
      final y = h * 0.565 + t * h * 0.45;
      final (cx, half) = _pathAt(y);
      final x = r(-20, w + 20);
      if ((x - cx).abs() < half * r(0.86, 1.05)) continue;
      _leaf(c, Offset(x, y), r(5, 12) + t * 24, -pi / 2 + r(-1.1, 1.1), _green(-0.12));
    }
  }

  void _lamp(Canvas c, double x, double y, double s) {
    final lit = Offset(x, y - 34 * s);
    c.drawLine(Offset(x, y), lit, Paint()
      ..color = Colors.black87
      ..strokeWidth = 3 * s);
    for (final (radius, alpha) in [(84.0, 0.10), (40.0, 0.22), (15.0, 0.55)]) {
      c.drawCircle(
        lit,
        radius * s,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = sky.lamp.withValues(alpha: alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * s * 0.45),
      );
    }
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: lit, width: 11 * s, height: 15 * s), Radius.circular(3 * s)),
      Paint()..color = Color.lerp(sky.lamp, Colors.white, 0.35)!,
    );
  }

  void _snowfall(Canvas c) {
    for (var i = 0; i < 420; i++) {
      c.drawCircle(Offset(r(0, w), r(0, h)), r(0.8, 3), Paint()..color = Colors.white.withValues(alpha: r(0.25, 0.85)));
    }
  }
}
