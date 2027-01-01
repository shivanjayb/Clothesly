import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'ui.dart';

/// Ruler of the coming hours with an orange "you are here" marker.
///
/// Tap or drag to look ahead, or press play to step through. It only ever
/// stops on hours the forecast really has, never between them.
class HourTimeline extends StatefulWidget {
  final List<String> labels; // the first one is "Now"
  final int value;
  final ValueChanged<int> onChanged;
  const HourTimeline({super.key, required this.labels, required this.value, required this.onChanged});

  @override
  State<HourTimeline> createState() => _HourTimelineState();
}

class _HourTimelineState extends State<HourTimeline> {
  static const _step = Duration(milliseconds: 1600); // long enough to read the new hour
  Timer? _timer;

  int get _last => widget.labels.length - 1;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _togglePlay() {
    if (_timer != null) return setState(_stop);
    setState(() => _timer = Timer.periodic(_step, (_) => _advance()));
    _advance();
  }

  void _advance() {
    if (widget.value < _last) return widget.onChanged(widget.value + 1);
    setState(_stop);
    widget.onChanged(0); // finish back at the present
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _select(int i) {
    if (_timer != null) setState(_stop);
    final next = i.clamp(0, _last);
    if (next == widget.value) return;
    HapticFeedback.selectionClick();
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final playing = _timer != null;
    final i = widget.value;
    return Row(
      children: [
        Pressable(
          onTap: _togglePlay,
          semanticLabel: playing ? 'Pause' : 'Play the next hours',
          focusRadius: BorderRadius.circular(Radii.pill),
          child: Container(
            width: 44,
            height: 44,
            margin: const EdgeInsets.fromLTRB(0, Space.xxs, Space.xs, Space.xxs), // takes touches in 48, in line with the page
            decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
            child: Icon(playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                size: 18, color: AppColors.onInk),
          ),
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Semantics(
            slider: true,
            label: 'Hour',
            value: widget.labels[i],
            increasedValue: i < _last ? widget.labels[i + 1] : null,
            decreasedValue: i > 0 ? widget.labels[i - 1] : null,
            onIncrease: i < _last ? () => _select(i + 1) : null,
            onDecrease: i > 0 ? () => _select(i - 1) : null,
            child: LayoutBuilder(builder: (context, box) {
              int at(double x) => (x / box.maxWidth * _last).round();
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (d) => _select(at(d.localPosition.dx)),
                onHorizontalDragUpdate: (d) => _select(at(d.localPosition.dx)),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: i.toDouble()),
                  duration: Motion.of(context, Motion.base),
                  curve: Motion.out,
                  builder: (_, v, _) => CustomPaint(
                    size: Size(box.maxWidth, 44),
                    painter: _RulerPainter(slots: _last, value: v),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _RulerPainter extends CustomPainter {
  static const _between = 5; // ruler marks per slot
  final int slots;
  final double value;
  const _RulerPainter({required this.slots, required this.value});

  @override
  void paint(Canvas canvas, Size size) {
    if (slots < 1) return;
    final mid = size.height / 2;
    final paint = Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final marks = slots * _between;
    for (var m = 0; m <= marks; m++) {
      final x = 1.5 + m / marks * (size.width - 3);
      final major = m % _between == 0;
      final half = major ? 9.0 : 5.0;
      paint.color = AppColors.ink.withValues(alpha: major ? 0.8 : 0.3);
      canvas.drawLine(Offset(x, mid - half), Offset(x, mid + half), paint);
    }
    final x = 1.5 + value / slots * (size.width - 3);
    canvas.drawLine(
      Offset(x, mid - 15),
      Offset(x, mid + 15),
      Paint()
        ..color = AppColors.glow
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.value != value || old.slots != slots;
}
