import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/catalog.dart';
import '../services/database_service.dart';
import '../services/outfit_photos.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/clothesline.dart';
import '../widgets/garment.dart';
import '../widgets/links.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
import 'signin_screen.dart';

/// Opens the "Add a piece" sheet. Resolves to true when a piece was saved.
Future<bool?> showAddPieceSheet(BuildContext context) =>
    showAppSheet<bool>(context, builder: (_) => const _AddItemSheet());

class WardrobeScreen extends StatefulWidget {
  final ValueChanged<NavTab> onNavTap;

  const WardrobeScreen({super.key, required this.onNavTap});

  @override
  State<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends State<WardrobeScreen> {
  final _db = DatabaseService();
  List<Map<String, dynamic>> _clothes = [];
  bool _loading = true;
  bool _seeding = false;
  String? _loadError;
  String? _actionError;
  static String _filter = 'All'; // survives tab switches

  @override
  void initState() {
    super.initState();
    _loadClothes();
  }

  Future<void> _loadClothes() async {
    setState(() => _loadError = null);
    try {
      final data = await _db.getClothes();
      if (!mounted) return;
      setState(() {
        _clothes = data;
        _loading = false;
        if (_filter != 'All' && !_types.contains(_filter)) _filter = 'All';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = "Couldn't load your wardrobe. Check your connection.";
      });
    }
  }

  /// Types actually present, in catalogue order, so every chip has results.
  List<String> get _types {
    final present = _clothes.map(Catalog.typeOf).toSet();
    return [
      ...Catalog.types.where(present.contains),
      ...present.where((t) => t.isNotEmpty && !Catalog.types.contains(t)),
    ];
  }

  List<Map<String, dynamic>> get _visible =>
      _filter == 'All' ? _clothes : _clothes.where((c) => Catalog.typeOf(c) == _filter).toList();

  void _signIn() => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const SignInScreen()));

  Future<void> _seed() async {
    if (_seeding) return;
    setState(() {
      _seeding = true;
      _actionError = null;
    });
    try {
      final added = await _db.seedWardrobe();
      await _loadClothes();
      if (mounted) _toast('Added $added sample pieces');
    } catch (e) {
      if (mounted) setState(() => _actionError = _messageFor(e, "Couldn't add the sample wardrobe."));
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }

  Future<void> _openAddSheet() async {
    final added = await showAddPieceSheet(context);
    if (added == true) {
      await _loadClothes();
      if (mounted) _toast('Added to your wardrobe');
    }
  }

  void _toast(String msg, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), action: action));
  }

  String _messageFor(Object e, String fallback) =>
      e is NotSignedInException ? 'Sign in to save changes to your wardrobe.' : '$fallback Check your connection and try again.';

  Future<void> _openPiece(Map<String, dynamic> item) async {
    final remove = await showAppSheet<bool>(context, builder: (_) => _PieceSheet(item: item));
    if (remove == true && mounted) _confirmDelete(item);
  }

  void _confirmDelete(Map<String, dynamic> item) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text('Remove “${item['name']}”?'),
        message: const Text('It will no longer be used in outfit suggestions.'),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              _delete(item);
            },
            child: const Text('Remove from wardrobe'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final index = _clothes.indexWhere((c) => c['id'] == item['id']);
    setState(() {
      _actionError = null;
      _clothes.removeWhere((c) => c['id'] == item['id']); // optimistic
    });
    try {
      await _db.deleteCloth(item['id'] as String);
      if (!mounted) return;
      _toast(
        'Removed “${item['name']}”',
        action: SnackBarAction(label: 'Undo', textColor: AppColors.accent, onPressed: () => _restore(item)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _clothes.insert(index.clamp(0, _clothes.length), item); // roll back
        _actionError = _messageFor(e, "Couldn't remove “${item['name']}”.");
      });
    }
  }

  Future<void> _restore(Map<String, dynamic> item) async {
    try {
      await _db.addCloth(
        name: item['name'] as String,
        category: item['category'] as String,
        imageUrl: item['image_url'] as String?,
        imageCredit: item['image_credit'] as String?,
        imageSource: item['image_source'] as String?,
        weatherTags: List<String>.from(item['weather_tags'] ?? const <String>[]),
      );
      await _loadClothes();
    } catch (e) {
      if (mounted) setState(() => _actionError = _messageFor(e, "Couldn't restore “${item['name']}”."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = DatabaseService.isSignedIn;
    final visible = _visible;
    final count = _clothes.length;

    return LargeTitlePage(
      title: 'Wardrobe',
      subtitle: !signedIn
          ? 'Guest'
          : _loading
              ? ' '
              : '$count ${count == 1 ? 'piece' : 'pieces'}',
      onRefresh: _loadClothes,
      actions: [
        IconCircleButton(
          icon: CupertinoIcons.plus,
          semanticLabel: 'Add a piece',
          onPressed: signedIn ? _openAddSheet : _signIn,
        ),
      ],
      slivers: [
        if (_actionError != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, Space.sm),
              child: FormMessage(_actionError!),
            ),
          ),
        if (!signedIn)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
              child: SurfaceCard(
                child: EmptyState(
                  icon: CupertinoIcons.person_crop_circle,
                  title: 'Sign in to build your wardrobe',
                  message: 'Your pieces are saved to your account so outfit picks come from your own closet.',
                  actionLabel: 'Sign in',
                  onAction: _signIn,
                ),
              ),
            ),
          )
        else if (_loading)
          SliverToBoxAdapter(
            child: Semantics(
              label: 'Loading your wardrobe',
              child: ExcludeSemantics(
                child: Column(
                  children: [
                    for (var i = 0; i < 2; i++)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.xxxl),
                        child: HangingRow(
                          count: 3,
                          card: _card,
                          builder: (_, _) => const SkeletonBox(height: double.infinity, radius: Radii.lg),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          )
        else if (_loadError != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
              child: SurfaceCard(
                child: ErrorState(title: 'Wardrobe unavailable', message: _loadError!, onRetry: _loadClothes),
              ),
            ),
          )
        else if (_clothes.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
              child: SurfaceCard(
                child: EmptyState(
                  icon: CupertinoIcons.square_grid_2x2,
                  title: 'Your wardrobe is empty',
                  message: 'Add the pieces you own so outfit picks come from your closet.',
                  actionLabel: 'Add a piece',
                  onAction: _openAddSheet,
                  secondaryLabel: _seeding ? 'Adding samples…' : 'Load a sample wardrobe',
                  onSecondary: _seeding ? null : _seed,
                ),
              ),
            ),
          )
        else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: Space.sm, bottom: Space.lg),
              child: ChoiceRow(
                semanticLabel: 'Filter by type',
                options: ['All', ..._types],
                value: _filter,
                onChanged: (f) => setState(() => _filter = f),
              ),
            ),
          ),
          if (visible.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: SurfaceCard(
                  child: EmptyState(
                    icon: CupertinoIcons.line_horizontal_3_decrease,
                    title: 'No ${_filter.toLowerCase()} pieces',
                    message: 'Nothing in your wardrobe matches this filter.',
                    actionLabel: 'Show all',
                    onAction: () => setState(() => _filter = 'All'),
                  ),
                ),
              ),
            )
          else if (_filter == 'All')
            SliverList.builder(
              itemCount: _types.length,
              itemBuilder: (_, i) => Reveal(
                key: ValueKey(_types[i]),
                order: i.clamp(0, 4),
                child: _TypeLine(
                  type: _types[i],
                  pieces: _clothes.where((c) => Catalog.typeOf(c) == _types[i]).toList(),
                  onSeeAll: () => setState(() => _filter = _types[i]),
                  onOpen: _openPiece,
                ),
              ),
            )
          else
            SliverLayoutBuilder(
              builder: (_, box) {
                // As many to a line as fit, each line across the full width.
                final across = (box.crossAxisExtent / 200).floor().clamp(2, 4);
                final width = (box.crossAxisExtent - 2 * Space.gutter - (across - 1) * Space.md) / across - Space.xxs;
                return SliverList.builder(
                  itemCount: (visible.length / across).ceil(),
                  itemBuilder: (_, row) {
                    final pieces = visible.skip(row * across).take(across).toList();
                    return Reveal(
                      key: ValueKey('$_filter$row'),
                      order: row.clamp(0, 4),
                      child: HangingRow(
                        count: pieces.length,
                        card: Size(width, width * 1.22),
                        builder: (_, i) => _Piece(item: pieces[i], onOpen: _openPiece),
                      ),
                    );
                  },
                );
              },
            ),
        ],
      ],
    );
  }
}

// ─── Pieces ───────────────────────────────────────────────────────────────────

const _card = Size(128, 164);

/// Everything of one type, on its own line.
class _TypeLine extends StatelessWidget {
  final String type;
  final List<Map<String, dynamic>> pieces;
  final VoidCallback onSeeAll;
  final ValueChanged<Map<String, dynamic>> onOpen;
  const _TypeLine({required this.type, required this.pieces, required this.onSeeAll, required this.onOpen});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            '$type  ${pieces.length}',
            action: pieces.length > 2 ? 'See all' : null,
            onAction: onSeeAll,
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xs, Space.gutter, 0),
          ),
          HangingRow(
            count: pieces.length,
            card: _card,
            builder: (_, i) => _Piece(item: pieces[i], onOpen: onOpen),
          ),
        ],
      );
}

class _Piece extends StatelessWidget {
  final Map<String, dynamic> item;
  final ValueChanged<Map<String, dynamic>> onOpen;
  const _Piece({required this.item, required this.onOpen});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () => onOpen(item),
        semanticLabel: '${item['name']}, ${_kind(item)}',
        focusRadius: BorderRadius.circular(Radii.lg),
        child: GarmentCard(item: item, compact: true),
      );
}

String _kind(Map<String, dynamic> item) {
  final type = Catalog.typeOf(item);
  final style = Catalog.normaliseStyle(Catalog.styleOf(item));
  return style.isEmpty || style == type ? type : '$type, $style';
}

/// One piece up close. Resolves to true when it should be removed.
class _PieceSheet extends StatelessWidget {
  final Map<String, dynamic> item;
  const _PieceSheet({required this.item});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xl, Space.xxl, Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(child: SizedBox(width: 240, height: 300, child: ExcludeSemantics(child: GarmentCard(item: item)))),
            const SizedBox(height: Space.xxl),
            Semantics(header: true, child: Text((item['name'] ?? '').toString(), style: AppText.title2())),
            const SizedBox(height: Space.xs),
            Text(_kind(item), style: AppText.body(color: AppColors.inkSecondary)),
            if (item['image_credit'] != null && item['image_source'] != null)
              CreditLink('Photo: ${item['image_credit']}', url: item['image_source'] as String),
            const SizedBox(height: Space.xxl),
            AppButton(label: 'Done', onPressed: () => Navigator.pop(context)),
            const SizedBox(height: Space.sm),
            Center(
              child: Pressable(
                onTap: () => Navigator.pop(context, true),
                semanticLabel: 'Remove from wardrobe',
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.md),
                    child: Text('Remove from wardrobe',
                        style: AppText.callout(color: AppColors.danger, weight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

// ─── Add sheet ────────────────────────────────────────────────────────────────

class _AddItemSheet extends StatefulWidget {
  const _AddItemSheet();
  @override
  State<_AddItemSheet> createState() => _AddItemSheetState();
}

class _AddItemSheetState extends State<_AddItemSheet> {
  final _nameCtrl = TextEditingController();
  String _type = 'T-shirt';
  PhotoLibrary _library = PhotoLibrary.empty;
  OutfitPhoto? _photo;
  String _style = 'Casual';
  bool _saving = false;
  String? _nameError;
  String? _formError;

  @override
  void initState() {
    super.initState();
    PhotoLibrary.load().then((l) {
      if (mounted) setState(() => _library = l);
    }).ignore();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return; // keyboard "Done" can't double-submit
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
    final photo = _photos.contains(_photo) ? _photo : null;
    try {
      await DatabaseService().addCloth(
        name: name,
        category: '$_type - $_style',
        imageUrl: photo?.url,
        imageCredit: photo?.credit,
        imageSource: photo?.source,
        weatherTags: Catalog.weatherTagsFor(_type),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = e is NotSignedInException
            ? 'Sign in to save pieces to your wardrobe.'
            : "Couldn't save. Check your connection and try again.";
      });
    }
  }

  /// Photos that fit what was typed so far.
  List<OutfitPhoto> get _photos => _library.search('${_nameCtrl.text} ${_type == 'Pants' ? 'trousers' : _type}');

  /// Real photos to stand in for the piece, on a line of their own.
  Widget _photoLine(List<OutfitPhoto> photos) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Closest photo (optional)', style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)),
          HangingRow(
            count: photos.length,
            card: const Size(104, 132),
            builder: (_, i) {
              final p = photos[i];
              final on = p == _photo;
              return Pressable(
                onTap: () => setState(() => _photo = on ? null : p),
                selected: on,
                semanticLabel: '${p.colour ?? ''} ${p.garment}'.trim(),
                focusRadius: BorderRadius.circular(Radii.lg),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Radii.lg),
                    border: Border.all(color: on ? AppColors.accent : AppColors.hairline, width: on ? 3 : 1),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.lg),
                    child: ColoredBox(
                      color: AppColors.tintCool,
                      child: GarmentPicture(imageUrl: p.url, name: p.garment, type: _type),
                    ),
                  ),
                ),
              );
            },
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
            runSpacing: Space.sm,
            children: [
              for (final o in options)
                ChoicePill(label: o, selected: o == value, onTap: () => setState(() => onChanged(o))),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.xxl, Space.lg, Space.xxl, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(header: true, child: Text('Add a piece', style: AppText.title2())),
          const SizedBox(height: Space.xs),
          Text('Outfits from “My clothes” only use what you add here.', style: AppText.subhead()),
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
          _choices('Type', Catalog.types, _type, (v) => _type = v),
          const SizedBox(height: Space.xl),
          _choices('Style', Catalog.styles, _style, (v) => _style = v),
          if (_photos case final photos when photos.isNotEmpty) ...[
            const SizedBox(height: Space.xl),
            _photoLine(photos),
          ],
          if (_formError != null) ...[
            const SizedBox(height: Space.xl),
            FormMessage(_formError!),
          ],
          const SizedBox(height: Space.xxxl),
          AppButton(label: 'Add to wardrobe', loading: _saving, onPressed: _submit),
        ],
      ),
    );
  }
}
