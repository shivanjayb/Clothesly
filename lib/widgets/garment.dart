import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart' show ImageRenderMethodForWeb;
import 'package:flutter/material.dart';

import '../services/catalog.dart';
import '../services/color_harmony.dart';
import '../services/own_photos.dart';
import '../theme/app_theme.dart';
import 'garment3d.dart';

/// The colour a piece's name gives it ("Navy tee"), or null.
Color? _colorInName(String name) => swatchIn(name)?.color;

/// Colour of a piece from its name, or a likely one for its type.
Color garmentColor(String name, String type) {
  if (_colorInName(name) case final c?) return c;
  return switch (type) {
    'Hoodie' => const Color(0xFF6E8FB8),
    'Outerwear' => const Color(0xFFB98A4E),
    'Pants' || 'Jeans' => const Color(0xFF4F6A9A),
    'Shoes' => const Color(0xFFC96F55),
    'Accessory' => const Color(0xFF7F6BB0),
    _ => const Color(0xFF5E9A84),
  };
}

/// Builds with the piece's own colour: the one in its name, or else the photo's
/// once that is known.
class GarmentTint extends StatefulWidget {
  final String name;
  final String type;
  final String? imageUrl;
  final Widget Function(BuildContext, Color tint) builder;
  const GarmentTint({super.key, required this.name, required this.type, this.imageUrl, required this.builder});

  /// Goes up each time a photo's colour has been read.
  static final ValueNotifier<int> known = ValueNotifier(0);

  /// The colour as known right now, without waiting for the photo.
  static Color of(String name, String type, String? imageUrl) =>
      _colorInName(name) ?? _GarmentTintState._photos[imageUrl] ?? garmentColor(name, type);

  @override
  State<GarmentTint> createState() => _GarmentTintState();
}

class _GarmentTintState extends State<GarmentTint> {
  static final _photos = <String, Color?>{};
  Color? _photo;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(GarmentTint old) {
    super.didUpdateWidget(old);
    if (old.imageUrl != widget.imageUrl) _read();
  }

  Future<void> _read() async {
    final url = widget.imageUrl;
    _photo = null;
    if (url == null || url.isEmpty) return;
    if (!_photos.containsKey(url)) {
      _photos[url] = await _mainColor(_provider(url));
      GarmentTint.known.value++;
    }
    if (mounted && url == widget.imageUrl) setState(() => _photo = _photos[url]);
  }

  static ImageProvider _provider(String imageUrl) {
    final (:url, :files) = OwnPhotos.source(imageUrl);
    return CachedNetworkImageProvider(url, cacheManager: files, imageRenderMethodForWeb: _webRender(files));
  }

  /// The strongest colour in a tiny copy of the photo; null when it's mostly grey.
  static Future<Color?> _mainColor(ImageProvider provider) async {
    final stream = ResizeImage(provider, width: 24).resolve(ImageConfiguration.empty);
    final done = Completer<ui.Image?>();
    final listener = ImageStreamListener(
      (info, _) {
        if (!done.isCompleted) done.complete(info.image);
      },
      onError: (_, _) {
        if (!done.isCompleted) done.complete(null);
      },
    );
    stream.addListener(listener);
    try {
      final data = await (await done.future)?.toByteData();
      if (data == null) return null;
      var r = 0.0, g = 0.0, b = 0.0, total = 0.0;
      for (var i = 0; i < data.lengthInBytes; i += 4) {
        final (pr, pg, pb) = (data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
        final strength = (max(pr, max(pg, pb)) - min(pr, min(pg, pb))) / 255;
        final w = strength * strength;
        (r, g, b, total) = (r + pr * w, g + pg * w, b + pb * w, total + w);
      }
      if (total / (data.lengthInBytes / 4) < 0.004) return null;
      return Color.fromARGB(255, r ~/ total, g ~/ total, b ~/ total);
    } catch (_) {
      return null; // colour is a nicety: keep the one from the name
    } finally {
      stream.removeListener(listener);
    }
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: _colorInName(widget.name) ?? _photo ?? garmentColor(widget.name, widget.type)),
        duration: Motion.of(context, Motion.slow),
        builder: (context, tint, _) => widget.builder(context, tint!),
      );
}

/// A browser's own image loader can't sign in, so private photos go through the cache.
ImageRenderMethodForWeb _webRender(Object? files) =>
    files == null ? ImageRenderMethodForWeb.HtmlImage : ImageRenderMethodForWeb.HttpGet;

/// The piece's photo. Without one, its 3D model, or a drawing when there is no
/// model of its kind or [flat] asks for one.
class GarmentPicture extends StatelessWidget {
  final String? imageUrl;
  final Uint8List? photo; // just taken, not saved yet
  final String name;
  final String type;
  final bool flat;
  const GarmentPicture(
      {super.key, required this.imageUrl, this.photo, required this.name, required this.type, this.flat = false});

  @override
  Widget build(BuildContext context) {
    final drawing = Padding(
      padding: const EdgeInsets.all(Space.md),
      child: flat || GarmentModel.of(name, type) == null
          ? CustomPaint(size: Size.infinite, painter: _GarmentPainter(GarmentShape.of(name, type), garmentColor(name, type)))
          : GarmentView(item: {'name': name, 'category': type}, angle: -0.35),
    );
    if (photo case final bytes?) {
      return Image.memory(bytes, fit: BoxFit.cover, width: double.infinity, height: double.infinity, gaplessPlayback: true);
    }
    if (imageUrl == null || imageUrl!.isEmpty) return drawing;
    final (:url, :files) = OwnPhotos.source(imageUrl!);
    return CachedNetworkImage(
      imageUrl: url,
      cacheManager: files,
      imageRenderMethodForWeb: _webRender(files),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: Motion.of(context, Motion.base),
      // An empty card until the photo is in: a drawing first would flicker.
      placeholder: (_, _) => const SizedBox.expand(),
      errorWidget: (_, _, _) => drawing,
    );
  }
}

/// A piece on a white card: picture, name, and what it is.
class GarmentCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final Widget? badge; // sits at the end of the caption
  final bool compact;
  final Uint8List? photo; // shown instead of the piece's own picture
  const GarmentCard({super.key, required this.item, this.badge, this.compact = false, this.photo});

  @override
  Widget build(BuildContext context) {
    final name = (item['name'] ?? '').toString();
    final type = Catalog.typeOf(item);
    const pad = Space.sm;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        boxShadow: Shadows.card,
      ),
      child: Padding(
        padding: const EdgeInsets.all(pad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.lg - pad),
                child: ColoredBox(
                  color: AppColors.surfaceMuted,
                  child: SizedBox.expand(
                    child: GarmentPicture(imageUrl: item['image_url'] as String?, photo: photo, name: name, type: type),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xxs, Space.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            style: compact
                                ? AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)
                                : AppText.callout(weight: FontWeight.w700),
                            maxLines: compact ? 1 : 2,
                            overflow: TextOverflow.ellipsis),
                        if (!compact) Text(type, style: AppText.footnote(), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  ?badge,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Drawings for pieces without a photo, on a 100 by 100 grid.
enum GarmentShape {
  tee, hoodie, jacket, dress, trousers, shorts, shoe, umbrella, beanie, hanger; //

  static GarmentShape of(String name, String type) {
    final n = '$type $name'.toLowerCase();
    bool has(List<String> words) => words.any(n.contains);
    if (has(['umbrella'])) return umbrella;
    if (has(['beanie', 'hat', 'cap'])) return beanie;
    if (has(['dhoti', 'churidar', 'salwar', 'mundu', 'veshti']) && !has(['suit', 'kameez'])) return trousers;
    if (type == 'Dress' || (type == 'Traditional' && !has(['shirt', 'jacket']))) return dress;
    if (has(['short']) && has(['pants', 'shorts'])) return shorts;
    if (has(['pants', 'jean', 'trouser', 'chino', 'jogger', 'tights'])) return trousers;
    if (has(['shoe', 'sneaker', 'boot', 'loafer', 'sandal', 'heel'])) return shoe;
    if (has(['hoodie', 'sweater', 'jumper', 'knit'])) return hoodie;
    if (has(['jacket', 'coat', 'blazer', 'outerwear'])) return jacket;
    if (has(['top', 'shirt', 'tee', 'blouse'])) return tee;
    return hanger;
  }
}

class _GarmentPainter extends CustomPainter {
  final GarmentShape shape;
  final Color color;
  const _GarmentPainter(this.shape, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 100;
    canvas.translate((size.width - 100 * s) / 2, (size.height - 100 * s) / 2);
    canvas.scale(s);

    final dark = HSLColor.fromColor(color).withLightness((HSLColor.fromColor(color).lightness * 0.42).clamp(0.08, 0.32)).toColor();
    final fill = Paint()..color = color;
    final shade = Paint()..color = Color.lerp(color, dark, 0.3)!;
    final line = Paint()
      ..color = Color.lerp(color, dark, 0.6)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    MaskFilter soft(double sigma) => MaskFilter.blur(BlurStyle.normal, sigma);
    // Lit from the upper left like the 3D clothes: a shadow on the card, a
    // darker lower right edge, a lighter upper left one.
    void solid(Path p, Paint fill, {double depth = 0.5}) {
      Paint edge(Color c) => Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..maskFilter = soft(4);
      canvas
        ..drawPath(p.shift(const Offset(3, 5)), Paint()
          ..color = AppColors.ink.withValues(alpha: 0.16)
          ..maskFilter = soft(4))
        ..drawPath(p, fill)
        ..save()
        ..clipPath(p)
        ..drawPath(p.shift(const Offset(-1.5, -2)), edge(dark.withValues(alpha: depth)))
        ..drawPath(p.shift(const Offset(2.5, 3)), edge(AppColors.surface.withValues(alpha: 0.16)))
        ..restore();
    }

    void body(Path p) => solid(p, fill);
    void stroke(Path p) => canvas.drawPath(p, line);

    Path sleeves({required double drop, required double hem}) => Path()
      ..moveTo(36, 16)
      ..lineTo(24, 21)
      ..quadraticBezierTo(16, 24, 13, 33)
      ..lineTo(6, drop)
      ..lineTo(20, drop + 5)
      ..lineTo(26, 42)
      ..lineTo(26, hem)
      ..lineTo(74, hem)
      ..lineTo(74, 42)
      ..lineTo(80, drop + 5)
      ..lineTo(94, drop)
      ..lineTo(87, 33)
      ..quadraticBezierTo(84, 24, 76, 21)
      ..lineTo(64, 16)
      ..quadraticBezierTo(50, 28, 36, 16)
      ..close();

    switch (shape) {
      case GarmentShape.tee:
        body(sleeves(drop: 45, hem: 88));
        stroke(Path()
          ..moveTo(33, 18)
          ..quadraticBezierTo(50, 34, 67, 18));
      case GarmentShape.hoodie:
        final hood = Path()
          ..moveTo(33, 22)
          ..quadraticBezierTo(32, 5, 50, 5)
          ..quadraticBezierTo(68, 5, 67, 22)
          ..close();
        solid(hood, shade);
        body(sleeves(drop: 74, hem: 90));
        stroke(Path()
          ..moveTo(37, 78)
          ..lineTo(42, 62)
          ..lineTo(58, 62)
          ..lineTo(63, 78)
          ..close());
        stroke(Path()
          ..moveTo(45, 25)
          ..lineTo(44, 40)
          ..moveTo(55, 25)
          ..lineTo(56, 38));
      case GarmentShape.dress:
        body(Path()
          ..moveTo(38, 8)
          ..quadraticBezierTo(50, 24, 62, 8)
          ..lineTo(74, 14)
          ..lineTo(80, 34)
          ..lineTo(67, 38)
          ..lineTo(64, 46)
          ..lineTo(82, 94)
          ..lineTo(18, 94)
          ..lineTo(36, 46)
          ..lineTo(33, 38)
          ..lineTo(20, 34)
          ..lineTo(26, 14)
          ..close());
        stroke(Path()
          ..moveTo(36, 46)
          ..quadraticBezierTo(50, 51, 64, 46)
          ..moveTo(43, 60)
          ..lineTo(38, 84)
          ..moveTo(57, 60)
          ..lineTo(62, 84));
      case GarmentShape.jacket:
        body(sleeves(drop: 74, hem: 90));
        final collar = Path()
          ..moveTo(36, 14)
          ..lineTo(50, 30)
          ..lineTo(64, 14)
          ..lineTo(58, 9)
          ..lineTo(42, 9)
          ..close();
        solid(collar, shade);
        stroke(Path()
          ..moveTo(50, 30)
          ..lineTo(50, 90)
          ..moveTo(33, 62)
          ..lineTo(42, 58)
          ..moveTo(67, 62)
          ..lineTo(58, 58));
      case GarmentShape.trousers || GarmentShape.shorts:
        final hem = shape == GarmentShape.shorts ? 62.0 : 94.0;
        body(Path()
          ..moveTo(30, 8)
          ..lineTo(70, 8)
          ..lineTo(76, hem)
          ..lineTo(55, hem)
          ..lineTo(50, 36)
          ..lineTo(45, hem)
          ..lineTo(24, hem)
          ..close());
        stroke(Path()
          ..moveTo(29, 17)
          ..lineTo(71, 17)
          ..moveTo(50, 17)
          ..lineTo(50, 36)
          ..moveTo(38, 18)
          ..quadraticBezierTo(37, 28, 28, 28)
          ..moveTo(62, 18)
          ..quadraticBezierTo(63, 28, 72, 28));
      case GarmentShape.shoe:
        body(Path()
          ..moveTo(10, 34)
          ..quadraticBezierTo(20, 42, 34, 32)
          ..lineTo(56, 50)
          ..quadraticBezierTo(90, 52, 92, 70)
          ..lineTo(9, 70)
          ..close());
        final sole = RRect.fromLTRBR(6, 69, 95, 80, const Radius.circular(5));
        solid(Path()..addRRect(sole), Paint()..color = AppColors.surface, depth: 0.12);
        stroke(Path()
          ..moveTo(40, 45)
          ..lineTo(45, 41)
          ..moveTo(48, 51)
          ..lineTo(52.5, 47.5)
          ..moveTo(10, 52)
          ..quadraticBezierTo(22, 56, 24, 69));
      case GarmentShape.umbrella:
        final pole = Path()
          ..moveTo(50, 6)
          ..lineTo(50, 82)
          ..quadraticBezierTo(50, 92, 60, 92)
          ..quadraticBezierTo(68, 92, 68, 84);
        canvas.drawPath(pole, Paint()
          ..color = AppColors.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round);
        body(Path()
          ..moveTo(8, 50)
          ..quadraticBezierTo(14, 14, 50, 12)
          ..quadraticBezierTo(86, 14, 92, 50)
          ..quadraticBezierTo(78, 41, 64, 50)
          ..quadraticBezierTo(50, 41, 36, 50)
          ..quadraticBezierTo(22, 41, 8, 50)
          ..close());
        stroke(Path()
          ..moveTo(50, 12)
          ..quadraticBezierTo(38, 28, 36, 50)
          ..moveTo(50, 12)
          ..quadraticBezierTo(62, 28, 64, 50));
      case GarmentShape.beanie:
        body(Path()
          ..moveTo(18, 64)
          ..quadraticBezierTo(18, 24, 50, 24)
          ..quadraticBezierTo(82, 24, 82, 64)
          ..close());
        solid(Path()..addOval(Rect.fromCircle(center: const Offset(50, 18), radius: 9)), shade);
        final cuff = RRect.fromLTRBR(12, 60, 88, 80, const Radius.circular(8));
        solid(Path()..addRRect(cuff), shade);
      case GarmentShape.hanger:
        line.strokeWidth = 2.6;
        stroke(Path()
          ..moveTo(42, 28)
          ..quadraticBezierTo(42, 18, 50, 18)
          ..quadraticBezierTo(60, 18, 58, 28)
          ..quadraticBezierTo(50, 32, 50, 42));
        body(Path()
          ..moveTo(50, 42)
          ..lineTo(92, 68)
          ..quadraticBezierTo(94, 76, 86, 76)
          ..lineTo(14, 76)
          ..quadraticBezierTo(6, 76, 8, 68)
          ..close());
    }
  }

  @override
  bool shouldRepaint(_GarmentPainter old) => old.shape != shape || old.color != color;
}
