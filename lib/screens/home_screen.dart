import 'dart:math';

import 'package:flutter/cupertino.dart';

import '../services/ai_service.dart';
import '../services/catalog.dart';
import '../services/database_service.dart';
import '../services/wear_tips.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/clothesline.dart';
import '../widgets/foggy_window.dart';
import '../widgets/garment.dart';
import '../widgets/hour_timeline.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
import '../widgets/weather_tiles.dart';
import 'signin_screen.dart';
import 'wardrobe_screen.dart' show showAddPieceSheet;

/// Choices that should survive switching tabs (the tab is rebuilt each time).
class _TodayMemory {
  static String style = 'Casual';
  static int shuffle = 0;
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
  bool _loadingRecommend = true;
  int _hour = 0; // which stop on the timeline is shown; 0 is now
  int _front = 0; // which piece is in front on the line
  bool _turned = false; // and whether it shows its reason
  int _request = 0; // drops stale results when the style changes quickly

  bool get _celsius => _profile?['temp_unit'] != 'Fahrenheit';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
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
        _hour = 0;
      });
      WindowWeather.show(weather.condition);
      await _recommend();
    } catch (e) {
      if (!mounted) return;
      setState(() {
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

  void _showHour(int hour) {
    setState(() => _hour = hour);
    WindowWeather.show(_weather!.timeline[hour].condition);
  }

  Future<void> _pickStyle() async {
    final style = await showAppSheet<String>(context, builder: (_) => _StyleSheet(value: _TodayMemory.style));
    if (style == null || style == _TodayMemory.style || !mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final weather = _weather;
    final pick = _recommendation;
    final hasOutfit = pick != null && pick.items.isNotEmpty && _outfitError == null;

    return LargeTitlePage(
      title: 'Today',
      onRefresh: _loadAll,
      header: _weatherError != null
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Column(
                children: [
                  _DateRow(onAdd: _addPiece),
                  const SizedBox(height: Space.xxl),
                  SurfaceCard(
                    child: ErrorState(title: 'Weather unavailable', message: _weatherError!, onRetry: _loadAll),
                  ),
                ],
              ),
            )
          : _today(context),
      slivers: [
        if (_weatherError == null && weather != null && hasOutfit) ...[
          const SliverToBoxAdapter(child: SectionHeader('Why this outfit')),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(pick.reasoning, style: AppText.body()),
                  const SizedBox(height: Space.lg),
                  WhyTiles(weather: weather, feels: pick.feels ?? weather.temp, celsius: _celsius),
                ],
              ),
            ),
          ),
        ],
        if (_weatherError == null && (weather?.daily ?? const []).isNotEmpty) ...[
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

  /// The whole answer on one screen: the verdict, the outfit, the weather.
  Widget _today(BuildContext context) {
    final weather = _weather;
    final hasOutfit = _recommendation?.items.isNotEmpty ?? false;
    // The line gets whatever height the text around it leaves on this phone.
    final screen = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).top;
    final around = 416 + (MediaQuery.textScalerOf(context).scale(10) / 10 - 1) * 220;
    final height = (screen - navClearance(context) - around).clamp(screen < 600 ? 248.0 : 292.0, 460.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: _DateRow(onAdd: _addPiece),
        ),
        const SizedBox(height: Space.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: MediaQuery.textScalerOf(context).scale(74)),
            child: weather == null
                ? const SizedBox.shrink()
                : RevealWords(todayHeadline(weather), key: ValueKey(todayHeadline(weather)), style: AppText.display()),
          ),
        ),
        const SizedBox(height: Space.md),
        _line(context, height),
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            children: [
              if (hasOutfit || (_loadingRecommend && DatabaseService.isSignedIn)) ...[
                Row(
                  children: [
                    _StylePill(style: _TodayMemory.style, onTap: _pickStyle),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: ValueListenableBuilder(
                        valueListenable: GarmentTint.known,
                        builder: (_, _, _) => _ShuffleButton(accent: _accent, onTap: _shuffle),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.lg),
              ],
              if (weather != null)
                Reveal(order: 4, child: _Conditions(weather: weather, hour: _hour, onHour: _showHour, celsius: _celsius)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _line(BuildContext context, double height) {
    final items = _recommendation?.items ?? const <Map<String, dynamic>>[];
    final reasons = _recommendation?.reasons ?? const <String>[]; // an outfit on its way out keeps its own
    final wind = _weather?.windKmh ?? 6;
    final width = MediaQuery.sizeOf(context).width;
    final cardWidth = min((height - Clothesline.overhead) * 0.76, width * 0.62);

    if (_outfitError != null || (!_loadingRecommend && items.isEmpty)) {
      final (String title, String message, String action, VoidCallback onAction) = _outfitError != null
          ? ('Outfit unavailable', _outfitError!, 'Try again', _recommend)
          : DatabaseService.isSignedIn
              ? (
                  'Nothing on the line yet',
                  'Add a few pieces and Clothesly will match them to the weather.',
                  'Add a piece',
                  _addPiece,
                )
              : (
                  'Hang up your own clothes',
                  'Outfits come from your wardrobe, which needs an account to save.',
                  'Sign in',
                  _promptSignIn,
                );
      return Clothesline(
        lineKey: title,
        count: 1,
        height: max(height, 300),
        cardWidth: min(width - 2 * Space.xxxl, 296),
        wind: wind,
        builder: (_, _, _, _) => _NoteCard(title: title, message: message, action: action, onAction: onAction),
      );
    }

    return Clothesline(
      lineKey: items.isEmpty ? 'loading' : '${_TodayMemory.style}/${_TodayMemory.shuffle}/${items.map((e) => e['id']).join()}',
      count: items.isEmpty ? 3 : items.length,
      height: height,
      cardWidth: cardWidth,
      wind: wind,
      onFocus: (i) => setState(() {
        _front = i;
        _turned = false;
      }),
      builder: (_, i, focused, bringForward) {
        if (items.isEmpty) {
          return Semantics(
            label: i == 0 ? 'Picking an outfit' : null,
            liveRegion: i == 0,
            child: const SkeletonBox(height: double.infinity, radius: Radii.xl - Space.xs),
          );
        }
        return _OutfitCard(
          item: items[i],
          reason: reasons[i],
          turned: focused && _turned,
          onTap: focused ? () => setState(() => _turned = !_turned) : bringForward,
        );
      },
    );
  }

  /// The colour of the card in front, carried into the button below it.
  Color get _accent {
    final items = _recommendation?.items ?? const [];
    if (items.isEmpty) return AppColors.ink;
    final item = items[min(_front, items.length - 1)];
    return GarmentTint.of((item['name'] ?? '').toString(), Catalog.typeOf(item), item['image_url'] as String?);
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

class _DateRow extends StatelessWidget {
  final VoidCallback onAdd;
  const _DateRow({required this.onAdd});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(_dateLine(DateTime.now()), style: AppText.callout(weight: FontWeight.w500))),
          IconCircleButton(
            icon: CupertinoIcons.plus,
            semanticLabel: 'Add a piece to your wardrobe',
            onPressed: onAdd,
          ),
        ],
      );
}

// ─── Weather, under the line ──────────────────────────────────────────────────

class _Conditions extends StatelessWidget {
  final WeatherData weather;
  final int hour;
  final ValueChanged<int> onHour;
  final bool celsius;

  const _Conditions({required this.weather, required this.hour, required this.onHour, required this.celsius});

  @override
  Widget build(BuildContext context) {
    final at = weather.timeline[hour];
    final today = weather.daily.isEmpty ? null : weather.daily.first;
    String temp(double c) => formatTemp(c, useCelsius: celsius);
    final details = hour > 0
        ? 'Forecast for ${at.time}'
        : [
            if (today != null) 'H ${temp(today.maxTemp)}',
            if (today != null) 'L ${temp(today.minTemp)}',
            'Rain ${weather.rainChance.round()}%',
          ].join('  •  ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              flex: 0,
              child: CountTo(at.temp, from: at.temp - 9, format: temp, style: AppText.hero(size: 68)),
            ),
            const SizedBox(width: Space.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${weather.cityName.split(',').first} • ${at.condition}',
                      style: AppText.headline(), maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: Space.xxs),
                  Text(details, style: AppText.subhead()),
                ],
              ),
            ),
          ],
        ),
        if (weather.timeline.length > 1) ...[
          const SizedBox(height: Space.md),
          HourTimeline(labels: [for (final h in weather.timeline) h.time], value: hour, onChanged: onHour),
        ],
      ],
    );
  }
}

// ─── Outfit ───────────────────────────────────────────────────────────────────

/// A piece on the line. Tap the one in front and it turns over: the back is a
/// care label that says why it was picked.
class _OutfitCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final String reason;
  final bool turned;
  final VoidCallback onTap;
  const _OutfitCard({required this.item, required this.reason, required this.turned, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final name = (item['name'] ?? '').toString();
    final type = Catalog.typeOf(item);
    final style = Catalog.normaliseStyle(Catalog.styleOf(item));
    return Pressable(
      onTap: onTap,
      semanticLabel: turned ? '$name. $reason' : '$name, $type. Show why it was picked',
      focusRadius: BorderRadius.circular(Radii.xl - Space.xs),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: turned ? 1 : 0),
        duration: Motion.of(context, Motion.flip),
        curve: Motion.out,
        builder: (_, t, _) {
          final back = t > 0.5;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(pi * (back ? t - 1 : t)),
            child: SizedBox.expand(
              child: back
                  ? CareLabel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Why this one', style: AppText.footnote(color: AppColors.onLabelSecondary, weight: FontWeight.w600)),
                          const SizedBox(height: Space.sm),
                          Expanded(
                            child: SingleChildScrollView(
                              child: Text(reason, style: AppText.headline(color: AppColors.onLabel)),
                            ),
                          ),
                          const SizedBox(height: Space.sm),
                          Text(name, style: AppText.footnote(color: AppColors.onLabel, weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text(style.isEmpty || style == type ? type : '$type, $style',
                              style: AppText.footnote(color: AppColors.onLabelSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    )
                  : GarmentCard(item: item, badge: const _WhyBadge()),
            ),
          );
        },
      ),
    );
  }
}

class _WhyBadge extends StatelessWidget {
  const _WhyBadge();

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(left: Space.sm),
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs + Space.xxs),
        decoration: BoxDecoration(color: AppColors.onLabel, borderRadius: BorderRadius.circular(Radii.pill)),
        child: Text('Why?', style: AppText.footnote(color: AppColors.label, weight: FontWeight.w600)),
      );
}

/// A note pegged up where the outfit would hang.
class _NoteCard extends StatelessWidget {
  final String title;
  final String message;
  final String action;
  final VoidCallback onAction;
  const _NoteCard({required this.title, required this.message, required this.action, required this.onAction});

  @override
  Widget build(BuildContext context) => CareLabel(
        padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xxxl, Space.xxl, Space.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.title2(color: AppColors.onLabel)),
                    const SizedBox(height: Space.sm),
                    Text(message, style: AppText.callout(color: AppColors.onLabelSecondary)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.md),
            AppButton(label: action, onPressed: onAction, variant: ButtonVariant.onLabel, height: 48),
          ],
        ),
      );
}

class _StylePill extends StatelessWidget {
  final String style;
  final VoidCallback onTap;
  const _StylePill({required this.style, required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        semanticLabel: 'Style: $style. Change',
        focusRadius: BorderRadius.circular(Radii.pill),
        child: Glass(
          borderRadius: BorderRadius.circular(Radii.pill),
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(style, style: AppText.callout(weight: FontWeight.w600)),
                const SizedBox(width: Space.xs + Space.xxs),
                const Icon(CupertinoIcons.chevron_down, size: 13, color: AppColors.ink),
              ],
            ),
          ),
        ),
      );
}

/// Pulls the outfit off the line and hangs another. Its round end takes the
/// colour of the piece in front.
class _ShuffleButton extends StatefulWidget {
  final Color accent;
  final VoidCallback onTap;
  const _ShuffleButton({required this.accent, required this.onTap});

  @override
  State<_ShuffleButton> createState() => _ShuffleButtonState();
}

class _ShuffleButtonState extends State<_ShuffleButton> {
  int _turns = 0;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () {
          setState(() => _turns++);
          widget.onTap();
        },
        semanticLabel: 'Show another outfit',
        focusRadius: BorderRadius.circular(Radii.pill),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xs, Space.xs),
          decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(Radii.pill)),
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text('Another outfit', style: AppText.headline(color: AppColors.onInk)),
                ),
              ),
              AnimatedContainer(
                duration: Motion.of(context, Motion.base),
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: widget.accent, shape: BoxShape.circle),
                child: AnimatedRotation(
                  turns: _turns.toDouble(),
                  duration: Motion.of(context, Motion.slow),
                  curve: Motion.pop,
                  child: const Icon(CupertinoIcons.shuffle, size: 19, color: AppColors.onLabel),
                ),
              ),
            ],
          ),
        ),
      );
}

class _StyleSheet extends StatelessWidget {
  final String value;
  const _StyleSheet({required this.value});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.sm),
              child: Semantics(header: true, child: Text('What’s the day like?', style: AppText.title2())),
            ),
            for (final (i, style) in Catalog.styles.indexed)
              Reveal(
                order: i,
                rise: 10,
                child: ListRow(
                  title: style,
                  selected: style == value,
                  trailing: style == value
                      ? const Icon(CupertinoIcons.checkmark_alt, size: 20, color: AppColors.accent)
                      : null,
                  onTap: () => Navigator.pop(context, style),
                ),
              ),
          ],
        ),
      );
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
                    Icon(weatherIcon(d.condition), size: 26, color: AppColors.ink),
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
