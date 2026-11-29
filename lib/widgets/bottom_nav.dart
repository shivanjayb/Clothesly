import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'ui.dart';

enum NavTab { home, forecast, wardrobe, profile }

/// Floating Liquid Glass tab bar. A capsule hovers above content; a soft lens
/// slides under the selected tab (critically damped, interruptible).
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
        child: Glass(
        borderRadius: BorderRadius.circular(Radii.pill),
        padding: const EdgeInsets.all(5),
        child: SizedBox(
          height: 58,
          child: Stack(
            children: [
              AnimatedAlign(
                alignment: Alignment(-1 + 2 * index / (_items.length - 1), 0),
                duration: Motion.of(context, Motion.base),
                curve: Motion.out,
                child: FractionallySizedBox(
                  widthFactor: 1 / _items.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.ink.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(Radii.pill),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final item in _items)
                    Expanded(
                      child: _NavItem(
                        icon: item.$2,
                        activeIcon: item.$3,
                        label: item.$4,
                        active: item.$1 == activeTab,
                        onTap: () {
                          if (item.$1 == activeTab) return;
                          HapticFeedback.selectionClick();
                          onTap(item.$1);
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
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
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.accent : AppColors.inkSecondary;
    return Pressable(
      onTap: onTap,
      haptic: false,
      scale: 0.9,
      selected: active,
      semanticLabel: label,
      focusRadius: BorderRadius.circular(Radii.pill),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedSwitcher(
              duration: Motion.of(context, Motion.quick),
              child: Icon(active ? activeIcon : icon, key: ValueKey(active), size: 23, color: color),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: Motion.of(context, Motion.quick),
              style: AppText.tabLabel(color: color, selected: active),
              child: Text(label, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
            ),
          ],
        ),
      ),
    );
  }
}
