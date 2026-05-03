import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../theme/app_theme.dart';
import 'create_account_screen.dart';
import '../main.dart';
import '../services/auth_service.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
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
      _showError('Please enter email and password');
      return;
    }

    setState(() => _loading = true);
    try {
      await _authService.signIn(email, password);
      if (mounted) _goToMain();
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

  void _goToMain() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainShell()),
    );
  }

  void _goToCreate() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CreateAccountScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFEAEDED),
      body: Column(
        children: [
          // Header
          Container(
            color: AppColors.appBarBg,
            width: double.infinity,
            height: 56 + MediaQuery.of(context).padding.top,
            padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
            child: Center(
              child: Text(
                'Clothesly',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ),
          // Body
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
              child: Column(
                children: [
                  // Sign-in card
                  _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sign in for personalized outfit suggestions',
                          style: headlineLg(color: const Color(0xFF111111)),
                        ),
                        const SizedBox(height: 24),

                        // Email
                        _FieldLabel('Email or mobile phone number'),
                        const SizedBox(height: 4),
                        _AuthInput(controller: _emailCtrl),
                        const SizedBox(height: 16),

                        // Password
                        _FieldLabel('Password'),
                        const SizedBox(height: 4),
                        _AuthInput(
                          controller: _passCtrl,
                          obscureText: _obscure,
                          suffix: GestureDetector(
                            onTap: () => setState(() => _obscure = !_obscure),
                            child: Icon(
                              _obscure ? Icons.visibility_off : Icons.visibility,
                              size: 18,
                              color: AppColors.secondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Continue button
                        _OrangeButton(
                          label: _loading ? 'Signing in...' : 'Continue',
                          onTap: _loading ? () {} : _signIn,
                        ),
                        const SizedBox(height: 12),

                        // Legal
                        Text.rich(
                          TextSpan(
                            style: bodySm(color: const Color(0xFF111111)),
                            children: [
                              const TextSpan(
                                  text: "By continuing, you agree to Clothesly's "),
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
                        const SizedBox(height: 16),

                        // Divider
                        _OrDivider(),
                        const SizedBox(height: 16),

                        // Google
                        _SocialButton(
                          icon: Icons.g_mobiledata,
                          label: 'Continue with Google',
                          onTap: _goToMain,
                        ),
                        const SizedBox(height: 10),

                        // Apple
                        _AppleButton(onTap: _goToMain),

                        const SizedBox(height: 32),
                        const Divider(color: Color(0xFFE7E7E7)),
                        const SizedBox(height: 20),

                        // Skip
                        _OutlinedBtn(label: 'Skip for now', onTap: _goToMain),
                        const SizedBox(height: 16),
                        Center(
                          child: Text('New to Clothesly?',
                              style: bodySm(color: const Color(0xFF767676))),
                        ),
                        const SizedBox(height: 8),
                        _OutlinedBtn(
                            label: 'Create your account', onTap: _goToCreate),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Hero image card
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      height: 192,
                      width: double.infinity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CachedNetworkImage(
                            imageUrl:
                                'https://lh3.googleusercontent.com/aida-public/AB6AXuDC0MVMcKspyDH3ggtVbJv_aUEpopy7V-Ut89E57t_jVk4phUdOxHHmOt9X5K0q0N1W0MqhI_zuXpgRmCEfJzEF6ww9xvwrOYrKDG1Lh630U8AUMfsOODLmVJkAm44zik79RKemTnVdmhpiyK7zZ-JEPGgDKpevayQSaPrCV1GBofitT1DK1y-aOEdG9f0zArhw6rMQpSNf-Q_qr_he2GsjGI9fr0Z3NsGLRVghSY_d5XkixyaBjNbezppLysYn-1wQQLvTW1D-Ejg',
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(
                                color: AppColors.surfaceContainerHigh),
                            errorWidget: (_, __, ___) =>
                                Container(color: AppColors.surfaceContainerHigh),
                          ),
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [
                                    Color(0x99000000),
                                    Colors.transparent
                                  ],
                                ),
                              ),
                              child: Text(
                                'Your weather-ready wardrobe awaits.',
                                style: headlineMd(color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Footer
          _Footer(),
        ],
      ),
    );
  }
}

// ─── Sub-widgets ────────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.cardBorder),
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(color: Color(0x0D000000), blurRadius: 4, offset: Offset(0, 1)),
        ],
      ),
      child: child,
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);
  @override
  Widget build(BuildContext context) =>
      Text(text, style: labelBold(color: const Color(0xFF111111)));
}

class _AuthInput extends StatelessWidget {
  final TextEditingController controller;
  final bool obscureText;
  final Widget? suffix;

  const _AuthInput({
    required this.controller,
    this.obscureText = false,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        obscureText: obscureText,
        style: bodyMd(),
        decoration: InputDecoration(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
          suffixIcon: suffix,
          suffixIconConstraints:
              const BoxConstraints(minWidth: 36, minHeight: 36),
          isDense: true,
        ),
      ),
    );
  }
}

class _OrangeButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _OrangeButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.orange,
          foregroundColor: const Color(0xFF111111),
          elevation: 1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.symmetric(vertical: 10),
          textStyle: bodyMd(color: const Color(0xFF111111)),
        ),
        child: Text(label, style: bodyMd(color: const Color(0xFF111111))),
      ),
    );
  }
}

class _OutlinedBtn extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _OutlinedBtn({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF131921),
          backgroundColor: const Color(0xFFF0F2F2),
          side: const BorderSide(color: AppColors.cardBorder),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.symmetric(vertical: 10),
        ),
        child: Text(label, style: bodyMd(color: const Color(0xFF131921))),
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider(color: Color(0xFFE7E7E7))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text('Or',
              style: labelCaps(color: const Color(0xFF767676))
                  .copyWith(textBaseline: TextBaseline.alphabetic)),
        ),
        const Expanded(child: Divider(color: Color(0xFFE7E7E7))),
      ],
    );
  }
}

class _SocialButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _SocialButton(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF131921),
          side: const BorderSide(color: AppColors.cardBorder),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.symmetric(vertical: 10),
          textStyle: bodyMd(),
        ),
      ),
    );
  }
}

class _AppleButton extends StatelessWidget {
  final VoidCallback onTap;
  const _AppleButton({required this.onTap});
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.apple, color: Colors.white, size: 20),
        label: Text('Continue with Apple ID',
            style: bodyMd(color: Colors.white)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF131921),
          foregroundColor: Colors.white,
          elevation: 1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.symmetric(vertical: 10),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF3F3F3),
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _FooterLink('Conditions of Use'),
              const SizedBox(width: 20),
              _FooterLink('Privacy Notice'),
              const SizedBox(width: 20),
              _FooterLink('Help'),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '© 2024-2025, Clothesly.com, Inc. or its affiliates',
            style: bodySm(color: const Color(0xFF555555)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _FooterLink extends StatelessWidget {
  final String text;
  const _FooterLink(this.text);
  @override
  Widget build(BuildContext context) =>
      Text(text, style: bodySm(color: AppColors.linkColor));
}
