import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';

import '../services/database_service.dart';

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

  @override
  void initState() {
    super.initState();
    _loadClothes();
  }

  Future<void> _loadClothes() async {
    setState(() => _loading = true);
    final data = await _db.getClothes();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFEAEDED),
      body: Column(
        children: [
          _WardrobeAppBar(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Add Item Section
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Inventory Management', style: headlineMd()),
                      TextButton.icon(
                        onPressed: _loading ? null : _seed,
                        icon: const Icon(Icons.auto_awesome, size: 16),
                        label: const Text('Seed Default Wardrobe'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _AmazonCard(child: _AddItemPanel(onAdded: _loadClothes)),
                  const SizedBox(height: 20),

                  // My Clothes grid
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('My Clothes', style: headlineMd()),
                      Text('${_clothes.length} Items Total',
                          style: bodySm(
                              color: AppColors.secondary,
                              weight: FontWeight.w500)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _ClothesGrid(
                          items: _clothes,
                          onDelete: (id) async {
                            await _db.deleteCloth(id);
                            _loadClothes();
                          },
                        ),
                  const SizedBox(height: 20),

                  // Style Preferences
                  Text('Style Preferences', style: headlineMd()),
                  const SizedBox(height: 12),
                  _StylePrefs(),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: ClotheslyBottomNav(
        activeTab: NavTab.wardrobe,
        onTap: widget.onNavTap,
      ),
    );
  }
}

// ─── AppBar ───────────────────────────────────────────────────────────────────
class _WardrobeAppBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56 + MediaQuery.of(context).padding.top,
      color: AppColors.appBarBg,
      padding: EdgeInsets.only(
          top: MediaQuery.of(context).padding.top, left: 16, right: 16),
      child: Row(
        children: [
          const Icon(Icons.location_on_outlined, color: Colors.white, size: 20),
          const SizedBox(width: 8),
          Text(
            'Clothesly',
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
          ),
          const Spacer(),
          const Icon(Icons.search, color: Colors.white, size: 22),
          const SizedBox(width: 12),
          ClipOval(
            child: CachedNetworkImage(
              imageUrl:
                  'https://lh3.googleusercontent.com/aida-public/AB6AXuDA2g8X8FaStmZE8pBcRavTu3VzsPMgb6cK_B8m-HRr952aLCIS7CkhDHvUnb9mLnmQ1reASqI3PLnKj3qqoeOlOpD6xj6hJd06nPoonkh-E99aYwve4VarGZX05bKQPvU3_-Tit7-qSg4F6KcebUC3KNmyIZu3iEkcfE8TJXxHGKf5rt1613FeDE715oemJpKCau9pjMuyn6-4ybOBFod7zGuWKdEty_R2WPkwxJ3jfT3ZpQM-nEmZfTutF3X9TuaVJJrqujj2RNE',
              width: 32,
              height: 32,
              fit: BoxFit.cover,
              placeholder: (_, __) =>
                  Container(width: 32, height: 32, color: Colors.grey),
              errorWidget: (_, __, ___) =>
                  const CircleAvatar(radius: 16, child: Icon(Icons.person)),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Add Item Panel ───────────────────────────────────────────────────────────
class _AddItemPanel extends StatefulWidget {
  final VoidCallback onAdded;
  const _AddItemPanel({required this.onAdded});
  @override
  State<_AddItemPanel> createState() => _AddItemPanelState();
}

class _AddItemPanelState extends State<_AddItemPanel> {
  final _nameCtrl = TextEditingController();
  String _type = 'T-shirt';
  String _category = 'Casual';
  bool _loading = false;

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;

    setState(() => _loading = true);
    await DatabaseService().addCloth(
      name: name,
      category: '$_type - $_category',
      weatherTags: _type == 'Hoodie' ? ['cold', 'rainy'] : ['warm'],
    );
    _nameCtrl.clear();
    setState(() => _loading = false);
    widget.onAdded();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _loading ? null : _submit,
            icon: _loading
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add_circle_outline, size: 18),
            label: Text(_loading ? 'Adding...' : '+ Add Clothing'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.orange,
              foregroundColor: const Color(0xFF131921),
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              textStyle: labelBold(),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Type', style: labelBold()),
                  const SizedBox(height: 4),
                  _Dropdown(
                    items: const ['T-shirt', 'Hoodie', 'Pants', 'Shoes'],
                    onChanged: (v) => setState(() => _type = v),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Category', style: labelBold()),
                  const SizedBox(height: 4),
                  _Dropdown(
                    items: const ['Casual', 'Formal', 'Sport'],
                    onChanged: (v) => setState(() => _category = v),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Name', style: labelBold()),
                  const SizedBox(height: 4),
                  TextField(
                    controller: _nameCtrl,
                    style: bodyMd(),
                    decoration: InputDecoration(
                      hintText: 'e.g. Navy Tee',
                      hintStyle: bodyMd(color: Colors.grey),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide:
                            const BorderSide(color: AppColors.inputBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide:
                            const BorderSide(color: AppColors.inputBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(
                            color: Color(0xFFE77600), width: 1.5),
                      ),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Dropdown extends StatefulWidget {
  final List<String> items;
  final ValueChanged<String> onChanged;
  const _Dropdown({required this.items, required this.onChanged});
  @override
  State<_Dropdown> createState() => _DropdownState();
}

class _DropdownState extends State<_Dropdown> {
  late String _value;
  @override
  void initState() {
    super.initState();
    _value = widget.items.first;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.inputBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _value,
          isExpanded: true,
          style: bodyMd(),
          isDense: true,
          items: widget.items
              .map((e) => DropdownMenuItem(value: e, child: Text(e)))
              .toList(),
          onChanged: (v) {
            setState(() => _value = v!);
            widget.onChanged(v!);
          },
        ),
      ),
    );
  }
}

// ─── Clothes Grid ─────────────────────────────────────────────────────────────
class _ClothesGrid extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final Function(String) onDelete;

  const _ClothesGrid({required this.items, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Container(
        height: 120,
        alignment: Alignment.center,
        child: Text('No items in your wardrobe yet.',
            style: bodyMd(color: AppColors.secondary)),
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.82,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final item = items[i];
        return _ClothingCard(
          id: item['id'],
          imageUrl: item['image_url'] ??
              'https://images.unsplash.com/photo-1521572163474-6864f9cf17ab?q=80&w=800&auto=format&fit=crop',
          name: item['name'],
          color: (item['category'] as String).split('-').last.trim(),
          category: (item['category'] as String).split('-').first.trim(),
          isFormal: item['category'].toString().contains('Formal'),
          onDelete: () => onDelete(item['id']),
        );
      },
    );
  }
}

class _ClothingCard extends StatelessWidget {
  final String id;
  final String imageUrl;
  final String name;
  final String color;
  final String category;
  final bool isFormal;
  final VoidCallback onDelete;

  const _ClothingCard({
    required this.id,
    required this.imageUrl,
    required this.name,
    required this.color,
    required this.category,
    required this.isFormal,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.cardBorder),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.hardEdge,
      child: Column(
        children: [
          if (isFormal)
            Container(height: 3, color: const Color(0xFF0D9488)),
          Expanded(
            child: Stack(
              children: [
                SizedBox.expand(
                  child: CachedNetworkImage(
                    imageUrl: imageUrl,
                    fit: BoxFit.cover,
                    placeholder: (_, __) =>
                        Container(color: AppColors.surfaceContainerLow),
                    errorWidget: (_, __, ___) =>
                        const Icon(Icons.image_not_supported),
                  ),
                ),
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color:
                          AppColors.surfaceContainerHighest.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: Text(
                      category.toUpperCase(),
                      style: labelCaps().copyWith(fontSize: 9),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    icon: const Icon(Icons.close, size: 16, color: Colors.red),
                    onPressed: onDelete,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: bodySm(
                        color: const Color(0xFF111827),
                        weight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                Text(color, style: bodySm(color: AppColors.secondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Style Preferences ────────────────────────────────────────────────────────
class _StylePrefs extends StatefulWidget {
  @override
  State<_StylePrefs> createState() => _StylePrefsState();
}

class _StylePrefsState extends State<_StylePrefs> {
  bool _avoidShorts = true;
  bool _lightColors = false;
  String _selectedStyle = 'Minimalist';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Toggles
        _AmazonCard(
          child: Column(
            children: [
              _ToggleRow(
                title: 'Avoid shorts',
                subtitle: 'Filter out leg-wear recommendations',
                value: _avoidShorts,
                onChanged: (v) => setState(() => _avoidShorts = v),
              ),
              const Divider(height: 1, color: AppColors.surfaceVariant),
              _ToggleRow(
                title: 'Prefer light colors',
                subtitle: 'Suggest bright & pastel palettes',
                value: _lightColors,
                onChanged: (v) => setState(() => _lightColors = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Style Selection
        _AmazonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Primary Style Selection', style: labelBold()),
              const SizedBox(height: 10),
              _StyleOption(
                icon: Icons.brush_outlined,
                title: 'Minimalist',
                subtitle: 'Clean lines, neutral tones',
                selected: _selectedStyle == 'Minimalist',
                onTap: () => setState(() => _selectedStyle = 'Minimalist'),
              ),
              const SizedBox(height: 8),
              _StyleOption(
                icon: Icons.directions_run,
                title: 'Streetwear',
                subtitle: 'Oversized, graphic, bold',
                selected: _selectedStyle == 'Streetwear',
                onTap: () => setState(() => _selectedStyle = 'Streetwear'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 60),
      ],
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: bodyMd(weight: FontWeight.w700)),
                Text(subtitle,
                    style: bodySm(color: AppColors.secondary)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.orange,
            activeTrackColor: AppColors.orange.withValues(alpha: 0.5),
          ),
        ],
      ),
    );
  }
}

class _StyleOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _StyleOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFF7ED) : Colors.white,
          border: Border.all(
            color: selected ? AppColors.orange : AppColors.cardBorder,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(icon,
                color: selected ? AppColors.orange : AppColors.secondary,
                size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: bodyMd(weight: FontWeight.w700)),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 10, color: AppColors.secondary)),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle,
                  color: AppColors.orange, size: 20),
          ],
        ),
      ),
    );
  }
}

// ─── Shared card ─────────────────────────────────────────────────────────────
class _AmazonCard extends StatelessWidget {
  final Widget child;
  const _AmazonCard({required this.child});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.cardBorder),
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1)),
        ],
      ),
      child: child,
    );
  }
}
