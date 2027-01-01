
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'ui.dart';

// ─── Tabs ─────────────────────────────────────────────────────────────────────

/// A row of equal choices with a pill on the chosen one. Tap a choice, or put a
/// finger down and slide the pill across; it settles on the nearest.
///
/// The leading edge of the pill runs ahead, so it stretches with speed and
/// draws back together on arrival. Used by the tab bar and [AppSegmented].
class PillSelector extends StatefulWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  /// Draws one choice. `active` follows the pill while it is being dragged.
  final Widget Function(BuildContext context, int i, bool active) builder;

  final Color pill;

  /// Between the pill and the edge of the control.
  final double inset;

  /// Draws the control's own surface around the row.
  final Widget Function(Widget row) surface;

  const PillSelector({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    required this.builder,
    required this.surface,
    this.pill = AppColors.ink,
    this.inset = 4,
  });

  @override
  State<PillSelector> createState() => _PillSelectorState();
}

class _PillSelectorState extends State<PillSelector> with TickerProviderStateMixin {
  static const _lead = SpringDescription(mass: 1, stiffness: 420, damping: 34);
  static const _trail = SpringDescription(mass: 1, stiffness: 190, damping: 24);

  late final AnimationController _left, _right, _held;
  late double _to;
  int? _under; // the choice below the pill while it is dragged

  int get _last => widget.labels.length - 1;
  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) == true;

  @override
  void initState() {
    super.initState();
    // Here and not where they are declared: read late, they would start from the next choice.
    _to = widget.index.toDouble();
    _left = AnimationController.unbounded(vsync: this, value: _to);
    _right = AnimationController.unbounded(vsync: this, value: _to + 1);
    _held = AnimationController.unbounded(vsync: this);
  }

  @override
  void didUpdateWidget(PillSelector old) {
    super.didUpdateWidget(old);
    if (_under == null && _to != widget.index) _run(widget.index.toDouble());
  }

  void _run(double to) {
    final forward = to > (_left.value + _right.value - 1) / 2;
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

  @override
  void dispose() {
    _left.dispose();
    _right.dispose();
    _held.dispose();
    super.dispose();
  }

  Rect _rect(Size size) {
    final slot = (size.width - 2 * widget.inset) / widget.labels.length;
    final squeeze = (_right.value - _left.value - 1).clamp(0.0, 2.0) * 5; // stretched, it gets thinner
    final grow = _held.value * 2; // swells a little under the finger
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
        child: widget.surface(
              CustomPaint(
                painter: _PillPainter(this, motion),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: widget.inset),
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
                            // Above and below the pill counts as the choice too.
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: widget.inset),
                              child: widget.builder(context, i, i == active),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
      ),
    );
  }
}

class _PillPainter extends CustomPainter {
  final _PillSelectorState state;
  _PillPainter(this.state, Listenable motion) : super(repaint: motion);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
        RRect.fromRectAndRadius(state._rect(size), const Radius.circular(Radii.pill)),
        Paint()..color = state.widget.pill,
      );

  @override
  bool shouldRepaint(_PillPainter old) => old.state.widget.pill != state.widget.pill;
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
    return PillSelector(
      labels: segments.values.toList(),
      index: keys.indexOf(value),
      onChanged: (i) => onChanged(keys[i]),
      surface: (row) => DecoratedBox(
        decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.pill)),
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
              style: AppText.subhead(color: active ? AppColors.onInk : AppColors.ink, weight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Slider ───────────────────────────────────────────────────────────────────

/// A thin track with a black thumb that swells while it is moved.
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
  static const _thumb = Size(38, 24), _lifted = Size(46, 30);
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
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.ink,
                          borderRadius: BorderRadius.all(Radius.circular(Radii.pill)),
                          boxShadow: Shadows.card,
                        ),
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
    bar(x, AppColors.glow);
  }

  @override
  bool shouldRepaint(_TrackPainter old) => old.x != x;
}

// ─── Alerts ───────────────────────────────────────────────────────────────────

class AlertAction<T> {
  final String label;
  final T value;
  final bool destructive;
  const AlertAction(this.label, this.value, {this.destructive = false});
}

/// A short question on a white card. Resolves to the chosen action's value,
/// or null for Cancel, which is always there, and for a tap outside.
Future<T?> showAppAlert<T>(
  BuildContext context, {
  String? title,
  required String message,
  required List<AlertAction<T>> actions,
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
  final List<AlertAction<T>> actions;
  const _Alert({required this.t, required this.title, required this.message, required this.actions});

  @override
  Widget build(BuildContext context) {
    final buttons = [
      for (final (i, a) in actions.indexed)
        AppButton(
          label: a.label,
          height: 48,
          variant: a.destructive ? ButtonVariant.destructive : (i == 0 ? ButtonVariant.primary : ButtonVariant.tinted),
          onPressed: () => Navigator.pop(context, a.value),
        ),
      AppButton(
        label: 'Cancel',
        height: 48,
        variant: ButtonVariant.tinted,
        onPressed: () => Navigator.pop(context),
      ),
    ];
    final content = SingleChildScrollView(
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
              child: Opacity(
                opacity: t,
                child: Panel(
                  floating: true,
                  borderRadius: BorderRadius.circular(Radii.xl),
                  child: Material(type: MaterialType.transparency, child: content),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
