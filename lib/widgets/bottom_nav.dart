import 'package:flutter/cupertino.dart';

import '../theme/app_theme.dart';
import 'glass_controls.dart';
import 'ui.dart';

enum NavTab { home, forecast, wardrobe, profile }

/// Floating glass tab bar. The page bends as it passes behind, and a lens marks
/// the selected tab: tap a tab, or slide the lens across (see [GlassSelector]).
class ClotheslyBottomNav extends StatelessWidget {
  final NavTab activeTab;
  final ValueChanged<NavTab> onTap;

  const ClotheslyBottomNav({super.key, required this.activeTab, required this.onTap});

  static const _items = [
    (NavTab.home, CupertinoIcons.house, CupertinoIcons.house_fill, 'Today'),
    (NavTab.forecast, CupertinoIcons.cloud_sun, CupertinoIcons.cloud_sun_fill, 'Forecast'),
    (NavTab.wardrobe, CupertinoIcons.square_grid_2x2, CupertinoIcons.square_grid_2x2_fill, 'Wardrobe'),
    (NavTab.profile, CupertinoIcons.person_crop_circle, CupertinoIcons.person_crop_circle_fill, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final index = _items.indexWhere((i) => i.$1 == activeTab);
    final bottom = MediaQuery.paddingOf(context).bottom;

    // Chrome text may grow, but only so far: the bar must stay one row.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Padding(
        padding: EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, bottom > 0 ? bottom : Space.md),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SizedBox(
              height: 68,
              child: GlassSelector(
                labels: [for (final item in _items) item.$4],
                index: index,
                inset: 5,
                onChanged: (i) => onTap(_items[i].$1),
                surface: (row) => Glass(blur: true, borderRadius: BorderRadius.circular(Radii.pill), child: row),
                builder: (_, i, active) =>
                    _NavItem(icon: _items[i].$2, activeIcon: _items[i].$3, label: _items[i].$4, active: active),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool active;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.accent : AppColors.ink;
    return SizedBox(
      height: 58,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(end: active ? 1 : 0),
            duration: Motion.of(context, Motion.base),
            curve: active ? Motion.pop : Motion.out,
            builder: (_, t, icon) => Transform.translate(
              offset: Offset(0, -1.5 * t),
              child: Transform.scale(scale: 1 + 0.12 * t, child: icon),
            ),
            child: Icon(active ? activeIcon : icon, size: 23, color: color),
          ),
          const SizedBox(height: 3),
          AnimatedDefaultTextStyle(
            duration: Motion.of(context, Motion.quick),
            style: AppText.tabLabel(color: color, selected: active),
            child: Text(label, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
          ),
        ],
      ),
    );
  }
}
