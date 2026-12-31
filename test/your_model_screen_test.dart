import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/screens/your_model_screen.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/garment3d.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Nobody is signed in here: the page works for guests too.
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

  final db = DatabaseService();
  setUp(() async {
    await db.saveAbout(const AboutYou());
    await db.saveStyle(null);
    await db.saveModel({'figure': null, 'size': null, 'hair': null, 'hair_color': null});
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester tester, {Size size = const Size(390, 844), double text = 1, bool? Function(bool?)? closed}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final saved =
                await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const YourModelScreen()));
            closed?.call(saved);
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, Finder it) async {
    await tester.ensureVisible(it);
    await tester.pump();
    await tester.tap(it);
    await settle(tester);
  }

  BodyModel shown(WidgetTester tester) => tester.widget<DressedModel>(find.byType(DressedModel)).who!;

  testWidgets('every choice shows at once, and is kept when saved', (tester) async {
    bool? saved;
    await show(tester, closed: (s) => saved = s);
    expect(shown(tester), const BodyModel());
    expect(tester.widget<AppButton>(find.widgetWithText(AppButton, 'Save my model')).onPressed, isNull); // nothing to save yet

    await press(tester, find.text('Woman'));
    expect(shown(tester).figure, Figure.woman);
    await press(tester, find.bySemanticsLabel(RegExp('^Triangle')));
    expect(shown(tester).shape, BodyShape.triangle);
    await press(tester, find.bySemanticsLabel('Deep, warm'));
    expect(shown(tester).skin, BodyModel.skinTones[3][2]);
    await press(tester, find.text('Long'));
    await press(tester, find.bySemanticsLabel('Black'));
    expect((shown(tester).wornHair, shown(tester).hairColor), (Hair.long, BodyModel.hairColors.first.$1));
    expect(BodyModel.current.value, const BodyModel()); // the other screens wait for Save

    final chosen = shown(tester);
    await press(tester, find.text('Save my model'));
    expect(saved, isTrue);
    expect(BodyModel.current.value, chosen);
    // The swatch says the words the palettes go by.
    final style = (await db.getStyle())!;
    expect((style.depth, style.undertone, style.body), (SkinDepth.deep, Undertone.warm, BodyShape.triangle));
  });

  testWidgets('the clothes suggested go with the model, until they said otherwise', (tester) async {
    Future<Wears> pick(String figure) async {
      await show(tester);
      await press(tester, find.text(figure));
      await press(tester, find.text('Save my model'));
      return (await db.getStyle())!.wears;
    }

    await db.saveStyle(const StyleProfile(body: BodyShape.oval)); // as saved with a shape and no gender
    expect(await pick('Woman'), Wears.womenswear);
    expect(await pick('Man'), Wears.menswear);
    await db.saveStyle(const StyleProfile(body: BodyShape.oval, wears: Wears.both));
    expect(await pick('Woman'), Wears.both);
  });

  testWidgets('a shape picked by hand is saved as it was shown, also when it is the one from the photo', (tester) async {
    await db.saveStyle(const StyleProfile(body: BodyShape.oval));
    await db.saveModel({'shoulders': 1.1, 'waist': 1.2, 'hips': 1.0});
    await show(tester);
    expect(shown(tester).measured, const Proportions(1.1, 1.2, 1.0));
    await press(tester, find.bySemanticsLabel(RegExp('^Triangle')));
    await press(tester, find.bySemanticsLabel(RegExp('^Oval')));
    final chosen = shown(tester);
    expect(chosen.proportions, Proportions.of(BodyShape.oval));
    await press(tester, find.text('Save my model'));
    expect(BodyModel.current.value, chosen);
  });

  testWidgets('starts from the answers, without calling anyone anything', (tester) async {
    await db.saveAbout(const AboutYou(gender: Gender.man, heightCm: 170, weightKg: 100));
    await show(tester);
    expect(shown(tester).figure, Figure.man);
    expect(shown(tester).size, greaterThan(.9));
    for (final word in ['overweight', 'BMI', 'kg', 'fat', 'thin', 'ideal', 'normal']) {
      expect(find.textContaining(word), findsNothing, reason: word);
    }
  });

  testWidgets('the outfit can be hidden and shown', (tester) async {
    await show(tester);
    int layers() => (tester.widget<CustomPaint>(find.descendant(of: find.byType(DressedModel), matching: find.byType(CustomPaint))).painter
            as dynamic)
        .parts
        .length as int;
    final plain = layers();
    await press(tester, find.text('Show outfit'));
    expect(layers(), plain + 3);
    await press(tester, find.text('Hide outfit'));
    expect(layers(), plain);
  });

  testWidgets('a phone on its side leaves room for the choices', (tester) async {
    for (final (size, text) in const [(Size(568, 320), 1.0), (Size(568, 320), 2.0), (Size(844, 390), 1.3)]) {
      await show(tester, size: size, text: text);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(SingleChildScrollView)).height, greaterThan(200), reason: '$size');
      expect(tester.getSize(find.byType(DressedModel)).height, greaterThan(200), reason: '$size');
      await press(tester, find.text('Woman'));
      expect(shown(tester).figure, Figure.woman);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('fits a small phone with very large text', (tester) async {
    await db.saveModel({'figure': 'woman'});
    await show(tester, size: const Size(320, 568), text: 2);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -3000));
    await settle(tester);
    expect(tester.takeException(), isNull);
  });
}
