import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'ui.dart';

/// Stands in for a part of a page that failed to draw, instead of Flutter's grey
/// box. It can land anywhere, so it brings everything it needs.
class BrokenPart extends StatelessWidget {
  const BrokenPart({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: AppColors.canvas,
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.lg),
              child: Text(
                'This part didn’t load. Close Clothesly and open it again.',
                style: AppText.subhead(color: AppColors.ink),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}

/// The whole app, when it couldn't read what the phone keeps for it.
class BrokenStart extends StatelessWidget {
  final VoidCallback onRetry;
  const BrokenStart({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Clothesly',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.theme,
        home: Scaffold(
          backgroundColor: AppColors.canvas,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                child: EmptyState(
                  icon: CupertinoIcons.exclamationmark_circle,
                  title: 'Clothesly didn’t open',
                  message: 'Try again. If it keeps happening, restart your phone.',
                  actionLabel: 'Try again',
                  onAction: onRetry,
                ),
              ),
            ),
          ),
        ),
      );
}
