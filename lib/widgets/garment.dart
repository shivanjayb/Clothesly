import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart' show ImageRenderMethodForWeb;
import 'package:flutter/material.dart';

import '../services/catalog.dart';
import '../services/color_harmony.dart';
import '../services/garment_kinds.dart';
import '../services/garment_reader_find.dart' show Lab, middleOf;
import '../services/own_photos.dart';
import '../services/photo_analysis.dart' show labToColor, rgbToLab;
import '../theme/app_theme.dart';
import 'garment3d.dart';

/// The colour a piece's name gives it ("Navy tee"), or null.
Color? _colorInName(String name) => swatchIn(name)?.color;

/// What some pieces are usually made in, for a drawing of one whose name
/// doesn't say. Never given as its color in words.
final _usual = [
  (RegExp(r'gold|kundan|temple jewel|nath|\bmuga\b|tussar|kente|chut thai|sabai|samping'), const Color(0xFFC39A45)),
  (RegExp(r'silver|pearl|wristwatch|solje'), const Color(0xFFB9BDC4)),
  (RegExp(r'jade'), const Color(0xFF6E9C7C)),
  (RegExp(r'abaya|shayla|bisht|songkok|charro suit|prince charlie|traje corto|chokha|cordoba|montera|sporran|silver-buckle|khan dong'
      r'|dark trousers|hakama|bunad|toghu|isiagu|karakou|najdi|tatreez|jordanian|tupenu|vakataga|faitaga|nehru vest|waistcoat|cepken|fermeli|haori|doppa|heeled shoes|cloth shoes|glasses\b|umbrella'),
      const Color(0xFF2B2B2E)),
  (RegExp(r'tartan|chechia|tsarouchi|shemagh|gamcha|\bgho\b|plakhta|fota\b|obi sash|krajka|safa turban|phulkari|chullo|lliclla|uc etek|poblana'), const Color(0xFFA63A36)),
  (RegExp(r'\bloden'), const Color(0xFF55694F)),
  (RegExp(r'kasavu|dho?ti\b|panch[ae]\b|garad|mekhela|barong|dishdasha|jalabiya|kanzu|foustanella|vyshyvanka|\bie blouse|romanian shirt|guayabera|huipil'
      r'|panamanian|kemis|gabi|netela|kofia|kumma|ghutra|keffiyeh|marama|churidar|pajama|gamosa|gomusin|kkotsin|djellaba|gandoura|jebba|burnous'
      r'|punjabi (salwar|tehmat)|daura|raj pattern|(?<!nyonya )kebaya|eingyi|filipiniana|maria clara|holoku|kosovorotka|kediyu|\blei\b|wreath|massar|bombachas|\bmask\b'), const Color(0xFFF0E8D8)),
  (RegExp(r'straw|leaf hat|sombrero|chupalla|pintado|espadrille|zori|\bgeta\b|\bmat\b|kiekie|woven clutch|babouche'), const Color(0xFFCDB37E)),
  (RegExp(r'lederhosen|pakol|chappal|jutti|mojari|khussa|opinci|boots|brogue|haferl|ahenema|tweed|gaucho|mdamma|fedora|batik|blangkon|sarong|longyi|ruana'), const Color(0xFF7C5A40)),
];

/// Colour of a piece from its name, or a likely one for its kind.
Color garmentColor(String name, String type) {
  if (_colorInName(name) case final c?) return c;
  if (_usual.where((e) => e.$1.hasMatch(name.toLowerCase())).firstOrNull case (_, final c)?) return c;
  return switch (type) {
    'Hoodie' => const Color(0xFF6E8FB8),
    'Outerwear' => const Color(0xFFB98A4E),
    'Pants' || 'Jeans' => const Color(0xFF4F6A9A),
    'Shoes' => const Color(0xFFC96F55),
    'Accessory' => const Color(0xFF7F6BB0),
    _ => const Color(0xFF5E9A84),
  };
}

/// What a photo says about a piece's colour: the strongest one in it, null when
/// it's mostly grey, and that of the cloth, when the piece is cut out on white.
class PhotoColour {
  final Color? strongest;
  final Lab? cloth;
  const PhotoColour(this.strongest, this.cloth);

  /// Reads a tiny copy, as red, green, blue and alpha.
  factory PhotoColour.of(ByteData rgba, int width) {
    var r = 0.0, g = 0.0, b = 0.0, total = 0.0;
    var sides = 0, white = 0;
    final cloth = <Lab>[];
    for (var i = 0; i < rgba.lengthInBytes; i += 4) {
      final (pr, pg, pb) = (rgba.getUint8(i), rgba.getUint8(i + 1), rgba.getUint8(i + 2));
      final strength = (max(pr, max(pg, pb)) - min(pr, min(pg, pb))) / 255;
      final w = strength * strength;
      (r, g, b, total) = (r + pr * w, g + pg * w, b + pb * w, total + w);
      final x = i ~/ 4 % width, side = x == 0 || x == width - 1, empty = min(pr, min(pg, pb)) > 243;
      if (side) sides++;
      if (side && empty) white++;
      if (!empty) cloth.add(rgbToLab(pr, pg, pb));
    }
    return PhotoColour(
      total / (rgba.lengthInBytes / 4) < 0.004 ? null : Color.fromARGB(255, r ~/ total, g ~/ total, b ~/ total),
      white > sides * 0.9 && cloth.length >= 20 ? middleOf(cloth) : null,
    );
  }

  /// This cloth in good light, when it can be the colour the [name] says.
  /// Photos show each colour darker and duller than its swatch, by as much as
  /// [GarmentColour.seen] says. A name far from the photo is right and the photo
  /// isn't: null then.
  Color? as(Swatch name) {
    final said = switch (name.name) { 'denim' => 'blue', 'grey' => 'gray', final n => n };
    final colour = garmentColours.where((c) => c.name.toLowerCase() == said).firstOrNull;
    final (cloth, swatch) = (this.cloth, name.color); // denim's own, which is duller than blue
    if (cloth == null || colour == null || colour.far(cloth) > 2.5) return null;
    final to = rgbToLab((swatch.r * 255).round(), (swatch.g * 255).round(), (swatch.b * 255).round());
    final seen = colour.seen;
    var (a, b) = (cloth.$2 + to.$2 - seen.$2, cloth.$3 + to.$3 - seen.$3);
    double strength(double a, double b) => sqrt(a * a + b * b);
    // Never stronger than both the photo and the swatch, or dark jeans turn bright blue.
    final most = max(strength(cloth.$2, cloth.$3), strength(to.$2, to.$3)), much = strength(a, b);
    if (much > most) (a, b) = (a * most / much, b * most / much);
    // No darker than Black and no lighter than White, or the folds don't show.
    return labToColor((cloth.$1 + to.$1 - seen.$1).clamp(14, 95), a, b);
  }
}

/// Builds with the piece's own colour: the one in its name, as the photo shows
/// it, or else the photo's once that is known.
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
      tint(name, type, _GarmentTintState._photos[imageUrl]);

  static Color tint(String name, String type, PhotoColour? photo) {
    final said = swatchIn(name);
    return said == null ? photo?.strongest ?? garmentColor(name, type) : photo?.as(said) ?? said.color;
  }

  @override
  State<GarmentTint> createState() => _GarmentTintState();
}

class _GarmentTintState extends State<GarmentTint> {
  static final _photos = <String, PhotoColour?>{};
  PhotoColour? _photo;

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
      _photos[url] = await _look(_provider(url));
      GarmentTint.known.value++;
    }
    if (mounted && url == widget.imageUrl) setState(() => _photo = _photos[url]);
  }

  static ImageProvider _provider(String imageUrl) {
    final (:url, :files) = OwnPhotos.source(imageUrl);
    return CachedNetworkImageProvider(url, cacheManager: files, imageRenderMethodForWeb: _webRender(files));
  }

  static Future<PhotoColour?> _look(ImageProvider provider) async {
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
      final image = await done.future, data = await image?.toByteData();
      return data == null ? null : PhotoColour.of(data, image!.width);
    } catch (_) {
      return null; // colour is a nicety: keep the one from the name
    } finally {
      stream.removeListener(listener);
    }
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: GarmentTint.tint(widget.name, widget.type, _photo)),
        duration: Motion.of(context, Motion.slow),
        builder: (context, tint, _) => widget.builder(context, tint!),
      );
}

/// A browser's own image loader can't sign in, so private photos go through the cache.
ImageRenderMethodForWeb _webRender(Object? files) =>
    files == null ? ImageRenderMethodForWeb.HtmlImage : ImageRenderMethodForWeb.HttpGet;

/// A photo decoded only as large as it covers its card. A whole one takes three
/// times the memory of what a card shows, and a wardrobe has many.
class _AsShown extends ImageProvider<(Object, int, int)> {
  final ImageProvider photo;
  final int width, height;

  /// In steps, so that a card a little wider doesn't read its photo again.
  _AsShown(this.photo, Size size) : width = _step(size.width), height = _step(size.height);
  static int _step(double pixels) => pixels.isFinite ? (pixels / 64).ceil() * 64 : 4096;

  @override
  Future<(Object, int, int)> obtainKey(ImageConfiguration configuration) =>
      photo.obtainKey(configuration).then((key) => (key, width, height));

  @override
  ImageStreamCompleter loadImage((Object, int, int) key, ImageDecoderCallback decode) => photo.loadImage(
        key.$1,
        (buffer, {getTargetSize}) => decode(buffer, getTargetSize: (w, h) {
          final scale = max(width / w, height / h);
          return ui.TargetImageSize(width: scale < 1 ? (w * scale).ceil() : w);
        }),
      )..addEphemeralErrorListener((_, _) => scheduleMicrotask(() => imageCache.evict(key))); // or it never tries again
}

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
    final ImageProvider picture;
    if (photo case final bytes?) {
      picture = MemoryImage(bytes);
    } else if (imageUrl case final url? when url.isNotEmpty) {
      picture = _GarmentTintState._provider(url);
    } else {
      return drawing;
    }
    return LayoutBuilder(builder: (context, box) {
      final ratio = MediaQuery.devicePixelRatioOf(context);
      return Image(
        key: photo == null ? ValueKey(imageUrl) : null,
        image: _AsShown(picture, box.biggest * ratio),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        // While its card grows, a photo is read again for the new size. It stays
        // in sight meanwhile: then there is no frame yet, but a picture there is.
        gaplessPlayback: true,
        // An empty card until the photo is in: a drawing first would flicker.
        frameBuilder: (context, child, frame, atOnce) => atOnce || photo != null
            ? child
            : AnimatedOpacity(
                opacity: frame == null && child is RawImage && child.image == null ? 0 : 1,
                duration: Motion.of(context, Motion.base),
                child: child,
              ),
        errorBuilder: (_, _, _) => drawing,
        excludeFromSemantics: true,
      );
    });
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
                            maxLines: 2,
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
  tee, hoodie, jacket, dress, trousers, shorts, shoe, umbrella, beanie, hanger, //
  skirt, robe, pair, vest, cape, hat, roundCap, turban, bag, belt, band, tie, gloves, jewelry, cloth, wrap, glasses, mask; //

  static final _words = {
    for (final (shape, words) in const [
      (umbrella, 'umbrella'),
      (glasses, 'sunglasses|glasses'),
      (mask, 'mask'),
      (gloves, 'gloves?'),
      (tie, 'tie'),
      (vest, 'vest|waistcoat'),
      (bag, r'\w*bags?|backpack|clutch|sporran'),
      (turban, r'turban|headwrap|baung'),
      (roundCap, 'topi|pakol|doppa|fila|kofia|chechia|songkok|kumma|blangkon|kokoshnik'),
      (beanie, 'beanie|chullo'),
      (hat, 'hats?|fedora|sombrero'),
      (belt, 'belt'),
      (band, 'girdle|obi|wonju|headband|wreath'),
      (jewelry, r'\w*rings?|necklace|bangles?|jewelry|beads|brooch|\w*watch|norigae|lei|hair flowers'),
      (cape, 'poncho|ruana|chamanto|cloak|toub|boubou|fugu|agbada'),
      (cloth, r'\w*scarf|shawl|stole|dupatta|sash|gamosa|gamcha|samping|keffiyeh|veil|taovala|square'),
    ])
      shape: RegExp('\\b($words)\\b(?!-)'),
  };

  // Traditional dress by its outline; what isn't named here is drawn as a dress.
  static final _skirts = RegExp(r'(?<!lehenga.*)(skirt$|kilt|foustanella)');
  static final _wraps = RegExp(r'sarong|longyi|mundu|veshti|tehmat|macawiis|^tupenu|ie faitaga|sulu vakataga');
  static final _pairs = RegExp(r'suruwal|tunban|baju melayu|and baji|bandhgala|beskap|traje corto|chokha|jabador|karakou|breeches|suit$|kameez|poshak|^punjabi salwar suit');
  static final _robes = RegExp(r'robe|kimono|yukata|kandura|dishdasha|galabeya|jalabiya|djellaba|gandoura|jebba|daraa|abaya|\bdeel|\bgho\b|'
      r'pheran|kanzu|toghu|thobe|kaftan|jubba|takchita|muumuu|ao dai|kurta|haori|overcoat');
  static final _tops = RegExp(r'shirt$|(?<!with )blouse$|barong|kediyu|isiagu|huipil|(?<!mekhela )kebaya$');

  static GarmentShape of(String name, String type) {
    final n = '$type $name'.toLowerCase(), own = name.toLowerCase().trim();
    bool has(List<String> words) => words.any(n.contains);
    if (type == 'Accessory' || has(['umbrella', 'beanie', 'waistcoat'])) {
      for (final MapEntry(key: shape, value: words) in _words.entries) {
        if (words.hasMatch(own)) return shape;
      }
    }
    if (type != 'T-shirt' && RegExp(r'\b(hat|cap)\b').hasMatch(own)) return beanie;
    if (type == 'Traditional') {
      if (_skirts.hasMatch(own) && !own.contains(' set ')) return skirt;
      if (_wraps.hasMatch(own) && !own.contains(' set ')) return wrap;
      if (own.contains('lederhosen')) return shorts;
      if (has(['jacket', 'janker']) && !own.contains('skirt')) return jacket;
      if (_words[cape]!.hasMatch(own)) return cape;
      if (_pairs.hasMatch(own)) return pair;
      if (_robes.hasMatch(own)) return robe;
      if (_tops.hasMatch(own)) return tee;
      return has(['dhoti', 'churidar', 'salwar', 'trousers', 'bombachas', 'pants', 'kben', 'kraben']) && !has(['suit', 'set', 'shirt']) ? trousers : dress;
    }
    if (_robes.hasMatch(own) && type != 'Top') return robe;
    if (type == 'Dress') return dress;
    if (has(['skirt'])) return skirt;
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
      case GarmentShape.skirt:
        body(Path()
          ..moveTo(33, 14)
          ..lineTo(67, 14)
          ..quadraticBezierTo(74, 48, 84, 86)
          ..quadraticBezierTo(50, 94, 16, 86)
          ..quadraticBezierTo(26, 48, 33, 14)
          ..close());
        stroke(Path()
          ..moveTo(32, 22)
          ..lineTo(68, 22)
          ..moveTo(42, 34)
          ..lineTo(36, 82)
          ..moveTo(58, 34)
          ..lineTo(64, 82));
      case GarmentShape.wrap: // one length of cloth, folded over in front
        body(Path()
          ..moveTo(30, 10)
          ..lineTo(70, 10)
          ..lineTo(73, 94)
          ..lineTo(27, 94)
          ..close());
        stroke(Path()
          ..moveTo(30, 17)
          ..lineTo(70, 17)
          ..moveTo(44, 17)
          ..lineTo(47, 94)
          ..moveTo(56, 17)
          ..quadraticBezierTo(60, 56, 59, 94)
          ..moveTo(27, 88)
          ..lineTo(73, 88));
      case GarmentShape.robe:
        body(Path()
          ..moveTo(38, 7)
          ..lineTo(62, 7)
          ..lineTo(76, 14)
          ..lineTo(92, 50)
          ..lineTo(79, 56)
          ..lineTo(69, 38)
          ..lineTo(74, 95)
          ..lineTo(26, 95)
          ..lineTo(31, 38)
          ..lineTo(21, 56)
          ..lineTo(8, 50)
          ..lineTo(24, 14)
          ..close());
        stroke(Path()
          ..moveTo(39, 8)
          ..quadraticBezierTo(50, 22, 61, 8)
          ..moveTo(50, 16)
          ..lineTo(50, 48));
      case GarmentShape.pair:
        solid(
          Path()
            ..moveTo(35, 52)
            ..lineTo(65, 52)
            ..lineTo(68, 96)
            ..lineTo(54, 96)
            ..lineTo(50, 66)
            ..lineTo(46, 96)
            ..lineTo(32, 96)
            ..close(),
          shade,
        );
        body(Path()
          ..moveTo(40, 6)
          ..lineTo(60, 6)
          ..lineTo(73, 12)
          ..lineTo(86, 44)
          ..lineTo(75, 49)
          ..lineTo(67, 32)
          ..lineTo(70, 66)
          ..lineTo(30, 66)
          ..lineTo(33, 32)
          ..lineTo(25, 49)
          ..lineTo(14, 44)
          ..lineTo(27, 12)
          ..close());
        stroke(Path()
          ..moveTo(50, 12)
          ..lineTo(50, 64)
          ..moveTo(41, 7)
          ..quadraticBezierTo(50, 17, 59, 7));
      case GarmentShape.vest:
        body(Path()
          ..moveTo(34, 10)
          ..lineTo(50, 44)
          ..lineTo(66, 10)
          ..lineTo(74, 14)
          ..quadraticBezierTo(68, 30, 80, 42)
          ..lineTo(80, 82)
          ..lineTo(60, 90)
          ..lineTo(50, 82)
          ..lineTo(40, 90)
          ..lineTo(20, 82)
          ..lineTo(20, 42)
          ..quadraticBezierTo(32, 30, 26, 14)
          ..close());
        stroke(Path()
          ..moveTo(50, 44)
          ..lineTo(50, 82)
          ..moveTo(27, 66)
          ..lineTo(38, 64)
          ..moveTo(73, 66)
          ..lineTo(62, 64));
      case GarmentShape.cape:
        body(Path()
          ..moveTo(40, 12)
          ..quadraticBezierTo(50, 22, 60, 12)
          ..quadraticBezierTo(84, 30, 94, 78)
          ..quadraticBezierTo(50, 98, 6, 78)
          ..quadraticBezierTo(16, 30, 40, 12)
          ..close());
        stroke(Path()
          ..moveTo(50, 19)
          ..lineTo(50, 40)
          ..moveTo(9, 70)
          ..quadraticBezierTo(50, 89, 91, 70));
      case GarmentShape.hat:
        body(Path()..addOval(const Rect.fromLTRB(4, 54, 96, 80)));
        body(Path()
          ..moveTo(27, 66)
          ..quadraticBezierTo(29, 26, 50, 28)
          ..quadraticBezierTo(71, 26, 73, 66)
          ..quadraticBezierTo(50, 74, 27, 66)
          ..close());
        stroke(Path()
          ..moveTo(27.5, 58)
          ..quadraticBezierTo(50, 66, 72.5, 58));
      case GarmentShape.roundCap:
        body(Path()
          ..moveTo(18, 70)
          ..lineTo(24, 38)
          ..quadraticBezierTo(50, 24, 76, 38)
          ..lineTo(82, 70)
          ..quadraticBezierTo(50, 82, 18, 70)
          ..close());
        stroke(Path()
          ..moveTo(20, 60)
          ..quadraticBezierTo(50, 72, 80, 60)
          ..moveTo(24, 38)
          ..quadraticBezierTo(50, 50, 76, 38));
      case GarmentShape.turban:
        body(Path()
          ..moveTo(14, 66)
          ..quadraticBezierTo(6, 24, 50, 20)
          ..quadraticBezierTo(94, 24, 86, 66)
          ..quadraticBezierTo(70, 82, 50, 60)
          ..quadraticBezierTo(30, 82, 14, 66)
          ..close());
        stroke(Path()
          ..moveTo(50, 60)
          ..quadraticBezierTo(30, 56, 13, 46)
          ..moveTo(50, 60)
          ..quadraticBezierTo(70, 56, 87, 46)
          ..moveTo(52, 50)
          ..quadraticBezierTo(38, 34, 22, 32)
          ..moveTo(48, 50)
          ..quadraticBezierTo(62, 34, 78, 32));
      case GarmentShape.bag:
        line.strokeWidth = 3;
        stroke(Path()
          ..moveTo(32, 42)
          ..quadraticBezierTo(32, 10, 50, 10)
          ..quadraticBezierTo(68, 10, 68, 42));
        line.strokeWidth = 1.2;
        body(Path()..addRRect(RRect.fromLTRBR(14, 38, 86, 88, const Radius.circular(9))));
        stroke(Path()
          ..moveTo(14, 54)
          ..quadraticBezierTo(50, 66, 86, 54));
      case GarmentShape.belt || GarmentShape.band:
        body(Path()
          ..addRRect(RRect.fromLTRBR(10, 26, 90, 74, const Radius.circular(24)))
          ..addRRect(RRect.fromLTRBR(20, 34, 80, 62, const Radius.circular(14)))
          ..fillType = PathFillType.evenOdd);
        if (shape == GarmentShape.belt) stroke(Path()..addRRect(RRect.fromLTRBR(42, 60, 58, 77, const Radius.circular(2.5))));
      case GarmentShape.tie:
        body(Path()
          ..moveTo(46, 22)
          ..lineTo(54, 22)
          ..lineTo(62, 78)
          ..lineTo(50, 94)
          ..lineTo(38, 78)
          ..close());
        solid(
          Path()
            ..moveTo(42, 8)
            ..lineTo(58, 8)
            ..lineTo(55, 23)
            ..lineTo(45, 23)
            ..close(),
          shade,
        );
      case GarmentShape.gloves:
        for (final flip in const [false, true]) {
          double x(double v) => flip ? 100 - v : v;
          body(Path()
            ..moveTo(x(16), 86)
            ..lineTo(x(16), 34)
            ..quadraticBezierTo(x(17), 16, x(28), 15)
            ..quadraticBezierTo(x(38), 16, x(39), 34)
            ..lineTo(x(39), 48)
            ..quadraticBezierTo(x(48), 42, x(47), 52)
            ..lineTo(x(39), 66)
            ..lineTo(x(39), 86)
            ..close());
          stroke(Path()
            ..moveTo(x(16), 76)
            ..lineTo(x(39), 76)
            ..moveTo(x(24), 18)
            ..lineTo(x(24), 38)
            ..moveTo(x(32), 18)
            ..lineTo(x(32), 38));
        }
      case GarmentShape.jewelry:
        line.strokeWidth = 3;
        stroke(Path()
          ..moveTo(20, 14)
          ..quadraticBezierTo(24, 60, 50, 64)
          ..quadraticBezierTo(76, 60, 80, 14));
        body(Path()..addOval(Rect.fromCircle(center: const Offset(50, 74), radius: 11)));
      case GarmentShape.cloth:
        body(Path()
          ..moveTo(20, 14)
          ..lineTo(80, 14)
          ..lineTo(80, 84)
          ..lineTo(20, 84)
          ..close());
        stroke(Path()
          ..moveTo(40, 14)
          ..lineTo(40, 84)
          ..moveTo(60, 14)
          ..lineTo(60, 84)
          ..moveTo(20, 76)
          ..lineTo(80, 76));
        for (var x = 24.0; x <= 76; x += 6.5) {
          stroke(Path()
            ..moveTo(x, 85)
            ..lineTo(x, 92));
        }
      case GarmentShape.glasses:
        line.strokeWidth = 3;
        stroke(Path()
          ..moveTo(42, 46)
          ..quadraticBezierTo(50, 40, 58, 46)
          ..moveTo(10, 44)
          ..lineTo(5, 38)
          ..moveTo(90, 44)
          ..lineTo(95, 38));
        for (final flip in const [false, true]) {
          double x(double v) => flip ? 100 - v : v;
          body(Path()
            ..moveTo(x(9), 41)
            ..lineTo(x(43), 41)
            ..quadraticBezierTo(x(45), 66, x(27), 67)
            ..quadraticBezierTo(x(10), 66, x(9), 41)
            ..close());
        }
      case GarmentShape.mask:
        line.strokeWidth = 1.8;
        stroke(Path()
          ..moveTo(24, 40)
          ..quadraticBezierTo(0, 34, 8, 52)
          ..quadraticBezierTo(14, 62, 26, 60)
          ..moveTo(76, 40)
          ..quadraticBezierTo(100, 34, 92, 52)
          ..quadraticBezierTo(86, 62, 74, 60));
        line.strokeWidth = 1.2;
        body(Path()
          ..moveTo(50, 24)
          ..quadraticBezierTo(62, 32, 77, 36)
          ..quadraticBezierTo(80, 66, 50, 80)
          ..quadraticBezierTo(20, 66, 23, 36)
          ..quadraticBezierTo(38, 32, 50, 24)
          ..close());
        stroke(Path()
          ..moveTo(50, 25)
          ..lineTo(50, 79));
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
