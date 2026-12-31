import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'garment3d.dart' show GarmentView;

/// The app's signature: a rail of clothes you walk along.
///
/// Pieces hang sideways, as they do on a real rail, and the one in front turns
/// to face you. Each is a small pendulum ([Swing]): it leans back when the rail
/// moves, settles when it stops, and stirs with the forecast's wind.

// ─── Physics ──────────────────────────────────────────────────────────────────

/// Angles for things hanging from one rail. Sleeps when nothing moves.
class Swing extends ChangeNotifier {
  static const _pull = 62.0, _drag = 3.4; // about one swing a second, dying out over three
  static const _maxLean = 0.34;

  late final Ticker _ticker;
  final _angle = <double>[], _speed = <double>[];
  double _travelled = 0, _pace = 0, _time = 0, _wind = 0;
  Duration _last = Duration.zero;
  bool _still = false;

  Swing(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  double angle(int i) => _still || i >= _angle.length ? 0 : _angle[i];

  /// Wind in km/h, or 0 for none.
  set wind(double kmh) {
    _wind = (kmh / 45).clamp(0, 1);
    _wake();
  }

  /// Reduce Motion: everything hangs straight.
  set still(bool value) {
    _still = value;
    if (value) _ticker.stop();
    if (!value) _wake();
  }

  void ensure(int count) {
    while (_angle.length < count) {
      _angle.add(0);
      _speed.add(0);
    }
  }

  /// The rail moved this far, in logical pixels.
  void moved(double dx) {
    _travelled += dx;
    _wake();
  }

  void kick(int i, double speed) {
    ensure(i + 1);
    _speed[i] += speed;
    _wake();
  }

  void _wake() {
    if (_still || _ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final dt = min((elapsed - _last).inMicroseconds / 1e6, 1 / 30);
    _last = elapsed;
    if (dt <= 0) return;
    _time += dt;
    _pace += (_travelled / dt - _pace) * min(1, dt * 16);
    _travelled = 0;
    final lean = (_pace * 0.00028).clamp(-_maxLean, _maxLean);
    var busy = _wind > 0 || _pace.abs() > 1;
    for (var i = 0; i < _angle.length; i++) {
      final gust = _wind * (0.055 * sin(_time * 1.1 + i * 0.8) + 0.035 * sin(_time * 2.7 + i * 2.1) + 0.03);
      _speed[i] += ((lean + gust - _angle[i]) * _pull - _speed[i] * _drag) * dt;
      _angle[i] = (_angle[i] + _speed[i] * dt).clamp(-0.6, 0.6);
      if (_angle[i].abs() > 0.0006 || _speed[i].abs() > 0.004) busy = true;
    }
    if (!busy) _ticker.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Space either side of the centred content column, [width] wide.
double _bleedOf(BuildContext context, double width) => max(0, (MediaQuery.sizeOf(context).width - width) / 2);

/// The rail: a dark steel tube on the wall, running on to both screen edges.
class RailPainter extends CustomPainter {
  final double y; // its middle
  final double bleed;
  final double thickness;
  const RailPainter({required this.y, this.bleed = 0, this.thickness = 8});

  @override
  void paint(Canvas canvas, Size size) {
    final tube = Rect.fromLTRB(-bleed - 4, y - thickness / 2, size.width + bleed + 4, y + thickness / 2);
    canvas
      ..drawRect(
          tube.translate(0, 13),
          Paint()
            ..color = AppColors.shadowDeep
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6))
      ..drawRect(tube, Paint()..color = AppColors.rail)
      ..drawRect(Rect.fromLTWH(tube.left, tube.top + thickness * 0.18, tube.width, thickness * 0.2), Paint()..color = AppColors.railLight)
      ..drawRect(Rect.fromLTWH(tube.left, tube.bottom - thickness * 0.24, tube.width, thickness * 0.24), Paint()..color = AppColors.railShade);
  }

  @override
  bool shouldRepaint(RailPainter old) => old.y != y || old.bleed != bleed || old.thickness != thickness;
}

// ─── One piece in front ───────────────────────────────────────────────────────

/// Pieces on a rail, one in front at a time. Swipe to walk along; when [lineKey]
/// changes the old ones are wheeled off and the new ones roll in.
class Rail extends StatefulWidget {
  final Object lineKey;
  final int count;
  final double height;
  final double pieceWidth;
  final double wind;

  /// [turn] is how far the piece faces away from you (see `GarmentView`).
  /// [focused] is the one in front; the others call [bringForward] on tap.
  final Widget Function(BuildContext context, int index, ValueListenable<double> turn, bool focused, VoidCallback bringForward)
      builder;
  final ValueChanged<int>? onFocus;

  const Rail({
    super.key,
    required this.lineKey,
    required this.count,
    required this.height,
    required this.pieceWidth,
    this.wind = 0,
    required this.builder,
    this.onFocus,
    this.show,
  });

  /// How far a piece beside the front one is turned.
  static const double aside = 1.13;

  /// Change it to walk to that piece.
  final int? show;

  @override
  State<Rail> createState() => _RailState();
}

class _RailState extends State<Rail> with TickerProviderStateMixin {
  late final Swing _swing = Swing(this)..ensure(widget.count);
  late final _position = AnimationController.unbounded(vsync: this)..addListener(_onPosition);
  // 1: off to the right, 0: hung, -1: pulled off to the left.
  late final _slide = AnimationController.unbounded(vsync: this, value: 1)..addListener(_onSlide);

  late Rail _shown = widget; // keeps the old outfit up while it leaves
  final _turns = <ValueNotifier<double>>[];
  int _focus = 0, _from = 0; // _from: the one in front when the finger went down
  double _lastPosition = 0, _lastSlide = 1, _width = 390, _bleed = 0;
  bool _entered = false, _leaving = false;

  double get _spacing => widget.pieceWidth * 0.62;
  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) == true;

  ValueNotifier<double> _turnOf(int i) {
    while (_turns.length <= i) {
      _turns.add(ValueNotifier(_facing(_turns.length)));
    }
    return _turns[i];
  }

  /// The front one looks at you, the rest towards the front one.
  double _facing(int i) => -(i - _position.value).clamp(-1.0, 1.0) * Rail.aside;

  void _face() {
    for (var i = 0; i < _turns.length; i++) {
      _turns[i].value = _facing(i);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _swing
      ..still = _still
      ..wind = widget.wind;
    if (!_entered) {
      _entered = true;
      _hang();
    }
  }

  @override
  void didUpdateWidget(Rail old) {
    super.didUpdateWidget(old);
    _swing.wind = widget.wind;
    if (widget.lineKey == _shown.lineKey) {
      _shown = widget;
      if (widget.show case final i? when i != old.show && i != _focus) _goTo(i);
    } else if (!_leaving) {
      _swap();
    }
  }

  void _hang() {
    if (_still) {
      _slide.value = 0;
    } else {
      _slide.animateWith(SpringSimulation(Motion.spring, 1, 0, 0));
    }
  }

  Future<void> _swap() async {
    _leaving = true;
    if (_still) {
      await Future<void>.value(); // a new outfit arrives mid-build, and [onFocus] rebuilds the page
      _leaving = false;
      if (!mounted) return;
    } else {
      await _slide.animateTo(-1, duration: Motion.base, curve: Curves.easeInCubic);
      _leaving = false;
      if (!mounted) return;
    }
    setState(() {
      _shown = widget;
      _swing.ensure(widget.count);
      _setFocus(0);
      _position.value = _lastPosition = 0;
      _face();
      _slide.value = _lastSlide = 1;
    });
    _hang();
  }

  void _onPosition() {
    _swing.moved((_lastPosition - _position.value) * _spacing);
    _lastPosition = _position.value;
    _face();
    final nearest = _position.value.round().clamp(0, max(0, _shown.count - 1)).toInt();
    if (nearest != _focus) {
      HapticFeedback.selectionClick();
      setState(() => _setFocus(nearest));
    }
  }

  void _setFocus(int i) {
    if (_focus == i) return;
    _focus = i;
    widget.onFocus?.call(i);
  }

  void _onSlide() {
    _swing.moved((_slide.value - _lastSlide) * (_width + 2 * _bleed));
    _lastSlide = _slide.value;
  }

  void _goTo(int i, [double speed = 0]) {
    final target = max(0, min(i, _shown.count - 1)).toDouble();
    if (_still) {
      _position.value = target;
    } else {
      _position.animateWith(SpringSimulation(Motion.spring, _position.value, target, speed));
    }
  }

  void _grab() {
    _position.stop();
    _from = _focus;
  }

  void _drag(DragUpdateDetails d) {
    final p = _position.value;
    final past = p < 0 || p > _shown.count - 1;
    _position.value = p - d.delta.dx / _spacing * (past ? 0.35 : 1);
  }

  void _release(DragEndDetails d) {
    final speed = -(d.primaryVelocity ?? 0) / _spacing;
    final next = (_position.value + speed * 0.18).round();
    final reach = _focus == _from ? 1 : 0; // a flick moves on one piece, however short the way there
    _goTo(next.clamp(min(_from, _focus - reach), max(_from, _focus + reach)).toInt(), speed);
  }

  @override
  void dispose() {
    _position.dispose();
    _slide.dispose();
    _swing.dispose();
    for (final t in _turns) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(builder: (context, box) {
        _width = box.maxWidth;
        _bleed = _bleedOf(context, _width);
        // How many on each side can be seen (see `_RailDelegate`). Only those are
        // there, or a long rail would hold every photo of it in memory.
        final reach = ((_width / 2 + _bleed + widget.pieceWidth) / (0.30 * widget.pieceWidth)).ceil();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: shown.count > 1 ? (_) => _grab() : null,
          onHorizontalDragUpdate: shown.count > 1 ? _drag : null,
          onHorizontalDragEnd: shown.count > 1 ? _release : null,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              CustomPaint(painter: RailPainter(y: GarmentView.hook, bleed: _bleed)),
              Flow(
                clipBehavior: Clip.none,
                delegate: _RailDelegate(this, shown.count, widget.pieceWidth),
                children: [
                  for (var i = 0; i < shown.count; i++)
                    KeyedSubtree(
                      key: ValueKey((shown.lineKey, i)),
                      child: (i - _focus).abs() > reach
                          ? const SizedBox.shrink()
                          : shown.builder(context, i, _turnOf(i), i == _focus, () => _goTo(i)),
                    ),
                ],
              ),
            ],
          ),
        );
      }),
    );
  }
}

class _RailDelegate extends FlowDelegate {
  final _RailState rail;
  final int count;
  final double width;
  _RailDelegate(this.rail, this.count, this.width)
      : super(repaint: Listenable.merge([rail._position, rail._slide, rail._swing]));

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints box) => BoxConstraints.tightFor(width: width, height: box.maxHeight);

  @override
  void paintChildren(FlowPaintingContext context) {
    final page = context.size.width, bleed = rail._bleed, at = rail._position.value;
    final order = [for (var i = 0; i < count; i++) i]..sort((a, b) => (b - at).abs().compareTo((a - at).abs()));
    for (final i in order) {
      final rel = i - at, away = rel.abs(), near = min(away, 1.0);
      // Seen from the side a piece is thin, so they close up away from the front.
      final x = page / 2 +
          rel.sign * width * (0.62 * near + 0.30 * max(0, away - 1)) +
          rail._slide.value * (page + 2 * bleed) * (1 + 0.16 * i);
      if (x < -bleed - width || x > page + bleed + width) continue;
      final scale = 1 - 0.10 * near;
      context.paintChild(
        i,
        transform: Matrix4.identity()
          ..translateByDouble(x, GarmentView.hook, 0, 1)
          ..rotateZ(rail._swing.angle(i) * 0.55)
          ..scaleByDouble(scale, scale, 1, 1)
          ..translateByDouble(-width / 2, -GarmentView.hook, 0, 1),
      );
    }
  }

  @override
  bool shouldRelayout(_RailDelegate old) => old.width != width;

  @override
  bool shouldRepaint(_RailDelegate old) => true; // focus or outfit changed
}

// ─── Many pieces side by side ─────────────────────────────────────────────────

/// A long rail you can scroll along. Pieces hang a little sideways and twist as
/// the rail moves.
class RailRow extends StatefulWidget {
  final int count;
  final Size piece;
  final Widget Function(BuildContext context, int index, ValueListenable<double> turn) builder;
  const RailRow({super.key, required this.count, required this.piece, required this.builder});

  /// How far pieces are turned when nothing moves.
  static const double rest = -0.62;
  static double heightFor(Size piece) => piece.height + Space.lg;

  @override
  State<RailRow> createState() => _RailRowState();
}

class _RailRowState extends State<RailRow> with SingleTickerProviderStateMixin {
  late final _swing = Swing(this)..ensure(widget.count);
  final _turns = <ValueNotifier<double>>[];
  final _scroll = ScrollController();
  double _last = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      _swing.moved(_last - _scroll.offset);
      _last = _scroll.offset;
    });
    _swing.addListener(_twist);
  }

  ValueNotifier<double> _turnOf(int i) {
    while (_turns.length <= i) {
      _turns.add(ValueNotifier(RailRow.rest));
    }
    return _turns[i];
  }

  void _twist() {
    for (var i = 0; i < _turns.length; i++) {
      _turns[i].value = RailRow.rest + _swing.angle(i) * 2.2;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _swing.still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    for (var i = 0; i < min(widget.count, 5); i++) {
      _swing.kick(i, 1.5 - i * 0.18); // still settling after being hung up
    }
  }

  @override
  void didUpdateWidget(RailRow old) {
    super.didUpdateWidget(old);
    _swing.ensure(widget.count);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _swing.dispose();
    for (final t in _turns) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: RailRow.heightFor(widget.piece),
      child: LayoutBuilder(builder: (context, box) {
        final bleed = _bleedOf(context, box.maxWidth);
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            CustomPaint(painter: RailPainter(y: GarmentView.hook, bleed: bleed)),
            ListView.builder(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              itemExtent: widget.piece.width,
              itemCount: widget.count,
              itemBuilder: (context, i) => Align(
                alignment: Alignment.topCenter,
                child: AnimatedBuilder(
                  animation: _swing,
                  builder: (_, child) => Transform.rotate(
                    angle: _swing.angle(i) * 0.45,
                    alignment: Alignment.topLeft,
                    origin: Offset(widget.piece.width / 2, GarmentView.hook),
                    child: child,
                  ),
                  child: SizedBox.fromSize(size: widget.piece, child: widget.builder(context, i, _turnOf(i))),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

// ─── Wordmark ─────────────────────────────────────────────────────────────────

/// CLOTHESLY hanging from the rail, a letter at a time. Brush it to set it
/// swinging.
class HangingWordmark extends StatefulWidget {
  const HangingWordmark({super.key});

  static const double height = 104;

  @override
  State<HangingWordmark> createState() => _HangingWordmarkState();
}

class _HangingWordmarkState extends State<HangingWordmark> with SingleTickerProviderStateMixin {
  static const _word = 'CLOTHESLY';
  late final _swing = Swing(this)..ensure(_word.length);
  bool _hung = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _swing
      ..still = MediaQuery.maybeDisableAnimationsOf(context) == true
      ..wind = 9; // a light breeze
    if (_hung) return;
    _hung = true;
    for (var i = 0; i < _word.length; i++) {
      _swing.kick(i, 2.6 - i * 0.2);
    }
  }

  void _brush(PointerMoveEvent e, double width) {
    final i = (e.localPosition.dx / width * _word.length).floor();
    if (i >= 0 && i < _word.length) _swing.kick(i, (-e.localDelta.dx * 0.12).clamp(-1.2, 1.2));
  }

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        label: 'Clothesly',
        child: SizedBox(
          height: HangingWordmark.height,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, box) => Listener(
              behavior: HitTestBehavior.translucent,
              onPointerMove: (e) => _brush(e, box.maxWidth),
              child: CustomPaint(size: Size.infinite, painter: _WordmarkPainter(_word, _swing, _bleedOf(context, box.maxWidth))),
            ),
          ),
        ),
      );
}

class _WordmarkPainter extends CustomPainter {
  final String word;
  final Swing swing;
  final double bleed;
  _WordmarkPainter(this.word, this.swing, this.bleed) : super(repaint: swing);

  static const double _top = 12, _drop = 26, _gap = 15;
  static List<TextPainter>? _letters;

  @override
  void paint(Canvas canvas, Size size) {
    final letters = _letters ??= [
      for (final l in word.characters)
        TextPainter(text: TextSpan(text: l, style: AppText.wordmark(size: 30).copyWith(letterSpacing: 0)), textDirection: TextDirection.ltr)..layout(),
    ];
    RailPainter(y: _top, bleed: bleed).paint(canvas, size);
    final wire = Paint()
      ..color = AppColors.railLight
      ..strokeWidth = 1.4;
    final total = letters.fold(0.0, (w, l) => w + l.width + _gap) - _gap;
    final scale = min(1.0, (size.width - 2 * Space.xxl) / total);
    var x = (size.width - total * scale) / 2;
    for (final (i, l) in letters.indexed) {
      final cx = x + l.width * scale / 2;
      canvas
        ..save()
        ..translate(cx, _top)
        ..rotate(swing.angle(i))
        ..scale(scale)
        ..drawLine(const Offset(0, -2), const Offset(0, _drop + 7), wire)
        ..drawCircle(Offset.zero, 5.5, wire..style = PaintingStyle.stroke);
      wire.style = PaintingStyle.fill;
      l.paint(canvas, Offset(-l.width / 2, _drop));
      canvas.restore();
      x += (l.width + _gap) * scale;
    }
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) => old.bleed != bleed;
}
