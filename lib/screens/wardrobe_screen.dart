import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/catalog.dart';
import '../services/database_service.dart';
import '../services/outfit_photos.dart';
import '../services/own_photos.dart';
import '../services/photo_analysis.dart' show PhotoProblem;
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/clothesline.dart';
import '../widgets/garment.dart';
import '../widgets/links.dart';
import '../widgets/motion.dart';
import '../widgets/photo_picker.dart';
import '../widgets/ui.dart';
import 'signin_screen.dart';

/// Opens the "Add a piece" sheet. Resolves to true when a piece was saved.
Future<bool?> showAddPieceSheet(BuildContext context) =>
    showAppSheet<bool>(context, builder: (_) => const _EditSheet());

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

  Future<SnackBarClosedReason> _toast(String msg, {SnackBarAction? action}) {
    final bar = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    return bar.showSnackBar(SnackBar(
      content: Text(msg),
      action: action,
      persist: false,
      duration: Duration(seconds: action == null ? 4 : 8), // time to reach Undo
    )).closed;
  }

  String _messageFor(Object e, String fallback) =>
      e is NotSignedInException ? 'Sign in to save changes to your wardrobe.' : '$fallback Check your connection and try again.';

  Future<void> _openPiece(Map<String, dynamic> item) async {
    final next = await showAppSheet<_Next>(context, builder: (_) => _PieceSheet(item: item));
    if (!mounted) return;
    if (next == _Next.remove) return _confirmDelete(item);
    if (next != _Next.edit) return;
    final saved = await showAppSheet<bool>(context, builder: (_) => _EditSheet(item: item));
    if (saved != true) return;
    await _loadClothes();
    if (mounted) _toast('Changes saved');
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
      final closed = _toast(
        'Removed “${item['name']}”',
        action: SnackBarAction(label: 'Undo', textColor: AppColors.accent, onPressed: () => _restore(item)),
      );
      // Only once Undo is gone; until then the piece may still need its photo.
      closed.then((why) async {
        if (why != SnackBarClosedReason.action) await OwnPhotos.delete(item['image_url'] as String?);
      }).ignore();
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

enum _Next { edit, remove }

/// One piece up close. Resolves to what to do with it next.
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
            AppButton(
              label: 'Edit',
              variant: ButtonVariant.secondary,
              onPressed: () => Navigator.pop(context, _Next.edit),
            ),
            const SizedBox(height: Space.sm),
            Center(
              child: Pressable(
                onTap: () => Navigator.pop(context, _Next.remove),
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

// ─── Add and edit sheet ────────────────────────────────────────────────────────────────

/// Adds a piece, or changes [item]. Resolves to true when it was saved.
class _EditSheet extends StatefulWidget {
  final Map<String, dynamic>? item;
  const _EditSheet({this.item});
  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _item = widget.item;
  late final _nameCtrl = TextEditingController(text: _item?['name'] as String?);
  late String _type = _item == null ? 'T-shirt' : Catalog.typeOf(_item);
  late final _firstType = _type; // an older piece can have a type of its own
  late String _style = _item == null ? 'Casual' : Catalog.normaliseStyle(Catalog.styleOf(_item));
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
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_picking || _saving) return;
    FocusScope.of(context).unfocus();
    try {
      final file = await pickPhoto(context, message: 'Lay the piece flat or hang it up, in daylight, and fill the frame.');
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
        _formError = e is NotSignedInException
            ? 'Sign in to save pieces to your wardrobe.'
            : "Couldn't save. Check your connection and try again.";
      });
    }
  }

  bool get _hasPicture => _own != null || _keepsPicture;

  /// The piece as it will hang in the wardrobe, and the way to its photo.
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
            variant: _hasPicture ? ButtonVariant.secondary : ButtonVariant.tinted,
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
                constraints: const BoxConstraints(minHeight: 44),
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

  /// Real photos to stand in for the piece, on a line of their own.
  Widget _photoLine(List<OutfitPhoto> photos) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Or pick the closest photo (optional)', style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)),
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
            _photoLine(photos),
          ],
          if (_formError != null) ...[
            const SizedBox(height: Space.xl),
            FormMessage(_formError!),
          ],
          const SizedBox(height: Space.xxxl),
          AppButton(label: _item == null ? 'Add to wardrobe' : 'Save changes', loading: _saving, onPressed: _submit),
        ],
      ),
    );
  }
}
