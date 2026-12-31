import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/database_service.dart';
import '../services/sync.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/controls.dart';
import '../widgets/garment.dart';
import '../widgets/garment3d.dart';
import '../widgets/motion.dart';
import '../widgets/rail.dart';
import '../widgets/showroom.dart';
import '../widgets/sync_line.dart';
import '../widgets/ui.dart';
import 'looks_screen.dart';
import 'lost_photo.dart' show addedMessage;
import 'piece_screen.dart';
import 'rail_screen.dart';
import 'scan_screen.dart';

/// Opens the "Add a piece" sheet. Resolves to true when a piece was saved.
Future<bool?> showAddPieceSheet(BuildContext context) => showPieceSheet(context);

const _all = 'All', _favorites = 'Favorites';

/// The wardrobe as a showroom: a wall for each type to walk along, and every
/// piece on a card below.
class WardrobeScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const WardrobeScreen({super.key, required this.onNavTap});

  @override
  State<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends State<WardrobeScreen> {
  final _closet = Closet();
  bool _seeding = false;
  int _waiting = 0; // found in photos, not added yet
  String? _actionError;
  static String _filter = _all; // both survive tab switches
  static String _wall = '';

  @override
  void initState() {
    super.initState();
    _closet
      ..addListener(_follow)
      ..load();
    scansLeft.addListener(_countWaiting); // a photo Android gave back may have opened one over this page
    _countWaiting();
  }

  Future<void> _countWaiting() async {
    final n = await scansWaiting();
    if (mounted) setState(() => _waiting = n);
  }

  @override
  void dispose() {
    scansLeft.removeListener(_countWaiting);
    _closet.dispose();
    super.dispose();
  }

  void _follow() => setState(() {
        final types = _closet.types;
        if (types.isEmpty) return;
        if (_filter != _all && _filter != _favorites && !types.contains(_filter)) _filter = _all;
        if (!types.contains(_wall)) _wall = types.first;
      });

  List<Map<String, dynamic>> get _visible => switch (_filter) {
        _all => _closet.pieces,
        _favorites => _closet.favorites,
        final type => _closet.ofType(type),
      };

  void _signIn() => openSignIn(Navigator.of(context));

  Future<void> _seed() async {
    if (_seeding) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _seeding = true;
      _actionError = null;
    });
    try {
      final added = await DatabaseService().seedWardrobe();
      await _closet.load();
      toast(messenger, 'Added $added sample pieces');
    } catch (e) {
      if (mounted) setState(() => _actionError = saveProblem("Couldn't add the sample wardrobe."));
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }

  Future<void> _add() async {
    final scan = await showAppAlert<bool>(
      context,
      title: 'Add clothes',
      message: 'Photograph many at once, or enter one piece yourself.',
      actions: const [AlertAction('Scan with photos', true), AlertAction('Add one by hand', false)],
    );
    if (scan == null || !mounted) return;
    return scan ? _scan() : _addOne();
  }

  Future<void> _scan() async {
    final messenger = ScaffoldMessenger.of(context);
    final added = await openScan(context);
    if (added == 0) return;
    await _closet.load();
    toast(messenger, addedMessage(added));
  }

  Future<void> _addOne() async {
    final messenger = ScaffoldMessenger.of(context);
    if (await showAddPieceSheet(context) != true) return;
    await _closet.load();
    toast(messenger, 'Added to your wardrobe');
  }

  void _openRail(String type) =>
      Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => RailScreen(closet: _closet, type: type)));

  void _openLooks() => Navigator.of(context)
      .push(CupertinoPageRoute<void>(builder: (_) => LooksScreen(onToday: () => widget.onNavTap(NavTab.home))));

  void _choose(String filter) => setState(() {
        _filter = filter;
        if (_closet.types.contains(filter)) _wall = filter;
      });

  void _walkTo(String type) => setState(() {
        _wall = type;
        if (_filter != _all && _filter != _favorites) _filter = type; // the cards show the same type
      });

  @override
  Widget build(BuildContext context) {
    final ready = !_closet.loading && _closet.loadError == null && _closet.pieces.isNotEmpty;

    return LargeTitlePage(
      title: 'Wardrobe',
      onRefresh: () => _closet.load(fresh: true),
      bleedHeader: true,
      header: _Stage(
        types: ready ? _closet.types : const [],
        type: _wall,
        piecesOf: _closet.ofType,
        onWalk: _walkTo,
        onOpen: _openRail,
        bar: PageBar(
          leading: const SizedBox(width: 48),
          title: 'Wardrobe',
          subtitle: _closet.loading || _closet.loadError != null ? ' ' : '${_closet.pieces.length} ${_closet.pieces.length == 1 ? 'piece' : 'pieces'}',
          trailing: IconCircleButton(
            icon: CupertinoIcons.plus,
            semanticLabel: 'Add a piece',
            filled: true,
            onPressed: _add,
          ),
        ),
      ),
      slivers: [
        if (_actionError != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, Space.md),
              child: FormMessage(_actionError!),
            ),
          ),
        if (!_closet.loading && _closet.loadError == null && (_closet.pieces.isNotEmpty || DatabaseService.isSignedIn || Sync.state.value.signedOut))
          SliverToBoxAdapter(
            child: SyncLine(
              wardrobe: true,
              onSignIn: _signIn,
              padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.md),
            ),
          ),
        if (_closet.loading)
          _cards(4, (_, i) => Semantics(
                label: i == 0 ? 'Loading your wardrobe' : null,
                child: const SkeletonBox(height: double.infinity, radius: Radii.lg),
              ))
        else if (_closet.loadError != null)
          _note(ErrorState(title: 'Wardrobe unavailable', message: _closet.loadError!, onRetry: _closet.load))
        else if (_closet.pieces.isEmpty) ...[
          _note(EmptyState(
            icon: CupertinoIcons.square_grid_2x2,
            title: 'Your wardrobe is empty',
            message: 'Photograph the clothes you own, and outfit picks come from your closet.',
            actionLabel: _waiting > 0 ? 'Finish your scan' : 'Scan your clothes',
            onAction: _scan,
            secondaryLabel: _seeding ? 'Adding samples…' : 'Load a sample wardrobe',
            onSecondary: _seeding ? null : _seed,
          )),
          // Looks can be kept before there are any clothes.
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0), child: _looksRow())),
        ] else
          ..._shelves(),
      ],
    );
  }

  Widget _looksRow() => Panel(
        child: ListRow(
          leading: const IconTile(CupertinoIcons.bookmark),
          title: 'Saved looks',
          subtitle: 'Outfits you kept',
          trailing: const Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.inkTertiary),
          onTap: _openLooks,
        ),
      );

  Widget _note(Widget child) => SliverToBoxAdapter(
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.gutter), child: SurfaceCard(child: child)),
      );

  /// Every piece on its card, with the ways to narrow them down.
  List<Widget> _shelves() {
    final visible = _visible, n = visible.length;
    final count = n == 1 ? '1 piece' : '$n pieces';
    final (title, text) = switch (_filter) {
      _all => ('Everything you own', '$count. “My clothes” on Today picks from these.'),
      _favorites => ('Your favorites', n == 0 ? 'The pieces you love most.' : '$count you love most.'),
      final type => (type, '$count you own.'),
    };
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(title, eyebrow: 'Your wardrobe', text: text),
              const SizedBox(height: Space.xl),
              if (_waiting > 0) ...[
                Panel(
                  child: ListRow(
                    leading: const IconTile(CupertinoIcons.camera),
                    title: 'Finish your scan',
                    subtitle: '$_waiting still to check and add',
                    trailing: const Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.inkTertiary),
                    onTap: _scan,
                  ),
                ),
                const SizedBox(height: Space.md),
              ],
              _looksRow(),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xl),
          child: ChoiceRow(
            semanticLabel: 'Filter by type',
            options: [_all, ..._closet.types, _favorites],
            value: _filter,
            onChanged: _choose,
          ),
        ),
      ),
      if (visible.isEmpty)
        _note(EmptyState(
          icon: CupertinoIcons.heart,
          title: 'No favorites yet',
          message: 'Tap the heart on a piece you love and it will be here.',
          actionLabel: 'Show all',
          onAction: () => _choose(_all),
        ))
      else
        _cards(
          n,
          (_, i) => Reveal(
            key: ValueKey('$_filter${visible[i]['id']}'),
            order: i.clamp(0, 4),
            child: _PieceCard(closet: _closet, item: visible[i]),
          ),
        ),
    ];
  }

  Widget _cards(int count, Widget Function(BuildContext, int) card) => SliverLayoutBuilder(
        builder: (context, box) {
          final across = cardsAcross(context, box.crossAxisExtent);
          final width = (box.crossAxisExtent - 2 * Space.gutter - (across - 1) * Space.md) / across;
          return SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: across,
                mainAxisSpacing: Space.md,
                crossAxisSpacing: Space.md,
                mainAxisExtent: pieceCardHeight(context, width),
              ),
              itemCount: count,
              itemBuilder: card,
            ),
          );
        },
      );
}

class _PieceCard extends StatelessWidget {
  final Closet closet;
  final Map<String, dynamic> item;
  const _PieceCard({required this.closet, required this.item});

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          Pressable(
            onTap: () => openPiece(context, closet, item),
            semanticLabel: '${item['name']}, ${kindOf(item)}',
            focusRadius: BorderRadius.circular(Radii.lg),
            child: GarmentCard(item: item),
          ),
          Positioned(top: Space.md - 2, right: Space.md - 2, child: HeartButton(closet: closet, item: item)),
        ],
      );
}

// ─── The walls ────────────────────────────────────────────────────────────────

/// The room at the top: one wall at a time, a wall for each type.
class _Stage extends StatelessWidget {
  final Widget bar;
  final List<String> types; // none while there is nothing to hang
  final String type;
  final List<Map<String, dynamic>> Function(String type) piecesOf;
  final ValueChanged<String> onWalk, onOpen;
  const _Stage({
    required this.bar,
    required this.types,
    required this.type,
    required this.piecesOf,
    required this.onWalk,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final tall = types.isEmpty ? 110.0 : (media.size.height * 0.46).clamp(250.0, 520.0);
    return Stack(
      children: [
        RoomStage(height: media.padding.top + tall + (types.isEmpty ? 120 : 170), child: const SizedBox.expand()),
        Column(
          children: [
            bar,
            const SizedBox(height: Space.xl),
            if (types.isEmpty)
              SizedBox(height: tall, width: double.infinity, child: const _BareRail())
            else
              _Walls(height: tall, types: types, type: type, piecesOf: piecesOf, onWalk: onWalk, onOpen: onOpen),
            const SizedBox(height: Space.xxl),
          ],
        ),
      ],
    );
  }
}

class _BareRail extends StatelessWidget {
  const _BareRail();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => CustomPaint(
          painter: RailPainter(
            y: GarmentView.hook,
            bleed: max(0, (MediaQuery.sizeOf(context).width - box.maxWidth) / 2),
          ),
        ),
      );
}

class _Walls extends StatefulWidget {
  final double height;
  final List<String> types;
  final String type;
  final List<Map<String, dynamic>> Function(String type) piecesOf;
  final ValueChanged<String> onWalk, onOpen;
  const _Walls({
    required this.height,
    required this.types,
    required this.type,
    required this.piecesOf,
    required this.onWalk,
    required this.onOpen,
  });

  @override
  State<_Walls> createState() => _WallsState();
}

class _WallsState extends State<_Walls> {
  late final _pages = PageController(initialPage: _at);
  bool _walking = false; // on the way to a wall that was asked for

  int get _at => max(0, widget.types.indexOf(widget.type));

  @override
  void didUpdateWidget(_Walls old) {
    super.didUpdateWidget(old);
    final moved = old.types.length != widget.types.length || !old.types.every(widget.types.contains);
    if (!moved && old.type == widget.type) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients || _pages.page?.round() == _at) return;
      moved ? _pages.jumpToPage(_at) : _walk(_at);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _walk(int to) async {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return _pages.jumpToPage(to);
    _walking = true;
    await _pages.animateToPage(to, duration: Motion.slow, curve: Motion.out);
    _walking = false;
    if (!mounted) return;
    // A finger may have stopped it half way.
    final here = widget.types[(_pages.page ?? 0).round().clamp(0, widget.types.length - 1)];
    if (here != widget.type) widget.onWalk(here);
  }

  void _onPage(int i) {
    if (!_walking && widget.types[i] != widget.type) widget.onWalk(widget.types[i]);
  }

  @override
  Widget build(BuildContext context) {
    final at = _at, types = widget.types;
    final type = types[at];
    final count = widget.piecesOf(type).length;
    return Column(
      children: [
        SizedBox(
          height: widget.height,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              const _BareRail(),
              PageView.builder(
                controller: _pages,
                clipBehavior: Clip.none,
                onPageChanged: _onPage,
                itemCount: types.length,
                itemBuilder: (_, i) => _fading(
                  i,
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () => widget.onOpen(types[i]),
                    child: ExcludeSemantics(child: _Wall(widget.piecesOf(types[i]))),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const IgnorePointer(child: _LiveDot()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                      child: HintPill(
                        type,
                        count: '$count',
                        trailing: CupertinoIcons.chevron_right,
                        semanticLabel: '$type, $count ${count == 1 ? 'piece' : 'pieces'}. Opens the rail',
                        onTap: () => widget.onOpen(type),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (types.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
            child: Row(
              children: [
                Expanded(child: Align(alignment: Alignment.centerLeft, child: at > 0 ? _next(at - 1, back: true) : null)),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Align(alignment: Alignment.centerRight, child: at < types.length - 1 ? _next(at + 1, back: false) : null),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// The way to the wall beside this one.
  Widget _next(int i, {required bool back}) {
    final type = widget.types[i], count = widget.piecesOf(type).length;
    return HintPill(
      type,
      count: '$count',
      icon: back ? CupertinoIcons.chevron_left : null,
      trailing: back ? null : CupertinoIcons.chevron_right,
      semanticLabel: 'Go to $type, $count ${count == 1 ? 'piece' : 'pieces'}',
      onTap: () => widget.onWalk(type),
    );
  }

  /// A wall fades as you walk away from it.
  Widget _fading(int i, Widget wall) => AnimatedBuilder(
        animation: _pages,
        builder: (_, child) {
          final page = _pages.hasClients && _pages.position.hasContentDimensions ? _pages.page! : _at.toDouble();
          return Opacity(opacity: (1 - (page - i).abs() * 1.3).clamp(0.0, 1.0), child: child);
        },
        child: wall,
      );
}

/// Pieces side by side on the rail, turned a little, as you see them from the
/// middle of the room.
class _Wall extends StatelessWidget {
  final List<Map<String, dynamic>> pieces;
  const _Wall(this.pieces);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final room = box.maxWidth - 2 * Space.gutter;
        final width = min(room * 0.6, box.maxHeight * 0.72);
        final fit = max(1, ((room - width) / (width * 0.42)).floor() + 1);
        final n = min(pieces.length, fit);
        // Few pieces hang loosely, many close together.
        final step = n < 2 ? 0.0 : min(width * 0.72, (room - width) / (n - 1));
        final from = (box.maxWidth - width - step * (n - 1)) / 2;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < n; i++)
              Positioned(
                key: ValueKey(pieces[i]['id']),
                left: from + step * i,
                top: 0,
                bottom: Space.xxxl,
                width: width,
                child: GarmentView(item: pieces[i], angle: n == 1 ? RailRow.rest / 2 : RailRow.rest),
              ),
          ],
        );
      });
}

/// The orange dot that says a wall can be opened. It pulses until Reduce Motion
/// asks it not to.
class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _pulse
        ..stop()
        ..value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(size: const Size.square(44), painter: _DotPainter(_pulse)));
}

class _DotPainter extends CustomPainter {
  final Animation<double> pulse;
  _DotPainter(this.pulse) : super(repaint: pulse);

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero), t = Motion.out.transform(pulse.value);
    canvas
      ..drawCircle(middle, 8 + 13 * t, Paint()..color = AppColors.glow.withValues(alpha: 0.38 * (1 - t)))
      ..drawCircle(middle, 9, Paint()..color = AppColors.surface)
      ..drawCircle(middle, 6, Paint()..color = AppColors.glow);
  }

  @override
  bool shouldRepaint(_DotPainter old) => old.pulse != pulse;
}
