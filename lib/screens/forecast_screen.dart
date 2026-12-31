import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/database_service.dart';
import '../services/wear_tips.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/hour_line.dart';
import '../widgets/keeps_up.dart';
import '../widgets/motion.dart';
import '../widgets/showroom.dart';
import '../widgets/sync_line.dart';
import '../widgets/ui.dart';

class ForecastScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const ForecastScreen({super.key, required this.onNavTap});

  @override
  State<ForecastScreen> createState() => _ForecastScreenState();
}

class _ForecastScreenState extends State<ForecastScreen> with KeepsUp {
  final _db = DatabaseService();
  final _weatherService = WeatherService();

  Map<String, dynamic>? _profile;
  WeatherData? _weather;
  bool _loading = true;
  String? _error;

  bool get _celsius => _profile?['temp_unit'] != 'Fahrenheit';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void loadAgain() => _loadAll();

  Future<void> _loadAll({bool refresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (refresh) await _db.refresh();
      final profile = await _db.getProfile();
      final weather = await _weatherService.getLocalWeather(profile?['location'] as String?, refresh: refresh);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _weather = weather;
      });
      WindowWeather.show(weather.condition);
      keepUp(weather);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _weather = null;
        _error = e is WeatherException ? e.message : "Couldn't load the forecast. Check your connection.";
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _weather;

    return LargeTitlePage(
      title: 'Forecast',
      onRefresh: () => _loadAll(refresh: true),
      header: _ForecastHeader(
        weather: w,
        loading: _loading,
        error: _error,
        onRetry: () => _loadAll(refresh: true),
        location: w?.cityName ?? _profile?['location'] ?? 'Your location',
        celsius: _celsius,
      ),
      slivers: [
        if (w != null) ...[
          if (w.hourly.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionHeader('Next hours')),
            _section(Reveal(order: 2, child: HourLine(hours: w.timeline, celsius: _celsius))),
          ],
          if (w.daily.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionHeader('Next days')),
            _section(Reveal(order: 3, child: _DailyList(daily: w.daily, celsius: _celsius))),
            const SliverToBoxAdapter(child: SectionHeader('What to wear')),
            _section(_WearTips(weather: w, celsius: _celsius)),
          ],
        ],
      ],
    );
  }

  Widget _section(Widget child) => SliverToBoxAdapter(
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.gutter), child: child),
      );
}

// ─── Header: the temperature on the wall ──────────────────────────────────────

class _ForecastHeader extends StatelessWidget {
  final WeatherData? weather;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;
  final String location;
  final bool celsius;

  const _ForecastHeader({
    required this.weather,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.location,
    required this.celsius,
  });

  @override
  Widget build(BuildContext context) {
    final w = weather;
    final today = (w?.daily.isNotEmpty ?? false) ? w!.daily.first : null;
    String temp(double c) => formatTemp(c, useCelsius: celsius);

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xl, Space.gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Heading(location.split(',').first, eyebrow: 'Forecast', style: AppText.largeTitle()),
          if (w == null)
            loading
                ? Padding(
                    padding: const EdgeInsets.only(top: Space.xxl),
                    child: Semantics(
                      label: 'Loading forecast',
                      child: const Column(children: [
                        SkeletonBox(height: 120, radius: Radii.xl),
                        SizedBox(height: Space.lg),
                        SkeletonBox(height: 190, radius: Radii.xl),
                      ]),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: Space.xxl),
                    child: SurfaceCard(
                      child: ErrorState(
                        title: 'Forecast unavailable',
                        message: error ?? "Couldn't load the forecast.",
                        onRetry: onRetry,
                      ),
                    ),
                  )
          else ...[
            SavedForecastLine(w, onRetry: onRetry, padding: const EdgeInsets.only(top: Space.md)),
            const SizedBox(height: Space.lg),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: CountTo(w.temp, from: w.temp - 9, format: temp, style: AppText.hero(size: 120)),
            ),
            const SizedBox(height: Space.sm),
            Row(
              children: [
                ExcludeSemantics(child: Icon(weatherIcon(w.condition), size: 24, color: AppColors.ink)),
                const SizedBox(width: Space.sm),
                Expanded(child: Text(w.condition, style: AppText.title3())),
              ],
            ),
            const SizedBox(height: Space.lg),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (today != null) ...[
                  HintPill('High ${temp(today.maxTemp)}', icon: CupertinoIcons.arrow_up),
                  HintPill('Low ${temp(today.minTemp)}', icon: CupertinoIcons.arrow_down),
                ],
                HintPill('${w.falling.name} ${w.falling.chance}%', icon: w.falling.name == 'Snow' ? CupertinoIcons.snow : CupertinoIcons.drop),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ─── Daily list with temperature range bars ───────────────────────────────────

class _DailyList extends StatelessWidget {
  final List<DailyForecast> daily;
  final bool celsius;
  const _DailyList({required this.daily, required this.celsius});

  @override
  Widget build(BuildContext context) {
    final lo = daily.map((d) => d.minTemp).reduce((a, b) => a < b ? a : b);
    final hi = daily.map((d) => d.maxTemp).reduce((a, b) => a > b ? a : b);
    final span = (hi - lo).abs() < 1 ? 1.0 : (hi - lo);
    String temp(double c) => formatTemp(c, useCelsius: celsius);
    final scaler = MediaQuery.textScalerOf(context);
    final large = scaler.scale(10) > 14; // the day gets its own row

    Widget range(int i) {
      final d = daily[i];
      final figure = scaler.scale(36);
      return Row(
        children: [
          SizedBox(
            width: figure,
            child: Text(temp(d.minTemp),
                textAlign: large ? TextAlign.left : TextAlign.right,
                maxLines: 1,
                style: AppText.numeric(color: AppColors.inkSecondary, weight: FontWeight.w500)),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: TweenAnimationBuilder<double>(
              // Each day's bar draws out from its low.
              tween: Tween(begin: 0, end: 1),
              duration: Motion.of(context, Motion.slow + Motion.stagger * (i * 2)),
              curve: Interval(i * 0.12, 1, curve: Motion.out),
              builder: (_, t, _) => CustomPaint(
                size: const Size(double.infinity, 8),
                painter: _RangePainter(
                  start: (d.minTemp - lo) / span,
                  end: (d.minTemp + (d.maxTemp - d.minTemp) * t - lo) / span,
                ),
              ),
            ),
          ),
          const SizedBox(width: Space.md),
          SizedBox(width: figure, child: Text(temp(d.maxTemp), maxLines: 1, style: AppText.numeric())),
        ],
      );
    }

    return SurfaceCard(
      radius: Radii.xl,
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Column(
        children: [
          for (final (i, d) in daily.indexed) ...[
            if (i > 0) const Padding(padding: EdgeInsets.symmetric(horizontal: Space.xl), child: Divider()),
            Semantics(
              label: '${d.day}, ${d.condition}, low ${temp(d.minTemp)}, high ${temp(d.maxTemp)}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
                child: large
                    ? Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(d.day, style: AppText.headline())),
                              Icon(weatherIcon(d.condition), size: 24, color: AppColors.ink),
                            ],
                          ),
                          const SizedBox(height: Space.sm),
                          range(i),
                        ],
                      )
                    : Row(
                        children: [
                          SizedBox(
                            width: scaler.scale(92),
                            child: Text(d.day,
                                style: AppText.callout(weight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                          Icon(weatherIcon(d.condition), size: 22, color: AppColors.ink),
                          Expanded(child: range(i)),
                        ],
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A day's low to high on the scale of all the days. Built from short pieces,
/// each in the color of its own temperature.
class _RangePainter extends CustomPainter {
  final double start, end; // 0..1
  const _RangePainter({required this.start, required this.end});

  static const _pieces = 48;

  @override
  void paint(Canvas canvas, Size size) {
    final round = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, round), Paint()..color = AppColors.surfaceMuted);

    final least = size.height / size.width; // never shorter than it is round
    final from = start.clamp(0.0, 1 - least);
    final to = end.clamp(from + least, 1.0);
    canvas
      ..save()
      ..clipRRect(RRect.fromLTRBR(from * size.width, 0, to * size.width, size.height, round));
    final step = size.width / _pieces;
    for (var i = 0; i < _pieces; i++) {
      canvas.drawRect(
        Rect.fromLTWH(i * step, 0, step + 0.5, size.height), // overlaps a little, so no seams show
        Paint()..color = Color.lerp(AppColors.coldGlow, AppColors.warmGlow, i / (_pieces - 1))!,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RangePainter old) => old.start != start || old.end != end;
}

// ─── Wardrobe tips derived from the forecast ──────────────────────────────────

class _WearTips extends StatelessWidget {
  final WeatherData weather;
  final bool celsius;
  const _WearTips({required this.weather, required this.celsius});

  @override
  Widget build(BuildContext context) {
    return InsetGroup(
      gutter: false,
      topGap: false,
      children: [
        for (final (i, d) in weather.daily.indexed)
          () {
            // The rain chance covers today only.
            final tip = i == 0 ? wearTipToday(weather) : wearTip(d);
            return ListRow(
              leading: ExcludeSemantics(child: IconTile(tip.icon, color: tip.color)),
              title: '${d.day} · up to ${formatTemp(d.maxTemp, useCelsius: celsius)}',
              subtitle: tip.text,
            );
          }(),
      ],
    );
  }
}
