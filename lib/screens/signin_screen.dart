import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../main.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/style_profile.dart';
import '../theme/app_theme.dart';
import '../widgets/google_button.dart';
import '../widgets/links.dart';
import '../widgets/motion.dart';
import '../widgets/rail.dart';
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'about_you_screen.dart';
import 'create_account_screen.dart';
import 'style_setup_screen.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Basic email check shared by sign in and sign up.
String? validateEmail(String email) {
  if (email.isEmpty) return 'Enter your email.';
  if (!_emailPattern.hasMatch(email)) return 'That doesn’t look like an email address.';
  return null;
}

/// Replaces the whole stack with the app (works whether sign-in was the first
/// screen or was opened from inside the app by a guest).
///
/// Someone signed in who has said nothing about themselves yet gets the
/// questions first; without a style, just the photos.
Future<void> goToApp(BuildContext context) async {
  final navigator = Navigator.of(context);
  void open(Widget screen) =>
      navigator.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => screen), (route) => false);

  void done(BuildContext _) => open(const MainShell());

  if (DatabaseService.isSignedIn) {
    try {
      final db = DatabaseService();
      if (!await db.bringGuestStyle()) {
        final profile = await db.getProfile();
        return open(nothingAbout(AboutYou.fromRow(profile))
            ? AboutYouScreen(profile: profile, onDone: done)
            : StyleSetupScreen(initial: styleToStart(profile), onDone: done));
      }
    } catch (_) {} // offline: Today and Profile offer it later
  }
  open(const MainShell());
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _emailFocus = FocusNode();
  final _passFocus = FocusNode();
  bool _loading = false;
  String? _emailError;
  String? _passError;
  String? _formError;
  final _authService = AuthService();

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _emailFocus.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_loading) return; // keyboard "Go" can't double-submit
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text; // never trim passwords

    final emailError = validateEmail(email);
    final passError = password.isEmpty ? 'Enter your password.' : null;
    if (emailError != null || passError != null) {
      setState(() {
        _emailError = emailError;
        _passError = passError;
        _formError = null;
      });
      HapticFeedback.heavyImpact();
      (emailError != null ? _emailFocus : _passFocus).requestFocus();
      return;
    }

    setState(() {
      _loading = true;
      _emailError = _passError = _formError = null;
    });
    try {
      await _authService.signIn(email, password);
      if (mounted) await goToApp(context);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _formError = e is AuthRetryableFetchException ? "Couldn't sign in. Check your connection and try again." : e.message);
      HapticFeedback.heavyImpact();
    } catch (_) {
      if (mounted) setState(() => _formError = "Couldn't sign in. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _browse() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    DatabaseService.browse().ignore();
    goToApp(context);
  }

  void _goToCreate() {
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const CreateAccountScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final canGoBack = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemBars,
        child: Showroom(
          child: ContentWidth(
          child: CustomScrollView(
            clipBehavior: Clip.none,
            physics: const ClampingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: AuthHero(
                  eyebrow: 'Sign in',
                  headline: 'Dress for the weather you’ll actually get.',
                  text: 'Outfit picks for your forecast and closet.',
                  leading: canGoBack
                      ? IconCircleButton(
                          icon: CupertinoIcons.chevron_back,
                          semanticLabel: 'Back',
                          onPressed: () => Navigator.of(context).maybePop(),
                        )
                      : null,
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xxxl, Space.xxl, 0),
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppTextField(
                          label: 'Email',
                          controller: _emailCtrl,
                          focusNode: _emailFocus,
                          hint: 'you@example.com',
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          textInputAction: TextInputAction.next,
                          error: _emailError,
                          onChanged: (_) {
                            if (_emailError != null) setState(() => _emailError = null);
                          },
                          onSubmitted: (_) => _passFocus.requestFocus(),
                        ),
                        const SizedBox(height: Space.lg),
                        AppTextField(
                          label: 'Password',
                          controller: _passCtrl,
                          focusNode: _passFocus,
                          obscure: true,
                          showVisibilityToggle: true,
                          autofillHints: const [AutofillHints.password],
                          textInputAction: TextInputAction.go,
                          error: _passError,
                          onChanged: (_) {
                            if (_passError != null || _formError != null) {
                              setState(() => _passError = _formError = null);
                            }
                          },
                          onSubmitted: (_) => _signIn(),
                        ),
                        if (_formError != null) ...[
                          const SizedBox(height: Space.lg),
                          FormMessage(_formError!),
                        ],
                        const SizedBox(height: Space.xxl),
                        AppButton(label: 'Sign in', loading: _loading, onPressed: _signIn),
                        const SizedBox(height: Space.md),
                        GoogleButton(enabled: !_loading, onSignedIn: () => goToApp(context)),
                        const SizedBox(height: Space.md),
                        AppButton(
                          label: 'Create an account',
                          variant: ButtonVariant.secondary,
                          onPressed: _goToCreate,
                        ),
                        const SizedBox(height: Space.sm),
                        Center(
                          child: TextLink(
                            'Browse as a guest',
                            onTap: _browse,
                          ),
                        ),
                        const SizedBox(height: Space.lg),
                        const LegalNote(),
                        SizedBox(height: MediaQuery.paddingOf(context).bottom + Space.xxl),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}

/// The wordmark hanging in the showroom, then what the page is for. Shared by
/// sign-in and sign-up.
class AuthHero extends StatelessWidget {
  final String headline;
  final String? eyebrow, text;
  final Widget? leading;

  const AuthHero({super.key, required this.headline, this.eyebrow, this.text, this.leading});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RoomStage(
          height: top + 208,
          child: Stack(
            children: [
              Positioned(left: 0, right: 0, top: top + 56, child: const HangingWordmark()),
              if (leading != null) Positioned(left: Space.gutter, top: top + Space.md, child: leading!),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xxl, Space.lg, Space.xxl, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow != null) ...[
                Text(eyebrow!.toUpperCase(), style: AppText.eyebrow()),
                const SizedBox(height: Space.sm),
              ],
              RevealWords(headline, key: ValueKey(headline), style: large ? AppText.title2() : AppText.display()),
              if (text != null) ...[
                const SizedBox(height: Space.sm),
                Text(text!, style: AppText.body(color: AppColors.inkSecondary)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens the privacy policy, before anyone hands over an email or a photo.
class LegalNote extends StatelessWidget {
  const LegalNote({super.key});

  @override
  Widget build(BuildContext context) =>
      const Center(child: CreditLink('Privacy policy', url: privacyPolicyUrl));
}
