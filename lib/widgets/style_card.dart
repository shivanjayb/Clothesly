import 'package:flutter/material.dart';

import '../services/style_profile.dart';
import '../services/style_rules.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// What suits someone on a white card: colours, cuts and necklines.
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

    return SurfaceCard(
      radius: Radii.xl,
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
            const SizedBox(height: Space.xl),
            _title('Keep away from your face'),
            const SizedBox(height: Space.xs),
            _text('${palette.avoid.map((c) => c.name).join(', ')}.'),
          ],
          if (fit != null) ...[
            if (palette != null) const SizedBox(height: Space.xl),
            _title('Fits to look for'),
            const SizedBox(height: Space.xs),
            _text('$cuts. ${fit.why[0].toUpperCase()}${fit.why.substring(1)}.'),
          ],
          if (neck != null) ...[
            if (palette != null || fit != null) const SizedBox(height: Space.xl),
            _title('Necklines'),
            const SizedBox(height: Space.xs),
            _text(neck),
          ],
        ],
      ),
    );
  }

  Widget _title(String s) => Semantics(header: true, child: Text(s, style: AppText.headline()));
  Widget _text(String s) => Text(s, style: AppText.subhead());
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
                        height: 56,
                        decoration: BoxDecoration(
                          color: c.color,
                          borderRadius: BorderRadius.circular(Radii.md),
                          border: Border.all(color: AppColors.ink.withValues(alpha: 0.08)),
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      // "Chocolate" is a little too long for a small phone, and must not break.
                      FittedBox(fit: BoxFit.scaleDown, child: Text(c.name, style: AppText.caption(), softWrap: false)),
                    ],
                  ),
                ),
            ],
          );
        },
      );
}
