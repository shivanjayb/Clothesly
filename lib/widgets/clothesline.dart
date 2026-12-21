import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// The app's signature: clothes pegged to a line in front of the window.
///
/// Everything on a line is a small pendulum ([Swing]). It leans back when the
/// line moves, settles when it stops, and stirs with the forecast's wind.

// ─── Physics ──────────────────────────────────────────────────────────────────

/// Angles for things hanging from one line. Sleeps when nothing moves.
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

  /// The line moved this far, in logical pixels.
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

/// Height of a slack line at [x] across [width]. The line runs on past both
/// ends by [bleed], to the edges of a wide window.
double ropeY(double x, double width, double sag, [double bleed = 0]) {
  final t = ((x + bleed) / (width + 2 * bleed) - 0.5) * 2;
  return sag * (1 - t * t);
}

class RopePainter extends CustomPainter {
  final double top;
  final double sag;
  final double bleed;
  const RopePainter({required this.top, required this.sag, this.bleed = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final from = -bleed - 4, to = size.width + bleed + 4;
    final end = ropeY(from, size.width, sag, bleed);
    Path line(double lift) => Path()
      ..moveTo(from, top + end + lift)
      ..quadraticBezierTo(size.width / 2, top + sag * 2 - end + lift, to, top + end + lift);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      line(5),
      stroke
        ..strokeWidth = 4
        ..color = AppColors.shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      line(0),
      stroke
        ..strokeWidth = 3.2
        ..color = AppColors.rope
        ..maskFilter = null,
    );
    // Twist of the cord.
    final twist = Paint()
      ..color = AppColors.ropeShade
      ..strokeWidth = 1.1;
    for (var x = from + 6; x < to; x += 6) {
      final y = top + ropeY(x, size.width, sag, bleed);
      canvas.drawLine(Offset(x - 1.4, y + 1.5), Offset(x + 1.4, y - 1.5), twist);
    }
  }

  @override
  bool shouldRepaint(RopePainter old) => old.top != top || old.sag != sag || old.bleed != bleed;
}

/// A wooden clothes peg. Its spring, [pivot] below the top, sits on the line.
class Peg extends StatelessWidget {
  static const size = Size(15, 40);
  static const pivot = 15.0;
  const Peg({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: size, painter: _PegPainter());
}

class _PegPainter extends CustomPainter {
  const _PegPainter();
  @override
  void paint(Canvas canvas, Size size) => paintPeg(canvas, Offset(size.width / 2, Peg.pivot), 1);
  @override
  bool shouldRepaint(_PegPainter old) => false;
}

void paintPeg(Canvas canvas, Offset spring, double scale) {
  final body = RRect.fromRectAndRadius(
    Rect.fromLTWH(spring.dx - 6 * scale, spring.dy - Peg.pivot * scale, 12 * scale, Peg.size.height * scale),
    Radius.circular(3 * scale),
  );
  canvas
    ..drawRRect(
        body.shift(Offset(1.5 * scale, 2 * scale)),
        Paint()
          ..color = AppColors.shadow
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2 * scale))
    ..drawRRect(body, Paint()..color = AppColors.peg)
    ..drawLine(Offset(spring.dx, body.top + 2 * scale), Offset(spring.dx, body.bottom - 2 * scale),
        Paint()
          ..color = AppColors.pegShade
          ..strokeWidth = 1.6 * scale)
    ..drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(center: spring, width: 15 * scale, height: 4.5 * scale), Radius.circular(2 * scale)),
        Paint()..color = AppColors.inkTertiary);
}

// ─── The outfit line ──────────────────────────────────────────────────────────

/// Cards pegged to a line, one in front at a time. Swipe to slide them along;
/// when [lineKey] changes the old ones are pulled off and the new ones hung.
class Clothesline extends StatefulWidget {
  final Object lineKey;
  final int count;
  final double height;
  final double cardWidth;
  final double wind;

  /// [focused] is the card in front; the others call [bringForward] on tap.
  final Widget Function(BuildContext context, int index, bool focused, VoidCallback bringForward) builder;
  final ValueChanged<int>? onFocus;

  const Clothesline({
    super.key,
    required this.lineKey,
    required this.count,
    required this.height,
    required this.cardWidth,
    this.wind = 0,
    required this.builder,
    this.onFocus,
  });

  static const double sag = 22;

  /// Part of [height] taken by the line and peg above a card.
  static const double overhead = sag + 8 + 24;

  @override
  State<Clothesline> createState() => _ClotheslineState();
}

class _ClotheslineState extends State<Clothesline> with TickerProviderStateMixin {
  late final Swing _swing = Swing(this)..ensure(widget.count);
  late final _position = AnimationController.unbounded(vsync: this)..addListener(_onPosition);
  // 1: off to the right, 0: hung, -1: pulled off to the left.
  late final _slide = AnimationController.unbounded(vsync: this, value: 1)..addListener(_onSlide);

  late Clothesline _shown = widget; // keeps the old outfit up while it leaves
  int _focus = 0;
  double _lastPosition = 0, _lastSlide = 1, _width = 390, _bleed = 0;
  bool _entered = false, _leaving = false;

  double get _spacing => widget.cardWidth * 0.98;
  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) == true;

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
  void didUpdateWidget(Clothesline old) {
    super.didUpdateWidget(old);
    _swing.wind = widget.wind;
    if (widget.lineKey == _shown.lineKey) {
      _shown = widget;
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
      _slide.value = _lastSlide = 1;
    });
    _hang();
  }

  void _onPosition() {
    _swing.moved((_lastPosition - _position.value) * _spacing);
    _lastPosition = _position.value;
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

  void _drag(DragUpdateDetails d) {
    final p = _position.value;
    final past = p < 0 || p > _shown.count - 1;
    _position.value = p - d.delta.dx / _spacing * (past ? 0.35 : 1);
  }

  void _release(DragEndDetails d) {
    final speed = -(d.primaryVelocity ?? 0) / _spacing;
    final next = (_position.value + speed * 0.18).round();
    _goTo(next.clamp(_focus - 1, _focus + 1).toInt(), speed);
  }

  @override
  void dispose() {
    _position.dispose();
    _slide.dispose();
    _swing.dispose();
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
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: shown.count > 1 ? (_) => _position.stop() : null,
          onHorizontalDragUpdate: shown.count > 1 ? _drag : null,
          onHorizontalDragEnd: shown.count > 1 ? _release : null,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              CustomPaint(painter: RopePainter(top: 8, sag: Clothesline.sag, bleed: _bleed)),
              Flow(
                clipBehavior: Clip.none,
                delegate: _LineDelegate(this, shown.count, widget.cardWidth),
                children: [
                  for (var i = 0; i < shown.count; i++)
                    Stack(
                      key: ValueKey((shown.lineKey, i)),
                      alignment: Alignment.topCenter,
                      children: [
                        Positioned.fill(
                          top: 24,
                          child: shown.builder(context, i, i == _focus, () => _goTo(i)),
                        ),
                        const IgnorePointer(child: Peg()),
                      ],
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

class _LineDelegate extends FlowDelegate {
  final _ClotheslineState line;
  final int count;
  final double cardWidth;
  _LineDelegate(this.line, this.count, this.cardWidth)
      : super(repaint: Listenable.merge([line._position, line._slide, line._swing]));

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints box) =>
      BoxConstraints.tightFor(width: cardWidth, height: box.maxHeight - Clothesline.sag - 8 + Peg.pivot);

  @override
  void paintChildren(FlowPaintingContext context) {
    final width = context.size.width, bleed = line._bleed;
    final order = [for (var i = 0; i < count; i++) i]
      ..sort((a, b) => (b - line._position.value).abs().compareTo((a - line._position.value).abs()));
    for (final i in order) {
      final rel = i - line._position.value;
      final side = rel.clamp(-1.0, 1.0);
      final slide = line._slide.value;
      final x = width / 2 + rel * cardWidth * 0.98 + slide * (width + 2 * bleed) * (1 + 0.22 * i);
      if (x < -bleed - cardWidth || x > width + bleed + cardWidth) continue;
      final scale = 1 - 0.13 * side.abs();
      context.paintChild(
        i,
        opacity: 1 - 0.18 * side.abs(),
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0011)
          ..translateByDouble(x, 8 + ropeY(x.clamp(-bleed, width + bleed), width, Clothesline.sag, bleed), 0, 1)
          ..rotateZ(line._swing.angle(i) + side * 0.045)
          ..rotateY(-side * 0.32)
          ..scaleByDouble(scale, scale, 1, 1)
          ..translateByDouble(-cardWidth / 2, -Peg.pivot, 0, 1),
      );
    }
  }

  @override
  bool shouldRelayout(_LineDelegate old) => old.cardWidth != cardWidth;

  @override
  bool shouldRepaint(_LineDelegate old) => true; // focus or outfit changed
}

// ─── A shelf of small pieces on their own line ────────────────────────────────

/// A long line you can scroll along, for browsing many pieces.
class HangingRow extends StatefulWidget {
  final int count;
  final Size card;
  final Widget Function(BuildContext, int) builder;
  const HangingRow({super.key, required this.count, required this.card, required this.builder});

  static const double sag = 12;
  static double heightFor(Size card) => card.height + sag + 24 + 8 + Space.lg;

  @override
  State<HangingRow> createState() => _HangingRowState();
}

class _HangingRowState extends State<HangingRow> with SingleTickerProviderStateMixin {
  late final _swing = Swing(this)..ensure(widget.count);
  final _scroll = ScrollController();
  double _last = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      _swing.moved(_last - _scroll.offset);
      _last = _scroll.offset;
    });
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
  void didUpdateWidget(HangingRow old) {
    super.didUpdateWidget(old);
    _swing.ensure(widget.count);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final extent = widget.card.width + Space.md;
    return SizedBox(
      height: HangingRow.heightFor(widget.card),
      child: LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth, bleed = _bleedOf(context, width);
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            CustomPaint(painter: RopePainter(top: 18, sag: HangingRow.sag, bleed: bleed)),
            ListView.builder(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              itemExtent: extent,
              itemCount: widget.count,
              itemBuilder: (context, i) => AnimatedBuilder(
                animation: Listenable.merge([_scroll, _swing]),
                builder: (_, child) {
                  final offset = _scroll.hasClients ? _scroll.offset : 0.0;
                  final x = Space.gutter + i * extent + widget.card.width / 2 - offset;
                  return Transform.translate(
                    offset: Offset(0, 18 - Peg.pivot + ropeY(x.clamp(-bleed, width + bleed), width, HangingRow.sag, bleed)),
                    child: Transform.rotate(
                      angle: _swing.angle(i),
                      alignment: Alignment.topLeft,
                      origin: Offset(widget.card.width / 2, Peg.pivot),
                      child: child,
                    ),
                  );
                },
                child: RepaintBoundary(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: widget.card.width,
                      height: widget.card.height + 24,
                      child: Stack(
                        alignment: Alignment.topCenter,
                        children: [
                          Positioned.fill(top: 24, child: widget.builder(context, i)),
                          const IgnorePointer(child: Peg()),
                        ],
                      ),
                    ),
                  ),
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

/// "clothesly" pegged to a line, a letter at a time. Brush it to set it swinging.
class HangingWordmark extends StatefulWidget {
  const HangingWordmark({super.key});

  static const double height = 124;

  @override
  State<HangingWordmark> createState() => _HangingWordmarkState();
}

class _HangingWordmarkState extends State<HangingWordmark> with SingleTickerProviderStateMixin {
  static const _word = 'clothesly';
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

  static const double _top = 12, _sag = 18, _gap = 5;
  static List<TextPainter>? _letters;

  @override
  void paint(Canvas canvas, Size size) {
    final letters = _letters ??= [
      for (final l in word.characters)
        TextPainter(text: TextSpan(text: l, style: AppText.wordmark()), textDirection: TextDirection.ltr)..layout(),
    ];
    RopePainter(top: _top, sag: _sag, bleed: bleed).paint(canvas, size);
    final total = letters.fold(0.0, (w, l) => w + l.width + _gap) - _gap;
    final scale = min(1.0, (size.width - 2 * Space.xxl) / total);
    var x = (size.width - total * scale) / 2;
    for (final (i, l) in letters.indexed) {
      final cx = x + l.width * scale / 2;
      canvas
        ..save()
        ..translate(cx, _top + ropeY(cx, size.width, _sag, bleed))
        ..rotate(swing.angle(i))
        ..scale(scale);
      l.paint(canvas, Offset(-l.width / 2, 2));
      paintPeg(canvas, Offset.zero, 0.62);
      canvas.restore();
      x += (l.width + _gap) * scale;
    }
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) => old.bleed != bleed;
}
