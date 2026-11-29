import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/database_service.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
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

  bool get _celsius => _profile?['temp_unit'] != 'Fahrenheit';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    try {
      final profile = await _db.getProfile();
      final weather = await _weatherService.getWeather(profile?['location'] ?? 'Seattle');
      if (mounted) {
        setState(() {
          _profile = profile;
          _weather = weather;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _weather;
    final sky = Sky.of(w?.condition ?? 'clear');

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: sky.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(
            child: _SkyHeader(
              weather: w,
              loading: _loading,
              location: w?.cityName ?? _profile?['location'] ?? 'Your location',
              celsius: _celsius,
            ),
          ),
          CupertinoSliverRefreshControl(onRefresh: _loadAll),
          if (w != null && w.daily.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionHeader('Daily outlook')),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: _DailyList(daily: w.daily, celsius: _celsius),
              ),
            ),
          ],
          if (w != null && w.daily.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionHeader('What to wear')),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: _WearTips(daily: w.daily),
              ),
            ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: navClearance(context))),
        ],
      ),
    );
  }
}

// ─── Sky header with hourly glass strip ───────────────────────────────────────

class _SkyHeader extends StatelessWidget {
  final WeatherData? weather;
  final bool loading;
  final String location;
  final bool celsius;

  const _SkyHeader({
    required this.weather,
    required this.loading,
    required this.location,
    required this.celsius,
  });

  @override
  Widget build(BuildContext context) {
    final w = weather;
    final sky = Sky.of(w?.condition ?? 'clear');
    final fg = sky.dark ? Colors.white : AppColors.ink;
    final fgSoft = sky.dark ? Colors.white.withValues(alpha: 0.82) : AppColors.inkSecondary;
    final top = MediaQuery.paddingOf(context).top;
    final today = (w?.daily.isNotEmpty ?? false) ? w!.daily.first : null;

    return AnimatedContainer(
      duration: Motion.of(context, const Duration(milliseconds: 600)),
      curve: Motion.inOut,
      decoration: BoxDecoration(
        gradient: sky.gradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(Radii.xl)),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(Radii.xl)),
        child: Stack(
          children: [
            Positioned(
              right: -40,
              top: top - 10,
              child: Icon(weatherIcon(w?.condition ?? 'clear'),
                  size: 230, color: Colors.white.withValues(alpha: sky.dark ? 0.18 : 0.45)),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(Space.gutter, top + Space.xl, Space.gutter, Space.gutter),
              child: Column(
                children: [
                  Text(location,
                      style: AppText.title2(color: fg), textAlign: TextAlign.center, maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  if (w == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 64),
                      child: loading
                          ? CupertinoActivityIndicator(color: fg)
                          : Text("Couldn't load the forecast. Pull to retry.",
                              style: AppText.callout(color: fgSoft)),
                    )
                  else ...[
                    Text(formatTemp(w.temp, useCelsius: celsius), style: AppText.hero(color: fg).copyWith(fontSize: 96)),
                    Text(w.condition, style: AppText.title3(color: fgSoft)),
                    if (today != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'H ${formatTemp(today.maxTemp, useCelsius: celsius)}   L ${formatTemp(today.minTemp, useCelsius: celsius)}',
                          style: AppText.callout(color: fg, weight: FontWeight.w600),
                        ),
                      ),
                    const SizedBox(height: Space.xxl),
                    if (w.hourly.isNotEmpty)
                      Glass(
                        onDark: sky.dark,
                        borderRadius: BorderRadius.circular(Radii.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, 0),
                              child: Row(
                                children: [
                                  Icon(CupertinoIcons.clock, size: 13, color: fgSoft),
                                  const SizedBox(width: 6),
                                  Text('HOURLY · RAIN ${w.rainChance.round()}%',
                                      style: AppText.overline(color: fgSoft).copyWith(fontSize: 11)),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: Space.md),
                              child: Divider(color: fg.withValues(alpha: 0.18)),
                            ),
                            SizedBox(
                              height: 104,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                physics: const BouncingScrollPhysics(),
                                padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                                itemCount: w.hourly.length,
                                itemBuilder: (_, i) {
                                  final h = w.hourly[i];
                                  return SizedBox(
                                    width: 64,
                                    child: Semantics(
                                      label: '${h.time}, ${formatTemp(h.temp, useCelsius: celsius)}, ${h.condition}',
                                      excludeSemantics: true,
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Text(i == 0 ? 'Now' : h.time,
                                              style: AppText.footnote(color: fg, weight: FontWeight.w600)),
                                          const SizedBox(height: 10),
                                          Icon(weatherIcon(h.condition), size: 22, color: fg),
                                          const SizedBox(height: 10),
                                          Text(formatTemp(h.temp, useCelsius: celsius),
                                              style: AppText.numeric(color: fg)),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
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
                    SizedBox(width: 92, child: Text(daily[i].day, style: AppText.body(weight: FontWeight.w600))),
                    Icon(weatherIcon(daily[i].condition), size: 22, color: weatherTint(daily[i].condition)),
                    const SizedBox(width: Space.md),
                    SizedBox(
                      width: 36,
                      child: Text(formatTemp(daily[i].minTemp, useCelsius: celsius),
                          textAlign: TextAlign.right,
                          style: AppText.numeric(color: AppColors.inkTertiary, weight: FontWeight.w500)),
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: _RangeBar(
                        start: (daily[i].minTemp - lo) / span,
                        end: (daily[i].maxTemp - lo) / span,
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    SizedBox(
                      width: 36,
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
              decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(3)),
            ),
            Positioned(
              left: left,
              width: width.clamp(0.0, w - left),
              top: 0,
              bottom: 0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  gradient: const LinearGradient(colors: [Color(0xFF6FA8DC), AppColors.warm]),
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
  final List<DailyForecast> daily;
  const _WearTips({required this.daily});

  (IconData, Color, String) _tip(DailyForecast d) {
    if (isRainy(d.condition)) return (CupertinoIcons.umbrella_fill, AppColors.rain, 'Waterproof layer and closed shoes');
    if (d.maxTemp < 10) return (CupertinoIcons.snow, AppColors.cold, 'Warm coat, knit and a scarf');
    if (d.maxTemp < 17) return (CupertinoIcons.wind, AppColors.inkSecondary, 'Light jacket or a hoodie over a tee');
    if (d.maxTemp > 26) return (CupertinoIcons.sun_max_fill, AppColors.warm, 'Breathable fabrics, keep it light');
    return (CupertinoIcons.checkmark_seal_fill, AppColors.success, 'A tee with an easy layer for the evening');
  }

  @override
  Widget build(BuildContext context) {
    return InsetGroupCard(
      children: [
        for (final d in daily)
          () {
            final (icon, color, text) = _tip(d);
            return ListRow(
              leading: IconTile(icon, color: color),
              title: d.day,
              subtitle: text,
            );
          }(),
      ],
    );
  }
}

/// Grouped rows inside a card (no outer gutter — caller supplies it).
class InsetGroupCard extends StatelessWidget {
  final List<Widget> children;
  const InsetGroupCard({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Padding(padding: EdgeInsets.only(left: 58), child: Divider()),
            children[i],
          ],
        ],
      ),
    );
  }
}
