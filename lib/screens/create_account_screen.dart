import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../theme/app_theme.dart';
import '../main.dart';
import '../services/auth_service.dart';

class CreateAccountScreen extends StatefulWidget {
  const CreateAccountScreen({super.key});

  @override
  State<CreateAccountScreen> createState() => _CreateAccountScreenState();
}

class _CreateAccountScreenState extends State<CreateAccountScreen> {
  final _nameCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _pass2Ctrl = TextEditingController();
  bool _obscure1 = true;
  bool _obscure2 = true;
  bool _loading = false;
  final _authService = AuthService();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _contactCtrl.dispose();
    _passCtrl.dispose();
    _pass2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _signUp() async {
    final name = _nameCtrl.text.trim();
    final email = _contactCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    final pass2 = _pass2Ctrl.text.trim();

    if (name.isEmpty || email.isEmpty || pass.isEmpty) {
      _showError('Please fill all fields');
      return;
    }

    if (pass != pass2) {
      _showError('Passwords do not match');
      return;
    }

    if (pass.length < 6) {
      _showError('Password must be at least 6 characters');
      return;
    }

    setState(() => _loading = true);
    try {
      // Store name in metadata
      await _authService.client.auth.signUp(
        email: email,
        password: pass,
        data: {'full_name': name},
      );
      
      if (mounted) {
        _showSuccess('Account created! Please check your email.');
        _goToMain();
      }
    } on AuthException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError('An unexpected error occurred');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade800,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green.shade800,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _goToMain() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Column(
            children: [
              // Brand logo
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Clothesly',
                    style: headlineLg(color: const Color(0xFF131921)),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.shopping_bag,
                      color: AppColors.orange, size: 22),
                ],
              ),
              const SizedBox(height: 24),

              // Registration card
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 400),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AppColors.cardBorder),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x0D000000),
                        blurRadius: 4,
                        offset: Offset(0, 1)),
                  ],
                ),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Create account',
                        style: headlineLg(color: const Color(0xFF111111))),
                    const SizedBox(height: 20),

                    // Name
                    _Label('Your name'),
                    const SizedBox(height: 4),
                    _Field(
                      controller: _nameCtrl,
                      hint: 'First and last name',
                    ),
                    const SizedBox(height: 14),

                    // Contact
                    _Label('Mobile number or email'),
                    const SizedBox(height: 4),
                    _Field(controller: _contactCtrl),
                    const SizedBox(height: 14),

                    // Password
                    _Label('Password'),
                    const SizedBox(height: 4),
                    _Field(
                      controller: _passCtrl,
                      hint: 'At least 6 characters',
                      obscure: _obscure1,
                      suffix: GestureDetector(
                        onTap: () =>
                            setState(() => _obscure1 = !_obscure1),
                        child: Icon(
                          _obscure1
                              ? Icons.visibility_off
                              : Icons.visibility,
                          size: 18,
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.info_outline,
                            size: 14, color: AppColors.linkColor),
                        const SizedBox(width: 4),
                        Text(
                          'Passwords must be at least 6 characters.',
                          style: bodySm(color: const Color(0xFF111111))
                              .copyWith(fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Re-enter password
                    _Label('Re-enter password'),
                    const SizedBox(height: 4),
                    _Field(
                      controller: _pass2Ctrl,
                      obscure: _obscure2,
                      suffix: GestureDetector(
                        onTap: () =>
                            setState(() => _obscure2 = !_obscure2),
                        child: Icon(
                          _obscure2
                              ? Icons.visibility_off
                              : Icons.visibility,
                          size: 18,
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Continue
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _loading ? () {} : _signUp,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.orange,
                          foregroundColor: const Color(0xFF111111),
                          elevation: 1,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                          padding:
                              const EdgeInsets.symmetric(vertical: 10),
                        ),
                        child: Text(_loading ? 'Creating...' : 'Continue',
                            style: bodyMd(color: const Color(0xFF111111))),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Legal
                    Text.rich(
                      TextSpan(
                        style: bodySm(color: const Color(0xFF111111)),
                        children: [
                          const TextSpan(
                              text:
                                  "By creating an account, you agree to Clothesly's "),
                          TextSpan(
                            text: 'Conditions of Use',
                            style: bodySm(color: AppColors.linkColor),
                          ),
                          const TextSpan(text: ' and '),
                          TextSpan(
                            text: 'Privacy Notice',
                            style: bodySm(color: AppColors.linkColor),
                          ),
                          const TextSpan(text: '.'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Divider(color: Color(0xFFEAEDED)),
                    const SizedBox(height: 16),

                    // Already have account
                    Row(
                      children: [
                        Text('Already have an account? ',
                            style: bodyMd()),
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: Row(
                            children: [
                              Text('Sign in',
                                  style: bodyMd(
                                      color: AppColors.linkColor)),
                              const Icon(Icons.chevron_right,
                                  size: 14, color: AppColors.linkColor),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text('Buying for work? ', style: bodyMd()),
                        Text('Create a business account',
                            style: bodyMd(color: AppColors.linkColor)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),

              // Footer
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _FLink('Conditions of Use'),
                  const SizedBox(width: 20),
                  _FLink('Privacy Notice'),
                  const SizedBox(width: 20),
                  _FLink('Help'),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '© 2023-2024, Clothesly.com, Inc. or its affiliates',
                style: bodySm(color: AppColors.secondary),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) =>
      Text(text, style: labelBold(color: const Color(0xFF111111)));
}

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String? hint;
  final bool obscure;
  final Widget? suffix;

  const _Field({
    required this.controller,
    this.hint,
    this.obscure = false,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: bodyMd(),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: bodyMd(color: Colors.grey),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3),
          borderSide: const BorderSide(color: AppColors.inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3),
          borderSide: const BorderSide(color: AppColors.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3),
          borderSide:
              const BorderSide(color: Color(0xFFE77600), width: 1.5),
        ),
        isDense: true,
        suffixIcon: suffix,
        suffixIconConstraints:
            const BoxConstraints(minWidth: 36, minHeight: 36),
      ),
    );
  }
}

class _FLink extends StatelessWidget {
  final String text;
  const _FLink(this.text);
  @override
  Widget build(BuildContext context) =>
      Text(text, style: bodySm(color: AppColors.linkColor));
}
