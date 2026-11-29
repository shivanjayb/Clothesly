import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/ai_service.dart';
import '../services/database_service.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/ui.dart';

class HomeScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const HomeScreen({super.key, required this.onNavTap});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _db = DatabaseService();
  final _weatherService = WeatherService();
  final _aiService = AIService();

  Map<String, dynamic>? _profile;
  WeatherData? _weather;
  RecommendationResult? _recommendation;
  bool _loadingRecommend = true;
  bool _rainDismissed = false;
  String _style = 'Casual';
  static const _styles = ['Casual', 'Formal', 'Sporty', 'Minimalist'];

  bool get _celsius => _profile?['temp_unit'] != 'Fahrenheit';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    try {
      final profile = await _db.getProfile();
      if (mounted) setState(() => _profile = profile);

      final weather = await _weatherService.getWeather(profile?['location'] ?? 'Seattle');
      if (mounted) setState(() => _weather = weather);

      await _recommend();
    } catch (_) {
      if (mounted) setState(() => _loadingRecommend = false);
    }
  }

  Future<void> _recommend() async {
    if (_weather == null) {
      setState(() => _loadingRecommend = false);
      return;
    }
    setState(() => _loadingRecommend = true);
    final wardrobe = await _db.getClothes();
    final result = await _aiService.predictClothes(
      weather: _weather!,
      wardrobe: wardrobe,
      style: _style,
      sensitivity: _profile?['temp_sensitivity'] ?? 0.5,
    );
    if (mounted) {
      setState(() {
        _recommendation = result;
        _loadingRecommend = false;
      });
    }
  }

  void _setStyle(String style) {
    if (style == _style) return;
    setState(() => _style = style);
    _recommend();
  }

  void _showReasoning() {
    final reasoning = _recommendation?.reasoning;
    if (reasoning == null) return;
    showAppSheet<void>(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.xxl, Space.lg, Space.xxl, Space.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const IconTile(CupertinoIcons.sparkles),
                const SizedBox(width: Space.md),
                Text('Why this outfit', style: AppText.title3()),
              ],
            ),
            const SizedBox(height: Space.lg),
            Text(reasoning, style: AppText.body(color: AppColors.inkSecondary)),
            const SizedBox(height: Space.xxl),
            AppButton(label: 'Done', onPressed: () => Navigator.pop(ctx)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final weather = _weather;
    final rainy = weather != null && (isRainy(weather.condition) || weather.rainChance > 40);
    final items = _recommendation?.items ?? const <Map<String, dynamic>>[];

    return LargeTitlePage(
      title: 'Today',
      subtitle: _dateLine(DateTime.now()),
      onRefresh: _loadAll,
      actions: [
        IconCircleButton(
          icon: CupertinoIcons.plus,
          semanticLabel: 'Add clothing',
          onPressed: () => widget.onNavTap(NavTab.wardrobe),
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
            child: _Entrance(
              child: _WeatherHero(
                weather: weather,
                location: weather?.cityName ?? _profile?['location'] ?? 'Your location',
                celsius: _celsius,
                onForecast: () => widget.onNavTap(NavTab.forecast),
              ),
            ),
          ),
        ),
        if (rainy && !_rainDismissed)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
              child: _RainNotice(
                chance: weather.rainChance.round(),
                onDismiss: () => setState(() => _rainDismissed = true),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: SectionHeader(
            "Today's outfit",
            action: items.isNotEmpty && !_loadingRecommend ? 'Why this?' : null,
            onAction: _showReasoning,
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: AppSegmented<String>(
              segments: {for (final s in _styles) s: s},
              value: _style,
              onChanged: _setStyle,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            switchInCurve: Motion.out,
            child: _loadingRecommend
                ? const _OutfitSkeleton(key: ValueKey('loading'))
                : items.isEmpty
                    ? Padding(
                        key: const ValueKey('empty'),
                        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
                        child: SurfaceCard(
                          child: EmptyState(
                            icon: CupertinoIcons.square_grid_2x2,
                            title: 'Nothing to pick from yet',
                            message: 'Add a few pieces and Clothesly will match them to the weather.',
                            actionLabel: 'Add clothes',
                            onAction: () => widget.onNavTap(NavTab.wardrobe),
                          ),
                        ),
                      )
                    : _OutfitRow(key: ValueKey('$_style-${items.length}'), items: items),
          ),
        ),
        if ((weather?.daily ?? const []).isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SectionHeader(
              'Next few days',
              action: 'Forecast',
              onAction: () => widget.onNavTap(NavTab.forecast),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: _DaysCard(daily: weather!.daily, celsius: _celsius),
            ),
          ),
        ],
      ],
    );
  }
}

String _dateLine(DateTime d) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  const months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];
  return '${days[d.weekday - 1]}, ${d.day} ${months[d.month - 1]}';
}

/// One-time entrance: fade up 10pt. Skipped under Reduce Motion.
class _Entrance extends StatelessWidget {
  final Widget child;
  const _Entrance({required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.of(context, const Duration(milliseconds: 520)),
      curve: Motion.out,
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: c),
      ),
      child: child,
    );
  }
}

// ─── Weather hero ─────────────────────────────────────────────────────────────

class _WeatherHero extends StatelessWidget {
  final WeatherData? weather;
  final String location;
  final bool celsius;
  final VoidCallback onForecast;

  const _WeatherHero({
    required this.weather,
    required this.location,
    required this.celsius,
    required this.onForecast,
  });

  @override
  Widget build(BuildContext context) {
    final w = weather;
    final sky = Sky.of(w?.condition ?? 'clear');
    final today = (w?.daily.isNotEmpty ?? false) ? w!.daily.first : null;
    final fg = sky.dark ? Colors.white : AppColors.ink;
    final fgSoft = sky.dark ? Colors.white.withValues(alpha: 0.82) : AppColors.inkSecondary;

    return Semantics(
      container: true,
      label: w == null
          ? 'Loading weather'
          : '$location, ${formatTemp(w.temp, useCelsius: celsius)}, ${w.condition}',
      child: AnimatedContainer(
        duration: Motion.of(context, const Duration(milliseconds: 600)),
        curve: Motion.inOut,
        decoration: BoxDecoration(
          gradient: sky.gradient,
          borderRadius: BorderRadius.circular(Radii.xl),
          boxShadow: [
            BoxShadow(color: sky.colors.first.withValues(alpha: 0.28), blurRadius: 30, offset: const Offset(0, 14)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.xl),
          child: Stack(
            children: [
              // Soft sun/cloud glyph bleeding off the corner — gives the glass something to refract.
              Positioned(
                right: -28,
                top: -24,
                child: Icon(
                  weatherIcon(w?.condition ?? 'clear'),
                  size: 190,
                  color: Colors.white.withValues(alpha: sky.dark ? 0.22 : 0.5),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(CupertinoIcons.location_fill, size: 14, color: fgSoft),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(location,
                              style: AppText.headline(color: fg), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.sm),
                    if (w == null)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: CupertinoActivityIndicator(color: Colors.white),
                      )
                    else ...[
                      Text(formatTemp(w.temp, useCelsius: celsius), style: AppText.hero(color: fg)),
                      Text(w.condition, style: AppText.title3(color: fg)),
                      const SizedBox(height: 2),
                      Text(
                        today == null
                            ? w.description
                            : 'H ${formatTemp(today.maxTemp, useCelsius: celsius)}   L ${formatTemp(today.minTemp, useCelsius: celsius)}',
                        style: AppText.callout(color: fgSoft, weight: FontWeight.w500),
                      ),
                    ],
                    const SizedBox(height: Space.lg),
                    Glass(
                      onDark: sky.dark,
                      borderRadius: BorderRadius.circular(Radii.lg),
                      shadow: false,
                      child: Pressable(
                        onTap: onForecast,
                        semanticLabel: 'Open full forecast',
                        scale: 0.98,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 12),
                          child: Row(
                            children: [
                              Icon(CupertinoIcons.drop, size: 16, color: fg),
                              const SizedBox(width: 6),
                              Text(
                                w == null ? 'Rain –' : 'Rain ${w.rainChance.round()}%',
                                style: AppText.subhead(color: fg, weight: FontWeight.w600),
                              ),
                              const Spacer(),
                              Text('Full forecast', style: AppText.subhead(color: fg, weight: FontWeight.w600)),
                              const SizedBox(width: 2),
                              Icon(CupertinoIcons.chevron_right, size: 14, color: fg),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RainNotice extends StatelessWidget {
  final int chance;
  final VoidCallback onDismiss;
  const _RainNotice({required this.chance, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.xs, Space.md),
      child: Row(
        children: [
          const IconTile(CupertinoIcons.umbrella_fill, color: AppColors.rain),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Rain likely today', style: AppText.callout(weight: FontWeight.w600)),
                Text('$chance% chance — pack an umbrella.', style: AppText.footnote()),
              ],
            ),
          ),
          Pressable(
            onTap: onDismiss,
            semanticLabel: 'Dismiss rain notice',
            child: const SizedBox(
              width: 44,
              height: 44,
              child: Icon(CupertinoIcons.xmark, size: 15, color: AppColors.inkTertiary),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Outfit ───────────────────────────────────────────────────────────────────

class _OutfitRow extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  const _OutfitRow({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 262,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.md),
        itemBuilder: (_, i) {
          final item = items[i];
          final category = (item['category'] ?? '').toString().split('-').first.trim();
          return _OutfitCard(
            imageUrl: item['image_url'] as String?,
            name: (item['name'] ?? '').toString(),
            category: category,
          );
        },
      ),
    );
  }
}

class _OutfitCard extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final String category;
  const _OutfitCard({required this.imageUrl, required this.name, required this.category});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 156,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 196,
            width: 156,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(Radii.lg),
              border: Border.all(color: AppColors.hairline, width: 0.5),
            ),
            clipBehavior: Clip.antiAlias,
            child: _ClothImage(url: imageUrl, fit: BoxFit.cover),
          ),
          const SizedBox(height: Space.sm),
          Text(name, style: AppText.callout(weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(category, style: AppText.footnote()),
        ],
      ),
    );
  }
}

class _OutfitSkeleton extends StatelessWidget {
  const _OutfitSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 262,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
        children: const [
          _SkeletonCard(),
          SizedBox(width: Space.md),
          _SkeletonCard(),
          SizedBox(width: Space.md),
          _SkeletonCard(),
        ],
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();
  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 156,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(height: 196, radius: Radii.lg),
            SizedBox(height: Space.sm),
            SkeletonBox(height: 14, width: 110, radius: 6),
            SizedBox(height: 6),
            SkeletonBox(height: 12, width: 64, radius: 6),
          ],
        ),
      );
}

class _ClothImage extends StatelessWidget {
  final String? url;
  final BoxFit fit;
  const _ClothImage({required this.url, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color: AppColors.surfaceMuted,
      alignment: Alignment.center,
      child: const Icon(CupertinoIcons.photo, color: AppColors.inkTertiary),
    );
    if (url == null || url!.isEmpty) return fallback;
    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      fadeInDuration: Motion.of(context, Motion.base),
      placeholder: (_, _) => Container(color: AppColors.surfaceMuted),
      errorWidget: (_, _, _) => fallback,
    );
  }
}

// ─── Days ─────────────────────────────────────────────────────────────────────

class _DaysCard extends StatelessWidget {
  final List<DailyForecast> daily;
  final bool celsius;
  const _DaysCard({required this.daily, required this.celsius});

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: Space.lg, horizontal: Space.sm),
      child: Row(
        children: [
          for (final d in daily)
            Expanded(
              child: Semantics(
                label: '${d.day}, ${d.condition}, high ${formatTemp(d.maxTemp, useCelsius: celsius)}, '
                    'low ${formatTemp(d.minTemp, useCelsius: celsius)}',
                excludeSemantics: true,
                child: Column(
                  children: [
                    Text(d.day, style: AppText.footnote(weight: FontWeight.w600)),
                    const SizedBox(height: Space.sm),
                    Icon(weatherIcon(d.condition), size: 26, color: weatherTint(d.condition)),
                    const SizedBox(height: Space.sm),
                    Text(formatTemp(d.maxTemp, useCelsius: celsius), style: AppText.numeric()),
                    Text(formatTemp(d.minTemp, useCelsius: celsius),
                        style: AppText.numeric(color: AppColors.inkTertiary, size: 15, weight: FontWeight.w500)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
