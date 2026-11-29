import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../main.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'signin_screen.dart' show AuthHero, LegalNote;

class CreateAccountScreen extends StatefulWidget {
  const CreateAccountScreen({super.key});

  @override
  State<CreateAccountScreen> createState() => _CreateAccountScreenState();
}

class _CreateAccountScreenState extends State<CreateAccountScreen> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _pass2Ctrl = TextEditingController();
  bool _loading = false;
  String? _error;
  final _authService = AuthService();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _pass2Ctrl.dispose();
    super.dispose();
  }

  void _fail(String message) {
    setState(() => _error = message);
    HapticFeedback.heavyImpact();
  }

  Future<void> _signUp() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    final pass2 = _pass2Ctrl.text.trim();

    if (name.isEmpty || email.isEmpty || pass.isEmpty) return _fail('Fill in your name, email and a password.');
    if (pass.length < 6) return _fail('Use at least 6 characters for your password.');
    if (pass != pass2) return _fail('The two passwords don’t match.');

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _authService.client.auth.signUp(email: email, password: pass, data: {'full_name': name});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Account created. Check your email to confirm it.')),
      );
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainShell()),
        (route) => false,
      );
    } on AuthException catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail("Couldn't create your account. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
            SliverToBoxAdapter(
              child: AuthHero(
                height: 260,
                headline: 'Your closet, matched\nto every forecast.',
                leading: IconCircleButton(
                  icon: CupertinoIcons.chevron_back,
                  onDark: true,
                  semanticLabel: 'Back to sign in',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xxl, Space.xxl, 0),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Create account', style: AppText.title1()),
                      const SizedBox(height: Space.xxl),
                      AppTextField(
                        label: 'Name',
                        controller: _nameCtrl,
                        hint: 'First and last name',
                        capitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.name],
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: Space.lg),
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
                        helper: 'At least 6 characters.',
                        autofillHints: const [AutofillHints.newPassword],
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: Space.lg),
                      AppTextField(
                        label: 'Confirm password',
                        controller: _pass2Ctrl,
                        obscure: true,
                        showVisibilityToggle: true,
                        autofillHints: const [AutofillHints.newPassword],
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) => _signUp(),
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
                                    Expanded(child: Text(_error!, style: AppText.footnote(color: AppColors.danger))),
                                  ],
                                ),
                              ),
                      ),
                      const SizedBox(height: Space.xxl),
                      AppButton(label: 'Create account', loading: _loading, onPressed: _signUp),
                      const SizedBox(height: Space.md),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('Already have an account?', style: AppText.callout(color: AppColors.inkSecondary)),
                          Pressable(
                            onTap: () => Navigator.of(context).maybePop(),
                            semanticLabel: 'Sign in',
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                              child: Text('Sign in',
                                  style: AppText.callout(color: AppColors.accent, weight: FontWeight.w600)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.md),
                      const LegalNote(prefix: 'By creating an account, you agree to the'),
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
