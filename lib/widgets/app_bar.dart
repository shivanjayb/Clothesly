import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';

class ClotheslyAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String? locationLabel;
  final String? sublabel;
  final bool showProfile;
  final bool showSearch;

  const ClotheslyAppBar({
    super.key,
    this.locationLabel,
    this.sublabel,
    this.showProfile = true,
    this.showSearch = true,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56 + MediaQuery.of(context).padding.top,
      color: AppColors.appBarBg,
      padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top, left: 16, right: 16),
      child: Row(
        children: [
          // Left: location + brand
          Expanded(
            child: Row(
              children: [
                const Icon(Icons.location_on_outlined, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                if (locationLabel != null)
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          locationLabel!,
                          style: headlineMd(color: Colors.white)
                              .copyWith(fontSize: 14, letterSpacing: -0.3),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (sublabel != null)
                          Text(
                            sublabel!,
                            style: bodySm(color: const Color(0xFFD1D5DB))
                                .copyWith(fontSize: 10),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  )
                else
                  Text(
                    'Clothesly',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (locationLabel != null)
            Text(
              'Clothesly',
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
              ),
            ),
          const SizedBox(width: 12),
          if (showSearch)
            const Icon(Icons.search, color: Color(0xFFD1D5DB), size: 22),
          if (showProfile) ...[
            const SizedBox(width: 12),
            ClipOval(
              child: CachedNetworkImage(
                imageUrl:
                    'https://lh3.googleusercontent.com/aida-public/AB6AXuDA2g8X8FaStmZE8pBcRavTu3VzsPMgb6cK_B8m-HRr952aLCIS7CkhDHvUnb9mLnmQ1reASqI3PLnKj3qqoeOlOpD6xj6hJd06nPoonkh-E99aYwve4VarGZX05bKQPvU3_-Tit7-qSg4F6KcebUC3KNmyIZu3iEkcfE8TJXxHGKf5rt1613FeDE715oemJpKCau9pjMuyn6-4ybOBFod7zGuWKdEty_R2WPkwxJ3jfT3ZpQM-nEmZfTutF3X9TuaVJJrqujj2RNE',
                width: 32,
                height: 32,
                fit: BoxFit.cover,
                placeholder: (_, __) => Container(
                  width: 32,
                  height: 32,
                  color: AppColors.surfaceContainerHigh,
                ),
                errorWidget: (_, __, ___) =>
                    const CircleAvatar(radius: 16, child: Icon(Icons.person)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
