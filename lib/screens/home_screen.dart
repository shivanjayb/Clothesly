import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/ai_service.dart';
import '../services/catalog.dart';
import '../services/database_service.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/ui.dart';
import 'signin_screen.dart';
import 'wardrobe_screen.dart' show showAddPieceSheet;

/// Choices that should survive switching tabs (the tab is rebuilt each time).
class _TodayMemory {
  static String style = 'Casual';
  static int shuffle = 0;
  static String? rainDismissedFor; // date key
}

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
  String? _weatherError;
  RecommendationResult? _recommendation;
  String? _outfitError;
  bool _loadingWeather = true;
  bool _loadingRecommend = true;
  int _request = 0; // drops stale results when the style changes quickly

  bool get _celsius => _profile?['temp_unit'] != 'Fahrenheit';
  String get _todayKey {
    final n = DateTime.now();
    return '${n.year}-${n.month}-${n.day}';
  }

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loadingWeather = true;
      _weatherError = null;
    });
    try {
      final profile = await _db.getProfile();
      if (!mounted) return;
      setState(() => _profile = profile);
      final weather = await _weatherService.getWeather(profile?['location'] ?? 'Seattle');
      if (!mounted) return;
      setState(() {
        _weather = weather;
        _loadingWeather = false;
      });
      await _recommend();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingWeather = false;
        _loadingRecommend = false;
        _weatherError = e is WeatherException ? e.message : "Couldn't load today's weather. Check your connection.";
      });
    }
  }

  Future<void> _recommend() async {
    final weather = _weather;
    if (weather == null) return;
    final id = ++_request;
    setState(() {
      _loadingRecommend = true;
      _outfitError = null;
    });
    try {
      final wardrobe = await _db.getClothes();
      final result = await _aiService.predictClothes(
        weather: weather,
        wardrobe: wardrobe,
        style: _TodayMemory.style,
        sensitivity: (_profile?['temp_sensitivity'] as num?)?.toDouble() ?? 0.5,
        useCelsius: _celsius,
        shuffle: _TodayMemory.shuffle,
      );
      if (!mounted || id != _request) return;
      setState(() {
        _recommendation = result;
        _loadingRecommend = false;
      });
    } catch (_) {
      if (!mounted || id != _request) return;
      setState(() {
        _loadingRecommend = false;
        _outfitError = "Couldn't load your wardrobe. Check your connection.";
      });
    }
  }

  void _setStyle(String style) {
    _TodayMemory.style = style;
    _TodayMemory.shuffle = 0;
    _recommend();
  }

  void _shuffle() {
    _TodayMemory.shuffle++;
    _recommend();
  }

  Future<void> _addPiece() async {
    if (!DatabaseService.isSignedIn) return _promptSignIn();
    final added = await showAddPieceSheet(context);
    if (added == true) _recommend();
  }

  void _promptSignIn() {
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const SignInScreen()));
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
                const IconTile(CupertinoIcons.lightbulb_fill, color: AppColors.warm),
                const SizedBox(width: Space.md),
                Semantics(header: true, child: Text('Why this outfit', style: AppText.title3())),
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
    final signedIn = DatabaseService.isSignedIn;

    return LargeTitlePage(
      title: 'Today',
      subtitle: _dateLine(DateTime.now()),
      onRefresh: _loadAll,
      actions: [
        IconCircleButton(
          icon: CupertinoIcons.plus,
          semanticLabel: 'Add a piece to your wardrobe',
          onPressed: _addPiece,
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
            child: _Entrance(
              child: _WeatherHero(
                weather: weather,
                loading: _loadingWeather,
                error: _weatherError,
                location: weather?.cityName ?? _profile?['location'] ?? 'Your location',
                celsius: _celsius,
                onForecast: () => widget.onNavTap(NavTab.forecast),
                onRetry: _loadAll,
              ),
            ),
          ),
        ),
        if (rainy && _TodayMemory.rainDismissedFor != _todayKey)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
              child: _RainNotice(
                chance: weather.rainChance.round(),
                onDismiss: () => setState(() => _TodayMemory.rainDismissedFor = _todayKey),
              ),
            ),
          ),
        if (_weatherError == null) ...[
          SliverToBoxAdapter(
            child: SectionHeader(
              "Today's outfit",
              action: items.isNotEmpty && !_loadingRecommend ? 'Why this?' : null,
              onAction: _showReasoning,
            ),
          ),
          SliverToBoxAdapter(
            child: ChoiceRow(
              semanticLabel: 'Outfit style',
              options: Catalog.styles,
              value: _TodayMemory.style,
              onChanged: _setStyle,
            ),
          ),
          SliverToBoxAdapter(
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.base),
              switchInCurve: Motion.out,
              child: _loadingRecommend
                  ? const _OutfitSkeleton(key: ValueKey('loading'))
                  : _outfitError != null
                      ? Padding(
                          key: const ValueKey('error'),
                          padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
                          child: SurfaceCard(
                            child: ErrorState(
                              title: 'Outfit unavailable',
                              message: _outfitError!,
                              onRetry: _recommend,
                            ),
                          ),
                        )
                      : items.isEmpty
                          ? Padding(
                              key: const ValueKey('empty'),
                              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
                              child: SurfaceCard(
                                child: signedIn
                                    ? EmptyState(
                                        icon: CupertinoIcons.square_grid_2x2,
                                        title: 'Nothing to pick from yet',
                                        message: 'Add a few pieces and Clothesly will match them to the weather.',
                                        actionLabel: 'Add a piece',
                                        onAction: _addPiece,
                                        secondaryLabel: 'Open wardrobe',
                                        onSecondary: () => widget.onNavTap(NavTab.wardrobe),
                                      )
                                    : EmptyState(
                                        icon: CupertinoIcons.person_crop_circle,
                                        title: 'Sign in to get outfit picks',
                                        message: 'Outfits come from your own wardrobe, which needs an account to save.',
                                        actionLabel: 'Sign in',
                                        onAction: _promptSignIn,
                                      ),
                              ),
                            )
                          : Column(
                              key: ValueKey('${_TodayMemory.style}-${_TodayMemory.shuffle}-${items.length}'),
                              children: [
                                _OutfitRow(items: items),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
                                  child: AppButton(
                                    label: 'Show another outfit',
                                    icon: CupertinoIcons.shuffle,
                                    variant: ButtonVariant.secondary,
                                    height: 44,
                                    onPressed: _shuffle,
                                  ),
                                ),
                              ],
                            ),
            ),
          ),
        ],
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
      duration: Motion.of(context, Motion.entrance),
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
  final bool loading;
  final String? error;
  final String location;
  final bool celsius;
  final VoidCallback onForecast;
  final VoidCallback onRetry;

  const _WeatherHero({
    required this.weather,
    required this.loading,
    required this.error,
    required this.location,
    required this.celsius,
    required this.onForecast,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final w = error == null ? weather : null;
    final sky = error != null ? Sky.cloudy : Sky.of(w?.condition ?? 'clear');
    final fg = sky.fg;
    final today = (w?.daily.isNotEmpty ?? false) ? w!.daily.first : null;

    Widget body;
    if (error != null) {
      body = Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: Space.md),
            Icon(CupertinoIcons.wifi_exclamationmark, size: 28, color: fg),
            const SizedBox(height: Space.sm),
            Text('Weather unavailable', style: AppText.title3(color: fg)),
            const SizedBox(height: Space.xs),
            Text(error!, style: AppText.callout(color: fg)),
            const SizedBox(height: Space.lg),
            AppButton(label: 'Try again', variant: ButtonVariant.glass, height: 44, onPressed: onRetry),
          ],
        ),
      );
    } else if (w == null) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Semantics(label: 'Loading weather', child: CupertinoActivityIndicator(color: fg)),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            excludeSemantics: true,
            label: '${formatTemp(w.temp, useCelsius: celsius)}, ${w.condition}'
                '${today == null ? '' : ', high ${formatTemp(today.maxTemp, useCelsius: celsius)}, low ${formatTemp(today.minTemp, useCelsius: celsius)}'}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(formatTemp(w.temp, useCelsius: celsius), style: AppText.hero(color: fg)),
                Text(w.condition, style: AppText.title3(color: fg)),
                const SizedBox(height: Space.xxs),
                Text(
                  today == null
                      ? w.description
                      : 'H ${formatTemp(today.maxTemp, useCelsius: celsius)}   L ${formatTemp(today.minTemp, useCelsius: celsius)}',
                  style: AppText.callout(color: fg, weight: FontWeight.w500),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.lg),
          Glass(
            onDark: sky.dark,
            borderRadius: BorderRadius.circular(Radii.lg),
            shadow: false,
            child: Pressable(
              onTap: onForecast,
              semanticLabel: 'Rain chance ${w.rainChance.round()} percent. Open full forecast',
              scale: 0.98,
              focusRadius: BorderRadius.circular(Radii.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.drop, size: 16, color: fg),
                      const SizedBox(width: Space.xs + Space.xxs),
                      Text('Rain ${w.rainChance.round()}%', style: AppText.subhead(color: fg, weight: FontWeight.w600)),
                      const Spacer(),
                      Flexible(
                        child: Text('Full forecast',
                            style: AppText.subhead(color: fg, weight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: Space.xxs),
                      Icon(CupertinoIcons.chevron_right, size: 14, color: fg),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return AnimatedContainer(
      duration: Motion.of(context, Motion.slow),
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
            // Soft glyph bleeding off the corner gives the glass something to refract.
            Positioned(
              right: -28,
              top: -24,
              child: ExcludeSemantics(
                child: Icon(
                  error != null ? CupertinoIcons.cloud_fill : weatherIcon(w?.condition ?? 'clear'),
                  size: 190,
                  color: Colors.white.withValues(alpha: sky.dark ? 0.14 : 0.5),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(CupertinoIcons.location_fill, size: 14, color: fg),
                      const SizedBox(width: Space.xs + Space.xxs),
                      Expanded(
                        child: Text(location,
                            style: AppText.headline(color: fg), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  body,
                  if (error != null) const SizedBox(height: Space.sm),
                ],
              ),
            ),
          ],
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
                Text('Up to $chance% chance. Pack an umbrella.', style: AppText.footnote()),
              ],
            ),
          ),
          Pressable(
            onTap: onDismiss,
            semanticLabel: 'Dismiss rain notice',
            child: const SizedBox(
              width: 44,
              height: 44,
              child: Icon(CupertinoIcons.xmark, size: 15, color: AppColors.inkSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Outfit ───────────────────────────────────────────────────────────────────

/// Row height that grows with Dynamic Type so names never clip.
double _outfitRowHeight(BuildContext context) =>
    Space.lg + 196 + Space.sm + MediaQuery.textScalerOf(context).scale(15 * 1.35 + 13 * 1.35) + Space.xs;

class _OutfitRow extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  const _OutfitRow({required this.items});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _outfitRowHeight(context),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.md),
        itemBuilder: (_, i) {
          final item = items[i];
          return _OutfitCard(
            imageUrl: item['image_url'] as String?,
            name: (item['name'] ?? '').toString(),
            category: Catalog.typeOf(item),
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
    return Semantics(
      container: true,
      label: '$name, $category',
      excludeSemantics: true,
      child: SizedBox(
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
            Text(category, style: AppText.footnote(), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _OutfitSkeleton extends StatelessWidget {
  const _OutfitSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Picking an outfit',
      liveRegion: true,
      child: ExcludeSemantics(
        child: SizedBox(
          height: _outfitRowHeight(context),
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
        ),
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
            SkeletonBox(height: 14, width: 110, radius: Radii.xs),
            SizedBox(height: Space.xs + Space.xxs),
            SkeletonBox(height: 12, width: 64, radius: Radii.xs),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final d in daily)
            Expanded(
              child: Semantics(
                label: '${d.day}, ${d.condition}, high ${formatTemp(d.maxTemp, useCelsius: celsius)}, '
                    'low ${formatTemp(d.minTemp, useCelsius: celsius)}',
                excludeSemantics: true,
                child: Column(
                  children: [
                    Text(d.day,
                        style: AppText.footnote(weight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: Space.sm),
                    Icon(weatherIcon(d.condition), size: 26, color: weatherTint(d.condition)),
                    const SizedBox(height: Space.sm),
                    Text(formatTemp(d.maxTemp, useCelsius: celsius), style: AppText.numeric()),
                    Text(formatTemp(d.minTemp, useCelsius: celsius),
                        style: AppText.numeric(color: AppColors.inkSecondary, size: 15, weight: FontWeight.w500)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
