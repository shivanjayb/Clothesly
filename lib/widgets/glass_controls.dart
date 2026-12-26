import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'liquid_glass.dart';
import 'ui.dart';

/// Glass that lifts off the control under a finger: clear, magnifying what it
/// slides over. [lift] runs from 0 (not there) to 1.
class _Lens extends StatelessWidget {
  final double lift;
  const _Lens(this.lift);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final radius = box.biggest.shortestSide / 2;
        return LiquidGlass(
          radius: radius,
          bevel: radius * 0.6,
          bend: 13 * lift,
          zoom: 1 + 0.08 * lift,
          split: 0.08,
          child: SizedBox.expand(
            child: CustomPaint(
              painter: GlassRim(BorderRadius.circular(radius), strength: lift.clamp(0, 1)),
            ),
          ),
        );
      });
}

// ─── Tabs ─────────────────────────────────────────────────────────────────────

/// A row of equal choices with a lens on the chosen one. Tap a choice, or put a
/// finger down and slide the lens across; it settles on the nearest.
///
/// The leading edge of the lens runs ahead, so it stretches with speed and
/// draws back together on arrival. Used by the tab bar and [AppSegmented].
class GlassSelector extends StatefulWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  /// Draws one choice. `active` follows the lens while it is being dragged.
  final Widget Function(BuildContext context, int i, bool active) builder;

  /// Between the lens at rest and the edge of the control.
  final double inset;

  /// Draws the control's own surface around the row.
  final Widget Function(Widget row) surface;

  const GlassSelector({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    required this.builder,
    required this.surface,
    this.inset = 4,
  });

  @override
  State<GlassSelector> createState() => _GlassSelectorState();
}

class _GlassSelectorState extends State<GlassSelector> with TickerProviderStateMixin {
  static const _lead = SpringDescription(mass: 1, stiffness: 420, damping: 34);
  static const _trail = SpringDescription(mass: 1, stiffness: 190, damping: 24);

  late final _left = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  late final _right = AnimationController.unbounded(vsync: this, value: widget.index + 1.0);
  late final _held = AnimationController.unbounded(vsync: this);
  late double _from = widget.index.toDouble();
  late double _to = _from;
  int? _under; // the choice below the lens while it is dragged

  int get _last => widget.labels.length - 1;
  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) == true;

  @override
  void didUpdateWidget(GlassSelector old) {
    super.didUpdateWidget(old);
    if (_under == null && _to != widget.index) _run(widget.index.toDouble());
  }

  void _run(double to) {
    final forward = to > (_left.value + _right.value - 1) / 2;
    _from = _to;
    _to = to;
    if (_still) {
      _left.value = to;
      _right.value = to + 1;
      return;
    }
    _left.animateWith(SpringSimulation(forward ? _trail : _lead, _left.value, to, _left.velocity));
    _right.animateWith(SpringSimulation(forward ? _lead : _trail, _right.value, to + 1, _right.velocity));
  }

  void _hold(bool on) {
    if (_still) return;
    _held.animateWith(SpringSimulation(Motion.spring, _held.value, on ? 1 : 0, _held.velocity));
  }

  void _drag(double x, double width) {
    final raw = x / width * widget.labels.length - 0.5;
    final inside = raw.clamp(0.0, _last.toDouble());
    _run(inside + (raw - inside) * 0.12); // the ends give a little
    final under = inside.round();
    if (under == _under) return;
    if (_under != null) HapticFeedback.selectionClick();
    setState(() => _under = under);
  }

  void _drop({bool commit = true}) {
    _hold(false);
    final chosen = _under;
    if (chosen == null) return;
    setState(() => _under = null);
    if (commit && chosen != widget.index) widget.onChanged(chosen);
    // Rest where the control really is, also when the change was refused.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _under == null && _to != widget.index) _run(widget.index.toDouble());
    });
  }

  void _tap(int i) {
    if (i == widget.index) return;
    HapticFeedback.selectionClick();
    widget.onChanged(i);
  }

  /// The lens also lifts to travel after a tap, and lands as it arrives.
  double get _lift {
    final at = (_left.value + _right.value - 1) / 2;
    final travel = 2.5 * min((at - _from).abs(), (at - _to).abs());
    return max(_held.value, travel).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    _left.dispose();
    _right.dispose();
    _held.dispose();
    super.dispose();
  }

  Rect _rect(Size size) {
    final slot = (size.width - 2 * widget.inset) / widget.labels.length;
    final squeeze = (_right.value - _left.value - 1).clamp(0.0, 2.0) * 5; // stretched glass gets thinner
    final grow = _lift * (widget.inset + 3);
    return Rect.fromLTRB(
      (widget.inset + _left.value * slot).clamp(0, size.width) - grow,
      widget.inset + squeeze - grow,
      (widget.inset + _right.value * slot).clamp(0, size.width) + grow,
      size.height - widget.inset - squeeze + grow,
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _under ?? widget.index;
    final motion = Listenable.merge([_left, _right, _held]);
    return LayoutBuilder(
      builder: (_, box) => GestureDetector(
        excludeFromSemantics: true,
        onHorizontalDragDown: (_) => _hold(true),
        onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx - widget.inset, box.maxWidth - 2 * widget.inset),
        onHorizontalDragEnd: (_) => _drop(),
        onHorizontalDragCancel: () => _drop(commit: false),
        child: Stack(
          clipBehavior: Clip.none, // a lifted lens is bigger than the control
          children: [
            widget.surface(
              CustomPaint(
                painter: _RestPainter(this, motion),
                child: Padding(
                  padding: EdgeInsets.all(widget.inset),
                  child: Row(
                    children: [
                      for (var i = 0; i <= _last; i++)
                        Expanded(
                          child: Pressable(
                            onTap: () => _tap(i),
                            haptic: false,
                            scale: 0.94,
                            selected: i == widget.index,
                            semanticLabel: widget.labels[i],
                            focusRadius: BorderRadius.circular(Radii.pill),
                            child: widget.builder(context, i, i == active),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: motion,
                  builder: (_, _) => _lift < 0.02
                      ? const SizedBox.shrink()
                      : CustomSingleChildLayout(delegate: _LensPlace(_rect), child: _Lens(_lift)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LensPlace extends SingleChildLayoutDelegate {
  final Rect Function(Size) rect;
  const _LensPlace(this.rect);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(rect(constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) => rect(size).topLeft;

  @override
  bool shouldRelayout(_LensPlace old) => true;
}

/// The lens lying flat on the control: a frosted pill that thins out as it lifts.
class _RestPainter extends CustomPainter {
  final _GlassSelectorState state;
  _RestPainter(this.state, Listenable motion) : super(repaint: motion);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
        RRect.fromRectAndRadius(state._rect(size), const Radius.circular(Radii.pill)),
        Paint()..color = AppColors.surfaceMuted.withValues(alpha: AppColors.surfaceMuted.a * (1 - 0.6 * state._lift)),
      );

  @override
  bool shouldRepaint(_RestPainter old) => false;
}

/// Sliding segmented control with the app's type.
class AppSegmented<T extends Object> extends StatelessWidget {
  final Map<T, String> segments;
  final T value;
  final ValueChanged<T> onChanged;
  const AppSegmented({super.key, required this.segments, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final keys = segments.keys.toList();
    return GlassSelector(
      labels: segments.values.toList(),
      index: keys.indexOf(value),
      onChanged: (i) => onChanged(keys[i]),
      surface: (row) => DecoratedBox(
        decoration: BoxDecoration(color: AppColors.surfaceDeep, borderRadius: BorderRadius.circular(Radii.pill)),
        child: row,
      ),
      builder: (_, i, active) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Center(
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xs),
            child: Text(
              segments[keys[i]]!,
              textAlign: TextAlign.center,
              style: AppText.subhead(color: AppColors.ink, weight: active ? FontWeight.w600 : FontWeight.w500),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Slider ───────────────────────────────────────────────────────────────────

/// A thin track with a white thumb that lifts into a lens while it is moved.
/// Runs from 0 to 1.
class AppSlider extends StatefulWidget {
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String semanticLabel;
  const AppSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    required this.semanticLabel,
  });

  @override
  State<AppSlider> createState() => _AppSliderState();
}

class _AppSliderState extends State<AppSlider> with SingleTickerProviderStateMixin {
  static const _thumb = Size(38, 24), _lifted = Size(56, 36);
  late final _held = AnimationController.unbounded(vsync: this);
  double? _dragged; // where the finger has it, before it is kept inside the track
  double _start = 0;
  double _last = 0; // `widget.value` is a frame behind a quick flick

  void _hold(bool on) {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return;
    _held.animateWith(SpringSimulation(on ? Motion.spring : Motion.jelly, _held.value, on ? 1 : 0, _held.velocity));
  }

  void _end() {
    _hold(false);
    final moved = _dragged != null && _dragged != _start;
    _dragged = null;
    if (moved) widget.onChangeEnd?.call(_last);
  }

  void _step(double by) {
    final v = (widget.value + by).clamp(0.0, 1.0);
    widget.onChanged(v);
    widget.onChangeEnd?.call(v);
  }

  @override
  void dispose() {
    _held.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String percent(double v) => '${(v.clamp(0, 1) * 100).round()}%';
    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: percent(widget.value),
      increasedValue: percent(widget.value + 0.1),
      decreasedValue: percent(widget.value - 0.1),
      onIncrease: () => _step(0.1),
      onDecrease: () => _step(-0.1),
      child: LayoutBuilder(builder: (_, box) {
        final run = box.maxWidth - _thumb.width;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragDown: (_) => _hold(true),
          onHorizontalDragStart: (_) => _dragged = _start = widget.value,
          onHorizontalDragUpdate: (d) {
            _dragged = _dragged! + d.primaryDelta! / run;
            widget.onChanged(_last = _dragged!.clamp(0.0, 1.0));
          },
          onHorizontalDragEnd: (_) => _end(),
          onHorizontalDragCancel: _end,
          child: SizedBox(
            height: 44,
            child: AnimatedBuilder(
              animation: _held,
              builder: (_, _) {
                final lift = _held.value.clamp(0.0, 1.0);
                final size = Size.lerp(_thumb, _lifted, _held.value)!;
                final x = _thumb.width / 2 + widget.value * run;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: CustomPaint(painter: _TrackPainter(x))),
                    Positioned(
                      left: x - size.width / 2,
                      top: 22 - size.height / 2,
                      width: size.width,
                      height: size.height,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (lift > 0.02) _Lens(lift),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppColors.ink.withValues(alpha: lerpDouble(1, 0.08, lift)),
                              borderRadius: BorderRadius.circular(Radii.pill),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      }),
    );
  }
}

class _TrackPainter extends CustomPainter {
  final double x;
  const _TrackPainter(this.x);

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    void bar(double to, Color color) => canvas.drawRRect(
          RRect.fromLTRBR(0, mid - 3, to, mid + 3, const Radius.circular(3)),
          Paint()..color = color,
        );
    bar(size.width, AppColors.surfaceMuted);
    bar(x, AppColors.accent);
  }

  @override
  bool shouldRepaint(_TrackPainter old) => old.x != x;
}

// ─── Alerts ───────────────────────────────────────────────────────────────────

class GlassAction<T> {
  final String label;
  final T value;
  final bool destructive;
  const GlassAction(this.label, this.value, {this.destructive = false});
}

/// A short question on a pane of glass. Resolves to the chosen action's value,
/// or null for Cancel, which is always there, and for a tap outside.
Future<T?> showAppAlert<T>(
  BuildContext context, {
  String? title,
  required String message,
  required List<GlassAction<T>> actions,
}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cancel',
      barrierColor: AppColors.scrim,
      transitionDuration: Motion.of(context, Motion.base),
      pageBuilder: (_, _, _) => const SizedBox.shrink(),
      transitionBuilder: (ctx, animation, _, _) {
        final t = CurvedAnimation(parent: animation, curve: Motion.out, reverseCurve: Motion.out.flipped).value;
        return _Alert(t: t, title: title, message: message, actions: actions);
      },
    );

class _Alert<T> extends StatelessWidget {
  final double t;
  final String? title;
  final String message;
  final List<GlassAction<T>> actions;
  const _Alert({required this.t, required this.title, required this.message, required this.actions});

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(Radii.xl));
    final solid = MediaQuery.highContrastOf(context);
    final buttons = [
      for (final a in actions)
        AppButton(
          label: a.label,
          height: 48,
          variant: a.destructive ? ButtonVariant.destructive : ButtonVariant.secondary,
          onPressed: () => Navigator.pop(context, a.value),
        ),
      AppButton(
        label: 'Cancel',
        height: 48,
        variant: ButtonVariant.secondary,
        onPressed: () => Navigator.pop(context),
      ),
    ];
    final content = Opacity(
      opacity: t,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.xxl, Space.lg, Space.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null) ...[
              Semantics(header: true, child: Text(title!, style: AppText.headline(), textAlign: TextAlign.center)),
              const SizedBox(height: Space.xs),
            ],
            Text(message, style: AppText.callout(color: AppColors.inkSecondary), textAlign: TextAlign.center),
            const SizedBox(height: Space.xl),
            for (final (i, b) in buttons.indexed) ...[
              if (i > 0) const SizedBox(height: Space.sm),
              b,
            ],
          ],
        ),
      ),
    );
    return SafeArea(
      child: Center(
        child: Transform.scale(
          scale: 0.92 + 0.08 * t,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 312),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              label: title ?? message,
              explicitChildNodes: true,
              // The glass itself thickens instead of fading: under an Opacity it couldn't see the screen.
              child: LiquidGlass(
                radius: Radii.xl,
                blur: solid ? 0 : 20 * t,
                bend: 18 * t,
                bevel: 18,
                readable: true,
                fallback: ColoredBox(color: AppColors.surfaceDense.withValues(alpha: AppColors.surfaceDense.a * t)),
                child: CustomPaint(
                  foregroundPainter: GlassRim(radius, strength: t),
                  child: ColoredBox(
                    color: solid ? AppColors.solid : AppColors.surfaceDeep.withValues(alpha: AppColors.surfaceDeep.a * t),
                    child: Material(type: MaterialType.transparency, child: content),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
