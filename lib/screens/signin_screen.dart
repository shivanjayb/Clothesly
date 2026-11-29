import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../main.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'create_account_screen.dart';

const _heroImage =
    'https://lh3.googleusercontent.com/aida-public/AB6AXuDC0MVMcKspyDH3ggtVbJv_aUEpopy7V-Ut89E57t_jVk4phUdOxHHmOt9X5K0q0N1W0MqhI_zuXpgRmCEfJzEF6ww9xvwrOYrKDG1Lh630U8AUMfsOODLmVJkAm44zik79RKemTnVdmhpiyK7zZ-JEPGgDKpevayQSaPrCV1GBofitT1DK1y-aOEdG9f0zArhw6rMQpSNf-Q_qr_he2GsjGI9fr0Z3NsGLRVghSY_d5XkixyaBjNbezppLysYn-1wQQLvTW1D-Ejg';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  final _authService = AuthService();

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text.trim();
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      HapticFeedback.heavyImpact();
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _authService.signIn(email, password);
      if (mounted) _goToMain();
    } on AuthException catch (e) {
      setState(() => _error = e.message);
      HapticFeedback.heavyImpact();
    } catch (_) {
      setState(() => _error = "Couldn't sign in. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _goToMain() {
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const MainShell()));
  }

  void _goToCreate() {
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const CreateAccountScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: CustomScrollView(
          physics: const ClampingScrollPhysics(),
          slivers: [
            const SliverToBoxAdapter(child: AuthHero(headline: 'Dress for the weather\nyou’ll actually get.')),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xxl, Space.xxl, 0),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Sign in', style: AppText.title1()),
                      const SizedBox(height: 4),
                      Text('Get outfit picks for your forecast and your closet.', style: AppText.subhead()),
                      const SizedBox(height: Space.xxl),
                      AppTextField(
                        label: 'Email',
                        controller: _emailCtrl,
                        hint: 'you@example.com',
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: Space.lg),
                      AppTextField(
                        label: 'Password',
                        controller: _passCtrl,
                        obscure: true,
                        showVisibilityToggle: true,
                        autofillHints: const [AutofillHints.password],
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) => _signIn(),
                      ),
                      AnimatedSize(
                        duration: Motion.of(context, Motion.quick),
                        curve: Motion.out,
                        child: _error == null
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                                padding: const EdgeInsets.only(top: Space.md),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(CupertinoIcons.exclamationmark_circle_fill,
                                        size: 16, color: AppColors.danger),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(_error!, style: AppText.footnote(color: AppColors.danger)),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      const SizedBox(height: Space.xxl),
                      AppButton(label: 'Continue', loading: _loading, onPressed: _signIn),
                      const SizedBox(height: Space.xl),
                      const _OrDivider(),
                      const SizedBox(height: Space.xl),
                      _SocialButton(
                        label: 'Continue with Apple',
                        icon: Icons.apple,
                        dark: true,
                        onTap: _goToMain,
                      ),
                      const SizedBox(height: Space.md),
                      _SocialButton(
                        label: 'Continue with Google',
                        icon: Icons.g_mobiledata_rounded,
                        onTap: _goToMain,
                      ),
                      const SizedBox(height: Space.xxl),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('New to Clothesly?', style: AppText.callout(color: AppColors.inkSecondary)),
                          Pressable(
                            onTap: _goToCreate,
                            semanticLabel: 'Create an account',
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                              child: Text('Create an account',
                                  style: AppText.callout(color: AppColors.accent, weight: FontWeight.w600)),
                            ),
                          ),
                        ],
                      ),
                      Center(
                        child: Pressable(
                          onTap: _goToMain,
                          semanticLabel: 'Skip for now',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            child: Text('Skip for now', style: AppText.subhead(weight: FontWeight.w600)),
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
    );
  }
}

/// Full-bleed photo that melts into the canvas, with the wordmark and a
/// glass-backed headline. Shared by sign-in and sign-up.
class AuthHero extends StatelessWidget {
  final String headline;
  final double height;
  final Widget? leading;

  const AuthHero({super.key, required this.headline, this.height = 360, this.leading});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: height + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CachedNetworkImage(
            imageUrl: _heroImage,
            fit: BoxFit.cover,
            placeholder: (_, _) => const DecoratedBox(decoration: BoxDecoration(gradient: _fallbackSky)),
            errorWidget: (_, _, _) => const DecoratedBox(decoration: BoxDecoration(gradient: _fallbackSky)),
          ),
          // Legibility scrim: dark at the top for the status bar, canvas at the bottom.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.35, 0.78, 1],
                colors: [Color(0x66000000), Color(0x00000000), Color(0x33000000), AppColors.canvas],
              ),
            ),
          ),
          Positioned(
            top: top + Space.md,
            left: Space.xl,
            right: Space.xl,
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: Space.md)],
                Text('Clothesly',
                    style: AppText.title3(color: Colors.white).copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.6)),
              ],
            ),
          ),
          Positioned(
            left: Space.xl,
            right: Space.xl,
            bottom: Space.xxxl,
            child: Glass(
              onDark: true,
              borderRadius: BorderRadius.circular(Radii.lg),
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, Space.lg),
              child: Text(headline, style: AppText.title2(color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }
}

const _fallbackSky = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFF3F86D6), Color(0xFF7DB4EA), Color(0xFFF2C99A)],
);

class LegalNote extends StatelessWidget {
  final String prefix;
  const LegalNote({super.key, required this.prefix});

  @override
  Widget build(BuildContext context) {
    final link = AppText.footnote(color: AppColors.ink, weight: FontWeight.w600);
    return Text.rich(
      TextSpan(
        style: AppText.footnote(),
        children: [
          TextSpan(text: '$prefix '),
          TextSpan(text: 'Terms', style: link),
          const TextSpan(text: ' and '),
          TextSpan(text: 'Privacy Policy', style: link),
          const TextSpan(text: '.'),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md),
          child: Text('or', style: AppText.footnote()),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }
}

class _SocialButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool dark;
  final VoidCallback onTap;

  const _SocialButton({required this.label, required this.icon, required this.onTap, this.dark = false});

  @override
  Widget build(BuildContext context) {
    final fg = dark ? Colors.white : AppColors.ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: dark ? Colors.black : AppColors.surface,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: dark ? null : Border.all(color: AppColors.hairline),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: fg, size: dark ? 22 : 28),
            const SizedBox(width: 6),
            Text(label, style: AppText.headline(color: fg)),
          ],
        ),
      ),
    );
  }
}
