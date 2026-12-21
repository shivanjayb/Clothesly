import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'theme/app_theme.dart';
import 'screens/signin_screen.dart';
import 'screens/home_screen.dart';
import 'screens/forecast_screen.dart';
import 'screens/wardrobe_screen.dart';
import 'screens/profile_screen.dart';
import 'widgets/bottom_nav.dart';
import 'widgets/foggy_window.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize Supabase
  await Supabase.initialize(
    url: 'https://cmfllxmnkyepzgvzwuub.supabase.co',
    anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNtZmxseG1ua3llcHpndnp3dXViIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzcxOTA0NTcsImV4cCI6MjA5Mjc2NjQ1N30.sWd8Q5m_-u4976ypHkTEILtDAS1GM61-55QG7_9qGXM',
  );

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Rubik'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  // Flutter web keeps its accessibility tree off unless asked; screen readers need it.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();
  runApp(const ClotheslyApp());
}

class ClotheslyApp extends StatelessWidget {
  const ClotheslyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final session = Supabase.instance.client.auth.currentSession;

    return MaterialApp(
      title: 'Clothesly',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      home: session != null ? const MainShell() : const SignInScreen(),
    );
  }
}

/// Main navigation shell that holds the bottom-nav tabs.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  NavTab _activeTab = NavTab.home;

  void _onNavTap(NavTab tab) {
    setState(() => _activeTab = tab);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      extendBody: true,
      resizeToAvoidBottomInset: false,
      // One window for every tab, so the weather carries on while content changes.
      body: FoggyWindow(
        child: AnimatedSwitcher(
          duration: Motion.of(context, Motion.base),
          // With no opaque page behind the text, the old tab must be gone before
          // the new one appears.
          switchInCurve: const Interval(0.35, 1, curve: Motion.out),
          switchOutCurve: const Interval(0.6, 1, curve: Motion.out),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.985, end: 1).animate(anim),
              child: child,
            ),
          ),
          child: _buildScreen(),
        ),
      ),
      bottomNavigationBar: ClotheslyBottomNav(activeTab: _activeTab, onTap: _onNavTap),
    );
  }

  Widget _buildScreen() {
    switch (_activeTab) {
      case NavTab.home:
        return HomeScreen(key: const ValueKey('home'), onNavTap: _onNavTap);
      case NavTab.forecast:
        return ForecastScreen(
            key: const ValueKey('forecast'), onNavTap: _onNavTap);
      case NavTab.wardrobe:
        return WardrobeScreen(
            key: const ValueKey('wardrobe'), onNavTap: _onNavTap);
      case NavTab.profile:
        return ProfileScreen(
            key: const ValueKey('profile'), onNavTap: _onNavTap);
    }
  }
}
