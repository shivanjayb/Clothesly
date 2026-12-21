import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/catalog.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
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
      await _db.seedWardrobe();
      await _loadClothes();
      if (mounted) _toast('Added 30 sample pieces');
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
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
            sliver: SliverToBoxAdapter(
              child: Semantics(
                label: 'Loading your wardrobe',
                child: ExcludeSemantics(
                  child: GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    mainAxisSpacing: Space.lg,
                    crossAxisSpacing: Space.md,
                    childAspectRatio: 0.7,
                    children: List.generate(4, (_) => const SkeletonBox(height: 200, radius: Radii.lg)),
                  ),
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
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  mainAxisSpacing: Space.xl,
                  crossAxisSpacing: Space.md,
                  childAspectRatio: 0.66,
                ),
                itemCount: visible.length,
                itemBuilder: (_, i) {
                  final item = visible[i];
                  return _ClothingCard(
                    imageUrl: item['image_url'] as String?,
                    name: (item['name'] ?? '').toString(),
                    type: Catalog.typeOf(item),
                    style: Catalog.normaliseStyle(Catalog.styleOf(item)),
                    onMore: () => _confirmDelete(item),
                  );
                },
              ),
            ),
        ],
      ],
    );
  }
}

// ─── Pieces ───────────────────────────────────────────────────────────────────

class _ClothingCard extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final String type;
  final String style;
  final VoidCallback onMore;

  const _ClothingCard({
    required this.imageUrl,
    required this.name,
    required this.type,
    required this.style,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color: AppColors.surfaceMuted,
      alignment: Alignment.center,
      child: const Icon(CupertinoIcons.photo, color: AppColors.inkTertiary),
    );
    final meta = style.isEmpty ? type : '$type · $style';
    return Semantics(
      container: true,
      label: '$name, $meta',
      onLongPress: onMore,
      onLongPressHint: 'show options',
      child: GestureDetector(
        onLongPress: onMore,
        excludeFromSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  border: Border.all(color: AppColors.hairline, width: 0.5),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (imageUrl == null || imageUrl!.isEmpty)
                      fallback
                    else
                      ExcludeSemantics(
                        child: CachedNetworkImage(
                          imageUrl: imageUrl!,
                          fit: BoxFit.cover,
                          fadeInDuration: Motion.of(context, Motion.base),
                          placeholder: (_, _) => Container(color: AppColors.surfaceMuted),
                          errorWidget: (_, _, _) => fallback,
                        ),
                      ),
                    Positioned(
                      top: Space.xs + Space.xxs,
                      right: Space.xs + Space.xxs,
                      child: IconCircleButton(
                        icon: CupertinoIcons.ellipsis,
                        overPhoto: true,
                        semanticLabel: 'Options for $name',
                        onPressed: onMore,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      style: AppText.callout(weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(meta, style: AppText.footnote(), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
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
  String _style = 'Casual';
  bool _saving = false;
  String? _nameError;
  String? _formError;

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
    try {
      await DatabaseService().addCloth(
        name: name,
        category: '$_type - $_style',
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
          Text('Outfit picks only use what you add here.', style: AppText.subhead()),
          const SizedBox(height: Space.xxl),
          AppTextField(
            label: 'Name',
            controller: _nameCtrl,
            hint: 'e.g. Navy tee',
            capitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            error: _nameError,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: Space.xl),
          _choices('Type', Catalog.types, _type, (v) => _type = v),
          const SizedBox(height: Space.xl),
          _choices('Style', Catalog.styles, _style, (v) => _style = v),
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
