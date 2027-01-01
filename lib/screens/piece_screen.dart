import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SliverConstraints, SliverGridLayout;
import 'package:flutter/services.dart';

import '../services/catalog.dart';
import '../services/color_harmony.dart';
import '../services/database_service.dart';
import '../services/outfit_photos.dart';
import '../services/own_photos.dart';
import '../services/photo_analysis.dart' show PhotoProblem;
import '../services/sync.dart';
import '../theme/app_theme.dart';
import '../widgets/controls.dart';
import '../widgets/garment.dart';
import '../widgets/garment3d.dart';
import '../widgets/links.dart';
import '../widgets/photo_picker.dart';
import '../widgets/rail.dart' show RailPainter;
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'signin_screen.dart';

// ─── The wardrobe's pieces ────────────────────────────────────────────────────

/// The pieces someone owns, shared by the walls, a rail and a piece's own page,
/// so a change on one shows on all. Follows the phone's copy, which also changes
/// when the account had something else, or refused something.
class Closet extends ChangeNotifier {
  Closet() {
    Sync.changes.addListener(_follow);
  }

  final _db = DatabaseService();
  final _hearts = <String, bool>{}; // tapped, not saved yet
  List<Map<String, dynamic>> pieces = [];
  bool loading = true;
  String? loadError;
  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    Sync.changes.removeListener(_follow);
    super.dispose();
  }

  void _changed() {
    if (!_gone) notifyListeners();
  }

  Future<void> _follow() async {
    if (loading) return; // [load] shows them
    if (loadError != null) return load(); // it may be there now
    final now = await _db.clothesOnPhone();
    if (!_gone) _show(now);
  }

  void _show(List<Map<String, dynamic>> now) {
    pieces = now;
    for (final p in pieces) {
      if (_hearts[p['id']] case final heart?) p['favorite'] = heart;
    }
    _changed();
  }

  /// Shows the phone's copy at once; [fresh] waits for the account's.
  Future<void> load({bool fresh = false}) async {
    try {
      final now = await _db.getClothes(fresh: fresh);
      loadError = null;
      loading = false;
      return _show(now);
    } catch (_) {
      loadError = "Couldn't load your wardrobe. Check your connection.";
    }
    loading = false;
    _changed();
  }

  /// Types actually present, in catalogue order.
  List<String> get types {
    final present = pieces.map(Catalog.typeOf).where((t) => t.isNotEmpty).toSet();
    return [...Catalog.types.where(present.contains), ...present.where((t) => !Catalog.types.contains(t))];
  }

  List<Map<String, dynamic>> ofType(String type) => pieces.where((p) => Catalog.typeOf(p) == type).toList();

  List<Map<String, dynamic>> get favorites => pieces.where(isFavorite).toList();

  Map<String, dynamic>? byId(Object? id) => pieces.where((p) => p['id'] == id).firstOrNull;

  static bool isFavorite(Map<String, dynamic> item) => item['favorite'] == true;

  /// Shows the change at once. Throws, with the heart back as it was, when it
  /// couldn't be saved.
  Future<void> toggleFavorite(Map<String, dynamic> item) async {
    final id = item['id'] as String;
    void show(bool on) {
      (byId(id) ?? item)['favorite'] = on;
      _changed();
    }

    var saved = isFavorite(byId(id) ?? item); // the page may still show an older copy
    final busy = _hearts.containsKey(id);
    _hearts[id] = !saved;
    show(!saved);
    if (busy) return; // the save under way sends the last tap too
    try {
      while (_hearts[id] != saved) {
        final want = _hearts[id]!;
        await _db.setFavorite(id, want);
        saved = want;
      }
      _hearts.remove(id);
    } catch (_) {
      _hearts.remove(id);
      show(saved);
      rethrow;
    }
  }

  /// Takes the piece away at once, offers Undo, and puts it back if that failed.
  Future<void> remove(Map<String, dynamic> item, ScaffoldMessengerState messenger) async {
    final at = pieces.indexWhere((p) => p['id'] == item['id']);
    if (at < 0) return;
    pieces.removeAt(at);
    _changed();
    try {
      await _db.deleteCloth(item['id'] as String);
    } catch (e) {
      if (byId(item['id']) == null) pieces.insert(at.clamp(0, pieces.length), item);
      _changed();
      toast(messenger, saveProblem("Couldn't remove “${item['name']}”."));
      return;
    }
    toast(
      messenger,
      'Removed “${item['name']}”',
      action: SnackBarAction(label: 'Undo', onPressed: () => _restore(item, messenger)),
    ).then((why) async {
      // Only once Undo is gone; until then the piece may still need its photo.
      if (why != SnackBarClosedReason.action) await OwnPhotos.delete(item['image_url'] as String?);
    }).ignore();
  }

  Future<void> _restore(Map<String, dynamic> item, ScaffoldMessengerState messenger) async {
    try {
      await _db.addCloth(
        name: item['name'] as String,
        category: item['category'] as String,
        imageUrl: item['image_url'] as String?,
        imageCredit: item['image_credit'] as String?,
        imageSource: item['image_source'] as String?,
        weatherTags: List<String>.from(item['weather_tags'] ?? const <String>[]),
        favorite: isFavorite(item),
      );
      await load();
    } catch (e) {
      toast(messenger, saveProblem("Couldn't restore “${item['name']}”."));
    }
  }
}

/// A short message at the bottom. Completes when it is gone.
Future<SnackBarClosedReason> toast(ScaffoldMessengerState messenger, String message, {SnackBarAction? action}) {
  messenger.hideCurrentSnackBar();
  return messenger
      .showSnackBar(SnackBar(
        content: Text(message),
        action: action,
        persist: false,
        duration: Duration(seconds: action == null ? 4 : 8), // time to reach the button
      ))
      .closed;
}

/// Saving works offline, so this is never about the connection.
String saveProblem(String what) => '$what Please try again.';

void openSignIn(NavigatorState navigator) =>
    navigator.push(CupertinoPageRoute<void>(builder: (_) => const SignInScreen()));

/// The heart of one piece.
class HeartButton extends StatelessWidget {
  final Closet closet;
  final Map<String, dynamic> item;
  final double size;
  const HeartButton({super.key, required this.closet, required this.item, this.size = 44});

  Future<void> _toggle(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await closet.toggleFavorite(item);
    } catch (e) {
      toast(messenger, saveProblem("Couldn't save your favorite."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = Closet.isFavorite(item);
    return IconCircleButton(
      icon: on ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
      selected: on,
      size: size,
      semanticLabel: 'Favorite ${item['name']}',
      onPressed: () => _toggle(context),
    );
  }
}

/// Closes this page because what it showed is gone, wherever it is in the stack.
void leavePage(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final navigator = Navigator.of(context);
  route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
}

// ─── Words and colours of a piece ─────────────────────────────────────────────

String styleNameOf(Map<String, dynamic> item) => Catalog.normaliseStyle(Catalog.styleOf(item));

/// "Pants, Casual", for screen readers.
String kindOf(Map<String, dynamic> item) {
  final type = Catalog.typeOf(item), style = styleNameOf(item);
  return style.isEmpty || style == type ? type : '$type, $style';
}

/// "Cold or rainy days"; null when the piece says nothing about weather.
String? weatherOf(Map<String, dynamic> item) {
  final tags = List<String>.from(item['weather_tags'] ?? const <String>[]).where((t) => t.isNotEmpty).toList();
  if (tags.isEmpty) return null;
  if (tags.contains('any')) return 'Any weather';
  final words = tags.join(' or ');
  return '${words[0].toUpperCase()}${words.substring(1)} days';
}

/// The colour a piece says it has. Null when its name doesn't tell: the app
/// never guesses one.
({String name, Color color})? colourOf(Map<String, dynamic> item) {
  final swatch = swatchIn('${item['name'] ?? ''}');
  if (swatch == null) return null;
  final name = swatch.name == 'grey' ? 'gray' : swatch.name;
  return (name: name[0].toUpperCase() + name.substring(1), color: swatch.color);
}

enum _Part { top, bottom, whole, layer, shoes, extra }

_Part _partOf(Map<String, dynamic> item) => switch (Catalog.typeOf(item)) {
      'Top' || 'T-shirt' || 'Hoodie' => _Part.top,
      'Pants' || 'Jeans' => _Part.bottom,
      'Dress' || 'Traditional' => _Part.whole,
      'Outerwear' => _Part.layer,
      'Shoes' => _Part.shoes,
      _ => _Part.extra,
    };

/// Pieces from [owned] to wear with [item]: another part of the outfit, in a
/// different color that goes with it by the same rules as Today.
List<Map<String, dynamic>> pairsWith(Map<String, dynamic> item, List<Map<String, dynamic>> owned) {
  final mine = swatchIn('${item['name'] ?? ''}');
  if (mine == null) return const [];
  final part = _partOf(item), style = styleNameOf(item);

  double score(Map<String, dynamic> other) {
    final p = _partOf(other), theirs = swatchIn('${other['name'] ?? ''}');
    if (theirs == null || p == part || theirs.name == mine.name) return 0;
    if ({p, part}.contains(_Part.whole) && ({p, part}.contains(_Part.top) || {p, part}.contains(_Part.bottom))) return 0;
    final styles = {style, styleNameOf(other)};
    if (styles.containsAll(const ['Formal', 'Sporty'])) return 0;
    final colors = Harmony.of([mine, theirs]).score;
    if (colors < 0.7) return 0;
    return colors + (styles.length == 1 ? 0.4 : 0) + (Closet.isFavorite(other) ? 0.2 : 0);
  }

  final scored = [for (final o in owned) if (o['id'] != item['id']) (o, score(o))].where((s) => s.$2 > 0).toList()
    ..sort((a, b) => b.$2.compareTo(a.$2));
  final perType = <String, int>{};
  return [
    for (final (o, _) in scored)
      if ((perType[Catalog.typeOf(o)] = (perType[Catalog.typeOf(o)] ?? 0) + 1) <= 2) o,
  ].take(8).toList();
}

// ─── Shared by the wardrobe's pages ───────────────────────────────────────────

/// Back, a centred title and one button, for pages opened from the wardrobe.
class PageBar extends StatelessWidget {
  final Widget? leading, trailing;
  final String? title, subtitle;
  const PageBar({super.key, this.leading, this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(Space.gutter - 2, MediaQuery.paddingOf(context).top + Space.md - 2, Space.gutter - 2, 0),
        child: Row(
          children: [
            leading ?? const _BackButton(),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                child: Column(
                  children: [
                    if (title != null)
                      Semantics(
                        header: true,
                        namesRoute: true,
                        child: Text(title!, style: AppText.title3(), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
                      ),
                    if (subtitle != null)
                      Text(subtitle!, style: AppText.footnote(), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
            trailing ?? const SizedBox(width: 48),
          ],
        ),
      );
}

/// Keeps the way back in reach while a long page scrolls under it.
class BackOnTop extends StatelessWidget {
  final Widget child;
  const BackOnTop({super.key, required this.child});

  /// Space the page leaves for the button at its top.
  static double room(BuildContext context) => MediaQuery.paddingOf(context).top + Space.md + 44;

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Positioned.fill(child: child),
          Positioned(
            left: Space.gutter - 2,
            top: MediaQuery.paddingOf(context).top + Space.md - 2,
            child: const _BackButton(),
          ),
        ],
      );
}

class _BackButton extends StatelessWidget {
  const _BackButton();

  @override
  Widget build(BuildContext context) => IconCircleButton(
        icon: CupertinoIcons.chevron_back,
        semanticLabel: 'Back',
        onPressed: () => Navigator.maybePop(context),
      );
}

/// Picture cards side by side, down the page. With large text a card gets the
/// whole width, or its name is cut off. A card is [ratio] times as high as it is
/// wide, or [alone] times when it has the row for itself, and [words] more.
class PictureCards extends StatelessWidget {
  final int count;
  final Widget Function(BuildContext, int) card;
  final double words, ratio;
  final double? alone;
  const PictureCards(this.count, this.card, {super.key, required this.words, required this.ratio, this.alone});

  @override
  Widget build(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      sliver: SliverGrid.builder(
        gridDelegate: _CardGrid(one: text.scale(10) > 14, words: text.scale(words) + Space.xxl, ratio: ratio, alone: alone ?? ratio),
        itemCount: count,
        itemBuilder: card,
      ),
    );
  }
}

/// Knows the width by itself. A builder around the grid would build every card
/// on the screen again with each step of a scroll.
class _CardGrid extends SliverGridDelegate {
  final bool one;
  final double words, ratio, alone;
  const _CardGrid({required this.one, required this.words, required this.ratio, required this.alone});

  @override
  SliverGridLayout getLayout(SliverConstraints box) {
    final across = one ? 1 : ((box.crossAxisExtent + 2 * Space.gutter) / 220).floor().clamp(2, 3);
    final width = (box.crossAxisExtent - (across - 1) * Space.md) / across;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: across,
      mainAxisSpacing: Space.md,
      crossAxisSpacing: Space.md,
      mainAxisExtent: width * (across == 1 ? alone : ratio) + words,
    ).getLayout(box);
  }

  @override
  bool shouldRelayout(_CardGrid old) => old.one != one || old.words != words || old.ratio != ratio || old.alone != alone;
}

/// Height of a picture card [width] wide, with room for its words.
double pieceCardHeight(BuildContext context, double width) =>
    width * 1.08 + MediaQuery.textScalerOf(context).scale(40) + Space.xxl;

/// Small cards side by side that you scroll through.
class PieceStrip extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final ValueChanged<Map<String, dynamic>>? onOpen;
  final double inset;
  const PieceStrip({super.key, required this.items, this.onOpen, this.inset = Space.xxl});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.textScalerOf(context).scale(10) > 14 ? 184.0 : 128.0;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      clipBehavior: Clip.none, // the cards' shadows
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Row(
        children: [
          for (final (i, item) in items.indexed)
            Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : Space.md),
              child: SizedBox(
                width: width,
                height: pieceCardHeight(context, width),
                child: onOpen == null
                    ? GarmentCard(item: item, compact: true)
                    : Pressable(
                        onTap: () => onOpen!(item),
                        semanticLabel: '${item['name']}, ${kindOf(item)}',
                        focusRadius: BorderRadius.circular(Radii.lg),
                        child: GarmentCard(item: item, compact: true),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens a piece's page. The room stays while the garment comes closer.
Future<void> openPiece(BuildContext context, Closet closet, Map<String, dynamic> item) =>
    Navigator.of(context).push(_CloserRoute(builder: (_) => PieceScreen(closet: closet, item: item)));

class _CloserRoute extends CupertinoPageRoute<void> {
  _CloserRoute({required super.builder});

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondary, Widget child) {
    // Fades in, but still follows the finger when swiped back from the edge.
    final swiping = popGestureInProgress;
    return super.buildTransitions(
      context,
      swiping ? animation : kAlwaysCompleteAnimation,
      secondary,
      FadeTransition(
        opacity: swiping ? kAlwaysCompleteAnimation : CurvedAnimation(parent: animation, curve: Motion.out),
        child: child,
      ),
    );
  }
}

// ─── One piece ────────────────────────────────────────────────────────────────

/// One piece large on the wall: turn it round, change it, see what goes with it.
class PieceScreen extends StatefulWidget {
  final Closet closet;
  final Map<String, dynamic> item;
  const PieceScreen({super.key, required this.closet, required this.item});

  @override
  State<PieceScreen> createState() => _PieceScreenState();
}

class _PieceScreenState extends State<PieceScreen> with TickerProviderStateMixin {
  late final _turn = TurnController(this);
  late Map<String, dynamic> _piece = widget.item;
  bool _photo = false;

  @override
  void initState() {
    super.initState();
    widget.closet.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _turn.still = MediaQuery.maybeDisableAnimationsOf(context) == true;
  }

  @override
  void dispose() {
    widget.closet.removeListener(_follow);
    _turn.dispose();
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    final now = widget.closet.byId(_piece['id']);
    if (now == null) return leavePage(context);
    setState(() {
      _piece = now;
      if (!_hasPicture) _photo = false;
    });
  }

  bool get _hasPicture => ((_piece['image_url'] as String?) ?? '').isNotEmpty;

  Future<void> _edit() async {
    final messenger = ScaffoldMessenger.of(context);
    if (await showPieceSheet(context, item: _piece) != true) return;
    await widget.closet.load();
    toast(messenger, 'Changes saved');
  }

  Future<void> _remove() async {
    final sure = await showAppAlert<bool>(
      context,
      title: 'Remove “${_piece['name']}”?',
      message: 'It will no longer be used in outfit suggestions.',
      actions: const [AlertAction('Remove from wardrobe', true, destructive: true)],
    );
    if (sure != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    await widget.closet.remove(_piece, messenger);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.canvas,
        body: Showroom(
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: AppTheme.systemBars,
            child: LayoutBuilder(builder: (context, box) {
              final tall = (box.maxHeight * 0.5).clamp(240.0, 560.0);
              final wall = MediaQuery.paddingOf(context).top + tall + 190;
              return BackOnTop(
                child: SingleChildScrollView(
                  child: Stack(
                    children: [
                      RoomStage(height: wall, child: const SizedBox.expand()),
                      Column(
                        children: [
                          SizedBox(height: BackOnTop.room(context)),
                          SizedBox(height: tall, child: _garment()),
                          const SizedBox(height: Space.sm),
                          _underGarment(),
                          const SizedBox(height: Space.xxl),
                          ContentWidth(child: _sheet(minHeight: max(0, box.maxHeight - wall))),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      );

  GarmentModel? get _model => GarmentModel.of('${_piece['name'] ?? ''}', Catalog.typeOf(_piece));

  Widget _garment() {
    final turns = _model != null && !_photo;
    final name = '${_piece['name'] ?? ''}';
    return Stack(
      fit: StackFit.expand,
      children: [
        const CustomPaint(painter: RailPainter(y: GarmentView.hook)),
        Semantics(
          image: true,
          label: name,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true, // the buttons beside it turn it
            onHorizontalDragUpdate: turns ? (d) => _turn.drag(d.delta.dx) : null,
            onHorizontalDragEnd: turns ? (d) => _turn.fling(d.primaryVelocity ?? 0) : null,
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.base),
              switchInCurve: Motion.out,
              child: _photo
                  ? Padding(
                      key: const ValueKey('photo'),
                      padding: const EdgeInsets.symmetric(vertical: Space.lg, horizontal: 64),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 0.8,
                          child: Panel(
                            borderRadius: BorderRadius.circular(Radii.xl),
                            child: GarmentPicture(imageUrl: _piece['image_url'] as String?, name: name, type: Catalog.typeOf(_piece)),
                          ),
                        ),
                      ),
                    )
                  : Hero(
                      key: const ValueKey('model'),
                      tag: 'piece-${_piece['id']}',
                      child: GarmentView(item: _piece, turn: _model == null ? null : _turn),
                    ),
            ),
          ),
        ),
        if (turns)
          Positioned(right: Space.gutter, top: 0, bottom: 0, child: Center(child: SideSwitch(turn: _turn))),
      ],
    );
  }

  /// How to turn it, and what this picture really is.
  Widget _underGarment() {
    final own = OwnPhotos.isOwn(_piece['image_url'] as String?);
    final what = _model != null && !_photo
        ? '3D model, not your exact piece'
        : !_hasPicture
            ? 'Drawing, not your exact piece'
            : own
                ? 'Your photo'
                : 'Library photo, not your exact piece';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        children: [
          if (_model != null && !_photo) ...[
            const ExcludeSemantics(child: HintPill('Drag to turn', icon: CupertinoIcons.arrow_2_circlepath)),
            const SizedBox(height: Space.md),
          ],
          if (_model != null && _hasPicture) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: AppSegmented<bool>(
                segments: const {false: '3D', true: 'Photo'},
                value: _photo,
                onChanged: (v) => setState(() => _photo = v),
              ),
            ),
            const SizedBox(height: Space.sm),
          ],
          Text(what, style: AppText.footnote(color: AppColors.ink), textAlign: TextAlign.center), // gray is too faint low on the wall
        ],
      ),
    );
  }

  Widget _sheet({required double minHeight}) {
    final colour = colourOf(_piece);
    final style = styleNameOf(_piece), weather = weatherOf(_piece);
    final pairs = pairsWith(_piece, widget.closet.pieces);
    Widget inset(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xxl), child: child);
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minHeight),
      padding: EdgeInsets.only(top: Space.xxl + Space.xs, bottom: MediaQuery.paddingOf(context).bottom + Space.xxl),
      decoration: const BoxDecoration(
        color: AppColors.solid,
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl)),
        boxShadow: Shadows.float,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          inset(Heading('${_piece['name'] ?? ''}', eyebrow: Catalog.typeOf(_piece))),
          if (colour != null) ...[
            const SizedBox(height: Space.md),
            inset(ColourName(colour)),
          ],
          if (style.isNotEmpty || weather != null) ...[
            const SizedBox(height: Space.lg),
            inset(Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [if (style.isNotEmpty) _Tag(style), if (weather != null) _Tag(weather)],
            )),
          ],
          if (_piece['image_credit'] != null && _piece['image_source'] != null) ...[
            const SizedBox(height: Space.xs),
            inset(CreditLink('Photo: ${_piece['image_credit']}', url: _piece['image_source'] as String)),
          ],
          if (pairs.isNotEmpty) ...[
            const SizedBox(height: Space.xxl),
            inset(Semantics(header: true, child: Text('Pairs well with', style: AppText.title3()))),
            const SizedBox(height: Space.xxs),
            inset(Text('Your own pieces in colors that go with it.', style: AppText.subhead())),
            const SizedBox(height: Space.md),
            PieceStrip(items: pairs, onOpen: (p) => openPiece(context, widget.closet, p)),
          ],
          const SizedBox(height: Space.xxl + Space.xs),
          inset(Row(
            children: [
              Expanded(child: AppButton(label: 'Edit', onPressed: _edit)),
              const SizedBox(width: Space.md),
              HeartButton(closet: widget.closet, item: _piece, size: 52),
            ],
          )),
          const SizedBox(height: Space.xs),
          Center(
            child: Pressable(
              onTap: _remove,
              semanticLabel: 'Remove from wardrobe',
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: Text('Remove', style: AppText.callout(color: AppColors.danger, weight: FontWeight.w600)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A dot in the piece's colour, and what that colour is called.
class ColourName extends StatelessWidget {
  final ({String name, Color color}) colour;
  const ColourName(this.colour, {super.key});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ColourDot(colour.color),
          const SizedBox(width: Space.sm),
          Flexible(child: Text(colour.name, style: AppText.callout(color: AppColors.inkSecondary, weight: FontWeight.w500))),
        ],
      );
}

class _Tag extends StatelessWidget {
  final String text;
  const _Tag(this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.md + Space.xxs, vertical: 7),
        decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.pill)),
        child: Text(text, style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)),
      );
}

/// F, S and B: turns a garment to its front, side or back.
class SideSwitch extends StatelessWidget {
  final TurnController turn;
  const SideSwitch({super.key, required this.turn});

  void _show(String side) => turn.turnTo(switch (side) {
        'Front' => 0,
        'Back' => pi,
        _ => sin(turn.value) < 0 ? -pi / 2 : pi / 2, // whichever side is closer
      });

  @override
  Widget build(BuildContext context) => Panel(
        floating: true,
        borderRadius: BorderRadius.circular(Radii.pill),
        padding: const EdgeInsets.all(Space.xxs),
        child: ValueListenableBuilder<double>(
          valueListenable: turn,
          builder: (context, _, _) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final side in const ['Front', 'Side', 'Back'])
                  Pressable(
                    onTap: () => _show(side),
                    selected: side[0] == turn.side,
                    semanticLabel: 'Show the ${side.toLowerCase()}',
                    focusRadius: BorderRadius.circular(Radii.pill),
                    child: AnimatedContainer(
                      duration: Motion.of(context, Motion.quick),
                      curve: Motion.out,
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: side[0] == turn.side ? AppColors.ink : AppColors.ink.withValues(alpha: 0),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(side[0],
                            style: AppText.subhead(color: side[0] == turn.side ? AppColors.onInk : AppColors.ink, weight: FontWeight.w700),
                            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5)),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      );
}

// ─── Add and edit sheet ───────────────────────────────────────────────────────

/// Adds a piece, or changes [item]. Resolves to true when it was saved.
/// [photo] is a new picture taken before Android closed the app.
Future<bool?> showPieceSheet(BuildContext context, {Map<String, dynamic>? item, Uint8List? photo}) =>
    showAppSheet<bool>(context, asks: true, builder: (_) => _PieceSheet(item: item, photo: photo));

class _PieceSheet extends StatefulWidget {
  final Map<String, dynamic>? item;
  final Uint8List? photo;
  const _PieceSheet({this.item, this.photo});
  @override
  State<_PieceSheet> createState() => _PieceSheetState();
}

class _PieceSheetState extends State<_PieceSheet> {
  late final _item = widget.item;
  late final _nameCtrl = TextEditingController(text: _item?['name'] as String?);
  late String _type = _item == null ? 'T-shirt' : Catalog.typeOf(_item);
  String get _firstStyle => _item == null ? 'Casual' : Catalog.normaliseStyle(Catalog.styleOf(_item));
  late final _firstType = _type; // an older piece can have a type of its own
  late String _style = _firstStyle;
  late bool _keepsPicture = ((_item?['image_url'] as String?) ?? '').isNotEmpty; // the one it was saved with
  Uint8List? _own; // a new photo, already shrunk
  bool _picking = false;
  String? _photoError;
  PhotoLibrary _library = PhotoLibrary.empty;
  OutfitPhoto? _photo;
  bool _saving = false;
  String? _nameError;
  String? _formError;

  @override
  void initState() {
    super.initState();
    PhotoLibrary.load().then((l) {
      if (mounted) setState(() => _library = l);
    }).ignore();
    if (widget.photo case final photo?) _use(() async => photo);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_picking || _saving) return;
    FocusScope.of(context).unfocus();
    await _use(() => pickPhoto(
          context,
          message: 'Lay the piece flat or hang it up, in daylight, and fill the frame.',
          use: PhotoUse.piece,
          piece: _item?['id'] as String?,
        ));
  }

  Future<void> _use(Future<Uint8List?> Function() photo) async {
    try {
      final file = await photo();
      if (file == null || !mounted) return;
      setState(() {
        _picking = true;
        _photoError = null;
      });
      final small = await OwnPhotos.shrink(file);
      _own = small;
      _keepsPicture = false;
      HapticFeedback.mediumImpact();
    } on PhotoProblem catch (e) {
      _photoError = e.message;
    } catch (_) {
      _photoError = 'That photo couldn’t be used. Try another one.';
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_saving || _picking) return; // keyboard "Done" can't double-submit
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Give the piece a name, like “Navy tee”.');
      return;
    }
    setState(() {
      _saving = true;
      _nameError = null;
      _formError = null;
    });
    final item = _item;
    final library = _photos.contains(_photo) ? _photo : null;
    final category = _style.isEmpty ? _type : '$_type - $_style';
    final (url, credit, source) = _own != null
        ? (null, null, null)
        : _keepsPicture
            ? (item!['image_url'] as String?, item['image_credit'] as String?, item['image_source'] as String?)
            : (library?.url, library?.credit, library?.source);
    try {
      if (item == null) {
        await DatabaseService().addCloth(
          name: name,
          category: category,
          photo: _own,
          imageUrl: url,
          imageCredit: credit,
          imageSource: source,
          weatherTags: Catalog.weatherTagsFor(_type),
        );
      } else {
        await DatabaseService().updateCloth(
          item,
          name: name,
          category: category,
          photo: _own,
          imageUrl: url,
          imageCredit: credit,
          imageSource: source,
          weatherTags: _type == Catalog.typeOf(item)
              ? List<String>.from(item['weather_tags'] ?? const <String>[])
              : Catalog.weatherTagsFor(_type),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = saveProblem("Couldn't save this piece.");
      });
    }
  }

  bool get _hasPicture => _own != null || _keepsPicture;

  /// The piece as it will look in the wardrobe, and the way to its photo.
  Widget _picture() => Column(
        children: [
          if (_hasPicture) ...[
            Center(
              child: SizedBox(
                width: 176,
                height: 220,
                child: Semantics(
                  image: true,
                  label: 'Photo of this piece',
                  child: ExcludeSemantics(
                    child: GarmentCard(
                      compact: true,
                      photo: _own,
                      item: {
                        'name': _nameCtrl.text.trim().isEmpty ? _type : _nameCtrl.text.trim(),
                        'category': _type,
                        'image_url': _keepsPicture ? _item!['image_url'] : null,
                      },
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: Space.lg),
          ],
          AppButton(
            label: _hasPicture ? 'Use another photo' : 'Add a photo',
            icon: CupertinoIcons.camera_fill,
            variant: ButtonVariant.tinted,
            loading: _picking,
            onPressed: _saving ? null : _pick,
          ),
          if (_hasPicture)
            Pressable(
              onTap: _saving || _picking
                  ? null
                  : () => setState(() {
                        _own = null;
                        _keepsPicture = false;
                      }),
              semanticLabel: 'Remove photo',
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: Text('Remove photo', style: AppText.callout(color: AppColors.inkSecondary, weight: FontWeight.w600)),
                ),
              ),
            ),
          if (_photoError != null) ...[
            const SizedBox(height: Space.md),
            FieldError(_photoError!),
          ],
        ],
      );

  /// Photos that fit what was typed so far.
  List<OutfitPhoto> get _photos => _library.search('${_nameCtrl.text} ${_type == 'Pants' ? 'trousers' : _type}');

  /// Real photos to stand in for the piece.
  Widget _photoChoices(List<OutfitPhoto> photos) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Or pick the closest photo (optional)', style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)),
          const SizedBox(height: Space.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final p in photos)
                  Padding(
                    padding: const EdgeInsets.only(right: Space.md),
                    child: Pressable(
                      onTap: () => setState(() => _photo = p == _photo ? null : p),
                      selected: p == _photo,
                      semanticLabel: '${p.colour ?? ''} ${p.garment}'.trim(),
                      focusRadius: BorderRadius.circular(Radii.lg),
                      child: Container(
                        width: 104,
                        height: 132,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(Radii.lg),
                        ),
                        foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Radii.lg),
                          border: Border.all(
                            color: p == _photo ? AppColors.accent : AppColors.hairline,
                            width: p == _photo ? 3 : 1,
                          ),
                        ),
                        // Its color too, for the drawing that stands in without a connection.
                        child: GarmentPicture(imageUrl: p.url, name: '${p.colour ?? ''} ${p.garment}'.trim(), type: _type),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );

  Widget _choices(String label, List<String> options, String value, ValueChanged<String> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Text(label, style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)),
        ),
        const SizedBox(height: Space.sm),
        Semantics(
          label: label,
          container: true,
          child: Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              for (final o in options)
                ChoicePill(label: o, selected: o == value, onTap: () => setState(() => onChanged(o))),
            ],
          ),
        ),
      ],
    );
  }

  bool get _changed {
    final item = _item, name = _nameCtrl.text.trim();
    if (_own != null || name != '${item?['name'] ?? ''}'.trim()) return true;
    return item != null &&
        (_type != _firstType || _style != _firstStyle || _photo != null || _keepsPicture != ((item['image_url'] as String?) ?? '').isNotEmpty);
  }

  /// Back, a tap beside the sheet or a pull at it: none may throw away a photo or a name unasked.
  Future<void> _close() async {
    if (_saving) return;
    if (_changed) {
      final sure = await showAppAlert<bool>(
        context,
        title: _item == null ? 'Discard this piece?' : 'Discard your changes?',
        message: _item == null ? 'It isn’t in your wardrobe yet.' : '“${_item['name']}” stays as it was.',
        actions: const [AlertAction('Discard', true, destructive: true)],
      );
      if (sure != true || !mounted) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xxl, Space.lg, Space.xxl, Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(header: true, child: Text(_item == null ? 'Add a piece' : 'Edit piece', style: AppText.title2())),
            if (_item == null) ...[
              const SizedBox(height: Space.xs),
              Text('Outfits from “My clothes” only use what you add here.', style: AppText.subhead()),
            ],
            const SizedBox(height: Space.xxl),
            _picture(),
            const SizedBox(height: Space.xxl),
            AppTextField(
              label: 'Name',
              controller: _nameCtrl,
              hint: 'e.g. Navy tee',
              capitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              error: _nameError,
              onChanged: (_) => setState(() => _nameError = null),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: Space.xl),
            _choices('Type', [...Catalog.types, if (!Catalog.types.contains(_firstType)) _firstType], _type, (v) => _type = v),
            const SizedBox(height: Space.xl),
            _choices('Style', Catalog.styles, _style, (v) => _style = v),
            if (_photos case final photos when photos.isNotEmpty && !_hasPicture) ...[
              const SizedBox(height: Space.xl),
              _photoChoices(photos),
            ],
            if (_formError != null) ...[
              const SizedBox(height: Space.xl),
              FormMessage(_formError!),
            ],
            const SizedBox(height: Space.xxxl),
            AppButton(label: _item == null ? 'Add to wardrobe' : 'Save changes', loading: _saving, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}
