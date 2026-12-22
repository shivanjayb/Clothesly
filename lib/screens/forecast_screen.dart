import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/database_service.dart';
import '../services/wear_tips.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/foggy_window.dart';
import '../widgets/hour_line.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

class ForecastScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const ForecastScreen({super.key, required this.onNavTap});

  @override
  State<ForecastScreen> createState() => _ForecastScreenState();
}

class _ForecastScreenState extends State<ForecastScreen> {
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

  Future<void> _loadAll({bool refresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await _db.getProfile();
      final weather = await _weatherService.getLocalWeather(profile?['location'] as String?, refresh: refresh);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _weather = weather;
      });
      WindowWeather.show(weather.condition);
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
        onRetry: _loadAll,
        location: w?.cityName ?? _profile?['location'] ?? 'Your location',
        celsius: _celsius,
      ),
      slivers: [
        if (w != null && w.daily.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionHeader('Daily outlook')),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Reveal(order: 3, child: _DailyList(daily: w.daily, celsius: _celsius)),
            ),
          ),
          const SliverToBoxAdapter(child: SectionHeader('What to wear')),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: _WearTips(weather: w, celsius: _celsius),
            ),
          ),
        ],
      ],
    );
  }
}

// ─── Header: conditions on the window, then an hourly glass strip ─────────────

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
        children: [
          Semantics(
            header: true,
            child: Text(location.split(',').first,
                style: AppText.title2(), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(height: Space.md),
          if (w == null)
            loading
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Semantics(
                        label: 'Loading forecast', child: const CupertinoActivityIndicator(color: AppColors.ink)),
                  )
                : SurfaceCard(
                    child: ErrorState(
                      title: 'Forecast unavailable',
                      message: error ?? "Couldn't load the forecast.",
                      onRetry: onRetry,
                    ),
                  )
          else ...[
            CountTo(w.temp, from: w.temp - 9, format: temp, style: AppText.hero(size: 104)),
            const SizedBox(height: Space.xs),
            Text(w.condition, style: AppText.title3(), textAlign: TextAlign.center),
            if (today != null) ...[
              const SizedBox(height: Space.lg),
              Glass(
                borderRadius: BorderRadius.circular(Radii.pill),
                padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
                child: Text('H ${temp(today.maxTemp)}  •  L ${temp(today.minTemp)}  •  Rain ${w.rainChance.round()}%',
                    style: AppText.subhead(color: AppColors.ink, weight: FontWeight.w500)),
              ),
            ],
            const SizedBox(height: Space.xxxl),
            if (w.hourly.isNotEmpty) Reveal(order: 2, child: HourLine(hours: w.timeline, celsius: celsius)),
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

    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < daily.length; i++) ...[
            if (i > 0) const Padding(padding: EdgeInsets.symmetric(horizontal: Space.lg), child: Divider()),
            Semantics(
              label: '${daily[i].day}, ${daily[i].condition}, '
                  'low ${formatTemp(daily[i].minTemp, useCelsius: celsius)}, '
                  'high ${formatTemp(daily[i].maxTemp, useCelsius: celsius)}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
                child: Row(
                  children: [
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(104).clamp(104, 152).toDouble(),
                      child: Text(daily[i].day,
                          style: AppText.body(weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    Icon(weatherIcon(daily[i].condition), size: 22, color: AppColors.ink),
                    const SizedBox(width: Space.md),
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(36).clamp(36, 64).toDouble(),
                      child: Text(formatTemp(daily[i].minTemp, useCelsius: celsius),
                          textAlign: TextAlign.right,
                          style: AppText.numeric(color: AppColors.inkSecondary, weight: FontWeight.w500)),
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: TweenAnimationBuilder<double>(
                        // Each day's bar draws out from its low.
                        tween: Tween(begin: 0, end: 1),
                        duration: Motion.of(context, Motion.slow + Motion.stagger * (i * 2)),
                        curve: Interval(i * 0.12, 1, curve: Motion.out),
                        builder: (_, t, _) => _RangeBar(
                          start: (daily[i].minTemp - lo) / span,
                          end: (daily[i].minTemp + (daily[i].maxTemp - daily[i].minTemp) * t - lo) / span,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(36).clamp(36, 64).toDouble(),
                      child: Text(formatTemp(daily[i].maxTemp, useCelsius: celsius), style: AppText.numeric()),
                    ),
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

class _RangeBar extends StatelessWidget {
  final double start; // 0..1
  final double end; // 0..1
  const _RangeBar({required this.start, required this.end});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, c) {
      final w = c.maxWidth;
      final left = (start.clamp(0.0, 1.0)) * w;
      final width = ((end - start).clamp(0.06, 1.0)) * w;
      return SizedBox(
        height: 6,
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.pill)),
            ),
            Positioned(
              left: left,
              width: width.clamp(0.0, w - left),
              top: 0,
              bottom: 0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  gradient: const LinearGradient(colors: [AppColors.cold, AppColors.warm]),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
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
            final tip = wearTip(d, rainChance: i == 0 ? weather.rainChance : 0);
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
