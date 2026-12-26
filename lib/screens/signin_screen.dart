import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../main.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';
import '../widgets/clothesline.dart';
import '../widgets/foggy_window.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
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
/// Someone signed in who has no style yet is asked for their photos first.
Future<void> goToApp(BuildContext context) async {
  final navigator = Navigator.of(context);
  void open(Widget screen) =>
      navigator.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => screen), (route) => false);

  var ask = false;
  if (DatabaseService.isSignedIn) {
    try {
      ask = !await DatabaseService().bringGuestStyle();
    } catch (_) {} // offline: Today offers it later
  }
  open(ask ? StyleSetupScreen(onDone: (_) => open(const MainShell())) : const MainShell());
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
      setState(() => _formError = e.message);
      HapticFeedback.heavyImpact();
    } catch (_) {
      if (mounted) setState(() => _formError = "Couldn't sign in. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
        child: FoggyWindow(
          child: ContentWidth(
          child: CustomScrollView(
            clipBehavior: Clip.none,
            physics: const ClampingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: AuthHero(
                  headline: 'Dress for the weather you’ll actually get.',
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
                  padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xxl, Space.xxl, 0),
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(header: true, child: Text('Sign in', style: AppText.title1())),
                        const SizedBox(height: Space.xs),
                        Text('Get outfit picks for your forecast and your closet.', style: AppText.subhead()),
                        const SizedBox(height: Space.xxl),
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
                        AppButton(
                          label: 'Create an account',
                          variant: ButtonVariant.secondary,
                          onPressed: _goToCreate,
                        ),
                        const SizedBox(height: Space.sm),
                        Center(
                          child: Pressable(
                            onTap: () => canGoBack ? Navigator.of(context).maybePop() : goToApp(context),
                            semanticLabel: 'Browse as a guest without saving',
                            focusRadius: BorderRadius.circular(Radii.pill),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md),
                                child: Text('Browse as a guest', style: AppText.subhead(weight: FontWeight.w600)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: Space.lg),
                        const LegalNote(prefix: 'By continuing, you agree to the'),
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

/// The wordmark pegged to a clothesline, then a headline on the glass. Shared
/// by sign-in and sign-up.
class AuthHero extends StatelessWidget {
  final String headline;
  final Widget? leading;

  const AuthHero({super.key, required this.headline, this.leading});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: MediaQuery.paddingOf(context).top + Space.md),
        if (leading != null)
          Padding(padding: const EdgeInsets.symmetric(horizontal: Space.gutter), child: leading)
        else
          const SizedBox(height: Space.xxl),
        const SizedBox(height: Space.md),
        const HangingWordmark(),
        const SizedBox(height: Space.xxl),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xxl),
          child: RevealWords(headline, style: AppText.display()),
        ),
      ],
    );
  }
}

/// Plain text: there are no Terms / Privacy pages to link to yet, so nothing
/// here pretends to be tappable.
class LegalNote extends StatelessWidget {
  final String prefix;
  const LegalNote({super.key, required this.prefix});

  @override
  Widget build(BuildContext context) {
    return Text(
      '$prefix Clothesly Terms and Privacy Policy.',
      style: AppText.footnote(),
      textAlign: TextAlign.center,
    );
  }
}
