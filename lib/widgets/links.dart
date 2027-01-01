import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import 'ui.dart';

/// The site is `docs/` in this repo. Both stores ask for this address too.
const privacyPolicyUrl = 'https://shivanjayb.github.io/Clothesly/privacy.html';

/// A quiet choice under the main button: words only, with a full-size target.
class TextLink extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final String? semanticLabel;
  const TextLink(this.text, {super.key, required this.onTap, this.semanticLabel});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        semanticLabel: semanticLabel ?? text,
        focusRadius: BorderRadius.circular(Radii.pill),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
              child: Text(text, style: AppText.callout(weight: FontWeight.w600), textAlign: TextAlign.center),
            ),
          ),
        ),
      );
}

/// A line of small print that opens a web page: photo and data credits.
class CreditLink extends StatelessWidget {
  final String text;
  final String url;
  const CreditLink(this.text, {super.key, required this.url});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        semanticLabel: '$text. Opens a web page',
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Text(
              text,
              style: AppText.footnote().copyWith(
                decoration: TextDecoration.underline,
                decorationColor: AppColors.inkTertiary,
              ),
            ),
          ),
        ),
      );
}
