import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shivanjay/main.dart';
import 'package:shivanjay/screens/create_account_screen.dart';
import 'package:shivanjay/screens/ideas_screen.dart' show LookPicture;
import 'package:shivanjay/screens/piece_screen.dart' show toast;
import 'package:shivanjay/screens/signin_screen.dart';
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/reminder.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/broken.dart';
import 'package:shivanjay/widgets/hour_timeline.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'whole_app.dart';

/// The whole app on every kind of screen Google Play sends it to: nothing may
/// overflow, and it has to open with no internet at all.
const _sizes = <(String, Size, double)>[
  ('a small phone', Size(320, 568), 1),
  ('a short phone', Size(360, 640), 1),
  ('a small phone with the largest text', Size(320, 568), 2),
  ('a phone with larger text', Size(360, 800), 1.25),
  ('a phone with the largest text', Size(360, 800), 2),
  ('a phone on its side', Size(800, 360), 1),
  ('a large phone on its side', Size(844, 390), 1),
  ('a phone on its side with larger text', Size(800, 360), 1.25),
  ('a small phone on its side with large text', Size(568, 320), 1.5),
  ('an open foldable', Size(673, 841), 1),
  ('a tablet', Size(1280, 800), 1),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(startWholeApp);
  setUp(signInSample);

  Future<void> wait(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> onScreen(WidgetTester tester, Size size, double text, Widget app, {FakeViewPadding edges = const FakeViewPadding(top: 24, bottom: 24)}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..padding = edges
      ..viewPadding = edges;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    LocationService.forget();
    await tester.pumpWidget(app);
    await wait(tester);
  }

  /// Down the whole page and back up, so every part of it is drawn.
  Future<void> look(WidgetTester tester, {Finder? until}) async {
    var seen = until == null || until.evaluate().isNotEmpty;
    final page = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
    if (page.evaluate().isEmpty) return;
    final position = tester.state<ScrollableState>(page.first).position;
    for (var i = 0; i < 60 && position.pixels < position.maxScrollExtent; i++) {
      position.jumpTo((position.pixels + 250).clamp(0, position.maxScrollExtent));
      await tester.pump(const Duration(milliseconds: 60));
      seen = seen || until!.evaluate().isNotEmpty;
    }
    expect(seen, isTrue, reason: 'never showed $until');
    await wait(tester, 4);
  }

  /// Nothing complains when the list of pieces runs over what is under it.
  Future<void> outfitClearOfHours(WidgetTester tester) async {
    final last = find.text('Yellow Umbrella');
    for (var i = 0; i < 40 && last.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100))); // files are read in real time
      await wait(tester, 2);
    }
    await wait(tester);
    final hours = find.byType(HourTimeline, skipOffstage: false); // not made yet when it is far below
    if (hours.evaluate().isNotEmpty) expect(tester.getRect(last.first).bottom, lessThan(tester.getRect(hours).top));
  }

  /// The first thing they see: the whole model with its button, clear of the
  /// tab bar, the weather, the plus button and the list of pieces.
  void modelClear(WidgetTester tester, String name) {
    Rect at(Finder f) => tester.getRect(f.first);
    // The figure keeps to the middle of its picture, about a third as wide as it is tall.
    final picture = at(find.byType(LookPicture)), side = (picture.width - picture.height * .4).clamp(0, 400) / 2;
    final model = Rect.fromLTRB(picture.left + side, picture.top, picture.right - side, picture.bottom);
    final edit = at(find.bySemanticsLabel('Change your model'));
    final bar = at(find.byType(ClotheslyBottomNav)), plus = at(find.bySemanticsLabel('Add a piece to your wardrobe'));
    expect(edit.bottom, lessThanOrEqualTo(bar.top), reason: 'button over the tab bar on $name');
    expect(edit.right, lessThanOrEqualTo(tester.view.physicalSize.width), reason: name);
    expect(edit.overlaps(model) || edit.overlaps(plus) || model.overlaps(plus), isFalse, reason: 'the model, its button and the plus on $name');
    expect(model.height, greaterThan(100), reason: name);
    for (final words in [find.text('52°'), find.text('Burgundy Sweater'), find.text('Yellow Umbrella'), find.text('Portland')]) {
      if (words.evaluate().isEmpty) continue;
      expect(at(words).overlaps(edit), isFalse, reason: '$words under the button on $name');
      expect(at(words).overlaps(model), isFalse, reason: '$words ${at(words)} under the model $model on $name');
    }
  }

  Finder tab(NavTab tab) => find.descendant(
      of: find.byType(ClotheslyBottomNav),
      matching: find.text(switch (tab) { NavTab.home => 'Today', NavTab.forecast => 'Forecast', NavTab.wardrobe => 'Wardrobe', NavTab.profile => 'Profile' }));

  final reminderHere = TargetPlatformVariant.only(TargetPlatform.android);

  for (final (name, size, text) in _sizes) {
    testWidgets('every tab fits $name', (tester) => http.runWithClient(() async {
      await onScreen(tester, size, text, const ClotheslyApp());
      for (final t in NavTab.values) {
        if (t != NavTab.home) await tester.tap(tab(t));
        await wait(tester);
        if (t == NavTab.home) {
          await outfitClearOfHours(tester);
          modelClear(tester, name);
        }
        final shows = switch (t) { NavTab.home || NavTab.forecast => '52°', NavTab.wardrobe => '6 pieces', NavTab.profile => 'Architect' };
        await look(tester, until: find.text(shows));
        expect(tester.takeException(), isNull, reason: '${t.name} on $name');
      }
    }, () => MockClient(sampleInternet)), variant: reminderHere);

    testWidgets('signing in and up fits $name', (tester) async {
      for (final page in const [SignInScreen(), CreateAccountScreen()]) {
        await onScreen(tester, size, text, MaterialApp(theme: AppTheme.theme, home: page));
        await look(tester);
        expect(tester.takeException(), isNull, reason: '$page on $name');
      }
    }, variant: reminderHere);
  }

  testWidgets('an ordinary phone shows the pieces beside the model, clear of the tab bar', (tester) => http.runWithClient(() async {
    await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp(), edges: const FakeViewPadding(top: 47, bottom: 34));
    await outfitClearOfHours(tester);
    expect(tester.getRect(find.text('Yellow Umbrella').first).bottom, lessThan(tester.getRect(find.byType(ClotheslyBottomNav)).top));

    // The round buttons are drawn at 44, in line with the page, and take touches in 48.
    final plus = find.bySemanticsLabel('Add a piece to your wardrobe'), play = find.bySemanticsLabel('Play the next hours');
    expect(tester.getRect(find.descendant(of: plus, matching: find.byType(Panel))).right, 390 - Space.gutter);
    expect(tester.getRect(find.descendant(of: play, matching: find.byType(DecoratedBox)).first).left, Space.gutter);
    for (final button in [plus, play]) {
      expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
    }
  }, () => MockClient(sampleInternet)), variant: reminderHere);

  testWidgets('opens without internet, says so, and every tab still works', (tester) => http.runWithClient(() async {
    online = false;
    await onScreen(tester, const Size(360, 800), 1, const ClotheslyApp());
    // The database client tries again for seven seconds before it gives up.
    for (var i = 0; i < 10 && find.text('Try again').evaluate().isEmpty; i++) {
      await wait(tester, 7);
    }
    expect(find.text('Try again'), findsWidgets);
    for (final t in NavTab.values.skip(1)) {
      await tester.tap(tab(t));
      await wait(tester);
      expect(tester.takeException(), isNull, reason: t.name);
    }
    online = true;
    await tester.tap(tab(NavTab.home));
    await wait(tester, 20);
    expect(find.text('Try again'), findsNothing);
    await wait(tester, 60); // the other tabs' last tries
  }, () => MockClient(sampleInternet)), variant: reminderHere);

  group('signed out', () {
    setUp(() => Supabase.instance.client.auth.signOut(scope: SignOutScope.local));

    testWidgets('a guest with the hinge of a foldable down the middle', (tester) => http.runWithClient(() async {
      tester.view.displayFeatures = const [
        DisplayFeature(bounds: Rect.fromLTWH(420, 0, 0, 720), type: DisplayFeatureType.fold, state: DisplayFeatureState.postureHalfOpened),
      ];
      await onScreen(tester, const Size(841, 720), 1, const ClotheslyApp(fromReminder: true));
      await look(tester);
      expect(tester.takeException(), isNull);
    }, () => MockClient(sampleInternet)), variant: reminderHere);
  });

  group('the reminder and the phone', () {
    testWidgets('a tap on the reminder comes back to Today from any page', (tester) => http.runWithClient(() async {
      await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp());
      await tester.tap(tab(NavTab.profile));
      await wait(tester);
      tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => const Text('a page on top')));
      await wait(tester);
      expect(find.text('a page on top'), findsOneWidget);
      await messenger.handlePlatformMessage('clothesly/reminder', const StandardMethodCodec().encodeMethodCall(const MethodCall('tapped')), null);
      await wait(tester);
      expect(find.text('a page on top'), findsNothing);
      expect(tester.widget<ClotheslyBottomNav>(find.byType(ClotheslyBottomNav)).activeTab, NavTab.home);
    }, () => MockClient(sampleInternet)), variant: reminderHere);

    testWidgets('Back goes to Today before it leaves', (tester) => http.runWithClient(() async {
      await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp());
      NavTab open() => tester.widget<ClotheslyBottomNav>(find.byType(ClotheslyBottomNav)).activeTab;
      await tester.tap(tab(NavTab.wardrobe));
      await wait(tester);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await wait(tester);
      expect(open(), NavTab.home);
      expect(await tester.binding.handlePopRoute(), isFalse); // Android closes the app
    }, () => MockClient(sampleInternet)), variant: reminderHere);

    testWidgets('comes back to the same tab after Android closed it', (tester) => http.runWithClient(() async {
      await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp());
      await tester.tap(tab(NavTab.wardrobe));
      await wait(tester);
      await tester.restartAndRestore();
      await wait(tester);
      expect(tester.widget<ClotheslyBottomNav>(find.byType(ClotheslyBottomNav)).activeTab, NavTab.wardrobe);
    }, () => MockClient(sampleInternet)), variant: reminderHere);

    testWidgets('opens again after Android closed it in the first visit', (tester) => http.runWithClient(() async {
      await tester.runAsync(() => Supabase.instance.client.auth.signOut(scope: SignOutScope.local));
      await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp());
      await tester.ensureVisible(find.text('Browse as a guest'));
      await wait(tester);
      await tester.tap(find.text('Browse as a guest'));
      await wait(tester);
      await tester.tap(tab(NavTab.wardrobe));
      await wait(tester);
      await tester.restartAndRestore();
      await wait(tester);
      expect(tester.takeException(), isNull);
      expect(tester.widget<ClotheslyBottomNav>(find.byType(ClotheslyBottomNav)).activeTab, NavTab.wardrobe);
    }, () => MockClient(sampleInternet)), variant: reminderHere);

    testWidgets('doesn’t ask someone to sign in again when Android closed it just after they did', (tester) => http.runWithClient(() async {
      await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp());
      await tester.runAsync(() => Supabase.instance.client.auth.signOut(scope: SignOutScope.local));
      replaceAll(tester.state<NavigatorState>(find.byType(Navigator).first), const SignInScreen());
      await wait(tester);
      expect(find.byType(SignInScreen), findsOneWidget);
      await tester.runAsync(signInSample);
      await tester.restartAndRestore();
      await wait(tester);
      expect(find.byType(SignInScreen), findsNothing);
      expect(find.byType(ClotheslyBottomNav), findsOneWidget);
    }, () => MockClient(sampleInternet)), variant: reminderHere);

    testWidgets('Undo for a piece goes when its owner signs out', (tester) => http.runWithClient(() async {
      await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp());
      toast(tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first), 'Removed “Coat”', action: SnackBarAction(label: 'Undo', onPressed: () {})).ignore();
      await wait(tester, 4);
      expect(find.text('Undo'), findsOneWidget);
      await tester.runAsync(() => Supabase.instance.client.auth.signOut(scope: SignOutScope.local));
      replaceAll(tester.state<NavigatorState>(find.byType(Navigator).first), const SignInScreen());
      await wait(tester, 4);
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.text('Undo'), findsNothing); // it would put the piece in the next person's wardrobe
      await wait(tester, 60);
    }, () => MockClient(sampleInternet)), variant: reminderHere);

    testWidgets('no reminder where there is no phone', (tester) async {
      expect(Reminder.available, isFalse);
      expect(await Reminder.wasTapped(), isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  testWidgets('something that fails to draw says so, however little room it has', (tester) async {
    for (final size in const [Size(360, 800), Size(120, 40)]) {
      await tester.pumpWidget(Center(child: SizedBox.fromSize(size: size, child: const BrokenPart())));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('didn’t load'), findsOneWidget);
    }
    // In a row or a list it gets no limits at all.
    await tester.pumpWidget(const Directionality(textDirection: TextDirection.ltr, child: Row(children: [Flexible(child: BrokenPart())])));
    expect(tester.takeException(), isNull);
    var tries = 0;
    await tester.pumpWidget(BrokenStart(onRetry: () => tries++));
    await tester.tap(find.text('Try again'));
    expect(tries, 1);
  });
}
