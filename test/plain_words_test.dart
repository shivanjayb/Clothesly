import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/screens/create_account_screen.dart';
import 'package:shivanjay/screens/signin_screen.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/screens/style_setup_screen.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/controls.dart';
import 'package:shivanjay/widgets/style_card.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Things only seen by looking at the screens one after another.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    return Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      httpClient: MockClient((r) => throw http.ClientException('Failed to fetch', r.url)),
      authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });

  Future<void> show(WidgetTester tester, Widget screen, {Size size = const Size(390, 1600)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: screen));
    await tester.pump(const Duration(seconds: 2));
  }

  for (final (screen, button, says) in [
    (const SignInScreen(), 'Sign in', "Couldn't sign in. Check your connection and try again."),
    (const CreateAccountScreen(), 'Create account', "Couldn't create your account. Check your connection and try again."),
  ]) {
    testWidgets('$button without internet says so in plain words', (tester) async {
      await show(tester, screen);
      Finder field(String label) => find.descendant(of: find.widgetWithText(AppTextField, label), matching: find.byType(TextField));
      if (screen is CreateAccountScreen) {
        await tester.enterText(field('Name'), 'Sam');
        await tester.enterText(field('Confirm password'), 'long-enough-1');
      }
      await tester.enterText(field('Email'), 'sam@example.com');
      await tester.enterText(field('Password'), 'long-enough-1');
      await tester.tap(find.widgetWithText(AppButton, button).last);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('ClientException'), findsNothing);
      expect(find.text(says), findsOneWidget);
    });
  }

  testWidgets('an alert with two ways on has one black button', (tester) async {
    await show(tester, Builder(builder: (context) => TextButton(
          onPressed: () => showAppAlert<int>(context, message: 'How?', actions: const [AlertAction('One', 1), AlertAction('Two', 2)]),
          child: const Text('ask'),
        )));
    await tester.tap(find.text('ask'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    ButtonVariant look(String label) => tester.widget<AppButton>(find.widgetWithText(AppButton, label)).variant;
    expect((look('One'), look('Two')), (ButtonVariant.primary, ButtonVariant.tinted));
  });

  testWidgets('a shape someone chose is no photo to replace', (tester) async {
    await show(tester, const StyleSetupScreen(initial: StyleProfile(body: BodyShape.rectangle, wears: Wears.both)), size: const Size(390, 2400));
    expect(find.text('Use another photo'), findsNothing);
    expect(find.text('Add a photo'), findsNWidgets(2));
  });

  testWidgets('names of colors stay on one line on a small phone', (tester) async {
    await show(tester, const Scaffold(body: SingleChildScrollView(
      child: StyleCard(StyleProfile(depth: SkinDepth.light, undertone: Undertone.warm, wears: Wears.both)),
    )), size: const Size(320, 1600));
    expect(tester.getSize(find.text('Chocolate')).height, tester.getSize(find.text('Rust')).height);
  });
}
