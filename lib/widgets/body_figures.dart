import 'package:flutter/material.dart';

import '../services/style_profile.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// Five plain figures side by side on a white card; the chosen one turns black
/// and says what it means underneath. Tap it again to choose none.
class BodyShapePicker extends StatelessWidget {
  final BodyShape? value;
  final ValueChanged<BodyShape?> onChanged;
  const BodyShapePicker({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => SurfaceCard(
        radius: Radii.xl,
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          children: [
            LayoutBuilder(builder: (context, box) {
              final least = MediaQuery.textScalerOf(context).scale(60); // the longest name still fits
              final across = [5, 3, 2].firstWhere((n) => box.maxWidth / n >= least, orElse: () => 1);
              return Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (final shape in BodyShape.values)
                    SizedBox(width: (box.maxWidth / across).floorToDouble(), child: _figure(context, shape)),
                ],
              );
            }),
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.sm, Space.md, Space.sm, Space.sm),
                child: Text(
                  value == null ? 'Tap the closest one' : '${value!.description}.',
                  style: AppText.subhead(color: value == null ? AppColors.inkSecondary : AppColors.ink),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _figure(BuildContext context, BodyShape shape) {
    final chosen = shape == value;
    return Pressable(
      onTap: () => onChanged(chosen ? null : shape),
      selected: chosen,
      semanticLabel: '${shape.label}. ${shape.description}',
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.quick),
        curve: Motion.out,
        padding: const EdgeInsets.symmetric(vertical: Space.md, horizontal: Space.xxs),
        decoration: BoxDecoration(
          color: chosen ? AppColors.surfaceMuted : AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Column(
          children: [
            BodyFigure(shape, color: chosen ? AppColors.ink : Color.lerp(AppColors.surfaceMuted, AppColors.railLight, 0.7)!),
            const SizedBox(height: Space.sm),
            Text(
              shape.label,
              textAlign: TextAlign.center,
              style: AppText.caption(
                color: chosen ? AppColors.ink : AppColors.inkSecondary,
                weight: chosen ? FontWeight.w700 : FontWeight.w500,
              ).copyWith(letterSpacing: 0),
            ),
          ],
        ),
      ),
    );
  }
}

/// One body shape as a flat silhouette, like the figure on a pattern envelope.
class BodyFigure extends StatelessWidget {
  final BodyShape shape;
  final Color color;
  final double height;
  const BodyFigure(this.shape, {super.key, this.color = AppColors.ink, this.height = 132});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(height * 0.42, height), painter: _FigurePainter(shape, color));
}

class _FigurePainter extends CustomPainter {
  final BodyShape shape;
  final Color color;
  const _FigurePainter(this.shape, this.color);

  /// Half widths of shoulders, waist and hips, as a share of the height.
  static (double, double, double) _widths(BodyShape shape) => switch (shape) {
        BodyShape.rectangle => (0.112, 0.094, 0.102),
        BodyShape.triangle => (0.090, 0.082, 0.124),
        BodyShape.invertedTriangle => (0.142, 0.092, 0.090),
        BodyShape.hourglass => (0.120, 0.074, 0.116),
        BodyShape.oval => (0.114, 0.138, 0.120),
      };

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height, x = size.width / 2;
    final (shoulder, waist, hip) = _widths(shape);
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;

    /// The outline down the left side, then back up the right.
    Path side(double s) {
      Offset p(double dx, double y) => Offset(x + s * dx * h, y * h);
      final path = Path()..moveTo(x, 0.135 * h);
      void line(Offset to) => path.lineTo(to.dx, to.dy);
      void curve(Offset a, Offset b, Offset to) => path.cubicTo(a.dx, a.dy, b.dx, b.dy, to.dx, to.dy);
      line(p(0.026, 0.135));
      line(p(0.028, 0.165)); // neck
      curve(p(0.05, 0.182), p(shoulder * 0.9, 0.178), p(shoulder, 0.215));
      curve(p(shoulder * 0.98, 0.27), p(waist, 0.32), p(waist, 0.375));
      curve(p(waist, 0.425), p(hip, 0.44), p(hip, 0.515));
      curve(p(hip, 0.62), p(0.068, 0.68), p(0.058, 0.78)); // thigh to knee
      curve(p(0.066, 0.84), p(0.044, 0.90), p(0.040, 0.965));
      curve(p(0.052, 0.985), p(0.050, 1), p(0.016, 1)); // foot
      line(p(0.012, 0.965));
      curve(p(0.014, 0.80), p(0.010, 0.66), p(0, 0.535)); // inside of the leg
      return path..close();
    }

    final body = Path.combine(PathOperation.union, side(-1), side(1));
    canvas
      ..drawOval(Rect.fromCenter(center: Offset(x, 0.068 * h), width: 0.098 * h, height: 0.128 * h), paint)
      ..drawPath(body, paint);

    // Arms hang clear of the widest part, so the outline stays readable.
    final out = [shoulder, waist, hip].reduce((a, b) => a > b ? a : b) + 0.034;
    final arm = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 0.03 * h;
    for (final s in [-1.0, 1.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(x + s * (shoulder + 0.008) * h, 0.225 * h)
          ..quadraticBezierTo(x + s * (out + 0.012) * h, 0.33 * h, x + s * out * h, 0.52 * h),
        arm,
      );
    }
  }

  @override
  bool shouldRepaint(_FigurePainter old) => old.shape != shape || old.color != color;
}
