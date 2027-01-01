import 'dart:math';

import 'package:flutter/cupertino.dart';

import '../services/stylist.dart' show aqiLabel;
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import 'links.dart';
import 'motion.dart';
import 'ui.dart';

/// Why the outfit looks the way it does, as small instruments: a scale for the
/// temperature, a tile that fills with rain, one the wind blows through, and
/// plain ones for the air. Every figure comes from the forecast, an air quality
/// model or the person's own setting; what isn't known isn't shown.
class WhyTiles extends StatelessWidget {
  final WeatherData weather;
  final double feels;
  final bool celsius;
  const WhyTiles({super.key, required this.weather, required this.feels, required this.celsius});

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _RainTile(name: weather.falling.name, chance: weather.falling.chance.toDouble(), now: isWet(weather.condition)),
      if (weather.windKmh case final wind?) _WindTile(kmh: wind, metric: celsius),
      if (weather.humidity case final humidity?) _humidity(humidity, weather.wearTemp),
      if (weather.uv case final uv?) _uv(uv),
      if (weather.aqi case final aqi?) _air(aqi),
    ];
    // Large text needs the whole width for a figure.
    final across = MediaQuery.textScalerOf(context).scale(10) > 14 ? 1 : 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FeelsTile(weather: weather, feels: feels, celsius: celsius),
        for (var i = 0; i < tiles.length; i += across) ...[
          const SizedBox(height: Space.md),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                if (across == 2 && i + 1 < tiles.length) ...[
                  const SizedBox(width: Space.md),
                  Expanded(child: tiles[i + 1]),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.xs),
        if (weather.aqi != null)
          const CreditLink('Air quality by Open-Meteo, from Copernicus Atmosphere data', url: 'https://open-meteo.com/'),
        const CreditLink('Place names © OpenStreetMap contributors', url: 'https://www.openstreetmap.org/copyright'),
      ],
    );
  }
}

// Moist air is only sticky when it's warm.
String _damp(double feels) => feels >= 20 ? 'Sticky: loose, breathable fabric' : (feels > 0 ? 'Damp air' : 'Frosty air');

Widget _humidity(double percent, double feels) => _Tile(
      title: 'Humidity',
      value: CountTo(percent, from: 0, format: (v) => '${v.round()}%', style: AppText.figure()),
      note: percent >= 65 ? _damp(feels) : (percent < 30 ? 'Dry air' : 'Comfortable'),
    );

Widget _uv(double index) => _Tile(
      title: 'UV today',
      value: CountTo(index, from: 0, format: (v) => '${v.round()}', style: AppText.figure()),
      note: index >= 6 ? 'Sunglasses, a hat and sunscreen' : (index >= 3 ? 'Sunscreen if you’re out long' : 'Low'),
    );

Widget _air(int aqi) => _Tile(
      title: 'Air quality index',
      value: CountTo(aqi.toDouble(), from: 0, format: (v) => '${v.round()}', style: AppText.figure()),
      note: aqi > 100 ? '${aqiLabel(aqi)}: wear a mask outdoors' : aqiLabel(aqi),
    );

const double _tileHeight = 136;

class _Tile extends StatelessWidget {
  final String title;
  final Widget value;
  final String note;
  final Widget? behind;
  const _Tile({required this.title, required this.value, required this.note, this.behind});

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Panel(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _tileHeight),
            child: Stack(
              children: [
                if (behind != null) Positioned.fill(child: ExcludeSemantics(child: behind!)),
                Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppText.footnote(weight: FontWeight.w600)),
                      const SizedBox(height: Space.xs),
                      value,
                      const SizedBox(height: Space.lg),
                      Text(note, style: AppText.footnote(color: AppColors.ink)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Loops while on screen; holds one frame under Reduce Motion.
class _Loop extends StatefulWidget {
  final CustomPainter Function(Animation<double> seconds) painter;
  const _Loop(this.painter);

  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController.unbounded(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _c.value = 2;
    } else if (!_c.isAnimating) {
      _c.repeat(min: 0, max: 3600, period: const Duration(hours: 1));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: widget.painter(_c)));
}

class _RainTile extends StatelessWidget {
  final String name; // Rain or Snow
  final double chance;
  final bool now;
  const _RainTile({required this.name, required this.chance, required this.now});

  @override
  Widget build(BuildContext context) => _Tile(
        title: '$name today',
        value: CountTo(chance, from: 0, format: (v) => '${v.round()}%', style: AppText.figure()),
        note: chance > 60 ? (name == 'Snow' ? 'Wrap up and watch your step' : 'Expect to get wet') : (chance > 30 ? 'Might catch a ${name == 'Snow' ? 'flurry' : 'shower'}' : (now ? 'There’s ${name.toLowerCase()} around right now' : 'Should stay dry')),
        behind: WhileSeen.child(_Loop((t) => _WaterPainter(t, chance / 100))),
      );
}

/// Water standing as high as the chance of rain, filling as the tile arrives.
class _WaterPainter extends CustomPainter {
  final Animation<double> t;
  final double level;
  _WaterPainter(this.t, this.level) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    if (level <= 0) return;
    final filled = Motion.out.transform((t.value / 1.6).clamp(0, 1)) * level;
    for (final (phase, lift, share) in [(0.0, 0.0, 1.0), (2.1, 5.0, 0.6)]) {
      final surface = size.height * (1 - filled) - lift;
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width + 6; x += 6) {
        path.lineTo(x, surface + 3 * sin(x * 0.045 + t.value * 1.7 + phase) + 1.6 * sin(x * 0.09 - t.value * 1.1));
      }
      path.lineTo(size.width, size.height);
      canvas.drawPath(path, Paint()..color = AppColors.water.withValues(alpha: AppColors.water.a * share));
    }
  }

  @override
  bool shouldRepaint(_WaterPainter old) => old.level != level;
}

class _WindTile extends StatelessWidget {
  final double kmh;
  final bool metric;
  const _WindTile({required this.kmh, required this.metric});

  @override
  Widget build(BuildContext context) => _Tile(
        title: 'Wind',
        value: CountTo(
          kmh,
          from: 0,
          format: (v) => formatWind(v, metric: metric),
          style: AppText.figure(),
        ),
        note: kmh < 8 ? 'Barely a breeze' : (kmh < 25 ? 'Enough to open a loose jacket' : 'Hold on to your hat'),
        behind: WhileSeen.child(_Loop((t) => _WindPainter(t, (kmh / 45).clamp(0.05, 1)))),
      );
}

/// Streaks of air, faster and longer the harder it blows.
class _WindPainter extends CustomPainter {
  final Animation<double> t;
  final double strength;
  _WindPainter(this.t, this.strength) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6;
    for (var i = 0; i < 6; i++) {
      final length = size.width * (0.18 + 0.34 * strength) * (0.7 + 0.12 * i);
      final run = size.width + length * 2;
      final head = (t.value * (26 + 130 * strength) * (0.8 + 0.09 * i) + i * 71) % run - length;
      final y = size.height * (0.16 + 0.145 * i);
      final path = Path()..moveTo(head, y + 4 * sin(head * 0.03 + i));
      for (var d = 6.0; d <= length; d += 6) {
        path.lineTo(head + d, y + 4 * sin((head + d) * 0.03 + i));
      }
      canvas.drawPath(path, paint..color = AppColors.ink.withValues(alpha: 0.05 + 0.02 * i));
    }
  }

  @override
  bool shouldRepaint(_WindPainter old) => old.strength != strength;
}

class _FeelsTile extends StatelessWidget {
  final WeatherData weather;
  final double feels;
  final bool celsius;
  const _FeelsTile({required this.weather, required this.feels, required this.celsius});

  @override
  Widget build(BuildContext context) {
    final shift = feels - weather.wearTemp;
    final own = shift.abs() >= 0.5;
    final air = (weather.wearTemp - weather.temp).abs() >= 0.5; // wind and humidity
    String temp(double c) => formatTemp(c, useCelsius: celsius);
    final day = weather.daily.isEmpty ? null : weather.daily.first;
    final values = [weather.temp, feels, if (day != null) ...[day.minTemp, day.maxTemp]];
    final (lo, hi) = (values.reduce(min) - 2, values.reduce(max) + 2);

    return MergeSemantics(
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(own || air ? 'Dressed for' : 'Dressed for, right now',
                style: AppText.footnote(weight: FontWeight.w600)),
            const SizedBox(height: Space.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                CountTo(feels, from: lo, format: temp, style: AppText.figure()),
                const SizedBox(width: Space.lg),
                Expanded(
                  child: Text(
                    [
                      if (air) 'It’s ${temp(weather.temp)} outside but feels like ${temp(weather.wearTemp)}.',
                      if (own)
                        air ? 'You run ${shift < 0 ? 'cold' : 'warm'} too.' : 'It’s ${temp(weather.temp)} outside, and you run ${shift < 0 ? 'cold' : 'warm'}.',
                      if (!air && !own) 'You feel temperature as it is. Change that in Profile.',
                    ].join(' '),
                    style: AppText.footnote(color: AppColors.ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),
            ExcludeSemantics(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: (feels - lo) / (hi - lo)),
                duration: Motion.of(context, Motion.slow),
                curve: Motion.out,
                builder: (_, at, _) => CustomPaint(
                  size: const Size(double.infinity, 34),
                  painter: _ScalePainter(
                    at: at,
                    outside: (weather.temp - lo) / (hi - lo),
                    from: day == null ? null : (day.minTemp - lo) / (hi - lo),
                    to: day == null ? null : (day.maxTemp - lo) / (hi - lo),
                  ),
                ),
              ),
            ),
            if (day != null) ...[
              const SizedBox(height: Space.sm),
              Text('Today runs from ${temp(day.minTemp)} to ${temp(day.maxTemp)}',
                  style: AppText.footnote(color: AppColors.ink)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Thermometer ticks, coloured over today's range, with a marker for you and a
/// ring where the real temperature is.
class _ScalePainter extends CustomPainter {
  final double at, outside;
  final double? from, to;
  const _ScalePainter({required this.at, required this.outside, this.from, this.to});

  @override
  void paint(Canvas canvas, Size size) {
    const marks = 41;
    final mid = size.height / 2;
    final paint = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < marks; i++) {
      final t = i / (marks - 1);
      final today = from != null && t >= from! - 0.01 && t <= to! + 0.01;
      final near = (1 - (t - at).abs() * 9).clamp(0.0, 1.0); // ticks swell around you
      final half = (today ? 7.0 : 4.0) + 6 * near;
      paint.color = today
          ? Color.lerp(AppColors.coldGlow, AppColors.warmGlow, (t - from!) / max(0.01, to! - from!))!
          : AppColors.ink.withValues(alpha: 0.2);
      final x = 2 + t * (size.width - 4);
      canvas.drawLine(Offset(x, mid - half), Offset(x, mid + half), paint);
    }
    double px(double t) => 2 + t * (size.width - 4);
    canvas
      ..drawCircle(Offset(px(outside), mid), 5, Paint()..color = AppColors.surface)
      ..drawCircle(
          Offset(px(outside), mid),
          5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = AppColors.ink)
      ..drawLine(
          Offset(px(at), 0),
          Offset(px(at), size.height),
          Paint()
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round
            ..color = AppColors.glow);
  }

  @override
  bool shouldRepaint(_ScalePainter old) => old.at != at || old.outside != outside || old.from != from || old.to != to;
}
