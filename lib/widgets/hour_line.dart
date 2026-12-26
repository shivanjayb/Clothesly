import 'package:flutter/cupertino.dart';

import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// The coming hours on a line that rises and falls with the temperature, the
/// weather hanging under each one.
class HourLine extends StatelessWidget {
  final List<HourlyForecast> hours;
  final bool celsius;
  const HourLine({super.key, required this.hours, required this.celsius});

  static const double _rise = 46; // between the coldest and warmest hour

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final slot = scaler.scale(62).clamp(62, 96).toDouble();
    final temps = [for (final h in hours) h.temp];
    final lo = temps.reduce((a, b) => a < b ? a : b);
    final hi = temps.reduce((a, b) => a > b ? a : b);
    final label = scaler.scale(17 * 1.2) + Space.md; // room for a temperature above the line
    double y(double t) => Space.lg + label + (hi - lo < 1 ? _rise / 2 : (hi - t) / (hi - lo) * _rise);
    final points = [for (final (i, t) in temps.indexed) Offset(Space.sm + slot * (i + 0.5), y(t))];
    final height = Space.lg + label + _rise + 62 + scaler.scale(13 * 1.35) + Space.lg;

    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.xl),
      child: Glass(
        borderRadius: BorderRadius.circular(Radii.xl),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Motion.of(context, const Duration(milliseconds: 1100)),
            curve: Motion.out,
            builder: (_, t, child) => CustomPaint(painter: _LinePainter(points, t), child: child),
            child: SizedBox(
              width: slot * hours.length + Space.lg,
              height: height,
              child: Stack(
                children: [
                  for (final (i, h) in hours.indexed)
                    Positioned(
                      left: points[i].dx - slot / 2,
                      width: slot,
                      top: 0,
                      bottom: 0,
                      child: Semantics(
                        label: '${h.time}, ${formatTemp(h.temp, useCelsius: celsius)}, ${h.condition}',
                        excludeSemantics: true,
                        child: Stack(
                          alignment: Alignment.topCenter,
                          children: [
                            Positioned(
                              top: points[i].dy - label,
                              child: Text(formatTemp(h.temp, useCelsius: celsius), style: AppText.numeric()),
                            ),
                            Positioned(
                              top: points[i].dy + 24,
                              child: Icon(weatherIcon(h.condition), size: 24, color: AppColors.ink),
                            ),
                            Positioned(
                              bottom: Space.lg,
                              child: Text(h.time,
                                  style: AppText.footnote(
                                      color: AppColors.ink, weight: i == 0 ? FontWeight.w700 : FontWeight.w500)),
                            ),
                          ],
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

class _LinePainter extends CustomPainter {
  final List<Offset> points;
  final double drawn; // 0..1
  const _LinePainter(this.points, this.drawn);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(-8, points.first.dy);
    path.lineTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final (a, b) = (points[i - 1], points[i]);
      final mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    path.lineTo(size.width + 8, points.last.dy);

    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * drawn),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = AppColors.rope,
    );
    for (final (i, p) in points.indexed) {
      if (p.dx > size.width * drawn) continue;
      canvas
        ..drawLine(p, p + const Offset(0, 22), Paint()
          ..strokeWidth = 1.2
          ..color = AppColors.rope.withValues(alpha: 0.6))
        ..drawCircle(p, i == 0 ? 6 : 4, Paint()..color = i == 0 ? AppColors.marker : AppColors.rope);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.drawn != drawn || old.points != points;
}
