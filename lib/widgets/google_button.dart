import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// Signs in, or signs up, with a Google account. Google's page opens in the
/// browser; [onSignedIn] runs once it has sent the person back.
class GoogleButton extends StatefulWidget {
  final Future<void> Function() onSignedIn;
  final bool enabled; // false while the form beside it is busy
  final AuthService? auth; // for tests
  const GoogleButton({super.key, required this.onSignedIn, this.enabled = true, this.auth});

  @override
  State<GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends State<GoogleButton> {
  late final _auth = widget.auth ?? AuthService();
  late final StreamSubscription<AuthState> _changes;
  bool _busy = false;
  bool _asked = false; // Google's page was opened from here
  String? _error;

  @override
  void initState() {
    super.initState();
    _changes = _auth.client.auth.onAuthStateChange.listen(_changed, onError: _failed);
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }

  /// Also hears an answer that arrives after Android closed the app meanwhile,
  /// so it doesn't ask for [_asked]. The form signs people in by itself.
  Future<void> _changed(AuthState state) async {
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    if (state.event != AuthChangeEvent.signedIn || !widget.enabled || !onTop) return;
    _asked = false;
    setState(() {
      _busy = true;
      _error = null;
    });
    await _auth.closeGoogle();
    if (!mounted) return;
    await widget.onSignedIn();
    if (mounted) setState(() => _busy = false);
  }

  void _failed(Object _, StackTrace _) {
    if (!_asked || !mounted) return; // some other request's trouble
    _asked = false;
    _auth.closeGoogle();
    _say("Google didn't sign you in. Try again, or use your email.");
  }

  void _say(String problem) {
    setState(() => _error = problem);
    HapticFeedback.heavyImpact();
  }

  Future<void> _open() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!await _auth.googleIsOn()) {
        if (mounted) _say("Google sign-in isn't available yet. Use your email for now.");
      } else {
        _asked = true;
        if (!await _auth.signInWithGoogle() && mounted) _say("Couldn't open Google. Try again, or use your email.");
      }
    } catch (_) {
      if (mounted) _say("Couldn't reach Google sign-in. Check your connection and try again.");
    } finally {
      // Not kept busy: someone may close Google's page and pick another way.
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: 'Continue with Google',
            mark: const CustomPaint(size: Size.square(20), painter: _GoogleMark()),
            variant: ButtonVariant.secondary,
            loading: _busy,
            onPressed: widget.enabled ? _open : null,
          ),
          if (_error != null) ...[
            const SizedBox(height: Space.md),
            FormMessage(_error!),
          ],
        ],
      );
}

/// Google's own mark. Its colors are Google's, not the app's.
class _GoogleMark extends CustomPainter {
  const _GoogleMark();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    void part(Color color, Path path) => canvas.drawPath(path..close(), Paint()..color = color);
    part(
        const Color(0xFF4285F4),
        Path()
          ..moveTo(22.56, 12.25)
          ..relativeCubicTo(0, -.78, -.07, -1.53, -.2, -2.25)
          ..lineTo(12, 10)
          ..relativeLineTo(0, 4.26)
          ..relativeLineTo(5.92, 0)
          ..relativeCubicTo(-.26, 1.37, -1.04, 2.53, -2.21, 3.31)
          ..relativeLineTo(0, 2.77)
          ..relativeLineTo(3.57, 0)
          ..relativeCubicTo(2.08, -1.92, 3.28, -4.74, 3.28, -8.09));
    part(
        const Color(0xFF34A853),
        Path()
          ..moveTo(12, 23)
          ..relativeCubicTo(2.97, 0, 5.46, -.98, 7.28, -2.66)
          ..relativeLineTo(-3.57, -2.77)
          ..relativeCubicTo(-.98, .66, -2.23, 1.06, -3.71, 1.06)
          ..relativeCubicTo(-2.86, 0, -5.29, -1.93, -6.16, -4.53)
          ..lineTo(2.18, 14.1)
          ..relativeLineTo(0, 2.84)
          ..cubicTo(3.99, 20.53, 7.7, 23, 12, 23));
    part(
        const Color(0xFFFBBC05),
        Path()
          ..moveTo(5.84, 14.09)
          ..relativeCubicTo(-.22, -.66, -.35, -1.36, -.35, -2.09)
          ..relativeCubicTo(0, -.73, .13, -1.43, .35, -2.09)
          ..lineTo(5.84, 7.07)
          ..lineTo(2.18, 7.07)
          ..cubicTo(1.43, 8.55, 1, 10.22, 1, 12)
          ..relativeCubicTo(0, 1.78, .43, 3.45, 1.18, 4.93)
          ..lineTo(5.84, 14.09));
    part(
        const Color(0xFFEA4335),
        Path()
          ..moveTo(12, 5.38)
          ..relativeCubicTo(1.62, 0, 3.06, .56, 4.21, 1.64)
          ..relativeLineTo(3.15, -3.15)
          ..cubicTo(17.45, 2.09, 14.97, 1, 12, 1)
          ..cubicTo(7.7, 1, 3.99, 3.47, 2.18, 7.07)
          ..relativeLineTo(3.66, 2.84)
          ..relativeCubicTo(.87, -2.6, 3.3, -4.53, 6.16, -4.53));
  }

  @override
  bool shouldRepaint(_GoogleMark old) => false;
}
