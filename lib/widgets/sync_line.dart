import 'package:flutter/cupertino.dart';

import '../services/database_service.dart';
import '../services/sync.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import 'controls.dart';
import 'ui.dart';

/// One quiet line about where things are kept, on the wall: an icon, a sentence
/// and what can be done about it.
class _QuietLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final List<(String, VoidCallback?)> actions;
  const _QuietLine(this.icon, this.text, {required this.actions});

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 16, color: AppColors.inkSecondary),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(liveRegion: true, child: Text(text, style: AppText.footnote())),
                Wrap(
                  spacing: Space.xl,
                  children: [
                    for (final (label, onTap) in actions)
                      Pressable(
                        onTap: onTap,
                        semanticLabel: label,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            widthFactor: 1,
                            heightFactor: 1,
                            child: Text(label, style: AppText.footnote(color: AppColors.accent, weight: FontWeight.w700)),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
}

/// Says when something is only on this phone, and why. Shows nothing while the
/// phone and the account are the same.
class SyncLine extends StatefulWidget {
  final VoidCallback onSignIn;

  /// Whether this page shows the wardrobe: then a guest reads that it is kept
  /// on the phone, and someone offline that they are looking at a copy.
  final bool wardrobe;
  final EdgeInsets padding;
  const SyncLine({super.key, required this.onSignIn, this.wardrobe = false, this.padding = EdgeInsets.zero});

  @override
  State<SyncLine> createState() => _SyncLineState();
}

class _SyncLineState extends State<SyncLine> {
  bool _trying = false;
  List<String> _refused = const [];

  @override
  void initState() {
    super.initState();
    Sync.state.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    Sync.state.removeListener(_follow);
    super.dispose();
  }

  Future<void> _follow() async {
    if (mounted) setState(() {});
    if (Sync.state.value.refused == 0) return;
    final names = await Sync.refusedNames();
    if (mounted) setState(() => _refused = names);
  }

  Future<void> _tryAgain() async {
    setState(() => _trying = true);
    try {
      await Sync.tryAgain();
    } finally {
      if (mounted) setState(() => _trying = false);
    }
  }

  Future<void> _discard() async {
    final sure = await showAppAlert<bool>(
      context,
      title: Sync.state.value.refused == 1 ? 'Discard this change?' : 'Discard these changes?',
      message: 'What you changed goes back to what your account has. A piece or look your account never got is deleted from this phone.',
      actions: const [AlertAction('Discard', true, destructive: true)],
    );
    if (sure == true) await Sync.discardRefused();
  }

  @override
  Widget build(BuildContext context) {
    final now = Sync.state.value;
    final again = (_trying ? 'Trying…' : 'Try again', _trying ? null : _tryAgain);
    final signIn = ('Sign in', widget.onSignIn);
    final line = switch (now) {
      (signedOut: true, waiting: _, refused: _, failing: _) => _QuietLine(
          CupertinoIcons.person_crop_circle,
          'You were signed out. Sign in to see your wardrobe again.',
          actions: [signIn],
        ),
      (refused: > 0, waiting: _, failing: _, signedOut: _) =>
        _QuietLine(CupertinoIcons.exclamationmark_circle, _refusal(now.refused), actions: [again, ('Discard', _trying ? null : _discard)]),
      (failing: true, waiting: > 0, refused: _, signedOut: _) => _QuietLine(
          CupertinoIcons.device_phone_portrait,
          'Saved on this phone. It will sync when you’re online.',
          actions: [again],
        ),
      (failing: true, waiting: _, refused: _, signedOut: _) when widget.wardrobe => _QuietLine(
          CupertinoIcons.device_phone_portrait,
          'You’re seeing the copy on this phone. Your account couldn’t be reached.',
          actions: [again],
        ),
      _ when widget.wardrobe && !DatabaseService.isSignedIn => _QuietLine(
          CupertinoIcons.device_phone_portrait,
          'Saved on this phone. Sign in to keep it in an account too.',
          actions: [signIn],
        ),
      _ => null,
    };
    return line == null ? const SizedBox.shrink() : Padding(padding: widget.padding, child: line);
  }

  String _refusal(int count) {
    if (count > 1 || _refused.length != 1) {
      return count == 1
          ? 'A change couldn’t be saved to your account. It’s only on this phone.'
          : '$count changes couldn’t be saved to your account. They’re only on this phone.';
    }
    return _refused.single == Sync.settings
        ? 'Your settings couldn’t be saved to your account. They’re only on this phone.'
        : 'Your change to “${_refused.single}” couldn’t be saved to your account. It’s only on this phone.';
  }
}

/// Says that a forecast is an old one, and from when. Nothing for a fresh one.
class SavedForecastLine extends StatelessWidget {
  final WeatherData weather;
  final VoidCallback onRetry;
  final EdgeInsets padding;
  const SavedForecastLine(this.weather, {super.key, required this.onRetry, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) {
    final at = weather.savedAt;
    if (at == null) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: _QuietLine(
        CupertinoIcons.clock,
        'Saved forecast from ${savedAtWords(at, DateTime.now())}. Couldn’t get a new one.',
        actions: [('Try again', onRetry)],
      ),
    );
  }
}

/// "9:10 AM today", "8:00 PM yesterday", "8:00 PM on Tuesday".
String savedAtWords(DateTime at, DateTime now) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  final time = '${at.hour % 12 == 0 ? 12 : at.hour % 12}:${'${at.minute}'.padLeft(2, '0')} ${at.hour < 12 ? 'AM' : 'PM'}';
  final ago = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  return switch (ago) { 0 => '$time today', 1 => '$time yesterday', _ => '$time on ${days[at.weekday - 1]}' };
}
