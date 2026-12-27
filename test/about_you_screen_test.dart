import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/screens/about_you_screen.dart';
import 'package:shivanjay/screens/style_setup_screen.dart';
import 'package:shivanjay/screens/your_model_screen.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Nobody is signed in here, so answers are kept in memory like a guest's.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    return Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });

  setUp(() async {
    await DatabaseService().saveAbout(const AboutYou());
    await DatabaseService().saveStyle(null);
  });

  Future<void> show(WidgetTester tester, Widget screen, {Size size = const Size(390, 844), double text = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: screen,
    ));
    await tester.pump();
  }

  // Long enough for a page to slide in; never pumpAndSettle, some things don't.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> press(WidgetTester tester, String label) async {
    final it = find.text(label).last;
    await tester.ensureVisible(it);
    await tester.pump();
    await tester.tap(it);
    await settle(tester);
  }

  Finder field(String label) =>
      find.descendant(of: find.widgetWithText(AppTextField, label), matching: find.byType(TextField));

  testWidgets('asks one thing at a time and saves the answers', (tester) async {
    var done = false;
    await show(tester, AboutYouScreen(onDone: (_) => done = true));
    expect(find.bySemanticsLabel('Step 1 of 8'), findsOneWidget);

    await tester.enterText(field('Name'), ' Sam ');
    await tester.enterText(field('Age'), '34');
    await press(tester, 'Continue');
    expect(find.bySemanticsLabel('Step 2 of 8'), findsOneWidget);
    await press(tester, 'Woman');
    await press(tester, 'Continue');
    expect(find.textContaining('Used only to suggest traditional dress for weddings and festivals'), findsOneWidget);
    await press(tester, 'South Asian');
    await tester.enterText(field('Or type your own'), 'Punjabi');
    await press(tester, 'Continue');
    await press(tester, 'Designer');
    await press(tester, 'Continue');
    await tester.enterText(field('Height (cm)'), '172');
    await tester.enterText(field('Weight (kg)'), '64,5');
    await press(tester, 'Continue');
    await press(tester, 'Hourglass');
    expect(find.text('${BodyShape.hourglass.description}.'), findsOneWidget);
    await press(tester, 'Continue');

    final about = await DatabaseService().getAbout();
    expect((about.name, about.age, about.gender), ('Sam', 34, Gender.woman));
    expect((about.ethnicity, about.job), ('Punjabi', 'Designer'));
    expect((about.heightCm, about.weightKg), (172, 64.5));
    final style = await DatabaseService().getStyle();
    expect((style?.body, style?.wears), (BodyShape.hourglass, Wears.womenswear));

    expect(find.byType(StyleSetupScreen), findsOneWidget);
    expect(find.bySemanticsLabel('Step 7 of 8'), findsOneWidget);
    expect(done, isFalse);
    await press(tester, 'Skip');
    // Last, the model with those answers in it.
    expect(find.byType(YourModelScreen), findsOneWidget);
    expect(find.bySemanticsLabel('Step 8 of 8'), findsOneWidget);
    expect((BodyModel.current.value.figure, BodyModel.current.value.shape), (Figure.woman, BodyShape.hourglass));
    expect(done, isFalse);
    await press(tester, 'Looks good');
    expect(done, isTrue);
  });

  testWidgets('everything can be skipped, and skipping drops what was typed', (tester) async {
    var done = false;
    await show(tester, AboutYouScreen(onDone: (_) => done = true));
    await tester.enterText(field('Age'), '900');
    for (var i = 0; i < 8; i++) {
      expect(find.bySemanticsLabel('Step ${i + 1} of 8'), findsOneWidget);
      await press(tester, 'Skip');
    }
    expect(done, isTrue);
    expect((await DatabaseService().getAbout()).isEmpty, isTrue);
    expect(await DatabaseService().getStyle(), isNull);
  });

  testWidgets('Back keeps the answers of the page before', (tester) async {
    await show(tester, const AboutYouScreen());
    await tester.enterText(field('Name'), 'Sam');
    await press(tester, 'Continue');
    await tester.tap(find.bySemanticsLabel('Back'));
    await settle(tester);
    expect(find.widgetWithText(TextField, 'Sam'), findsOneWidget);
  });

  testWidgets('says what is wrong under the field and stays there', (tester) async {
    await show(tester, const AboutYouScreen());
    for (final wrong in ['7', '140', 'old']) {
      await tester.enterText(field('Age'), wrong);
      await press(tester, 'Continue');
      expect(find.text('Enter an age between 13 and 110.'), findsOneWidget, reason: wrong);
    }
    await tester.enterText(field('Age'), '34');
    await tester.pump();
    expect(find.text('Enter an age between 13 and 110.'), findsNothing);
  });

  testWidgets('height and weight in either unit, with friendly limits', (tester) async {
    await show(
      tester,
      const AboutYouScreen(
        profile: {'temp_unit': 'Fahrenheit', 'height_cm': 178, 'weight_kg': 70},
        only: AboutStep.size,
      ),
    );
    expect(find.widgetWithText(TextField, '5'), findsOneWidget);
    expect(find.widgetWithText(TextField, '10'), findsOneWidget);
    expect(find.widgetWithText(TextField, '154'), findsOneWidget);

    await press(tester, 'cm, kg');
    expect(find.widgetWithText(TextField, '178'), findsOneWidget); // not 177.8 rounded twice
    expect(find.widgetWithText(TextField, '70'), findsOneWidget);
    await tester.enterText(field('Height (cm)'), '20');
    await tester.enterText(field('Weight (kg)'), '900');
    await press(tester, 'Save');
    expect(find.text('Enter a height between 90 and 250 cm.'), findsOneWidget);
    expect(find.text('Enter a weight between 25 and 350 kg.'), findsOneWidget);

    await press(tester, 'ft, lb');
    await tester.enterText(field('Height (feet)'), '6');
    await tester.enterText(field('Inches'), '14');
    await press(tester, 'Save');
    expect(find.text('Use 0 to 11 inches.'), findsOneWidget);
    await tester.enterText(field('Inches'), '');
    await press(tester, 'Save');
    expect((await DatabaseService().getAbout()).heightCm, closeTo(182.9, 0.1));
  });

  testWidgets('fits a small phone with very large text', (tester) async {
    await show(tester, AboutYouScreen(onDone: (_) {}), size: const Size(320, 568), text: 2);
    for (final next in ['Continue', 'Continue', 'Continue', 'Continue', 'ft, lb', 'Continue', 'Triangle', 'Continue']) {
      expect(tester.takeException(), isNull, reason: 'before $next');
      await press(tester, next);
    }
    expect(find.bySemanticsLabel('Step 7 of 8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('going back from the model, the page before it can be saved again', (tester) async {
    await show(tester, AboutYouScreen(onDone: (_) {}));
    for (var i = 0; i < 6; i++) {
      await press(tester, 'Skip');
    }
    await press(tester, Wears.both.label);
    final save = find.descendant(of: find.byType(StyleSetupScreen), matching: find.byType(AppButton));
    await tester.ensureVisible(save.last);
    await tester.tap(save.last);
    await settle(tester);
    expect(find.byType(YourModelScreen), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back').last);
    await settle(tester);
    expect(find.byType(YourModelScreen), findsNothing);
    expect(tester.widget<AppButton>(save.last).loading, isFalse);
  });

  testWidgets('the button stays reachable above a keyboard', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await show(tester, const AboutYouScreen(), size: const Size(320, 568), text: 2);
    expect(tester.takeException(), isNull);
    await press(tester, 'Continue');
    expect(find.bySemanticsLabel('Step 2 of 8'), findsOneWidget);
  });
}
