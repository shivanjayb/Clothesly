import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/database_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/ui.dart';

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
  String _filter = 'All';

  bool _avoidShorts = true;
  bool _lightColors = false;
  String _primaryStyle = 'Minimalist';

  static const _types = ['T-shirt', 'Hoodie', 'Pants', 'Shoes'];

  @override
  void initState() {
    super.initState();
    _loadClothes();
  }

  Future<void> _loadClothes() async {
    final data = await _db.getClothes();
    if (!mounted) return;
    setState(() {
      _clothes = data;
      _loading = false;
    });
  }

  Future<void> _seed() async {
    setState(() => _loading = true);
    await _db.seedWardrobe();
    await _loadClothes();
  }

  static String _typeOf(Map<String, dynamic> item) =>
      (item['category'] ?? '').toString().split('-').first.trim();
  static String _occasionOf(Map<String, dynamic> item) {
    final parts = (item['category'] ?? '').toString().split('-');
    return parts.length > 1 ? parts.last.trim() : '';
  }

  List<Map<String, dynamic>> get _visible =>
      _filter == 'All' ? _clothes : _clothes.where((c) => _typeOf(c) == _filter).toList();

  Future<void> _openAddSheet() async {
    final added = await showAppSheet<bool>(context, builder: (_) => const _AddItemSheet());
    if (added == true) {
      await _loadClothes();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Added to your wardrobe')));
      }
    }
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
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _clothes.removeWhere((c) => c['id'] == item['id'])); // optimistic
              await _db.deleteCloth(item['id'] as String);
              _loadClothes();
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

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final count = _clothes.length;

    return LargeTitlePage(
      title: 'Wardrobe',
      subtitle: _loading ? ' ' : '$count ${count == 1 ? 'piece' : 'pieces'}',
      onRefresh: _loadClothes,
      actions: [
        IconCircleButton(
          icon: CupertinoIcons.plus,
          filled: true,
          semanticLabel: 'Add a piece',
          onPressed: _openAddSheet,
        ),
      ],
      slivers: [
        // Type filters (interactive chips)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
              children: [
                for (final f in ['All', ..._types])
                  Padding(
                    padding: const EdgeInsets.only(right: Space.sm),
                    child: _FilterChip(
                      label: f,
                      selected: _filter == f,
                      onTap: () => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: Space.lg)),
        if (_loading)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            sliver: SliverGrid.count(
              crossAxisCount: 2,
              mainAxisSpacing: Space.lg,
              crossAxisSpacing: Space.md,
              childAspectRatio: 0.7,
              children: List.generate(4, (_) => const SkeletonBox(height: 200, radius: Radii.lg)),
            ),
          )
        else if (_clothes.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: SurfaceCard(
                child: Column(
                  children: [
                    const EmptyState(
                      icon: CupertinoIcons.square_grid_2x2,
                      title: 'Your wardrobe is empty',
                      message: 'Add the pieces you own so outfit picks come from your closet.',
                    ),
                    AppButton(label: 'Add a piece', icon: CupertinoIcons.plus, onPressed: _openAddSheet),
                    const SizedBox(height: Space.sm),
                    AppButton(
                      label: 'Load a sample wardrobe',
                      variant: ButtonVariant.secondary,
                      onPressed: _seed,
                    ),
                  ],
                ),
              ),
            ),
          )
        else if (visible.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: CupertinoIcons.line_horizontal_3_decrease,
              title: 'No ${_filter.toLowerCase()} yet',
              message: 'Nothing in this category.',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: Space.xl,
                crossAxisSpacing: Space.md,
                childAspectRatio: 0.68,
              ),
              itemCount: visible.length,
              itemBuilder: (_, i) {
                final item = visible[i];
                return _ClothingCard(
                  imageUrl: item['image_url'] as String?,
                  name: (item['name'] ?? '').toString(),
                  type: _typeOf(item),
                  occasion: _occasionOf(item),
                  onMore: () => _confirmDelete(item),
                );
              },
            ),
          ),

        // Preferences
        SliverToBoxAdapter(
          child: InsetGroup(
            header: 'Style preferences',
            children: [
              ListRow(
                leading: const IconTile(CupertinoIcons.nosign, color: AppColors.inkSecondary),
                title: 'Avoid shorts',
                subtitle: 'Leave shorts out of suggestions',
                trailing: AppSwitch(value: _avoidShorts, onChanged: (v) => setState(() => _avoidShorts = v)),
              ),
              ListRow(
                leading: const IconTile(CupertinoIcons.paintbrush_fill, color: AppColors.warm),
                title: 'Prefer light colours',
                subtitle: 'Favour bright and pastel pieces',
                trailing: AppSwitch(value: _lightColors, onChanged: (v) => setState(() => _lightColors = v)),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: InsetGroup(
            header: 'Primary style',
            footer: 'Used as the starting point for daily outfit picks.',
            children: [
              for (final (name, desc, icon) in const [
                ('Minimalist', 'Clean lines, neutral tones', CupertinoIcons.circle_grid_hex),
                ('Streetwear', 'Oversized, graphic, bold', CupertinoIcons.flame_fill),
              ])
                ListRow(
                  leading: IconTile(icon, color: _primaryStyle == name ? AppColors.accent : AppColors.inkTertiary),
                  title: name,
                  subtitle: desc,
                  onTap: () => setState(() => _primaryStyle = name),
                  trailing: AnimatedOpacity(
                    opacity: _primaryStyle == name ? 1 : 0,
                    duration: Motion.of(context, Motion.quick),
                    child: const Icon(CupertinoIcons.checkmark_alt, color: AppColors.accent, size: 22),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Pieces ───────────────────────────────────────────────────────────────────

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        scale: 0.95,
        child: AnimatedContainer(
          duration: Motion.of(context, Motion.quick),
          curve: Motion.out,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.ink : AppColors.surface,
            borderRadius: BorderRadius.circular(Radii.pill),
            border: Border.all(color: selected ? AppColors.ink : AppColors.hairline),
          ),
          child: Text(
            label,
            style: AppText.subhead(color: selected ? Colors.white : AppColors.ink, weight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _ClothingCard extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final String type;
  final String occasion;
  final VoidCallback onMore;

  const _ClothingCard({
    required this.imageUrl,
    required this.name,
    required this.type,
    required this.occasion,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color: AppColors.surfaceMuted,
      alignment: Alignment.center,
      child: const Icon(CupertinoIcons.photo, color: AppColors.inkTertiary),
    );
    return Pressable(
      onLongPress: onMore,
      scale: 0.98,
      semanticLabel: '$name, $type. Long press for options',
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
                    CachedNetworkImage(
                      imageUrl: imageUrl!,
                      fit: BoxFit.cover,
                      fadeInDuration: Motion.of(context, Motion.base),
                      placeholder: (_, _) => Container(color: AppColors.surfaceMuted),
                      errorWidget: (_, _, _) => fallback,
                    ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: IconCircleButton(
                      icon: CupertinoIcons.ellipsis,
                      semanticLabel: 'Options for $name',
                      onPressed: onMore,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          Text(name, style: AppText.callout(weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(occasion.isEmpty ? type : '$type · $occasion', style: AppText.footnote(), maxLines: 1),
        ],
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
  String _occasion = 'Casual';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the piece a name, like “Navy tee”.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await DatabaseService().addCloth(
        name: name,
        category: '$_type - $_occasion',
        weatherTags: _type == 'Hoodie' ? ['cold', 'rainy'] : ['warm'],
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = "Couldn't save. Check your connection and try again.";
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.xxl, Space.lg, Space.xxl, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Add a piece', style: AppText.title2()),
          const SizedBox(height: 4),
          Text('Outfit picks only use what you add here.', style: AppText.subhead()),
          const SizedBox(height: Space.xxl),
          AppTextField(
            label: 'Name',
            controller: _nameCtrl,
            hint: 'e.g. Navy tee',
            capitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 6),
              child: Text(_error!, style: AppText.footnote(color: AppColors.danger)),
            ),
          const SizedBox(height: Space.xl),
          Text('Type', style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          AppSegmented<String>(
            segments: const {'T-shirt': 'T-shirt', 'Hoodie': 'Hoodie', 'Pants': 'Pants', 'Shoes': 'Shoes'},
            value: _type,
            onChanged: (v) => setState(() => _type = v),
          ),
          const SizedBox(height: Space.xl),
          Text('Occasion', style: AppText.footnote(color: AppColors.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          AppSegmented<String>(
            segments: const {'Casual': 'Casual', 'Formal': 'Formal', 'Sport': 'Sport'},
            value: _occasion,
            onChanged: (v) => setState(() => _occasion = v),
          ),
          const SizedBox(height: Space.xxxl),
          AppButton(label: 'Add to wardrobe', loading: _saving, onPressed: _submit),
        ],
      ),
    );
  }
}
