import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../services/body_model.dart';
import '../services/catalog.dart';
import '../theme/app_theme.dart';
import 'garment.dart';

// Whole words, because "herringbone" has a ring in it and "baggy" a bag.
// Paperbag trousers are named for their waist.
final _small = RegExp(r'\b(?!paperbag)(umbrella|mask|sunglass(es)?|belt|\w*watch|\w*bag|tie(?!-dye)|jewel\w*|(ear)?ring|necklace|glove|sock|beanie|waistcoat)s?\b');
final _cap = RegExp(r'\bcap\b(?![ -]sleeve)');
final _boot = RegExp(r'\b(boots?|booties?|bootees?|wellingtons?|wellies)\b');
final _shoe = RegExp(r'sneaker|shoe|loafer|heel|sandal|' + _boot.pattern);
final _skirt = RegExp(r'skirts?\b');

// Shoes as the model wears them. The first one that fits counts, so a leather
// sneaker is a sneaker and a heeled boot a boot.
final _tallBoot = RegExp(
    '^(?=.*${_boot.pattern})' r'(?!.*\b(ankle|chelsea)\b).*\b(knee|thigh|tall|riding|rain|rubber boots?|wellingtons?|wellies|cowboy|gutal)\b');
final _shoes = [
  ('tallboot', _tallBoot),
  ('boot', _boot),
  ('sneaker', RegExp(r'sneaker|trainers?\b|running|training|canvas|tennis|walking|cycling|\bgym\b')),
  ('pump', RegExp(r'\bheel(s|ed)?\b|\bpumps?\b|stiletto|slingback|court shoe|\bwedges\b')),
  ('sandal', RegExp(r'sandal|\bslides?\b|flip[- ]?flop|chappal|huarache')),
  ('flat', RegExp(r'\bflats\b|ballet|ballerina|mary jane|\bjutt?is?\b|mojari|khussa|espadrille|moccasin|slipper|kkotsin|gomusin|cloth shoe')),
  ('loafer', RegExp(r'loafer|oxford|derby|derbies|brogue|monk|dress shoe|leather|suede|patent|buckle|\bclogs?\b|driving|boat shoe|haferl')),
];

// Shoes on a shelf are seen up close, so here a piece needs to be like the
// model. The first one that fits counts; with a word of the last column the
// piece keeps its picture.
final _shelved = [
  (GarmentModel.tallboot, _tallBoot, RegExp(r'thigh|over[- ]the[- ]knee|cowboy|\bgutal\b|heel|lace')),
  (GarmentModel.boot, _boot, RegExp(r'lace|combat|hik|snow|desert|chukka|work|western|cowboy|military|platform|wedge|stiletto|sock|\bch?arro\b|\bhuaso\b')),
  (GarmentModel.sneaker, RegExp(r'sneaker|running|trainer|canvas|^\s*shoes\s*$'), null),
  (GarmentModel.sandal, RegExp(r'sandal|\bslides?\b'), RegExp(r'heel|wedge|platform|sport|strap|hik|gladiator|thong|toe|zori|geta|kolhapuri|omani|ahenema')),
  (GarmentModel.pump, RegExp(r'\bheel(s|ed)?\b|\bpumps?\b'), RegExp(r'high|stiletto|slingback|strap|platform|wedge|peep|mule')),
  (GarmentModel.flat, RegExp(r'\bflats\b|ballet|ballerina'), RegExp(r'pointed|mary jane|strap')),
  (GarmentModel.loafer, RegExp(r'loafer|driving'), RegExp(r'platform|chunky|tassel')),
];
final _padded = RegExp(r'puffer|quilted|parka|(?<!button[- ])\bdown\b');

// Close to a model by name only: a skirt isn't trousers, nor a sharara suit a
// blazer. The skirt there is a model of is plain and flared.
final _unlike = RegExp(r'skirt|kilt\b');
final _otherSkirt = RegExp(
    r'\b(mini|maxi|long|pencil|tube|bodycon|tulle|tutu|sequin(ned|s)?|denim|jean|leather|faux|tennis|golf|sports?|skort|tiered|ruffled?|pleated|wrap|sarong|slip|satin|bubble|asymmetric|prairie|gypsy|patchwork|hula|grass|lace|mesh)\b');
final _unlikeTraditional =
    RegExp(r'\b(suit|jacket|overcoat|blouse|dress|gown|salwar$|sharovary|salvar|salong|vyshyvanka|kosovorotka|collarless|romanian)');

/// The garments there are 3D models of. Each was modelled for this app
/// (`tool/showroom`) and photographed all the way round in grey, so it can be
/// dyed the colour of the piece it stands for.
enum GarmentModel {
  tee, polo, shirt, sweater, hoodie, jacket, zipup, denim, blazer, coat, dress, kurta, trousers, shorts, saree, scarf,
  sneaker, cap, skirt, loafer, sandal, flat, pump, boot, tallboot; //

  /// The model for a piece, by what it is called; null when none is like it.
  static GarmentModel? of(String name, String type) {
    final n = name.toLowerCase();
    final all = '$n ${type.toLowerCase()}';
    bool has(String words) => words.split(' ').any(n.contains);
    if (_small.hasMatch(n)) return null;
    if (_unlike.hasMatch(n)) {
      return type != 'Traditional' && _skirt.hasMatch(n) && !_otherSkirt.hasMatch(n) ? skirt : null;
    }
    if (type == 'Accessory' && has('overcoat tights')) return null;
    if (type == 'Traditional' && !n.contains(RegExp('salwar suit|anarkali')) && _unlikeTraditional.hasMatch(n)) return null;
    if (n.contains('shawl-collar')) return sweater;
    if (has('scarf shawl stole dupatta')) return scarf;
    if (has('saree sari')) return saree;
    if (n.contains('baseball') || _cap.hasMatch(n)) return cap;
    if (type == 'Shoes' || _shoe.hasMatch(n)) {
      final like = _shelved.where((s) => s.$2.hasMatch(n)).firstOrNull;
      return like?.$3?.hasMatch(n) ?? false ? null : like?.$1;
    }
    if (has('kurta sherwani kameez salwar anarkali thobe kaftan jubba agbada')) return kurta;
    if (type == 'Dress' || has('dress gown') && !has('shirt')) return dress;
    if (type == 'Pants' || has('trouser jeans chino pants shorts jogger tights legging')) {
      return has('shorts') ? shorts : trousers;
    }
    if (has('coat trench')) return coat;
    if (has('blazer') || has('suit') && !has('track')) return blazer;
    if (has('denim') && has('jacket')) return denim;
    if (_padded.hasMatch(n)) return jacket;
    if (type == 'Outerwear' || has('bomber jacket fleece windbreaker')) return zipup;
    final knit = has('jumper sweater knit cardigan thermal pullover turtleneck');
    if (type == 'Hoodie' && !knit || has('hood sweatshirt')) return hoodie;
    if (knit) return sweater;
    if (has('polo')) return polo;
    if (all.contains('t-shirt') || has('tee tank')) return tee;
    if (type == 'Top' || has('shirt blouse')) return shirt;
    return null;
  }

  /// Stands on a shelf instead of hanging.
  bool get stands => _onShelf.contains(this);
  static const _onShelf = {cap, sneaker, loafer, sandal, flat, pump, boot, tallboot};
}

// ─── The pictures ─────────────────────────────────────────────────────────────

const _steps = 24;

class _Layer {
  final int at, length;
  final Rect box; // where it goes, as a part of the whole picture
  const _Layer(this.at, this.length, this.box);
}

class _Turn {
  final Size size; // of the whole picture, in metres
  final List<Map<String, _Layer>> steps;
  final List<_Edge>? edges; // of a jacket that is done up
  _Turn(this.size, this.steps, this.edges);
}

/// How wide a jacket is at each height: what edge() in tool/showroom/pack.py wrote.
class _Edge {
  final List<double> _all;
  const _Edge(this._all);

  static const _out = -.4; // a broad model goes past the picture's sides

  /// Lines across the picture, from the top down: what is under this jacket is
  /// only seen between their ends. They go right across down to the neck of
  /// [over], are as wide as the jacket from there, and widen below its hem.
  List<Rect> beside(_Over over) {
    Rect line(double y, double left, double right) => Rect.fromLTRB(left, y, right, y);
    final rows = [
      for (var i = 3; i < _all.length; i += 2)
        if (_all[0] + (i - 3) / 400 case final y when y >= over.neck) line(y, _all[i], _all[i + 1]),
    ];
    Rect across(double y) => line(y, _out, 1 - _out);
    final low = over.to + .035;
    return [
      across(0), across(rows.first.top), ...rows, //
      if (over.to < 1) ...[line(over.to, _all[1], _all[2]), line(low, _all[1] - .045, _all[2] + .045), across(low)],
      across(1),
    ];
  }
}

typedef _Key = (String kind, int step, String layer, int smaller); // drawn from 1/smaller of its size

/// Every model's pictures: read when first asked for, decoded one at a time,
/// and let go again when they haven't been looked at for a while.
class _Models extends ChangeNotifier with WidgetsBindingObserver {
  static final it = _Models();
  static const _budget = 72 * 1024 * 1024;

  _Models() {
    WidgetsBinding.instance.addObserver(this);
  }

  Map<String, _Turn>? _kinds;
  final outlines = <String, List<Outline>>{}; // of each figure, by its prefix
  Future<void>? _reading;
  final _files = <String, Future<Uint8List>>{};
  final _ready = <_Key, ui.Image>{}; // oldest use first
  final _waiting = <_Key>[];
  final _failed = <_Key>{};
  int _busy = 0, _held = 0;

  _Turn? turn(String kind) {
    _reading ??= _read();
    return _kinds?[kind];
  }

  Future<void> _read() async {
    final book = jsonDecode(await rootBundle.loadString('assets/showroom/showroom.json')) as Map<String, dynamic>;
    double d(Object? v) => (v as num).toDouble();
    for (final MapEntry(:key, :value) in (book['outlines'] as Map<String, dynamic>? ?? const {}).entries) {
      outlines[key] = Outline.listFrom(value as List);
    }
    _kinds = {
      for (final MapEntry(:key, :value) in (book['pieces'] as Map<String, dynamic>).entries)
        key: _Turn(Size(d(value['size'][0]), d(value['size'][1])), [
          for (final step in value['steps'] as List)
            {
              for (final MapEntry(key: layer, value: List l) in (step as Map<String, dynamic>).entries)
                layer: _Layer(l[0] as int, l[1] as int, Rect.fromLTRB(d(l[2]), d(l[3]), d(l[4]), d(l[5]))),
            },
        ], switch (value['edges']) {
          final List l => [for (final e in l) _Edge([for (final v in e as List) d(v)])],
          _ => null,
        }),
    };
    notifyListeners();
  }

  ui.Image? image(_Key key) {
    final image = _ready.remove(key);
    if (image != null) _ready[key] = image;
    return image;
  }

  bool has(_Key key) => _ready.containsKey(key);

  void want(_Key key, {bool now = true}) {
    if (_ready.containsKey(key) || _failed.contains(key)) return;
    final at = _waiting.indexOf(key);
    if (at >= 0 && !now) return;
    if (at >= 0) _waiting.removeAt(at);
    now ? _waiting.insert(0, key) : _waiting.add(key);
    scheduleMicrotask(_next);
  }

  void _next() {
    while (_busy < 3 && _waiting.isNotEmpty) {
      final key = _waiting.removeAt(0);
      if (_ready.containsKey(key)) continue;
      _busy++;
      _decode(key).catchError((Object e) {
        assert(() {
          debugPrint('No picture of $key: $e');
          return true;
        }());
        return _failed.add(key);
      }).whenComplete(() {
        _busy--;
        _next();
      });
    }
  }

  Future<bool> _decode(_Key key) async {
    final (kind, step, layer, smaller) = key;
    final turn = _kinds![kind]!;
    final bytes = await (_files[kind] ??= rootBundle.load('assets/showroom/$kind.bin').then(Uint8List.sublistView));
    final l = turn.steps[step][layer]!;
    final buffer = await ui.ImmutableBuffer.fromUint8List(Uint8List.sublistView(bytes, l.at, l.at + l.length));
    // This also lets go of the buffer. Works the same in a browser, where
    // ImageDescriptor can't tell the size.
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) => ui.TargetImageSize(width: smaller > 1 ? max(1, w ~/ smaller) : null),
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    _ready[key] = image;
    _held += image.width * image.height * 4;
    _letGo(_budget);
    notifyListeners();
    return true;
  }

  /// Down to [size], but never the ones looked at last.
  void _letGo(int size) {
    while (_held > size && _ready.length > 40) {
      final old = _ready.remove(_ready.keys.first)!;
      _held -= old.width * old.height * 4;
      old.dispose();
    }
  }

  /// The phone is short of memory, and closes apps that keep theirs.
  @override
  void didHaveMemoryPressure() {
    _letGo(0);
    _files.clear();
  }
}

/// One model to draw: its pictures, its colour, the colour of the plain top a
/// body has on, and what is worn over it.
typedef _Part = ({String kind, Color? dye, Color? base, _Over? under});

/// What is worn over a piece. It hides the piece in a band of the picture, and
/// from [neck] down to there nothing of the piece may stick out beside it. All
/// as parts of the height. Slacks hide a boot down to wherever their hem is.
typedef _Over = ({String kind, double from, double to, double neck});

class _ModelPainter extends CustomPainter {
  final List<_Part> parts;
  final ValueListenable<double>? turn;
  final double angle, ratio;
  final BodyModel? who; // stands on the floor instead of hanging, with this body

  _ModelPainter(this.parts, {this.turn, this.angle = 0, required this.ratio, this.who})
      : super(repaint: Listenable.merge([_Models.it, turn]));

  bool get worn => who != null;

  /// The last outfit each screen drew whole. It stays until the pictures of the
  /// next are there, or the model would stand half dressed in between.
  static final _shown = Expando<List<_Part>>();

  /// Where the board of the shelf is and what a metre measures there. Between
  /// two pictures the lowest point moves on, and shoes stay on the board. A cap
  /// stays where it is, with its brim over the edge.
  static ({double board, double top, double scale})? shelf(String kind, Size size, double at) {
    final turn = _Models.it.turn(kind);
    if (turn == null) return null;
    Rect box(int step) =>
        [for (final l in turn.steps[step % _steps].entries) if (l.key != 'shadow') l.value.box].reduce((a, b) => a.expandToInclude(b));
    final tallest = [for (var i = 0; i < _steps; i++) box(i).height].reduce(max) * turn.size.height;
    const over = GarmentView.hook + 6, under = 14; // room for the rail and for the board
    final scale = min(size.width / turn.size.width, (size.height - over - under) / max(tallest, turn.size.height * .8));
    final board = max(size.height * 0.72, min(size.height - under, over + tallest * scale));
    final low = kind == GarmentModel.cap.name
        ? [for (var i = 0; i < _steps; i++) box(i).bottom].reduce(min)
        : ui.lerpDouble(box(at.floor()).bottom, box(at.floor() + 1).bottom, at - at.floor())!;
    return (board: board, top: board + 2 - low * turn.size.height * scale, scale: scale);
  }

  double get _at => ((turn?.value ?? angle) / (2 * pi) * _steps) % _steps;

  /// What grey cloth lit by the photo is multiplied by to be in the piece's
  /// colour, with a little sheen so that folds still show on black.
  static (double, double, double) dyed(Color c, {double lift = 1.10, double sheen = 0.035}) =>
      (c.r * lift + sheen, c.g * lift + sheen, c.b * lift + sheen);

  static ColorFilter _filter((double, double, double) k) =>
      ColorFilter.matrix([k.$1, 0, 0, 0, 0, 0, k.$2, 0, 0, 0, 0, 0, k.$3, 0, 0, 0, 0, 0, 1, 0]);

  @override
  void paint(Canvas canvas, Size size) {
    final models = _Models.it;
    // Seen a little from above, the hem of the leg further away is higher.
    double hem(String slacks, int step) =>
        (models.turn(slacks)?.steps[step]['cloth']?.box.bottom ?? .966) - .007 - .016 * sin(step * 2 * pi / _steps).abs();
    var parts = this.parts;
    final whole = models.turn(parts.first.kind)?.size;
    if (whole == null) return;
    final at = _at;
    final shelved = !worn && GarmentModel.values.byName(parts.first.kind).stands ? shelf(parts.first.kind, size, at) : null;
    final scale = shelved?.scale ?? min(size.width / whole.width, (size.height - (worn ? 0 : 4)) / whole.height);
    final top = shelved?.top ?? (worn ? size.height - whole.height * scale : GarmentView.hook - _hookDown * scale);
    final stands = Rect.fromLTWH((size.width - whole.width * scale) / 2, top, whole.width * scale, whole.height * scale);
    // Pixels to the metre; the pictures have 560 to 800. Never drawn at much less
    // than half its size, a picture needs no smaller copies on the graphics chip:
    // where Android draws with OpenGL, those left thin lines around every piece.
    final density = scale * ratio;
    final smaller = density >= 420 ? 1 : density >= 210 ? 2 : density >= 105 ? 4 : 8;

    final near = at.round() % _steps, low = at.floor() % _steps, high = (low + 1) % _steps, t = at - at.floorToDouble();
    final paint = Paint()
      ..filterQuality = FilterQuality.low
      ..isAntiAlias = true;

    // Pictures of one angle belong together, or a zip leaves the gap cut for it.
    // The nearest angle that has them all stands in until the right one does.
    final around = [for (var d = 0; d <= _steps ~/ 2; d++) ...{(near + d) % _steps, (near - d) % _steps}];
    int? wholeAt(List<_Part> parts) => around
        .where((step) => parts.every((part) =>
            models.turn(part.kind)?.steps[step].keys.every((layer) => models.has((part.kind, step, layer, smaller))) ?? false))
        .firstOrNull;
    var together = wholeAt(parts);
    if (turn case final turn? when worn) {
      if (together != null) {
        _shown[turn] = parts;
      } else if (_shown[turn] case final before? when before.any((p) => p.kind == '${who!.figure.prefix}body')) {
        if (wholeAt(before) case final step?) {
          for (final part in parts) {
            for (final layer in models.turn(part.kind)?.steps[near].keys ?? const <String>[]) {
              models.want((part.kind, near, layer, smaller));
            }
          }
          (parts, together) = (before, step);
        }
      }
    }
    final lift = !worn ? null : parts.map((p) => _heel[p.kind.split('_').last]).nonNulls.firstOrNull;
    final frame = stands.translate(0, -(lift ?? 0) * scale);

    if (worn) {
      final ground = Rect.fromCenter(
          center: Offset(stands.center.dx, stands.bottom - stands.height * 0.022), width: frame.width * 0.62, height: frame.height * 0.035);
      canvas.drawOval(ground, Paint()..color = AppColors.shadowDeep..maskFilter = MaskFilter.blur(BlurStyle.normal, frame.width * 0.035));
    }
    // Between two pictures the outline moves on, so the turn doesn't tick.
    // Everything moves as one.
    Rect outline(int step) => [
          for (final part in parts)
            if (models.turn(part.kind)?.steps[step] case final layers?)
              for (final MapEntry(:key, :value) in layers.entries)
                if (key != 'shadow') value.box,
        ].reduce((a, b) => a.expandToInclude(b));
    final here = outline(near), next = Rect.lerp(outline(low), outline(high), t)!;
    final wider = next.width / here.width, taller = next.height / here.height;
    Rect moved(Rect r) => Rect.fromLTRB(
          next.left + (r.left - here.left) * wider, next.top + (r.top - here.top) * taller, //
          next.left + (r.right - here.left) * wider, next.top + (r.bottom - here.top) * taller,
        );

    // The body's own shape: one bend for all layers, so they stay in line.
    final bend = who == null ? null : _bendFor(who!, models);
    // A picture standing in for this angle is bent for its own.
    double facing(int step) => step == near ? turn?.value ?? angle : step * 2 * pi / _steps;
    final middle = frame.center.dx, floor = frame.bottom - _underFloor / whole.height * frame.height;
    final meshes = <int, ui.Vertices Function(Color)>{};
    ui.Vertices Function(Color) bent(int step) => meshes[step] ??= bend!.mesh(facing(step), x0: middle, floor: floor, scale: scale);

    // Shadows fall on the wall, so behind everything.
    for (final (part, layers) in [
      for (final part in parts) (part, const ['shadow']),
      for (final part in parts) (part, const ['cloth', 'hard']),
    ]) {
      final pictures = models.turn(part.kind);
      if (pictures == null) continue;
      for (final layer in layers) {
        if (!pictures.steps[near].containsKey(layer)) continue;
        ui.Image? image;
        var step = near;
        for (final s in together == null ? around : [together]) {
          if ((image = models.image((part.kind, s, layer, smaller))) == null) continue;
          step = s;
          break;
        }
        models.want((part.kind, near, layer, smaller));
        if (turn != null) {
          for (final d in const [1, -1, 2, -2]) {
            final s = (near + d) % _steps;
            if (pictures.steps[s].containsKey(layer)) models.want((part.kind, s, layer, smaller), now: false);
          }
        }
        if (image == null) continue;
        final still = pictures.steps[step][layer]!.box, box = step == near ? moved(still) : still;
        var to = Rect.fromLTRB(
          frame.left + box.left * frame.width, frame.top + box.top * frame.height, //
          frame.left + box.right * frame.width, frame.top + box.bottom * frame.height,
        );
        if (layer == 'shadow') to = to.translate(frame.width * 0.045, frame.width * 0.055);
        final dye = layer == 'hard' && part.base != null
            ? dyed(part.base!)
            : layer != 'cloth' || part.dye == null
                ? null
                : part.kind.endsWith('_body') || part.kind.endsWith('_arch')
                    ? dyed(part.dye!, lift: _skinLift, sheen: 0)
                    : dyed(part.dye!);
        final flat = bend == null || layer == 'shadow';
        paint
          ..colorFilter = dye == null || !flat ? null : _filter(dye)
          ..color = Color.fromRGBO(0, 0, 0, layer == 'shadow' ? 0.34 : 1);
        canvas.save();
        if (part.under case final over? when layer != 'shadow') {
          canvas.clipRect(
            Rect.fromLTRB(0, frame.top + over.from * frame.height, size.width,
                frame.top + (over.kind.endsWith('slacks') ? hem(over.kind, step) : over.to) * frame.height),
            clipOp: ui.ClipOp.difference,
          );
          if (models.turn(over.kind)?.edges?[step] case final edge?) {
            final rows = [
              for (final r in edge.beside(over))
                if (step == near ? moved(r) : r case final at)
                  Rect.fromLTRB(
                    frame.left + at.left * frame.width, frame.top + at.top * frame.height, //
                    frame.left + at.right * frame.width, frame.top + at.bottom * frame.height,
                  ),
            ];
            final sides = [for (final r in rows) r.topRight, for (final r in rows.reversed) r.topLeft];
            canvas.clipPath(Path()..addPolygon(bend?.bent(sides, facing(step), x0: middle, floor: floor, scale: scale) ?? sides, true));
          }
        }
        if (flat) {
          canvas.drawImageRect(image, Offset.zero & Size(image.width.toDouble(), image.height.toDouble()), to, paint);
        } else {
          final placed = Float64List(16)
            ..[0] = to.width / image.width
            ..[5] = to.height / image.height
            ..[10] = 1
            ..[12] = to.left
            ..[13] = to.top
            ..[15] = 1;
          final shader = ui.ImageShader(image, TileMode.decal, TileMode.decal, placed, filterQuality: FilterQuality.low);
          final room = bend.most * scale + 1; // nothing outside this is touched
          canvas.clipRect(Rect.fromLTRB(to.left - room, to.top, to.right + room, to.bottom));
          paint.shader = shader;
          // Triangles can only be dyed darker. What makes a white shirt whiter
          // than the picture of it goes on top.
          final (r, g, b) = dye ?? (1.0, 1.0, 1.0);
          double upTo1(double v) => v.clamp(0, 1).toDouble();
          for (final (k, blend) in [((r, g, b), BlendMode.srcOver), ((r - 1, g - 1, b - 1), BlendMode.plus)]) {
            if (max(k.$1, max(k.$2, k.$3)) <= 0) continue;
            final triangles = bent(step)(Color.from(alpha: 1, red: upTo1(k.$1), green: upTo1(k.$2), blue: upTo1(k.$3)));
            canvas.drawVertices(triangles, BlendMode.modulate, paint..blendMode = blend);
            triangles.dispose();
          }
          paint.blendMode = BlendMode.srcOver;
          paint.shader = null;
          shader.dispose();
        }
        canvas.restore();
      }
    }
  }

  /// How far below the floor the pictures of a model go, in metres.
  static const _underFloor = 0.03;

  /// In heels the ball of the foot is this far below that floor: DROP in
  /// tool/showroom/worn.py. The model stands taller by it.
  static const _heel = {'pump': 0.036, 'boot': 0.028, 'tallboot': 0.028};

  /// Lit skin in the pictures is this much darker than the colour it stands for.
  static const _skinLift = 1.15;

  static (BodyModel, Bend?)? _lastBend;
  static Bend? _bendFor(BodyModel who, _Models models) {
    if (models.outlines[who.figure.prefix] case final rows?) {
      if (_lastBend case (final m, final b) when m == who) return b;
      final bend = Bend.of(rows, who.proportions, who.size);
      _lastBend = (who, bend);
      return bend;
    }
    return null;
  }

  /// How far down the picture the hook goes round the rail, in metres.
  static const _hookDown = 0.057;

  @override
  bool shouldRepaint(_ModelPainter old) =>
      old.who != who || !listEquals(old.parts, parts) || old.turn != turn || old.angle != angle || old.ratio != ratio;
}

/// A thin shelf on two wires, for things that don't hang.
class _ShelfPainter extends CustomPainter {
  final String kind; // of what stands on it
  _ShelfPainter(this.kind) : super(repaint: _Models.it);

  @override
  void paint(Canvas canvas, Size size) {
    final y = _ModelPainter.shelf(kind, size, 0)?.board ?? size.height * 0.72, w = min(size.width * 0.94, size.height * 1.5);
    final left = (size.width - w) / 2;
    final board = RRect.fromRectAndRadius(Rect.fromLTWH(left, y, w, 7), const Radius.circular(2));
    final wire = Paint()
      ..color = AppColors.railLight
      ..strokeWidth = 1.2;
    for (final x in [left + 10, left + w - 10]) {
      canvas.drawLine(Offset(x, GarmentView.hook), Offset(x, y), wire);
    }
    canvas
      ..drawRRect(board.shift(const Offset(4, 9)),
          Paint()..color = AppColors.shadowDeep..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7))
      ..drawRRect(board, Paint()..color = AppColors.rail);
  }

  @override
  bool shouldRepaint(_ShelfPainter old) => old.kind != kind;
}

// ─── Turning ──────────────────────────────────────────────────────────────────

/// Which way a model faces: 0 is the front, and it grows as the front turns to
/// your right. Follows a finger, spins on when let go, and can be sent to a side.
class TurnController extends ValueNotifier<double> {
  /// Reduce Motion: go straight there.
  bool still = false;
  late final AnimationController _run;

  TurnController(TickerProvider vsync, {double from = 0}) : super(from) {
    _run = AnimationController.unbounded(vsync: vsync)..addListener(() => value = _run.value);
  }

  /// The short way round to [angle].
  void turnTo(double angle) {
    final away = (angle - value + pi) % (2 * pi) - pi;
    if (still) {
      _run.stop();
      value += away;
    } else {
      _run.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 70, damping: 15), value, value + away, 0));
    }
  }

  void drag(double dx) {
    _run.stop();
    value += dx * 0.011;
  }

  void fling(double speed) {
    if (still || speed.abs() < 60) return;
    _run.animateWith(FrictionSimulation(0.12, value, speed * 0.011));
  }

  /// 'F', 'S' or 'B': the side showing now.
  String get side => sideAt(value);
  static String sideAt(double angle) {
    final c = cos(angle);
    return c > 0.7 ? 'F' : (c < -0.7 ? 'B' : 'S');
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }
}

// ─── Widgets ──────────────────────────────────────────────────────────────────

/// A picture to drag round. Without a finger to drag, a screen reader turns it
/// a quarter at a time and says which side shows. Null [turn]: it stays put.
class Turnable extends StatelessWidget {
  final String label;
  final TurnController? turn;
  final Widget child;
  const Turnable({super.key, required this.label, required this.turn, required this.child});

  static String _seen(double angle) => switch (TurnController.sideAt(angle)) {
        'F' => 'Seen from the front',
        'B' => 'Seen from the back',
        _ => 'Seen from the side',
      };

  @override
  Widget build(BuildContext context) {
    final turn = this.turn;
    if (turn == null) return Semantics(label: label, image: true, child: child);
    return ValueListenableBuilder(
      valueListenable: turn,
      builder: (_, angle, child) => Semantics(
        label: label,
        image: true,
        value: _seen(angle),
        increasedValue: _seen(angle + pi / 2),
        decreasedValue: _seen(angle - pi / 2),
        onIncrease: () => turn.turnTo(turn.value + pi / 2),
        onDecrease: () => turn.turnTo(turn.value - pi / 2),
        child: child,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragUpdate: (d) => turn.drag(d.delta.dx),
        onHorizontalDragEnd: (d) => turn.fling(d.primaryVelocity ?? 0),
        child: child,
      ),
    );
  }
}

/// A piece hanging on its hanger, in its own colour. It is sized to fit its
/// box, with the hook [hook] below the top, where a rail goes. A piece there is
/// no model of hangs as a picture instead.
class GarmentView extends StatelessWidget {
  final Map<String, dynamic> item;
  final ValueListenable<double>? turn;
  final double angle;
  const GarmentView({super.key, required this.item, this.turn, this.angle = 0});

  static const double hook = 14;

  @override
  Widget build(BuildContext context) {
    final name = (item['name'] ?? '').toString(), type = Catalog.typeOf(item);
    final model = GarmentModel.of(name, type);
    if (model == null) return _HangingPicture(item: item, turn: turn, angle: angle);
    return GarmentTint(
      name: name,
      type: type,
      imageUrl: item['image_url'] as String?,
      builder: (context, tint) => CustomPaint(
        size: Size.infinite,
        painter: model.stands ? _ShelfPainter(model.name) : null,
        foregroundPainter: _ModelPainter(
          [(kind: model.name, dye: tint, base: null, under: null)],
          turn: turn,
          angle: angle,
          ratio: MediaQuery.devicePixelRatioOf(context),
        ),
      ),
    );
  }
}

/// A white card on a hook, for pieces without a model.
class _HangingPicture extends StatelessWidget {
  final Map<String, dynamic> item;
  final ValueListenable<double>? turn;
  final double angle;
  const _HangingPicture({required this.item, this.turn, this.angle = 0});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = min(box.maxWidth * 0.72, (box.maxHeight - GarmentView.hook) * 0.62);
        final name = (item['name'] ?? '').toString(), type = Catalog.typeOf(item);
        final card = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: width, height: width * 0.22, child: const CustomPaint(painter: _HookPainter())),
            Container(
              width: width,
              height: width * 1.2,
              padding: const EdgeInsets.all(Space.xs + Space.xxs),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(Radii.lg),
                boxShadow: Shadows.card,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.md),
                child: ColoredBox(
                  color: AppColors.surfaceMuted,
                  child: GarmentPicture(imageUrl: item['image_url'] as String?, name: name, type: type, flat: true),
                ),
              ),
            ),
          ],
        );
        Widget turned(double a) => Transform(
              alignment: Alignment.topCenter,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(-a),
              child: card,
            );
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: GarmentView.hook - 6),
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: double.infinity,
              child: turn == null ? turned(angle) : ValueListenableBuilder(valueListenable: turn!, builder: (_, a, _) => turned(a)),
            ),
          ),
        );
      });
}

class _HookPainter extends CustomPainter {
  const _HookPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    canvas.drawPath(
      Path()
        ..moveTo(x - 6, 9)
        ..arcToPoint(Offset(x + 6, 6), radius: const Radius.circular(6))
        ..quadraticBezierTo(x + 6, 12, x, 14)
        ..lineTo(x, size.height),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = AppColors.railLight,
    );
  }

  @override
  bool shouldRepaint(_HookPainter old) => false;
}

/// The outfit on the person's own model (`BodyModel.current`, or [who]). It shows
/// what each piece is and its colour, not the exact cut or how it will fit.
class DressedModel extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final ValueListenable<double>? turn;
  final BodyModel? who;
  const DressedModel({super.key, required this.items, this.turn, this.who});

  static const _order = [
    'sneaker', 'sandal', 'flat', 'loafer', 'pump', 'boot', 'tallboot', 'trousers', 'shorts', 'skirt', 'dress', 'kurta', 'tee', 'shirt', 'sweater', 'hoodie', //
    'zipup', 'denim', 'jacket', 'blazer', 'coat',
  ];

  /// What a piece looks like when worn, or null when the model can't wear it.
  static String? _worn(Map<String, dynamic> item) {
    final name = (item['name'] ?? '').toString(), type = Catalog.typeOf(item);
    final n = name.toLowerCase();
    return switch (GarmentModel.of(name, type)) {
      final m when type == 'Shoes' || (m?.stands ?? false) && m != GarmentModel.cap => _footwear(n, Catalog.styleOf(item)),
      GarmentModel.tee || GarmentModel.polo => 'tee',
      GarmentModel.saree || GarmentModel.scarf || GarmentModel.cap => null,
      // The kurta worn ends at the knee, where a robe goes on to the ankles.
      GarmentModel.kurta when _robe.hasMatch(n) => null,
      null when _skirt.hasMatch(n) => 'skirt',
      null => null,
      final m => m.name,
    };
  }

  static final _robe = RegExp(r'\b(thobe|kaftan|jubba|agbada)\b');

  /// One name for a top and its trousers.
  static final _withTrousers = RegExp(r'\b(salwar|shalwar) (suit|kameez)\b');

  static String _footwear(String name, String style) =>
      _shoes.where((s) => s.$2.hasMatch(name)).firstOrNull?.$1 ?? (style == 'Formal' ? 'loafer' : 'sneaker');

  static String _place(String worn) => switch (worn) {
        'sneaker' || 'sandal' || 'flat' || 'loafer' || 'pump' || 'boot' || 'tallboot' => 'feet',
        'trousers' || 'shorts' || 'skirt' => 'legs',
        'jacket' || 'zipup' || 'denim' || 'blazer' || 'coat' => 'over',
        _ => 'body',
      };

  /// Where each outer layer is done up, from where it opens to its hem or, on
  /// a longer one, above its cuffs. What is under it can't show there.
  static const _closed = {
    'jacket': (0.262, 0.565), 'zipup': (0.312, 0.535), 'denim': (0.312, 0.535), 'blazer': (0.398, 0.516), 'coat': (0.398, 0.516), //
  };

  /// These end at the hips, higher than a top does: it is worn tucked in under them.
  static const _short = {'zipup', 'denim', 'jacket'}, _tucked = {'tee', 'shirt', 'sweater', 'hoodie'};

  /// Down to here a hood hangs out over a jacket's collar.
  static const _underHood = 0.21;

  /// In heels the model has other feet, which start here on the picture.
  static const _ankle = 0.893;

  /// Boots have no foot to see in them: the body ends inside the shaft.
  static const _boots = {'boot', 'tallboot'}, _inBoot = 0.91;

  /// The pieces the model wears, one for each place.
  static List<Map<String, dynamic>> worn(List<Map<String, dynamic>> items) {
    final places = <String>{};
    return [
      for (final item in items)
        if (_worn(item) case final w? when places.add(item['category'].toString().startsWith('Outerwear') ? 'over' : _place(w))) item,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pieces = worn(items);
    // Photos may still have to say what colour a piece is.
    return ListenableBuilder(
      listenable: Listenable.merge([GarmentTint.known, BodyModel.current]),
      builder: (context, _) {
        final body = who ?? BodyModel.current.value, prefix = body.figure.prefix, hair = body.wornHair.kind;
        final parts = [
          for (final item in pieces)
            (
              kind: _worn(item)!,
              dye: GarmentTint.of((item['name'] ?? '').toString(), Catalog.typeOf(item), item['image_url'] as String?),
              over: Catalog.typeOf(item) == 'Outerwear' ? 1 : 0,
            ),
        ];
        final suit = pieces.indexWhere((item) => _withTrousers.hasMatch('${item['name']}'.toLowerCase()));
        if (suit >= 0 && !parts.any((p) => _place(p.kind) == 'legs')) parts.add((kind: 'trousers', dye: parts[suit].dye, over: 0));
        parts.sort((a, b) {
          final over = a.over.compareTo(b.over);
          return over != 0 ? over : _order.indexOf(a.kind).compareTo(_order.indexOf(b.kind));
        });
        final heels = parts.any((p) => p.kind == 'pump'), sneakers = parts.any((p) => p.kind == 'sneaker');
        final legs = parts.any((p) => _place(p.kind) == 'legs');
        final boots = parts.any((p) => _boots.contains(p.kind)), covered = parts.any((p) => p.kind == 'trousers');
        _Over? under(String kind, String? over) => switch (_closed[over]) {
              _ when _boots.contains(kind) => covered ? (kind: '${prefix}slacks', from: 0, to: 1, neck: 0) : null, // the shaft is in the leg
              // A gathered skirt is wider than a jacket's hem.
              (_, final to) when kind == 'skirt' && _short.contains(over) => (kind: '$prefix$over', from: 0, to: to, neck: 0),
              _ when _place(kind) != 'body' => null,
              (final from, final to) => (
                  kind: '$prefix$over',
                  from: from,
                  to: legs && _short.contains(over) && _tucked.contains(kind) ? 1 : to,
                  neck: kind == 'hoodie' ? _underHood : 0,
                ),
              null => null,
            };
        return CustomPaint(
          size: Size.infinite,
          painter: _ModelPainter(
            [
              if (heels) (kind: '${prefix}arch', dye: body.skin ?? BodyModel.stone, base: null, under: null),
              (
                kind: '${prefix}body',
                dye: body.skin ?? BodyModel.stone,
                // Where a sleeve lets the plain top show, it passes for the shirt.
                base: parts.where((p) => _place(p.kind) == 'body').firstOrNull?.dye,
                under: heels || boots ? (kind: '', from: heels ? _ankle : _inBoot, to: 2, neck: 0) : null,
              ),
              for (final (i, p) in parts.indexed)
                (
                  // Trousers are cut to open over a sneaker. With any other shoe they end above it.
                  kind: p.kind == 'trousers' && !sneakers ? '${prefix}slacks' : '$prefix${p.kind}',
                  dye: p.dye,
                  base: null,
                  under: under(p.kind, parts.skip(i + 1).lastOrNull?.kind),
                ),
              if (hair != null) (kind: '$prefix$hair', dye: body.hairColor, base: null, under: null),
            ],
            turn: turn,
            ratio: MediaQuery.devicePixelRatioOf(context),
            who: body,
          ),
        );
      },
    );
  }
}
