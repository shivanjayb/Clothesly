import 'package:flutter/material.dart';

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
