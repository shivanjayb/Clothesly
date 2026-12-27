import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/catalog.dart';
import '../services/database_service.dart';
import '../services/outfit_catalog.dart';
import '../services/outfit_photos.dart';
import '../services/style_profile.dart';
import '../services/stylist.dart';
import '../services/traditions.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/controls.dart';
import '../widgets/garment.dart';
import '../widgets/garment3d.dart';
import '../widgets/links.dart';
import '../widgets/motion.dart';
import '../widgets/rail.dart';
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'piece_screen.dart' show BackOnTop, openSignIn;

typedef _Pieces = List<Map<String, dynamic>>;

/// "the Philippines" stands under P.
String _listed(String place) => place.replaceFirst('the ', '');

const _everywhere = ''; // what the place sheet answers for all of them

/// "Looks to try": the outfit collection, a card for each look.
class IdeasScreen extends StatefulWidget {
  final WeatherData weather;
  final Occasion occasion;
  final StyleProfile? style;
  final AboutYou? about;
  final double sensitivity;
  final bool useCelsius;
  const IdeasScreen({
    super.key, required this.weather, this.occasion = Occasion.everyday, this.style, this.about, this.sensitivity = 0.5, //
    this.useCelsius = true,
  });

  @override
  State<IdeasScreen> createState() => _IdeasScreenState();
}

class _IdeasScreenState extends State<IdeasScreen> {
  static const _home = 'At home';

  final _stylist = Stylist();
  late Occasion? _occasion = widget.occasion; // null is a day at home
  bool _today = true; // only what suits today's weather
  String? _place; // the tradition asked for
  OutfitPhotos _photos = PhotoLibrary.empty;
  List<CatalogLook>? _looks;
  bool _failed = false;
  final _worn = <String, _Pieces>{}; // dressed when a card first comes into view
  final _kept = _Kept();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      _photos = await PhotoLibrary.load();
      await OutfitCatalog.load();
      if (mounted) setState(_find);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _find() {
    _worn.clear();
    _looks = _stylist.browse(
      weather: widget.weather,
      occasion: _occasion,
      place: _place,
      today: _today,
      style: widget.style,
      about: widget.about,
      sensitivity: widget.sensitivity,
    );
  }

  _Pieces _dress(CatalogLook look) => _worn[look.id] ??= _stylist.wear(
        look,
        weather: widget.weather,
        occasion: _occasion,
        style: widget.style,
        about: widget.about,
        sensitivity: widget.sensitivity,
        photos: _photos,
      );

  void _dressFor(String label) => setState(() {
        _occasion = Occasion.values.where((o) => o.label == label).firstOrNull;
        if (_occasion?.traditional != true) _place = null;
        if (_looks != null) _find();
      });

  void _fit(bool today) => setState(() {
        _today = today;
        if (_looks != null) _find();
      });

  Future<void> _choosePlace() async {
    final here = widget.weather;
    final first = [
      for (final c in Tradition.choices(ethnicity: widget.about?.ethnicity, country: here.country, region: here.region)) c.tradition.place,
    ];
    final has = {for (final l in OutfitCatalog.current.looks) if (l.occasions.contains(_occasion)) ?l.place};
    final places = [...first.where(has.contains), ...(has.difference(first.toSet()).toList()..sort((a, b) => _listed(a).compareTo(_listed(b))))];
    final place = await showAppSheet<String>(context, builder: (_) => _PlaceSheet(places: places, value: _place));
    if (place == null || !mounted) return;
    setState(() {
      _place = place == _everywhere ? null : place;
      _find();
    });
  }

  void _open(CatalogLook look) => showAppSheet<void>(
        context,
        builder: (_) => _IdeaSheet(
          look: look,
          pieces: _dress(look),
          occasion: _occasion?.label ?? _home,
          range: _range(look),
          wind: widget.weather.windKmh ?? 6,
          kept: _kept,
        ),
      );

  /// "8° to 17°", or one side of it where the other has no end.
  String _range(CatalogLook look) {
    String t(int c) => formatTemp(c, useCelsius: widget.useCelsius);
    if (look.high >= 40) return 'For ${t(look.low)} and warmer';
    if (look.low <= -20) return 'For ${t(look.high)} and colder';
    return 'For ${t(look.low)} to ${t(look.high)}';
  }

  @override
  Widget build(BuildContext context) {
    final looks = _looks;
    final city = widget.weather.cityName.split(',').first;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Showroom(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.systemBars,
          child: BackOnTop(child: ContentWidth(
            child: CustomScrollView(
              clipBehavior: Clip.none,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: BackOnTop.room(context))),
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(Space.gutter, Space.xl, Space.gutter, Space.xl),
                    child: Heading('Looks to try', eyebrow: 'Ideas', text: 'Whole outfits to copy or borrow from.'),
                  ),
                ),
                SliverToBoxAdapter(
                  child: ChoiceRow(
                    semanticLabel: 'Dress for',
                    options: [for (final o in Occasion.values) o.label, _home],
                    value: _occasion?.label ?? _home,
                    onChanged: _dressFor,
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_occasion?.traditional ?? false) ...[
                          AppButton(
                            label: _place == null ? 'See one place’s dress' : 'Dress from $_place',
                            icon: CupertinoIcons.globe,
                            variant: ButtonVariant.secondary,
                            onPressed: looks == null ? null : _choosePlace,
                          ),
                          const SizedBox(height: Space.md),
                        ],
                        if (_place == null)
                          Semantics(
                            label: 'Weather',
                            child: AppSegmented<bool>(
                              segments: const {true: 'Right for today', false: 'Any weather'},
                              value: _today,
                              onChanged: _fit,
                            ),
                          ),
                        if (looks != null && looks.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: Space.lg),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                '${looks.length} ${looks.length == 1 ? 'look' : 'looks'}'
                                '${_place == null && _today ? ' for $city today' : ''}',
                                style: AppText.footnote(),
                              ),
                            ),
                          ),
                        const SizedBox(height: Space.md),
                      ],
                    ),
                  ),
                ),
                if (_failed)
                  _note(ErrorState(title: 'Looks unavailable', message: "Couldn't open the looks. Try again.", onRetry: _load))
                else if (looks == null)
                  _grid(4, (_, _) => const SkeletonBox(height: double.infinity, radius: Radii.lg))
                else if (looks.isEmpty)
                  _note(_today && _place == null
                      ? EmptyState(
                          icon: CupertinoIcons.thermometer,
                          title: 'Nothing for this weather',
                          message: 'None of these looks suits ${formatTemp(widget.weather.wearTemp, useCelsius: widget.useCelsius)} today.',
                          actionLabel: 'Show any weather',
                          onAction: () => _fit(false),
                        )
                      : EmptyState(
                          icon: CupertinoIcons.square_grid_2x2,
                          title: 'No looks here yet',
                          message: 'Try another occasion or place.',
                          actionLabel: _place == null ? null : 'Show every place',
                          onAction: () => setState(() {
                            _place = null;
                            _find();
                          }),
                        ))
                else
                  _grid(looks.length, (_, i) {
                    final look = looks[i];
                    final card = _IdeaCard(
                      key: ValueKey(look.id),
                      look: look,
                      pieces: _dress(look),
                      note: look.place ?? _range(look),
                      onTap: () => _open(look),
                    );
                    return i < 4 ? Reveal(key: ValueKey('$_occasion $_place $_today ${look.id}'), order: i, child: card) : card;
                  }),
                SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + Space.xxxl)),
              ],
            ),
          )),
        ),
      ),
    );
  }

  Widget _note(Widget child) => SliverToBoxAdapter(
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.gutter), child: SurfaceCard(child: child)),
      );

  Widget _grid(int count, Widget Function(BuildContext, int) card) => SliverLayoutBuilder(
        builder: (context, box) {
          final across = (box.crossAxisExtent / 220).floor().clamp(2, 3);
          final width = (box.crossAxisExtent - 2 * Space.gutter - (across - 1) * Space.md) / across;
          return SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: across,
                mainAxisSpacing: Space.md,
                crossAxisSpacing: Space.md,
                mainAxisExtent: width * 1.3 + MediaQuery.textScalerOf(context).scale(62) + Space.xxl,
              ),
              itemCount: count,
              itemBuilder: card,
            ),
          );
        },
      );
}

/// What was kept from this page, so a look opened again still says so. By name,
/// because the same look can come with other shoes for another occasion.
class _Kept {
  final saved = <String>{}, owned = <String>{};

  static String piece(Map<String, dynamic> p) => '${Catalog.typeOf(p)} ${p['name']}';
  static String look(CatalogLook look, _Pieces pieces) => [look.id, ...pieces.map(piece)].join(', ');
}

/// A name for a look, from its main piece: "Navy Oxford shirt with stone chinos".
String _nameOf(CatalogLook look, _Pieces pieces) {
  final body = [for (final p in pieces) if (Catalog.wornOrder(p) < 2) '${p['name']}'];
  final names = body.isEmpty ? ['${pieces.first['name']}'] : body;
  if (names.length < 2) return names.first;
  final second = names[1], proper = look.worn.any((g) => g.name == second); // "Punjabi salwar" keeps its capital
  return '${names[0]} with ${proper ? second : second[0].toLowerCase() + second.substring(1)}';
}

class _IdeaCard extends StatelessWidget {
  final CatalogLook look;
  final _Pieces pieces;
  final String note;
  final VoidCallback onTap;
  const _IdeaCard({super.key, required this.look, required this.pieces, required this.note, required this.onTap});

  /// The piece to see first in the picture: on the model, a coat hides the shirt.
  String get _title {
    final coat = LookPicture.onModel(pieces) ? pieces.where((p) => Catalog.typeOf(p) == 'Outerwear').firstOrNull : null;
    return '${(coat ?? pieces.first)['name']}';
  }

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        semanticLabel: '${_nameOf(look, pieces)}. $note',
        focusRadius: BorderRadius.circular(Radii.lg),
        child: Panel(
          padding: const EdgeInsets.all(Space.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(Space.md),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(Radii.lg - Space.sm),
                  ),
                  child: RepaintBoundary(child: LookPicture(items: pieces)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, Space.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_title,
                        style: AppText.callout(weight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                    Text(note, style: AppText.footnote(), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

/// A look on the model. One the model can't wear whole, such as a saree or a
/// skirt, hangs side by side instead of leaving it half dressed.
class LookPicture extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final ValueListenable<double>? turn;
  const LookPicture({super.key, required this.items, this.turn});

  static bool onModel(List<Map<String, dynamic>> items) {
    final worn = DressedModel.worn(items);
    return items.every((e) => Catalog.wornOrder(e) > 1 || worn.contains(e));
  }

  @override
  Widget build(BuildContext context) {
    if (onModel(items)) return DressedModel(items: items, turn: turn);
    final shown = items.take(4).toList();
    return LayoutBuilder(builder: (context, box) {
      // Side by side where there's room, else the main piece above the others.
      final beside = box.maxWidth > 1.3 * box.maxHeight;
      Widget one(Map<String, dynamic> item) {
        final name = '${item['name']}', type = Catalog.typeOf(item);
        // A picture on a hanger is too small to see on a little card.
        if (box.maxWidth > 260 || GarmentModel.of(name, type) != null) return GarmentView(item: item, turn: turn);
        return ClipRRect(
          borderRadius: BorderRadius.circular(Radii.sm),
          child: GarmentPicture(imageUrl: item['image_url'] as String?, name: name, type: type),
        );
      }

      Widget row(Iterable<Map<String, dynamic>> of) => Row(children: [for (final item in of) Expanded(child: one(item))]);
      if (beside || shown.length < 2) return row(shown);
      return Column(children: [
        Expanded(flex: 3, child: row(shown.take(1))),
        Expanded(flex: 2, child: row(shown.skip(1))),
      ]);
    });
  }
}

/// One look up close: turn it, keep it, or say which pieces are at home already.
class _IdeaSheet extends StatefulWidget {
  final CatalogLook look;
  final _Pieces pieces;
  final String occasion, range;
  final double wind;
  final _Kept kept;
  const _IdeaSheet({
    required this.look, required this.pieces, required this.occasion, required this.range, required this.wind, required this.kept, //
  });

  @override
  State<_IdeaSheet> createState() => _IdeaSheetState();
}

class _IdeaSheetState extends State<_IdeaSheet> with TickerProviderStateMixin {
  final _db = DatabaseService();
  late final _turn = TurnController(this);
  int _front = 0;
  bool _saving = false, _adding = false;
  String? _saveError, _addError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _turn.still = MediaQuery.maybeDisableAnimationsOf(context) == true;
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    String? error;
    try {
      final name = _nameOf(widget.look, widget.pieces);
      await _db.saveLook(
        name: name.length > 80 ? '${widget.pieces.first['name']}' : name,
        occasion: widget.occasion,
        pieces: widget.pieces,
      );
      widget.kept.saved.add(_Kept.look(widget.look, widget.pieces));
    } on NotSignedInException {
      if (mounted) openSignIn(Navigator.of(context));
    } catch (_) {
      error = "Couldn't save this look. Check your connection and try again.";
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saveError = error;
    });
  }

  Future<void> _own(Map<String, dynamic> piece) async {
    setState(() {
      _adding = true;
      _addError = null;
    });
    String? error;
    try {
      await _db.addCloth(
        name: piece['name'] as String,
        category: piece['category'] as String,
        imageUrl: piece['image_url'] as String?,
        imageCredit: piece['image_credit'] as String?,
        imageSource: piece['image_source'] as String?,
        weatherTags: Catalog.weatherTagsFor(Catalog.typeOf(piece)),
      );
      widget.kept.owned.add(_Kept.piece(piece));
    } on NotSignedInException {
      if (mounted) openSignIn(Navigator.of(context));
    } catch (_) {
      error = "Couldn't add “${piece['name']}” to your wardrobe. Check your connection and try again.";
    }
    if (!mounted) return;
    setState(() {
      _adding = false;
      _addError = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pieces = widget.pieces;
    final item = pieces[_front];
    final saved = widget.kept.saved.contains(_Kept.look(widget.look, pieces)), owned = widget.kept.owned.contains(_Kept.piece(item));
    final size = MediaQuery.sizeOf(context);
    final width = min(size.width * 0.5, 230.0);
    final onModel = LookPicture.onModel(pieces);
    final names = [for (final p in onModel ? DressedModel.worn(pieces) : pieces) '${p['name']}'].join(', ');
    Widget inset(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xxl), child: child);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            image: true,
            label: onModel ? 'A model wearing $names' : 'The pieces of this look: $names',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onHorizontalDragUpdate: (d) => _turn.drag(d.delta.dx),
              onHorizontalDragEnd: (d) => _turn.fling(d.primaryVelocity ?? 0),
              child: SizedBox(
                height: (size.height * 0.42).clamp(220.0, 460.0),
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xxl),
                  child: LookPicture(items: pieces, turn: _turn),
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.md),
          const Center(child: ExcludeSemantics(child: HintPill('Drag to turn', icon: CupertinoIcons.arrow_2_circlepath))),
          const SizedBox(height: Space.xxl),
          inset(Heading(
            _nameOf(widget.look, pieces),
            eyebrow: widget.look.place ?? widget.occasion,
            text: '${widget.range}.${widget.look.rain == 2 ? ' Keeps the rain off.' : ''}',
          )),
          const SizedBox(height: Space.xl),
          inset(AppButton(
            label: saved ? 'Saved' : 'Save look',
            icon: saved ? CupertinoIcons.check_mark : CupertinoIcons.heart,
            variant: saved ? ButtonVariant.done : ButtonVariant.primary,
            loading: _saving,
            onPressed: saved ? null : _save,
          )),
          if (_saveError != null) inset(Padding(padding: const EdgeInsets.only(top: Space.md), child: FormMessage(_saveError!))),
          const SizedBox(height: Space.xxl),
          Rail(
            lineKey: widget.look.id,
            count: pieces.length,
            height: width * 1.28,
            pieceWidth: width,
            wind: widget.wind,
            onFocus: (i) => setState(() {
              _front = i;
              _addError = null;
            }),
            builder: (_, i, turn, focused, bringForward) => Semantics(
              label: '${pieces[i]['name']}',
              image: true,
              button: !focused,
              onTap: focused ? null : bringForward,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                excludeFromSemantics: true,
                onTap: focused ? null : bringForward,
                child: GarmentView(item: pieces[i], turn: turn),
              ),
            ),
          ),
          const SizedBox(height: Space.lg),
          Center(child: PageDots(count: pieces.length, index: _front)),
          const SizedBox(height: Space.lg),
          inset(Center(child: Text('${item['name']}', style: AppText.title3(), textAlign: TextAlign.center))),
          const SizedBox(height: Space.md),
          inset(Center(
            child: AppButton(
              label: owned ? 'In your wardrobe' : 'I own this',
              icon: owned ? CupertinoIcons.check_mark : null,
              variant: owned ? ButtonVariant.done : ButtonVariant.tinted,
              loading: _adding,
              onPressed: owned ? null : () => _own(item),
              expand: false,
            ),
          )),
          if (_addError != null) inset(Padding(padding: const EdgeInsets.only(top: Space.md), child: FormMessage(_addError!))),
          for (final p in pieces)
            if (p['image_credit'] != null && p['image_source'] != null)
              inset(CreditLink('${p['name']}: example photo by ${p['image_credit']}', url: p['image_source'] as String)),
          const SizedBox(height: Space.sm),
        ],
      ),
    );
  }
}

/// Whose dress to look at. Resolves to a place, or [_everywhere].
class _PlaceSheet extends StatelessWidget {
  final List<String> places; // theirs and the local one first
  final String? value;
  const _PlaceSheet({required this.places, required this.value});

  @override
  Widget build(BuildContext context) => CustomScrollView(
        slivers: [
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(Space.xxl, Space.xl, Space.xxl, Space.lg),
            sliver: SliverToBoxAdapter(child: Heading('Dress from one place', eyebrow: 'Traditions')),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.sm), // in line with the heading
            sliver: SliverList.builder(
              itemCount: places.length + 1,
              itemBuilder: (context, i) {
                final place = i == 0 ? null : places[i - 1];
                return ListRow(
                  title: place == null ? 'Every place' : place[0].toUpperCase() + place.substring(1),
                  selected: place == value,
                  trailing: place == value ? const Icon(CupertinoIcons.check_mark, size: 18, color: AppColors.accent) : null,
                  onTap: () => Navigator.pop(context, place ?? _everywhere),
                );
              },
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: Space.lg)),
        ],
      );
}
