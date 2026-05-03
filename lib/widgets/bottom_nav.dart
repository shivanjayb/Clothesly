import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';

enum NavTab { home, forecast, wardrobe, profile }

class ClotheslyBottomNav extends StatelessWidget {
  final NavTab activeTab;
  final ValueChanged<NavTab> onTap;

  const ClotheslyBottomNav({
    super.key,
    required this.activeTab,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFEAEDED), width: 1)),
      ),
      height: 64,
      child: Row(
        children: [
          _NavItem(
            icon: Icons.home_outlined,
            filledIcon: Icons.home,
            label: 'Home',
            active: activeTab == NavTab.home,
            onTap: () => onTap(NavTab.home),
          ),
          _NavItem(
            icon: Icons.cloud_outlined,
            filledIcon: Icons.cloud,
            label: 'Forecast',
            active: activeTab == NavTab.forecast,
            onTap: () => onTap(NavTab.forecast),
          ),
          _NavItem(
            icon: Icons.checkroom_outlined,
            filledIcon: Icons.checkroom,
            label: 'Wardrobe',
            active: activeTab == NavTab.wardrobe,
            onTap: () => onTap(NavTab.wardrobe),
          ),
          _NavItem(
            icon: Icons.person_outline,
            filledIcon: Icons.person,
            label: 'Profile',
            active: activeTab == NavTab.profile,
            onTap: () => onTap(NavTab.profile),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData filledIcon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.filledIcon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.orange : const Color(0xFF131921);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          decoration: active
              ? const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: AppColors.orange, width: 2),
                  ),
                )
              : null,
          padding: EdgeInsets.only(top: active ? 12 : 14, bottom: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(active ? filledIcon : icon, color: color, size: 22),
              const SizedBox(height: 2),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
