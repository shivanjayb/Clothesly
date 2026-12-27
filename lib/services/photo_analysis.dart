import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'body_model.dart';
import 'style_profile.dart';

/// Why a photo couldn't be read, in words to show the person.
class PhotoProblem implements Exception {
  final String message;
  final String? cause; // what the phone reported, for tests and never for people
  const PhotoProblem(this.message, {this.cause});
  @override
  String toString() => message;
}

/// [tone] is the colour the 3D model's skin is drawn in.
typedef FaceReading = ({FaceShape shape, SkinDepth depth, Undertone undertone, ui.Color tone});

typedef BodyReading = ({BodyShape shape, Proportions proportions});

/// Reads a face or body photo on the phone itself. The points come from native
/// code (ML Kit on Android, Apple Vision on iOS); this file turns them into
/// shapes and colours. The photo is never uploaded.
///
/// These are estimates: light, clothes and pose all shift them, so every
/// result can be changed by the person.
class PhotoAnalysis {
  static const _channel = MethodChannel('clothesly/photo_analysis');

  /// Browsers and desktops have no analyser: there, people choose themselves.
  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<FaceReading> face(Uint8List file) async {
    final photo = await PixelPhoto.decode(file);
    final found = await _call('face', photo);
    final count = found['count'] as int? ?? 0;
    if (count == 0) throw const PhotoProblem('We couldn’t find a face. Face the camera in good light and try again.');
    if (count > 1) throw const PhotoProblem('There’s more than one face here. Use a photo of just you.');
    if (found['steady'] == false) {
      throw const PhotoProblem('We couldn’t read this photo clearly. Try another one, or choose yourself below.', cause: 'unsteady');
    }
    final points = FacePoints.fromMap(found);
    if (points == null) throw const PhotoProblem('Part of your face is hidden. Look straight at the camera and try again.');
    final skin = readSkin(photo, points);
    return (shape: faceShapeOf(points), depth: skin.depth, undertone: skin.undertone, tone: skin.tone);
  }

  Future<BodyReading> body(Uint8List file) async {
    final photo = await PixelPhoto.decode(file);
    final found = await _call('body', photo);
    final outline = BodyOutline.fromMap(found);
    if (outline == null) {
      throw const PhotoProblem('We couldn’t see your whole body. Step back until your head and hips are both in the photo.');
    }
    final widths = bodyWidths(outline);
    return (shape: shapeOfWidths(widths), proportions: proportionsOf(widths));
  }

  Future<Map<Object?, Object?>> _call(String method, PixelPhoto photo) async {
    try {
      final reply = await _channel.invokeMapMethod<Object?, Object?>(
        method,
        {'rgba': photo.rgba, 'width': photo.width, 'height': photo.height},
      );
      return reply ?? const {};
    } on PlatformException catch (e) {
      throw PhotoProblem('Your phone couldn’t read this photo. Try another one, or choose yourself below.', cause: e.message);
    } on MissingPluginException {
      throw const PhotoProblem('Photos can’t be read on this device. Choose yourself below.');
    }
  }
}

/// An upright photo as plain pixels, small enough to read quickly.
class PixelPhoto {
  final Uint8List rgba;
  final int width, height;
  const PixelPhoto(this.rgba, this.width, this.height);

  /// Flutter's decoder turns the photo upright, so native code never has to
  /// know how the phone was held.
  static Future<PixelPhoto> decode(Uint8List file, {int longest = 1280}) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(file);
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (w, h) {
          final scale = min(1.0, longest / max(w, h));
          return ui.TargetImageSize(width: (w * scale).round(), height: (h * scale).round());
        },
      );
      final image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final photo = PixelPhoto(data!.buffer.asUint8List(), image.width, image.height);
      image.dispose();
      codec.dispose();
      return photo;
    } catch (_) {
      throw const PhotoProblem('That file isn’t a photo we can open. Try another one.');
    }
  }
}

typedef Pt = Point<double>;

List<Pt> _points(Object? flat) {
  final v = (flat as List?)?.cast<num>() ?? const [];
  return [for (var i = 0; i + 1 < v.length; i += 2) Point(v[i].toDouble(), v[i + 1].toDouble())];
}

Pt _middle(List<Pt> p) => Point(
      p.map((e) => e.x).reduce((a, b) => a + b) / p.length,
      p.map((e) => e.y).reduce((a, b) => a + b) / p.length,
    );

// ─── Face ─────────────────────────────────────────────────────────────────────

/// Landmarks in pixels, already turned so the eyes are level.
class FacePoints {
  final List<Pt> contour, leftBrow, rightBrow, lips, leftEye, rightEye;
  final double tilt; // radians the photo was turned by to level the eyes
  final Pt pivot;
  const FacePoints(this.contour, this.leftBrow, this.rightBrow, this.lips, this.leftEye, this.rightEye,
      {this.tilt = 0, this.pivot = const Point(0, 0)});

  static FacePoints? fromMap(Map<Object?, Object?> m) {
    final parts = [
      for (final k in ['contour', 'leftBrow', 'rightBrow', 'lips', 'leftEye', 'rightEye']) _points(m[k]),
    ];
    if (parts.any((p) => p.length < 3)) return null;
    // "Left" is whichever side the platform says; put the leftmost first.
    if (_middle(parts[4]).x > _middle(parts[5]).x) {
      parts.insert(4, parts.removeAt(5));
    }
    if (_middle(parts[1]).x > _middle(parts[2]).x) {
      parts.insert(1, parts.removeAt(2));
    }
    final (l, r) = (_middle(parts[4]), _middle(parts[5]));
    final tilt = atan2(r.y - l.y, r.x - l.x);
    final pivot = Point((l.x + r.x) / 2, (l.y + r.y) / 2);
    Pt level(Pt p) => _turn(p, pivot, -tilt);
    final t = [for (final p in parts) p.map(level).toList()];
    return FacePoints(t[0], t[1], t[2], t[3], t[4], t[5], tilt: tilt, pivot: pivot);
  }

  static Pt _turn(Pt p, Pt about, double by) {
    final (dx, dy) = (p.x - about.x, p.y - about.y);
    return Point(about.x + dx * cos(by) - dy * sin(by), about.y + dx * sin(by) + dy * cos(by));
  }

  /// Back to where the point is in the photo.
  Pt inPhoto(Pt p) => _turn(p, pivot, tilt);

  double get browY => (_middle(leftBrow).y + _middle(rightBrow).y) / 2;
  double get mouthY => _middle(lips).y;
  double get chinY => contour.map((p) => p.y).reduce(max);

  /// How wide the outline is at height [y].
  (double, double)? sidesAt(double y) {
    final xs = <double>[];
    for (var i = 0; i < contour.length; i++) {
      final a = contour[i];
      final b = contour[(i + 1) % contour.length];
      if ((a.y <= y) == (b.y <= y)) continue;
      xs.add(a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y));
    }
    if (xs.length < 2) return null;
    return (xs.reduce(min), xs.reduce(max));
  }

  double? widthAt(double y) {
    final s = sidesAt(y);
    return s == null ? null : s.$2 - s.$1;
  }
}

/// Compares length with cheekbone, jaw and forehead widths.
///
/// Apple Vision's outline stops at the temples, so on both platforms the
/// hairline is placed by the rule of thirds (brow to chin is two thirds of the
/// face) and the forehead is judged from the span of the brows.
FaceShape faceShapeOf(FacePoints p) {
  final below = p.chinY - p.browY;
  final eyeY = (_middle(p.leftEye).y + _middle(p.rightEye).y) / 2;
  final widths = [for (final t in [0.0, 0.15, 0.3]) p.widthAt(eyeY + (p.mouthY - eyeY) * t)].nonNulls;
  final jaw = p.widthAt(p.mouthY);
  if (widths.isEmpty || jaw == null) return FaceShape.oval;
  final cheeks = widths.reduce(max);
  final brows = [...p.leftBrow, ...p.rightBrow].map((e) => e.x);
  final length = below * 1.5 / cheeks;
  final forehead = (brows.reduce(max) - brows.reduce(min)) * 1.12 / cheeks;
  final jawRatio = jaw / cheeks;

  if (length > 1.55) return FaceShape.oblong;
  if (jawRatio >= 0.88) return FaceShape.square;
  if (length < 1.25) return FaceShape.round;
  if (jawRatio < 0.76) return forehead >= 0.88 ? FaceShape.heart : FaceShape.diamond;
  return FaceShape.oval;
}

/// Skin depth, undertone and colour from the middle of both cheeks.
({SkinDepth depth, Undertone undertone, ui.Color tone}) readSkin(PixelPhoto photo, FacePoints p) {
  final eyeY = (_middle(p.leftEye).y + _middle(p.rightEye).y) / 2;
  final y = eyeY + (p.mouthY - eyeY) * 0.55;
  final sides = p.sidesAt(y);
  if (sides == null) throw const PhotoProblem('Part of your face is hidden. Look straight at the camera and try again.');
  final width = sides.$2 - sides.$1;
  final patch = max(2.0, width * 0.06);

  final samples = <(double, double, double)>[]; // CIELAB
  for (final x in [sides.$1 + width * 0.24, sides.$2 - width * 0.24]) {
    for (var dy = -patch; dy <= patch; dy += max(1, patch / 8)) {
      for (var dx = -patch; dx <= patch; dx += max(1, patch / 8)) {
        final at = p.inPhoto(Point(x + dx, y + dy));
        final (px, py) = (at.x.round(), at.y.round());
        if (px < 0 || py < 0 || px >= photo.width || py >= photo.height) continue;
        final i = (py * photo.width + px) * 4;
        samples.add(rgbToLab(photo.rgba[i], photo.rgba[i + 1], photo.rgba[i + 2]));
      }
    }
  }
  if (samples.isEmpty) throw const PhotoProblem('Your face is cut off. Fit your whole face in the photo and try again.');
  double median(double Function((double, double, double)) of) {
    final v = samples.map(of).toList()..sort();
    return v[v.length ~/ 2];
  }

  final (l, a, b) = (median((s) => s.$1), median((s) => s.$2), median((s) => s.$3));
  if (l < 12) throw const PhotoProblem('This photo is too dark to read your colors. Try again near a window.');
  if (l > 94) throw const PhotoProblem('This photo is too bright to read your colors. Step out of direct light and try again.');
  final read = skinFromLab(l, a, b);
  return (depth: read.depth, undertone: read.undertone, tone: skinToneOf(l, a, b));
}

/// The colour to draw skin in. Colored light or a dim room can push a photo
/// outside what skin looks like, so the colour is brought back to where skin
/// colours are; how light it is stays what was read.
ui.Color skinToneOf(double l, double a, double b) {
  final light = l.clamp(18.0, 86.0);
  final hue = atan2(max(b, 0.1), max(a, 0.1)).clamp(38 * pi / 180, 72 * pi / 180);
  // Skin is most colorful in the middle, and less so when very light or very deep.
  final most = 36 - 0.012 * pow(light - 56, 2), least = most * 0.45;
  final chroma = sqrt(a * a + b * b).clamp(least, most).toDouble();
  return labToColor(light, chroma * cos(hue), chroma * sin(hue));
}

/// Depth by the individual typology angle, the measure used in skin research;
/// undertone by hue angle, redder being cooler and yellower warmer.
({SkinDepth depth, Undertone undertone}) skinFromLab(double l, double a, double b) {
  final ita = atan2(l - 50, max(b, 0.1)) * 180 / pi;
  final hue = atan2(b, max(a, 0.1)) * 180 / pi;
  return (
    depth: ita > 41 ? SkinDepth.light : (ita > 10 ? SkinDepth.medium : (ita > -30 ? SkinDepth.brown : SkinDepth.deep)),
    undertone: hue < 50 ? Undertone.cool : (hue > 60 ? Undertone.warm : Undertone.neutral),
  );
}

ui.Color labToColor(double l, double a, double b) {
  double inverse(double t) => t > 0.206893 ? t * t * t : (t - 16 / 116) / 7.787;
  final fy = (l + 16) / 116;
  final x = 0.95047 * inverse(fy + a / 500), y = inverse(fy), z = 1.08883 * inverse(fy - b / 200);
  double gamma(double v) => (v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055).clamp(0, 1).toDouble();
  return ui.Color.from(
    alpha: 1,
    red: gamma(3.2406 * x - 1.5372 * y - 0.4986 * z),
    green: gamma(-0.9689 * x + 1.8758 * y + 0.0415 * z),
    blue: gamma(0.0557 * x - 0.2040 * y + 1.0570 * z),
  );
}

(double, double, double) rgbToLab(int r, int g, int b) {
  double linear(int v) {
    final c = v / 255;
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  final (lr, lg, lb) = (linear(r), linear(g), linear(b));
  double f(double t) => t > 0.008856 ? pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
  final x = f((0.4124 * lr + 0.3576 * lg + 0.1805 * lb) / 0.95047);
  final y = f(0.2126 * lr + 0.7152 * lg + 0.0722 * lb);
  final z = f((0.0193 * lr + 0.1192 * lg + 0.9505 * lb) / 1.08883);
  return (116 * y - 16, 500 * (x - y), 200 * (y - z));
}

// ─── Body ─────────────────────────────────────────────────────────────────────

/// Joints in 0 to 1 of the photo, and a mask of where the person is.
class BodyOutline {
  final Pt leftShoulder, rightShoulder, leftHip, rightHip;
  final List<Pt> arms; // elbows and wrists that were found
  final Uint8List mask; // one byte per pixel, 128 and up is the person
  final int width, height;
  const BodyOutline({
    required this.leftShoulder,
    required this.rightShoulder,
    required this.leftHip,
    required this.rightHip,
    this.arms = const [],
    required this.mask,
    required this.width,
    required this.height,
  });

  static BodyOutline? fromMap(Map<Object?, Object?> m) {
    final joints = [for (final k in ['leftShoulder', 'rightShoulder', 'leftHip', 'rightHip']) _points(m[k]).firstOrNull];
    final mask = m['mask'];
    final (w, h) = (m['maskWidth'], m['maskHeight']);
    if (joints.contains(null) || mask is! Uint8List || w is! int || h is! int || mask.length < w * h) return null;
    return BodyOutline(
      leftShoulder: joints[0]!, rightShoulder: joints[1]!, leftHip: joints[2]!, rightHip: joints[3]!, //
      arms: _points(m['arms']), mask: mask, width: w, height: h,
    );
  }

  /// The unbroken stretch of person around the middle of the body at [y].
  (double, double)? spanAt(double y, double middle) {
    final row = (y * height).round();
    if (row < 0 || row >= height) return null;
    final mid = (middle * width).round().clamp(0, width - 1);
    bool on(int x) => mask[row * width + x] >= 128;
    if (!on(mid)) return null;
    var (l, r) = (mid, mid);
    while (l > 0 && on(l - 1)) {
      l--;
    }
    while (r < width - 1 && on(r + 1)) {
      r++;
    }
    return ((l) / width, (r + 1) / width);
  }
}

/// How wide a body is at the shoulders, waist and hips, as parts of the photo.
typedef BodyWidths = ({double shoulders, double waist, double hips});

BodyShape bodyShapeOf(BodyOutline o) => shapeOfWidths(bodyWidths(o));

BodyWidths bodyWidths(BodyOutline o) {
  final top = (o.leftShoulder.y + o.rightShoulder.y) / 2;
  final hip = (o.leftHip.y + o.rightHip.y) / 2;
  final torso = hip - top;
  final joints = (o.leftShoulder.x - o.rightShoulder.x).abs();
  if (torso * o.height < 24 || joints * o.width < 12 || joints * o.width < torso * o.height * 0.35) {
    throw const PhotoProblem('Stand facing the camera, with your head and hips both in the photo.');
  }
  final centreTop = (o.leftShoulder.x + o.rightShoulder.x) / 2;
  final centreHip = (o.leftHip.x + o.rightHip.x) / 2;

  /// Widths from [from] to [to] of the way down the torso. An arm resting
  /// against the body would count as body, so those rows are left out.
  List<double> widths(double from, double to) {
    final out = <double>[];
    for (var t = from; t <= to; t += 0.03) {
      final y = top + torso * t;
      final span = o.spanAt(y, centreTop + (centreHip - centreTop) * t);
      if (span == null) continue;
      final touching = o.arms.any((a) => (a.y - y).abs() < torso * 0.12 && a.x > span.$1 && a.x < span.$2);
      if (!touching) out.add(span.$2 - span.$1);
    }
    return out;
  }

  final shoulders = o.spanAt(top + torso * 0.04, centreTop);
  final waist = widths(0.45, 0.8);
  final hips = widths(0.95, 1.25);
  if (shoulders == null || waist.length < 3 || hips.length < 3) {
    throw const PhotoProblem('Your arms are hiding your waist. Hold them slightly away from your body and try again.');
  }
  return (shoulders: shoulders.$2 - shoulders.$1, waist: waist.reduce(min), hips: hips.reduce(max));
}

/// The model's proportions for a body in a photo: halfway between what was
/// measured and the shape it was read as, because clothes add width of their own.
Proportions proportionsOf(BodyWidths b) {
  final shape = Proportions.of(shapeOfWidths(b)), even = (b.shoulders + b.hips) / 2;
  double mix(double measured, double usual) => ((measured + usual) / 2).clamp(0.85, 1.32);
  return Proportions(
    mix(b.shoulders / even / 1.02, shape.shoulders), //
    mix(b.waist / even / 0.80, shape.waist),
    mix(b.hips / even / 0.98, shape.hips),
  );
}

BodyShape shapeOfWidths(BodyWidths b) {
  final (shoulders: s, waist: w, hips: h) = b;
  if (w >= 0.95 * max(s, h)) return BodyShape.oval;
  if (s > h * 1.18) return BodyShape.invertedTriangle;
  if (h > s * 1.06) return BodyShape.triangle;
  if (w < 0.76 * (s + h) / 2) return BodyShape.hourglass;
  return BodyShape.rectangle;
}
