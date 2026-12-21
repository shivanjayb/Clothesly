import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'ui.dart';

enum NavTab { home, forecast, wardrobe, profile }

/// Floating glass tab bar. A brighter lens runs to the selected tab, leading
/// edge first, so it stretches with speed and draws back together on arrival.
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
        blur: true,
        borderRadius: BorderRadius.circular(Radii.pill),
        padding: const EdgeInsets.all(5),
        child: SizedBox(
          height: 58,
          child: Stack(
            children: [
              Positioned.fill(child: _Lens(index: index, count: _items.length)),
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

class _Lens extends StatefulWidget {
  final int index;
  final int count;
  const _Lens({required this.index, required this.count});

  @override
  State<_Lens> createState() => _LensState();
}

class _LensState extends State<_Lens> with TickerProviderStateMixin {
  static const _lead = SpringDescription(mass: 1, stiffness: 420, damping: 34);
  static const _trail = SpringDescription(mass: 1, stiffness: 190, damping: 24);

  late final _left = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  late final _right = AnimationController.unbounded(vsync: this, value: widget.index + 1.0);

  @override
  void didUpdateWidget(_Lens old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    final to = widget.index.toDouble();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _left.value = to;
      _right.value = to + 1;
      return;
    }
    final forward = widget.index > old.index;
    _left.animateWith(SpringSimulation(forward ? _trail : _lead, _left.value, to, _left.velocity));
    _right.animateWith(SpringSimulation(forward ? _lead : _trail, _right.value, to + 1, _right.velocity));
  }

  @override
  void dispose() {
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _LensPainter(_left, _right, widget.count));
}

class _LensPainter extends CustomPainter {
  final Animation<double> left, right;
  final int count;
  _LensPainter(this.left, this.right, this.count) : super(repaint: Listenable.merge([left, right]));

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / count;
    // Stretched glass gets thinner.
    final squeeze = ((right.value - left.value - 1).clamp(0.0, 2.0)) * 5;
    canvas.drawRRect(
      RRect.fromLTRBR(
        (left.value * slot).clamp(0, size.width),
        squeeze,
        (right.value * slot).clamp(0, size.width),
        size.height - squeeze,
        const Radius.circular(Radii.pill),
      ),
      Paint()..color = AppColors.surfaceMuted,
    );
  }

  @override
  bool shouldRepaint(_LensPainter old) => false;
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
    final color = active ? AppColors.accent : AppColors.ink;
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
      ),
    );
  }
}
