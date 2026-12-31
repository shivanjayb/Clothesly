import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/google_button.dart';
import '../widgets/showroom.dart';
import '../widgets/ui.dart';
import 'signin_screen.dart' show AuthHero, LegalNote, goToApp, validateEmail;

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
  final _focus = List.generate(4, (_) => FocusNode());
  bool _loading = false;
  bool _awaitingConfirmation = false;
  final Map<String, String?> _errors = {};
  String? _formError;
  final _authService = AuthService();

  @override
  void dispose() {
    for (final c in [_nameCtrl, _emailCtrl, _passCtrl, _pass2Ctrl]) {
      c.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  void _clear(String key) {
    if (_errors[key] != null || _formError != null) {
      setState(() {
        _errors[key] = null;
        _formError = null;
      });
    }
  }

  Future<void> _signUp() async {
    if (_loading) return;
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text; // never trim passwords
    final pass2 = _pass2Ctrl.text;

    final errors = <String, String?>{
      'name': name.isEmpty ? 'Enter your name.' : null,
      'email': validateEmail(email),
      'pass': pass.length < 6 ? 'Use at least 6 characters.' : null,
      'pass2': pass2 != pass ? 'Passwords don’t match.' : null,
    };
    final firstInvalid = ['name', 'email', 'pass', 'pass2'].indexWhere((k) => errors[k] != null);
    if (firstInvalid != -1) {
      setState(() {
        _errors
          ..clear()
          ..addAll(errors);
        _formError = null;
      });
      HapticFeedback.heavyImpact();
      _focus[firstInvalid].requestFocus();
      return;
    }

    setState(() {
      _loading = true;
      _errors.clear();
      _formError = null;
    });
    try {
      final res = await _authService.client.auth.signUp(email: email, password: pass, data: {'full_name': name});
      if (!mounted) return;
      if (res.session != null) {
        await goToApp(context); // email confirmation is off: signed in straight away
      } else {
        setState(() => _awaitingConfirmation = true); // must confirm before signing in
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _formError = e is AuthRetryableFetchException ? "Couldn't create your account. Check your connection and try again." : e.message);
      HapticFeedback.heavyImpact();
    } catch (_) {
      if (mounted) setState(() => _formError = "Couldn't create your account. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                  eyebrow: _awaitingConfirmation ? 'Almost there' : 'Create account',
                  headline: _awaitingConfirmation ? 'Check your inbox' : 'Your closet, matched to every forecast.',
                  text: _awaitingConfirmation ? null : 'A few questions about you come next. You can skip any of them.',
                  leading: IconCircleButton(
                    icon: CupertinoIcons.chevron_back,
                    semanticLabel: 'Back to sign in',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xxxl, Space.xxl, 0),
                  child: _awaitingConfirmation ? _confirmation() : _form(),
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  Widget _confirmation() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormMessage(
          'We sent a confirmation link to ${_emailCtrl.text.trim()}. Open it, then sign in. Anything you kept on this phone moves into your account.',
          isError: false,
        ),
        const SizedBox(height: Space.xxl),
        AppButton(label: 'Back to sign in', onPressed: () => Navigator.of(context).maybePop()),
        SizedBox(height: MediaQuery.paddingOf(context).bottom + Space.xxl),
      ],
    );
  }

  Widget _form() {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            label: 'Name',
            controller: _nameCtrl,
            focusNode: _focus[0],
            hint: 'First and last name',
            capitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            textInputAction: TextInputAction.next,
            error: _errors['name'],
            onChanged: (_) => _clear('name'),
            onSubmitted: (_) => _focus[1].requestFocus(),
          ),
          const SizedBox(height: Space.lg),
          AppTextField(
            label: 'Email',
            controller: _emailCtrl,
            focusNode: _focus[1],
            hint: 'you@example.com',
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            error: _errors['email'],
            onChanged: (_) => _clear('email'),
            onSubmitted: (_) => _focus[2].requestFocus(),
          ),
          const SizedBox(height: Space.lg),
          AppTextField(
            label: 'Password',
            controller: _passCtrl,
            focusNode: _focus[2],
            obscure: true,
            showVisibilityToggle: true,
            helper: 'At least 6 characters.',
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
            error: _errors['pass'],
            onChanged: (_) => _clear('pass'),
            onSubmitted: (_) => _focus[3].requestFocus(),
          ),
          const SizedBox(height: Space.lg),
          AppTextField(
            label: 'Confirm password',
            controller: _pass2Ctrl,
            focusNode: _focus[3],
            obscure: true,
            showVisibilityToggle: true,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.go,
            error: _errors['pass2'],
            onChanged: (_) => _clear('pass2'),
            onSubmitted: (_) => _signUp(),
          ),
          if (_formError != null) ...[
            const SizedBox(height: Space.lg),
            FormMessage(_formError!),
          ],
          const SizedBox(height: Space.xxl),
          AppButton(label: 'Create account', loading: _loading, onPressed: _signUp),
          const SizedBox(height: Space.md),
          GoogleButton(enabled: !_loading, onSignedIn: () => goToApp(context)),
          const SizedBox(height: Space.md),
          AppButton(
            label: 'I already have an account',
            variant: ButtonVariant.secondary,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(height: Space.lg),
          const LegalNote(),
          SizedBox(height: MediaQuery.paddingOf(context).bottom + Space.xxl),
        ],
      ),
    );
  }
}
