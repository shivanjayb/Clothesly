import 'package:flutter/material.dart';

import '../services/style_profile.dart';
import '../services/style_rules.dart';
import '../theme/app_theme.dart';
import 'garment.dart';

/// What suits someone, written on a care label: colours, neckline and cuts.
class StyleCard extends StatelessWidget {
  final StyleProfile style;
  const StyleCard(this.style, {super.key});

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(style);
    final fit = FitGuide.of(style.body);
    final neck = necklineFor(style.face);
    final cuts = fit == null
        ? null
        : [
            '${fit.top} tops',
            '${fit.bottom.toLowerCase()} trousers',
            if (style.wears != Wears.menswear) '${fit.dress == 'A-line' ? fit.dress : fit.dress.toLowerCase()} dresses',
          ].join(', ');

    return CareLabel(
      padding: const EdgeInsets.all(Space.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (palette != null) ...[
            _title('Colors to wear'),
            const SizedBox(height: Space.md),
            _Swatches(palette.wear),
            const SizedBox(height: Space.md),
            _text(palette.why),
            const SizedBox(height: Space.lg),
            _title('Keep away from your face'),
            const SizedBox(height: Space.xs),
            _text('${palette.avoid.map((c) => c.name).join(', ')}.'),
          ],
          if (fit != null) ...[
            if (palette != null) const SizedBox(height: Space.lg),
            _title('Fits to look for'),
            const SizedBox(height: Space.xs),
            _text('$cuts. ${fit.why[0].toUpperCase()}${fit.why.substring(1)}.'),
          ],
          if (neck != null) ...[
            if (palette != null || fit != null) const SizedBox(height: Space.lg),
            _title('Necklines'),
            const SizedBox(height: Space.xs),
            _text(neck),
          ],
        ],
      ),
    );
  }

  Widget _title(String s) =>
      Semantics(header: true, child: Text(s, style: AppText.headline(color: AppColors.onLabel)));
  Widget _text(String s) => Text(s, style: AppText.subhead(color: AppColors.onLabelSecondary));
}

class _Swatches extends StatelessWidget {
  final List<StyleColor> colors;
  const _Swatches(this.colors);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          // Four to a row, fewer when large text needs the room.
          final across = MediaQuery.textScalerOf(context).scale(10) > 14 ? 2 : 4;
          final width = (box.maxWidth - (across - 1) * Space.sm) / across;
          return Wrap(
            spacing: Space.sm,
            runSpacing: Space.md,
            children: [
              for (final c in colors)
                SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.color,
                          borderRadius: BorderRadius.circular(Radii.sm),
                          border: Border.all(color: AppColors.onLabel.withValues(alpha: 0.16)),
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(c.name, style: AppText.caption(color: AppColors.onLabel)),
                    ],
                  ),
                ),
            ],
          );
        },
      );
}
