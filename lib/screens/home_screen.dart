import 'dart:math';

import 'package:flutter/cupertino.dart';

import '../services/ai_service.dart';
import '../services/catalog.dart';
import '../services/database_service.dart';
import '../services/location_service.dart';
import '../services/outfit_photos.dart';
import '../services/style_profile.dart';
import '../services/style_rules.dart';
import '../services/stylist.dart';
import '../services/wear_tips.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/clothesline.dart';
import '../widgets/foggy_window.dart';
import '../widgets/garment.dart';
import '../widgets/glass_controls.dart';
import '../widgets/hour_timeline.dart';
import '../widgets/links.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
import '../widgets/weather_tiles.dart';
import 'signin_screen.dart';
import 'style_setup_screen.dart';
import 'wardrobe_screen.dart' show showAddPieceSheet;

/// Choices that should survive switching tabs (the tab is rebuilt each time).
class _TodayMemory {
  static Occasion occasion = Occasion.everyday;
  static bool ideas = true; // looks to aim for, or only what's in the wardrobe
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
  final _stylist = Stylist();

  Map<String, dynamic>? _profile;
  WeatherData? _weather;
  String? _weatherError;
  bool _noPlace = false;
  StyleProfile? _style;
  final _owned = <String>{}; // ideas added to the wardrobe just now
  String? _addError;
  RecommendationResult? _recommendation;
  String? _outfitError;
  bool _loadingRecommend = true;
  int _hour = 0; // which stop on the timeline is shown; 0 is now
  int _front = 0; // which piece is in front on the line
  bool _onlyOutfit = false; // "Another outfit" found nothing different
  bool _turned = false; // and whether it shows its reason
  int _request = 0; // drops stale results when the style changes quickly

  bool get _celsius => _profile?['temp_unit'] != 'Fahrenheit';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll({bool refresh = false}) async {
    setState(() {
      _weatherError = null;
      _noPlace = false;
    });
    try {
      final profile = await _db.getProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _style = StyleProfile.fromRow(profile);
      });
      final weather = await _weatherService.getLocalWeather(profile?['location'] as String?, refresh: refresh);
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
        _noPlace = e is NoPlaceException;
        _weatherError = e is WeatherException ? e.message : "Couldn't load today's weather. Check your connection.";
      });
    }
  }

  Future<void> _useLocation() async {
    try {
      await LocationService.locate();
      if (mounted) await _loadAll(refresh: true);
    } on WeatherException catch (e) {
      if (mounted) setState(() => _weatherError = e.message);
    } catch (_) {
      if (mounted) setState(() => _weatherError = "Couldn't find your location. Set your city instead.");
    }
  }

  /// Picks an outfit; [another] looks past any that match the one on the line.
  Future<void> _recommend({bool another = false}) async {
    final weather = _weather;
    if (weather == null) return;
    final id = ++_request;
    setState(() {
      _loadingRecommend = true;
      _outfitError = _addError = null;
      _onlyOutfit = false;
    });
    try {
      final occasion = _TodayMemory.occasion;
      final sensitivity = (_profile?['temp_sensitivity'] as num?)?.toDouble() ?? 0.5;
      final photos = await PhotoLibrary.load();
      final wardrobe = _TodayMemory.ideas ? const <Map<String, dynamic>>[] : await _db.getClothes();
      Future<RecommendationResult> pick(int shuffle) async => _TodayMemory.ideas
          ? _stylist.suggest(
              weather: weather,
              occasion: occasion,
              style: _style,
              sensitivity: sensitivity,
              useCelsius: _celsius,
              shuffle: shuffle,
              photos: photos,
            )
          : await _aiService.predictClothes(
              weather: weather,
              wardrobe: wardrobe,
              style: occasion.style,
              sensitivity: sensitivity,
              useCelsius: _celsius,
              shuffle: shuffle,
              palette: Palette.of(_style),
              traditional: occasion.traditional,
            );
      final start = _TodayMemory.shuffle;
      final (:result, :shuffle) = await nextOutfit(pick, start, unlike: another ? _recommendation : null);
      if (!mounted || id != _request) return;
      _TodayMemory.shuffle = shuffle ?? start - 1; // the same number leaves the line hanging
      setState(() {
        _onlyOutfit = shuffle == null;
        _recommendation = result;
        _loadingRecommend = false;
      });
    } catch (_) {
      if (!mounted || id != _request) return;
      setState(() {
        _loadingRecommend = false;
        _outfitError = _TodayMemory.ideas
            ? "Couldn't put an outfit together. Try again."
            : "Couldn't load your wardrobe. Check your connection.";
      });
    }
  }

  void _showHour(int hour) {
    setState(() => _hour = hour);
    WindowWeather.show(_weather!.timeline[hour].condition);
  }

  void _dressFor(Occasion occasion) {
    _TodayMemory.occasion = occasion;
    _TodayMemory.shuffle = 0;
    _recommend();
  }

  void _pickFrom(bool ideas) {
    _TodayMemory.ideas = ideas;
    _TodayMemory.shuffle = 0;
    _recommend();
  }

  void _shuffle() {
    _TodayMemory.shuffle++;
    _recommend(another: true);
  }

  Future<void> _addPiece() async {
    if (!DatabaseService.isSignedIn) return _promptSignIn();
    final added = await showAddPieceSheet(context);
    if (added == true) _recommend();
  }

  /// Adds a suggested piece the person already has to their wardrobe.
  Future<void> _own(Map<String, dynamic> idea) async {
    if (!DatabaseService.isSignedIn) return _promptSignIn();
    final id = idea['id'] as String;
    if (_owned.contains(id)) return;
    setState(() {
      _owned.add(id);
      _addError = null;
    });
    try {
      await _db.addCloth(
        name: idea['name'] as String,
        category: idea['category'] as String,
        imageUrl: idea['image_url'] as String?,
        imageCredit: idea['image_credit'] as String?,
        imageSource: idea['image_source'] as String?,
        weatherTags: Catalog.weatherTagsFor(Catalog.typeOf(idea)),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _owned.remove(id);
        _addError = "Couldn't add “${idea['name']}” to your wardrobe. Check your connection and try again.";
      });
    }
  }

  Future<void> _setUpStyle() async {
    final saved = await Navigator.of(context).push<bool>(CupertinoPageRoute(builder: (_) => StyleSetupScreen(initial: _style)));
    if (saved == true) _loadAll();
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
      onRefresh: () => _loadAll(refresh: true),
      header: _weatherError != null
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Column(
                children: [
                  _DateRow(onAdd: _addPiece),
                  const SizedBox(height: Space.xxl),
                  SurfaceCard(
                    child: _noPlace
                        ? EmptyState(
                            icon: CupertinoIcons.location,
                            title: 'Where are you?',
                            message: _weatherError!,
                            actionLabel: 'Use my location',
                            onAction: _useLocation,
                            secondaryLabel: 'Set my city',
                            onSecondary: () => widget.onNavTap(NavTab.profile),
                          )
                        : ErrorState(title: 'Weather unavailable', message: _weatherError!, onRetry: _loadAll),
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
                  if (_style == null) ...[
                    _StyleInvite(onTap: _setUpStyle),
                    const SizedBox(height: Space.md),
                  ],
                  WhyTiles(weather: weather, feels: pick.feels ?? weather.temp, celsius: _celsius),
                  for (final item in pick.items)
                    if (item['image_credit'] != null && item['image_source'] != null)
                      CreditLink('${item['name']}: example photo by ${item['image_credit']}', url: item['image_source'] as String),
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
    final around = 472 + (MediaQuery.textScalerOf(context).scale(10) / 10 - 1) * 220;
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
        ChoiceRow(
          semanticLabel: 'Dress for',
          options: [for (final o in Occasion.values) o.label],
          value: _TodayMemory.occasion.label,
          onChanged: (label) => _dressFor(Occasion.values.firstWhere((o) => o.label == label)),
        ),
        const SizedBox(height: Space.md),
        _line(context, height),
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: hasOutfit ? 9 : 1,
                    child: Semantics(
                      label: 'Outfits from',
                      child: AppSegmented<bool>(
                        segments: const {true: 'Ideas', false: 'My clothes'},
                        value: _TodayMemory.ideas,
                        onChanged: _pickFrom,
                      ),
                    ),
                  ),
                  if (hasOutfit) ...[
                    const SizedBox(width: Space.sm),
                    Expanded(
                      flex: 8,
                      child: ValueListenableBuilder(
                        valueListenable: GarmentTint.known,
                        builder: (_, _, _) => _ShuffleButton(accent: _accent, onTap: _shuffle),
                      ),
                    ),
                  ],
                ],
              ),
              if (_onlyOutfit) ...[
                const SizedBox(height: Space.md),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _TodayMemory.ideas
                        ? 'That’s the only outfit for this weather and occasion.'
                        : 'That’s the only outfit your wardrobe makes for this. Add pieces for more.',
                    style: AppText.footnote(),
                  ),
                ),
              ],
              if (_addError != null) ...[
                const SizedBox(height: Space.md),
                FormMessage(_addError!),
              ],
              const SizedBox(height: Space.lg),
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
                  'Your wardrobe needs an account to save. Until then, Ideas works without one.',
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
      lineKey: items.isEmpty ? 'loading' : '${_TodayMemory.occasion}/${_TodayMemory.shuffle}/${items.map((e) => e['id']).join()}',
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
          // Only suggestions have an id of this kind; the rest is theirs already.
          onOwn: '${items[i]['id']}'.startsWith('idea-') ? () => _own(items[i]) : null,
          owned: _owned.contains(items[i]['id']),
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
  final VoidCallback? onOwn; // set for a suggestion that isn't in the wardrobe
  final bool owned;
  const _OutfitCard({
    required this.item,
    required this.reason,
    required this.turned,
    required this.onTap,
    this.onOwn,
    this.owned = false,
  });

  @override
  Widget build(BuildContext context) {
    final name = (item['name'] ?? '').toString();
    final type = Catalog.typeOf(item);
    final style = Catalog.normaliseStyle(Catalog.styleOf(item));
    final card = Pressable(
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
                              child: Text(
                                reason,
                                // The button takes a third of the label, so the words step down a size.
                                style: onOwn == null
                                    ? AppText.headline(color: AppColors.onLabel)
                                    : AppText.callout(color: AppColors.onLabel, weight: FontWeight.w500),
                              ),
                            ),
                          ),
                          if (onOwn != null)
                            const SizedBox(height: 44 + Space.xs) // the button lies over this
                          else ...[
                          const SizedBox(height: Space.sm),
                          Text(name, style: AppText.footnote(color: AppColors.onLabel, weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text(style.isEmpty || style == type ? type : '$type, $style',
                              style: AppText.footnote(color: AppColors.onLabelSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ],
                      ),
                    )
                  : GarmentCard(item: item, badge: const _WhyBadge()),
            ),
          );
        },
      ),
    );
    if (onOwn == null) return card;
    // Beside the card rather than in it, so each has its own tap and label.
    return Stack(
      fit: StackFit.expand,
      children: [
        card,
        if (turned)
          Positioned(
            left: Space.lg,
            right: Space.lg,
            bottom: Space.lg,
            child: Reveal(
              order: 3,
              child: AppButton(
                label: owned ? 'In your wardrobe' : 'I own this',
                onPressed: owned ? null : onOwn,
                variant: ButtonVariant.onLabel,
                height: 44,
              ),
            ),
          ),
      ],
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

/// Offered until there is a style: where one's own colours and fits come from.
class _StyleInvite extends StatelessWidget {
  final VoidCallback onTap;
  const _StyleInvite({required this.onTap});

  @override
  Widget build(BuildContext context) => SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Make it about you', style: AppText.headline()),
            const SizedBox(height: Space.xs),
            Text('Find the colors and fits that suit your face and body.', style: AppText.subhead()),
            const SizedBox(height: Space.lg),
            AppButton(label: 'Set up my style', variant: ButtonVariant.tinted, onPressed: onTap),
          ],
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
        glass: true,
        semanticLabel: 'Show another outfit',
        focusRadius: BorderRadius.circular(Radii.pill),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.xs, Space.xs),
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
              const SizedBox(width: Space.sm),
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
