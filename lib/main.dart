import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry, kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'services/auth_service.dart';
import 'services/database_service.dart';
import 'services/reminder.dart';
import 'theme/app_theme.dart';
import 'screens/signin_screen.dart';
import 'screens/home_screen.dart';
import 'screens/forecast_screen.dart';
import 'screens/wardrobe_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/lost_photo.dart';
import 'widgets/bottom_nav.dart';
import 'widgets/broken.dart';
import 'widgets/showroom.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // While developing, Flutter's own red box says more.
  if (!kDebugMode) ErrorWidget.builder = (_) => const BrokenPart();

  SystemChrome.setSystemUIOverlayStyle(AppTheme.systemBars);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Hanken Grotesk'], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks(['Clothes models'], await rootBundle.loadString('assets/licences/garments.txt'));
  });
  // Flutter web keeps its accessibility tree off unless asked; screen readers need it.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();
  await _open();
}

/// Reads who is signed in from this phone, so it also works offline.
Future<void> _open() async {
  try {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  } catch (_) {
    return runApp(BrokenStart(onRetry: _open));
  }
  DatabaseService.start();
  runApp(ClotheslyApp(guest: await DatabaseService.guestIsHere(), fromReminder: await Reminder.wasTapped()));
}

class ClotheslyApp extends StatelessWidget {
  /// The morning reminder opened the app, so a guest goes to Today too.
  final bool fromReminder;

  /// A guest goes straight back to what they had.
  final bool guest;
  const ClotheslyApp({super.key, this.guest = false, this.fromReminder = false});

  @override
  Widget build(BuildContext context) {
    final session = Supabase.instance.client.auth.currentSession;

    return MaterialApp(
      title: 'Clothesly',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      restorationScopeId: 'clothesly',
      onGenerateRoute: (route) => namedPage(route, fromReminder: fromReminder),
      home: session != null || guest || fromReminder ? MainShell(fromReminder: fromReminder) : const SignInScreen(),
    );
  }
}

Widget? _opening;

/// Puts [page] in place of everything that is open.
///
/// Android closes apps to free memory and opens them again where they were, but
/// it can only bring back a page that has a name. With none, nothing was left to
/// bring back and the app failed to open. So sign in comes back as sign in, and
/// anything else as the app itself; the first questions are asked again from there.
void replaceAll(NavigatorState navigator, Widget page) {
  // Undo would put a piece of who just left in the next person's wardrobe.
  ScaffoldMessenger.of(navigator.context).removeCurrentSnackBar();
  _opening = page;
  navigator.restorablePushNamedAndRemoveUntil(page is SignInScreen ? '/sign-in' : '/app', (_) => false);
}

Route<void>? namedPage(RouteSettings route, {bool fromReminder = false}) {
  final page = _opening ??
      switch (route.name) {
        // They may have signed in just before Android closed it.
        '/sign-in' when Supabase.instance.client.auth.currentSession == null => const SignInScreen(),
        '/sign-in' || '/app' => MainShell(fromReminder: fromReminder),
        _ => null,
      };
  _opening = null;
  return page == null ? null : MaterialPageRoute(settings: route, builder: (_) => page);
}

/// Main navigation shell that holds the bottom-nav tabs.
class MainShell extends StatefulWidget {
  final bool fromReminder;
  const MainShell({super.key, this.fromReminder = false});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with RestorationMixin {
  // Phones close apps to free memory; this comes back to the tab that was open.
  final _tab = RestorableEnum<NavTab>(NavTab.home, values: NavTab.values);
  NavTab get _activeTab => _tab.value;
  bool _toCity = false; // Profile opens at its city field
  int _saved = 0; // makes the open tab load again after something was saved over it

  @override
  String get restorationId => 'tabs';

  @override
  void restoreState(RestorationBucket? old, bool first) {
    registerForRestoration(_tab, 'tab');
    if (first && widget.fromReminder) _tab.value = NavTab.home;
  }

  @override
  void initState() {
    super.initState();
    Reminder.onTap(_openToday);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted && await bringBackPhoto(context) && mounted) setState(() => _saved++);
    });
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  /// From wherever they left the app.
  void _openToday() {
    if (!mounted) return; // signed out since
    final here = ModalRoute.of(context);
    Navigator.of(context).popUntil((route) => route == here || route.isFirst);
    _onNavTap(NavTab.home);
  }

  void _onNavTap(NavTab tab, {bool toCity = false}) {
    setState(() {
      _tab.value = tab;
      _toCity = toCity;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Android's back goes to Today first, and only from there out of the app.
    return PopScope(
      canPop: _activeTab == NavTab.home,
      onPopInvokedWithResult: (left, _) {
        if (!left) _onNavTap(NavTab.home);
      },
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        extendBody: true,
        resizeToAvoidBottomInset: false,
        body: Showroom(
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
      ),
    );
  }

  Widget _buildScreen() {
    switch (_activeTab) {
      case NavTab.home:
        return HomeScreen(key: ValueKey(('home', _saved)), onNavTap: _onNavTap, onSetCity: () => _onNavTap(NavTab.profile, toCity: true));
      case NavTab.forecast:
        return ForecastScreen(
            key: ValueKey(('forecast', _saved)), onNavTap: _onNavTap);
      case NavTab.wardrobe:
        return WardrobeScreen(
            key: ValueKey(('wardrobe', _saved)), onNavTap: _onNavTap);
      case NavTab.profile:
        return ProfileScreen(
            key: ValueKey(('profile', _saved)), onNavTap: _onNavTap, toCity: _toCity);
    }
  }
}
