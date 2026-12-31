import 'dart:math';

import 'package:flutter/cupertino.dart';

import '../services/ai_service.dart';
import '../services/catalog.dart';
import '../services/database_service.dart';
import '../services/location_service.dart';
import '../services/outfit_catalog.dart';
import '../services/outfit_photos.dart';
import '../services/style_profile.dart';
import '../services/style_rules.dart';
import '../services/stylist.dart';
import '../services/sync.dart';
import '../services/try_on.dart';
import '../services/wear_tips.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/controls.dart';
import '../widgets/garment.dart';
import '../widgets/garment3d.dart';
import '../widgets/hour_timeline.dart';
import '../widgets/keeps_up.dart';
import '../widgets/links.dart';
import '../widgets/motion.dart';
import '../widgets/rail.dart';
import '../widgets/showroom.dart';
import '../widgets/sync_line.dart';
import '../widgets/ui.dart';
import '../widgets/weather_tiles.dart';
import 'ideas_screen.dart';
import 'style_setup_screen.dart';
import 'wardrobe_screen.dart' show showAddPieceSheet;
import 'your_model_screen.dart';

/// Choices that should survive switching tabs (the tab is rebuilt each time),
/// but not someone else signing in or out.
class _TodayMemory {
  static String? _whose;
  static Occasion occasion = Occasion.everyday;
  static bool ideas = true; // looks to aim for, or only what's in the wardrobe
  static bool picked = false; // by them; until then their own clothes come first
  static int shuffle = 0;

  static void isFor(String? person) {
    if (person == _whose) return;
    _whose = person;
    occasion = Occasion.everyday;
    ideas = true;
    picked = false;
    shuffle = 0;
  }
}

class HomeScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  /// Opens Profile at the city, which is far down that page.
  final VoidCallback? onSetCity;

  const HomeScreen({super.key, required this.onNavTap, this.onSetCity});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin, KeepsUp {
  final _db = DatabaseService();
  final _weatherService = WeatherService();
  final _aiService = AIService();
  Stylist? _stylist;

  Map<String, dynamic>? _profile;
  WeatherData? _weather;
  String? _weatherError;
  bool _noPlace = false;
  StyleProfile? _style;
  AboutYou _about = const AboutYou();
  final _owned = <String>{}; // what the wardrobe holds, by type and name
  String? _addError;
  RecommendationResult? _recommendation;
  String? _outfitError;
  bool _loadingRecommend = true;
  int _hour = 0; // which stop on the timeline is shown; 0 is now
  late final _turn = TurnController(this); // which way the model faces
  final _piecesKey = GlobalKey();
  int _front = 0; // which piece is in front on the rail
  int? _show; // the piece asked for by tapping its name
  SavedLook? _saved; // this outfit, once it is kept
  bool _saving = false;
  String? _saveError;
  bool _onlyOutfit = false; // "Another outfit" found nothing different
  bool _decide = true; // the wardrobe may have changed: do their own clothes make an outfit now?
  int _request = 0; // drops stale results when the style changes quickly

  bool get _celsius => _profile?['temp_unit'] != 'Fahrenheit';

  @override
  void initState() {
    super.initState();
    _TodayMemory.isFor(DatabaseService.client.auth.currentUser?.id);
    _loadAll();
    Sync.changes.addListener(_follow);
  }

  /// A city typed in Profile is checked first, so it can be saved after they came here.
  Future<void> _follow() async {
    if (_weather == null && _weatherError == null) return; // still asking
    final before = _profile;
    final now = await _db.profileOnPhone().onError((_, _) => before);
    if (mounted && identical(before, _profile) && now != null && now['location'] != before?['location']) _loadAll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _turn.still = MediaQuery.maybeDisableAnimationsOf(context) == true;
  }

  @override
  void dispose() {
    Sync.changes.removeListener(_follow);
    _turn.dispose();
    super.dispose();
  }

  @override
  void loadAgain() => _loadAll();

  Future<void> _loadAll({bool refresh = false}) async {
    setState(() {
      _weatherError = null;
      _noPlace = false;
    });
    try {
      if (refresh) await _db.refresh();
      final profile = await _db.getProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _style = StyleProfile.fromRow(profile);
        _about = AboutYou.fromRow(profile);
      });
      final weather = await _weatherService.getLocalWeather(profile?['location'] as String?, refresh: refresh);
      if (!mounted) return;
      setState(() {
        _weather = weather;
        _hour = 0;
      });
      WindowWeather.show(weather.condition);
      keepUp(weather);
      _decide = true;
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

  Future<void> _editModel() async {
    final items = _recommendation?.items;
    final saved = await Navigator.of(context).push<bool>(CupertinoPageRoute(
      builder: (_) => YourModelScreen(items: items == null || DressedModel.worn(items).isEmpty ? null : items),
    ));
    if (saved == true && mounted) _loadAll();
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

  /// Picks an outfit; [another] looks past any that match the one shown.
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
      await OutfitCatalog.load();
      final recent = await RecentLooks.load();
      final stylist = _stylist ??= Stylist(recent: recent);
      final own = _decide && !_TodayMemory.picked;
      var wardrobe = const <Map<String, dynamic>>[];
      if (own || !_TodayMemory.ideas) {
        wardrobe = await _db.getClothes().onError((e, _) => own ? const [] : throw e!);
      }
      Future<RecommendationResult> fromWardrobe(int shuffle) => _aiService.predictClothes(
            weather: weather,
            wardrobe: wardrobe,
            style: occasion.style,
            occasion: occasion,
            body: _style?.body,
            sensitivity: sensitivity,
            useCelsius: _celsius,
            shuffle: shuffle,
            palette: Palette.of(_style),
            about: _about,
            traditional: occasion.traditional,
          );
      if (own) {
        // Their own clothes, as soon as they make a whole outfit.
        final ideas = !(await fromWardrobe(0)).whole;
        if (!mounted || id != _request) return;
        if (ideas != _TodayMemory.ideas) _TodayMemory.shuffle = 0;
        _TodayMemory.ideas = ideas;
        _decide = false;
      }
      Future<RecommendationResult> pick(int shuffle) async => _TodayMemory.ideas
          ? stylist.suggest(
              weather: weather,
              occasion: occasion,
              style: _style,
              about: _about,
              sensitivity: sensitivity,
              useCelsius: _celsius,
              shuffle: shuffle,
              photos: photos,
            )
          : await fromWardrobe(shuffle);
      final start = _TodayMemory.shuffle;
      final now = DateTime.now();
      final (:result, :shuffle) = await nextOutfit(pick, start,
          unlike: another ? _recommendation : null, seen: (r) => r.look != null && recent.today(r.look!, now));
      if (!mounted || id != _request) return;
      if (result.look case final look?) recent.saw(look, now);
      _TodayMemory.shuffle = shuffle ?? start - 1; // the same number leaves the rail as it is
      setState(() {
        _onlyOutfit = shuffle == null;
        _loadingRecommend = false;
        if (!_onlyOutfit) {
          if (SavedLook.wearing(result.items) != SavedLook.wearing(_recommendation?.items ?? const [])) _saved = null;
          _saveError = null;
          _show = null;
          _front = 0;
        }
        _recommendation = result;
      });
      _turn.turnTo(0);
      _findKept(result).ignore();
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

  /// Marks what was kept before, so the heart and "I own this" can't keep it twice.
  Future<void> _findKept(RecommendationResult outfit) async {
    final wearing = SavedLook.wearing(outfit.items);
    final (looks, clothes) = await (_db.getLooks(), _db.getClothes()).wait;
    if (!mounted || !identical(_recommendation, outfit)) return;
    setState(() {
      _owned.addAll(clothes.map((p) => SavedLook.wearing([p])));
      if (!_saving) _saved ??= looks.where((l) => SavedLook.wearing(l.pieces) == wearing).firstOrNull;
    });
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
    _TodayMemory.picked = true;
    _TodayMemory.shuffle = 0;
    _recommend();
  }

  void _shuffle() {
    _TodayMemory.shuffle++;
    _recommend(another: true);
  }

  Future<void> _addPiece() async {
    final added = await showAddPieceSheet(context);
    if (added != true || !mounted) return;
    _decide = true;
    _recommend();
  }

  /// Adds a suggested piece the person already has to their wardrobe.
  Future<void> _own(Map<String, dynamic> idea) async {
    final id = SavedLook.wearing([idea]);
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
        _addError = "Couldn't add “${idea['name']}” to your wardrobe. Please try again.";
      });
    }
  }

  /// Keeps this outfit in the saved looks, or lets it go again.
  Future<void> _toggleSaved() async {
    final outfit = _recommendation;
    if (_saving || outfit == null || outfit.items.isEmpty) return;
    final before = _saved;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    SavedLook? after;
    String? error;
    try {
      if (before == null) {
        final occasion = _TodayMemory.occasion.label;
        after = await _db.saveLook(name: SavedLook.nameFor(outfit.items) ?? '$occasion look', occasion: occasion, pieces: outfit.items);
      } else {
        await _db.deleteLook(before.id);
      }
    } catch (_) {
      after = before;
      error = before == null
          ? "Couldn't save this look. Please try again."
          : "Couldn't remove this look. Please try again.";
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (!identical(_recommendation, outfit)) return; // another outfit came in the meantime
      _saved = after;
      _saveError = error;
    });
  }

  void _showPiece(int i) {
    setState(() => _show = i);
    final pieces = _piecesKey.currentContext;
    if (pieces == null) return;
    Scrollable.ensureVisible(pieces, duration: Motion.of(context, Motion.slow), curve: Motion.out, alignment: 0.12);
  }

  Future<void> _setUpStyle() async {
    final saved = await Navigator.of(context).push<bool>(CupertinoPageRoute(builder: (_) => StyleSetupScreen(initial: _style)));
    if (saved == true) _loadAll();
  }

  void _openIdeas() => Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (_) => IdeasScreen(
          weather: _weather!,
          occasion: _TodayMemory.occasion,
          style: _style,
          about: _about,
          sensitivity: (_profile?['temp_sensitivity'] as num?)?.toDouble() ?? 0.5,
          useCelsius: _celsius,
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final weather = _weather;
    final pick = _recommendation;
    final hasOutfit = pick != null && pick.items.isNotEmpty && _outfitError == null;

    if (_weatherError != null) {
      return LargeTitlePage(
        title: 'Today',
        onRefresh: () => _loadAll(refresh: true),
        header: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            children: [
              _TopRow(onAdd: _addPiece),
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
                        onSecondary: widget.onSetCity ?? () => widget.onNavTap(NavTab.profile),
                      )
                    : ErrorState(title: 'Weather unavailable', message: _weatherError!, onRetry: _loadAll),
              ),
            ],
          ),
        ),
        slivers: const [],
      );
    }

    Widget inset(Widget child) =>
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.gutter), child: child));

    return LargeTitlePage(
      title: 'Today',
      bleedHeader: true,
      onRefresh: () => _loadAll(refresh: true),
      header: _stage(context),
      slivers: [
        if (weather != null)
          SliverToBoxAdapter(
            child: SavedForecastLine(
              weather,
              onRetry: () => _loadAll(refresh: true),
              padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.md),
            ),
          ),
        if (weather != null && weather.timeline.length > 1)
          inset(Padding(
            padding: const EdgeInsets.only(bottom: Space.xxl),
            child: HourTimeline(labels: [for (final h in weather.timeline) h.time], value: _hour, onChanged: _showHour),
          )),
        inset(ConstrainedBox(
          constraints: BoxConstraints(minHeight: MediaQuery.textScalerOf(context).scale(94)),
          child: weather == null
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('WEAR TODAY', style: AppText.eyebrow()),
                    const SizedBox(height: Space.xs + Space.xxs),
                    RevealWords(todayHeadline(weather), key: ValueKey(todayHeadline(weather)), style: AppText.title1()),
                  ],
                ),
        )),
        const SliverToBoxAdapter(child: SizedBox(height: Space.lg)),
        SliverToBoxAdapter(
          child: ChoiceRow(
            semanticLabel: 'Dress for',
            options: [for (final o in Occasion.values) o.label],
            value: _TodayMemory.occasion.label,
            onChanged: (label) => _dressFor(Occasion.values.firstWhere((o) => o.label == label)),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: Space.lg)),
        inset(_controls(hasOutfit)),
        if (weather != null && !_loadingRecommend && !hasOutfit)
          inset(Padding(padding: const EdgeInsets.only(top: Space.xl), child: _nothingYet())),
        if (weather != null && hasOutfit) ...[
          SliverToBoxAdapter(child: KeyedSubtree(key: _piecesKey, child: _pieces(context, pick))),
          if (pick.avoid.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionHeader('What to skip today')),
            inset(_SkipCard(pick.avoid)),
          ],
          const SliverToBoxAdapter(child: SectionHeader('Why this outfit')),
          inset(Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(pick.reasoning, style: AppText.body(color: AppColors.inkSecondary)),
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
          )),
          if (!kTryOnActive)
            inset(const Padding(padding: EdgeInsets.only(top: Space.xl), child: _TryOnRow())),
        ],
        if ((weather?.daily ?? const []).isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SectionHeader('Next few days', action: 'Forecast', onAction: () => widget.onNavTap(NavTab.forecast)),
          ),
          inset(_DaysCard(daily: weather!.daily, celsius: _celsius)),
        ],
      ],
    );
  }

  /// The room: the weather on the wall, and today's outfit on the model.
  Widget _stage(BuildContext context) {
    final media = MediaQuery.of(context);
    final weather = _weather;
    final items = _outfitError == null ? _recommendation?.items ?? const <Map<String, dynamic>>[] : const <Map<String, dynamic>>[];
    final large = media.textScaler.scale(10) > 13; // then the words need the wall to themselves
    final room = media.size.height - media.padding.top - navClearance(context);
    // A phone on its side is too low to put the model under the top row, so it
    // stands beside it.
    final wide = media.size.width > media.size.height && room < 420;
    // The tab bar is part of the padding here, so this ends just above it.
    final low = media.size.height - media.padding.vertical - 2 * Space.md;
    final model = wide ? max(150.0, low) : (room * 0.74).clamp(300.0, 520.0);
    // On a short screen the wall has room for the weather, and the pieces go under it.
    final short = wide || model + Space.lg < media.textScaler.scale(214) + max(3, items.length) * (media.size.width < 360 ? 60 : 44);
    final conditions = weather == null ? null : _Conditions(weather: weather, hour: _hour, celsius: _celsius, wide: wide);
    final pieces = _WearList(items: items, loading: _loadingRecommend, onTap: _showPiece);
    Widget words({required bool above, required bool below}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (above) ?conditions,
            if (above && below && conditions != null) const SizedBox(height: Space.md),
            if (below) pieces,
          ],
        );
    final dressed = _Model(items: items, turn: _turn, height: model, onEdit: _editModel);

    return Column(
      children: [
        RoomStage(
          height: media.padding.top + Space.md + (wide ? 0 : 44 + Space.sm) + model + Space.lg + Space.lg,
          child: Padding(
            padding: EdgeInsets.fromLTRB(Space.gutter, media.padding.top + Space.md, Space.gutter, Space.lg),
            child: wide ? LayoutBuilder(
              builder: (context, box) {
                final width = max(232.0, box.maxWidth * 0.4), right = 44 + Space.md; // clear of the plus button
                return Stack(
                  children: [
                    Positioned(right: right, top: 0, height: model, width: width, child: dressed),
                    _TopRow(onAdd: _addPiece),
                    if (!large)
                      Positioned(left: 0, right: right + width, top: 44 + Space.sm, child: words(above: true, below: false)),
                  ],
                );
              },
            ) : Column(
              children: [
                _TopRow(onAdd: _addPiece),
                const SizedBox(height: Space.sm),
                Expanded(
                  child: large
                      ? dressed
                      : LayoutBuilder(
                          builder: (context, box) => Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                right: -Space.lg,
                                top: 0,
                                bottom: 0,
                                width: min(box.maxWidth * 0.62, model * 0.6),
                                child: dressed,
                              ),
                              Positioned(left: 0, top: Space.lg, width: box.maxWidth * 0.47, child: words(above: true, below: !short)),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
        if (large || short)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.xl),
            child: Align(alignment: Alignment.centerLeft, child: words(above: large, below: true)),
          ),
      ],
    );
  }

  Widget _controls(bool hasOutfit) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: 'Outfits from',
            child: AppSegmented<bool>(
              segments: const {true: 'Ideas', false: 'My clothes'},
              value: _TodayMemory.ideas,
              onChanged: _pickFrom,
            ),
          ),
          if (hasOutfit) ...[
            const SizedBox(height: Space.md),
            Row(
              children: [
                Expanded(child: _ShuffleButton(onTap: _shuffle)),
                const SizedBox(width: Space.md),
                IconCircleButton(
                  icon: _saved != null ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                  semanticLabel: _saved != null ? 'Remove from saved looks' : 'Save this look',
                  selected: _saved != null,
                  size: 52,
                  onPressed: _toggleSaved,
                ),
              ],
            ),
          ],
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
          if (_saveError != null) ...[
            const SizedBox(height: Space.md),
            FormMessage(_saveError!),
          ],
          if (_weather != null) ...[
            const SizedBox(height: Space.md),
            AppButton(
              label: 'More looks to try',
              icon: CupertinoIcons.square_grid_2x2,
              variant: ButtonVariant.secondary,
              onPressed: _openIdeas,
            ),
          ],
        ],
      );

  Widget _nothingYet() => SurfaceCard(
        child: _outfitError != null
            ? ErrorState(title: 'Outfit unavailable', message: _outfitError!, onRetry: _recommend)
            : EmptyState(
                icon: CupertinoIcons.square_grid_2x2,
                title: 'Your rail is empty',
                message: 'Add a few pieces and Clothesly will match them to the weather.',
                actionLabel: 'Add a piece',
                onAction: _addPiece,
              ),
      );

  /// The outfit again, a piece at a time: what it is and why it was picked.
  Widget _pieces(BuildContext context, RecommendationResult pick) {
    final items = pick.items;
    final front = min(_front, items.length - 1);
    final item = items[front];
    final name = '${item['name']}';
    final idea = '${item['id']}'.startsWith('idea-'); // the rest is theirs already
    final owned = _owned.contains(SavedLook.wearing([item]));
    final width = MediaQuery.sizeOf(context).width;
    final piece = min(width * 0.66, 300.0);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xxxl + Space.sm, Space.gutter, Space.lg),
          child: Heading('Piece by piece', eyebrow: items.length == 1 ? '1 piece' : '${items.length} pieces', centered: true, style: AppText.title2()),
        ),
        Rail(
          lineKey: '${_TodayMemory.occasion}/${_TodayMemory.shuffle}/${items.map((e) => e['id']).join()}',
          count: items.length,
          height: piece * 1.28,
          pieceWidth: piece,
          wind: _weather?.windKmh ?? 6,
          show: _show,
          onFocus: (i) => setState(() => _front = _show = i),
          builder: (_, i, turn, focused, bringForward) => Semantics(
            label: '${items[i]['name']}',
            image: true,
            button: !focused,
            onTap: focused ? null : bringForward,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              excludeFromSemantics: true,
              onTap: focused ? null : bringForward,
              child: GarmentView(item: items[i], turn: turn),
            ),
          ),
        ),
        const SizedBox(height: Space.lg),
        PageDots(count: items.length, index: front),
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter + Space.sm),
          child: AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            switchInCurve: Motion.out,
            child: Column(
              key: ValueKey(item['id']),
              children: [
                Text(name, style: AppText.title2(), textAlign: TextAlign.center),
                const SizedBox(height: Space.xs + Space.xxs),
                Text(pick.reasons[front], style: AppText.callout(color: AppColors.inkSecondary), textAlign: TextAlign.center),
                if (idea) ...[
                  const SizedBox(height: Space.lg),
                  AppButton(
                    label: owned ? 'In your wardrobe' : 'I own this',
                    icon: owned ? CupertinoIcons.check_mark : null,
                    onPressed: owned ? null : () => _own(item),
                    variant: owned ? ButtonVariant.done : ButtonVariant.secondary,
                    expand: false,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_addError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
            child: FormMessage(_addError!),
          ),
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
  return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}';
}

class _TopRow extends StatelessWidget {
  final VoidCallback onAdd;
  const _TopRow({required this.onAdd});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Semantics(label: 'Clothesly', excludeSemantics: true, child: Text('CLOTHESLY', style: AppText.wordmark())),
              ),
            ),
            const SizedBox(width: Space.md),
            IconCircleButton(icon: CupertinoIcons.plus, semanticLabel: 'Add a piece to your wardrobe', onPressed: onAdd),
          ],
        ),
      );
}

// ─── On the wall ──────────────────────────────────────────────────────────────

class _Conditions extends StatelessWidget {
  final WeatherData weather;
  final int hour;
  final bool celsius;
  final bool wide; // on a phone on its side: beside each other, not in a column
  const _Conditions({required this.weather, required this.hour, required this.celsius, this.wide = false});

  @override
  Widget build(BuildContext context) {
    final at = weather.timeline[hour];
    final today = weather.daily.isEmpty ? null : weather.daily.first;
    String temp(double c) => formatTemp(c, useCelsius: celsius);

    final now = [
      Text(_dateLine(weather.today), style: AppText.footnote(color: AppColors.accent, weight: FontWeight.w700)),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: CountTo(at.temp, from: at.temp - 9, format: temp, style: AppText.hero(size: 76)),
      ),
      Text(at.condition, style: AppText.headline(), maxLines: 2, overflow: TextOverflow.ellipsis),
    ];
    final rest = [
      Text(weather.cityName.split(',').first, style: AppText.subhead(), maxLines: 1, overflow: TextOverflow.ellipsis),
      Text(
        hour > 0
            ? 'Forecast for ${at.time}'
            : [
                if (today != null) 'H ${temp(today.maxTemp)}  L ${temp(today.minTemp)}',
                '${weather.falling.name} ${weather.falling.chance}%',
              ].join('\n'),
        style: AppText.subhead(),
      ),
    ];
    Widget column(List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    return wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [Flexible(flex: 3, child: column(now)), const SizedBox(width: Space.xl), Flexible(flex: 2, child: column(rest))],
          )
        : column([...now, const SizedBox(height: Space.xxs), ...rest]);
  }
}

/// The outfit in words, beside the model. A name goes to its piece on the rail.
class _WearList extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final bool loading;
  final ValueChanged<int> onTap;
  const _WearList({required this.items, required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      if (!loading) return const SizedBox.shrink();
      return Semantics(
        label: 'Picking an outfit',
        liveRegion: true,
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(height: 18, width: 128),
            SizedBox(height: Space.lg),
            SkeletonBox(height: 18, width: 104),
            SizedBox(height: Space.lg),
            SkeletonBox(height: 18, width: 118),
          ],
        ),
      );
    }
    return ValueListenableBuilder(
      valueListenable: GarmentTint.known,
      builder: (context, _, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, item) in items.indexed)
            Reveal(
              key: ValueKey(item['id']),
              order: i,
              child: Pressable(
                onTap: () => onTap(i),
                semanticLabel: '${item['name']}. See why it was picked',
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: GarmentTint.of('${item['name']}', Catalog.typeOf(item), item['image_url'] as String?),
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.surface, width: 1.5),
                          boxShadow: Shadows.card,
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Text('${item['name']}',
                            style: AppText.callout(weight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Today's outfit on the model. Drag to turn it.
class _Model extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final TurnController turn;
  final double height;
  final VoidCallback onEdit;
  const _Model({required this.items, required this.turn, required this.height, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    final worn = LookPicture.onModel(items) ? DressedModel.worn(items) : items;
    return Semantics(
      label: worn.isEmpty
          ? 'A plain model'
          : LookPicture.onModel(items)
              ? 'A model wearing ${worn.map((e) => e['name']).join(', ')}'
              : 'The outfit: ${items.map((e) => e['name']).join(', ')}',
      image: true,
      increasedValue: worn.isEmpty ? null : 'Turned right',
      decreasedValue: worn.isEmpty ? null : 'Turned left',
      value: worn.isEmpty ? null : 'Facing you',
      onIncrease: worn.isEmpty ? null : () => turn.turnTo(turn.value + pi / 2),
      onDecrease: worn.isEmpty ? null : () => turn.turnTo(turn.value - pi / 2),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragUpdate: (d) => turn.drag(d.delta.dx),
        onHorizontalDragEnd: (d) => turn.fling(d.primaryVelocity ?? 0),
        // The buttons take what they need, so large text stays clear of the shoes.
        child: Column(
          children: [
            Expanded(
              // The old outfit stays under the new one while it appears, so the
              // model itself never fades.
              child: AnimatedSwitcher(
                duration: Motion.of(context, Motion.entrance),
                switchInCurve: Motion.out,
                switchOutCurve: const Interval(0, 0.01),
                layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
                child: LookPicture(
                  key: ValueKey(items.map((e) => e['id']).join()),
                  items: items,
                  turn: turn,
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (worn.isNotEmpty)
                  const Flexible(
                    child: ExcludeSemantics(child: HintPill('Drag to turn', icon: CupertinoIcons.arrow_2_circlepath)),
                  ),
                const SizedBox(width: Space.sm),
                IconCircleButton(icon: CupertinoIcons.person, semanticLabel: 'Change your model', onPressed: onEdit),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Below the room ───────────────────────────────────────────────────────────

class _SkipCard extends StatelessWidget {
  final List<({String what, String why})> avoid;
  const _SkipCard(this.avoid);

  @override
  Widget build(BuildContext context) => SurfaceCard(
        child: Column(
          children: [
            for (final (i, skip) in avoid.indexed) ...[
              if (i > 0) const SizedBox(height: Space.lg),
              MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const IconTile(CupertinoIcons.xmark, color: AppColors.accent),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(skip.what, style: AppText.headline()),
                          const SizedBox(height: Space.xxs),
                          Text(skip.why, style: AppText.subhead()),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
}

/// Trying clothes on a photo of yourself. Built in, but switched off: see
/// `kTryOnActive`.
class _TryOnRow extends StatelessWidget {
  const _TryOnRow();

  @override
  Widget build(BuildContext context) => SurfaceCard(
        child: Semantics(
          enabled: false,
          container: true,
          child: Row(
            children: [
              const IconTile(CupertinoIcons.cube_box, color: AppColors.inkSecondary),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Try it on yourself', style: AppText.headline()),
                    const SizedBox(height: Space.xxs),
                    Text('3D try-on is off for now. The model above shows the outfit.', style: AppText.subhead()),
                  ],
                ),
              ),
            ],
          ),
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

/// The page's black pill: wheels this outfit off and another in.
class _ShuffleButton extends StatefulWidget {
  final VoidCallback onTap;
  const _ShuffleButton({required this.onTap});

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
          padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
          decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(Radii.pill)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedRotation(
                turns: _turns.toDouble(),
                duration: Motion.of(context, Motion.slow),
                curve: Motion.pop,
                child: const Icon(CupertinoIcons.shuffle, size: 18, color: AppColors.onInk),
              ),
              const SizedBox(width: Space.sm),
              Flexible(child: Text('Another outfit', style: AppText.headline(color: AppColors.onInk))),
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
