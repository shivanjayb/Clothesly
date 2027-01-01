import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';

/// One-time entrance: rises and fades in, [order] steps after the first one.
/// Shows at once under Reduce Motion.
class Reveal extends StatefulWidget {
  final int order;
  final double rise;
  final Widget child;
  const Reveal({super.key, this.order = 0, this.rise = 18, required this.child});

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final Duration _delay = Motion.stagger * widget.order;
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.entrance + _delay);
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(_delay.inMicroseconds / _c.duration!.inMicroseconds, 1, curve: Motion.out),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _c.value = 1;
    } else if (_c.isDismissed) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _t,
        child: AnimatedBuilder(
          animation: _t,
          builder: (_, child) => Transform.translate(offset: Offset(0, (1 - _t.value) * widget.rise), child: child),
          child: widget.child,
        ),
      );
}

/// A headline that arrives word by word. Read aloud as one sentence.
class RevealWords extends StatelessWidget {
  final String text;
  final TextStyle style;
  const RevealWords(this.text, {super.key, required this.style});

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        label: text,
        child: ExcludeSemantics(
          child: Wrap(
            spacing: MediaQuery.textScalerOf(context).scale(style.fontSize!) * 0.24,
            children: [
              for (final (i, word) in text.split(' ').indexed)
                Reveal(key: ValueKey('$i$word'), order: i, child: Text(word, style: style)),
            ],
          ),
        ),
      );
}

/// A number that rolls to its new value. Screen readers only get the result.
class CountTo extends StatelessWidget {
  final double value;
  final double? from; // where the first roll starts
  final String Function(double) format;
  final TextStyle style;
  const CountTo(this.value, {super.key, this.from, required this.format, required this.style});

  @override
  Widget build(BuildContext context) => Semantics(
        label: format(value),
        child: ExcludeSemantics(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: from ?? value, end: value),
            duration: Motion.of(context, Motion.slow),
            curve: Motion.out,
            builder: (_, v, _) => Text(format(v), style: style, maxLines: 1),
          ),
        ),
      );
}

/// Tells what moves all the time, such as wind or rain, if it is on the screen
/// now. Further down a page it would keep the phone busy for nobody.
class WhileSeen extends StatefulWidget {
  final Widget Function(BuildContext context, bool seen) builder;
  const WhileSeen(this.builder, {super.key});

  /// For what runs on tickers: they rest while it can't be seen.
  WhileSeen.child(Widget child, {super.key}) : builder = ((_, seen) => TickerMode(enabled: seen, child: child));

  @override
  State<WhileSeen> createState() => _WhileSeenState();
}

class _WhileSeenState extends State<WhileSeen> {
  ScrollPosition? _page;
  bool _seen = false, _looking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final page = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (page == _page) return;
    _page?.removeListener(_look);
    _page = page?..addListener(_look);
  }

  @override
  void dispose() {
    _page?.removeListener(_look);
    super.dispose();
  }

  void _look() {
    if (_looking) return;
    _looking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _looking = false;
      final box = mounted ? context.findRenderObject() : null;
      if (box is! RenderBox || !box.hasSize) return;
      final top = box.localToGlobal(Offset.zero).dy;
      final seen = top < MediaQuery.sizeOf(context).height && top + box.size.height > 0;
      if (seen != _seen) setState(() => _seen = seen);
    });
  }

  // It also moves without a scroll, when something above it grows or shrinks.
  @override
  Widget build(BuildContext context) => _Painted(_look, child: widget.builder(context, _seen));
}

class _Painted extends SingleChildRenderObjectWidget {
  final VoidCallback onPaint;
  const _Painted(this.onPaint, {super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPainted(onPaint);
  @override
  void updateRenderObject(BuildContext context, _RenderPainted box) => box.onPaint = onPaint;
}

class _RenderPainted extends RenderProxyBox {
  VoidCallback onPaint;
  _RenderPainted(this.onPaint);

  @override
  void paint(PaintingContext context, Offset offset) {
    onPaint();
    super.paint(context, offset);
  }
}
