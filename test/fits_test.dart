import 'dart:convert';
import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/main.dart';
import 'package:shivanjay/screens/create_account_screen.dart';
import 'package:shivanjay/screens/ideas_screen.dart' show LookPicture;
import 'package:shivanjay/screens/signin_screen.dart';
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/services/reminder.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/broken.dart';
import 'package:shivanjay/widgets/hour_timeline.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The whole app on every kind of screen Google Play sends it to: nothing may
/// overflow, and it has to open with no internet at all.
bool _online = true;

Future<http.Response> _internet(http.Request request) async {
  if (!_online) throw http.ClientException('offline');
  http.Response json(Object body) => http.Response(jsonEncode(body), 200, request: request, headers: {'content-type': 'application/json'});
  List<Object> say(String v) => [{'value': v}];
  if (request.url.host == 'wttr.in') {
    return json({
      'current_condition': [
        {'temp_C': '11', 'FeelsLikeC': '9', 'windspeedKmph': '18', 'humidity': '82', 'weatherDesc': say('Patchy light rain with thunder')},
      ],
      'request': [{'query': 'Portland'}],
      'nearest_area': [{'areaName': say('Portland'), 'country': say(''), 'region': say(''), 'latitude': '45.5', 'longitude': '-122.6'}],
      'weather': [
        for (var d = 0; d < 3; d++)
          {
            'date': DateTime.now().add(Duration(days: d)).toIso8601String().substring(0, 10),
            'maxtempC': '14', 'mintempC': '8', 'uvIndex': '3', //
            'hourly': [
              for (var h = 0; h < 8; h++)
                {'time': '${h * 300}', 'tempC': '${8 + h}', 'chanceofrain': '70', 'weatherDesc': say('Patchy light rain with thunder')},
            ],
          },
      ],
    });
  }
  if (request.url.host.startsWith('air-quality')) return json({'current': {'us_aqi': 42}});
  final rows = switch (request.url.pathSegments.lastOrNull) {
    'profiles' => [
        {
          'id': 'me', 'full_name': 'Alexandra Montgomery-Fitzgerald', 'location': 'Portland', 'temp_unit': 'Fahrenheit',
          'birth_year': 1998, 'gender': 'woman', 'ethnicity': 'South Asian', 'job': 'Architect', 'height_cm': 178, 'weight_kg': 74.5,
          'face_shape': 'oval', 'skin_depth': 'brown', 'undertone': 'warm', 'body_shape': 'rectangle', 'wears': 'womenswear', //
        },
      ],
    'clothes' => [
        for (final (i, (name, category)) in const [
          ('Burgundy Sweater', 'Hoodie - Casual'), ('White Tee', 'T-shirt - Casual'), ('Navy Rain Jacket', 'Outerwear - Casual'),
          ('Khaki Chinos', 'Pants - Casual'), ('White Sneakers', 'Shoes - Casual'), ('Yellow Umbrella', 'Accessory'), //
        ].indexed)
          {'id': 's$i', 'user_id': 'me', 'name': name, 'category': category, 'image_url': null, 'weather_tags': ['any'], 'favorite': i == 0},
      ],
    _ => <Object>[],
  };
  final one = request.headers['Accept']?.contains('vnd.pgrst.object') ?? false;
  return json(one && rows.isNotEmpty ? rows.first : rows);
}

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

  setUpAll(() async {
    await (PhotoLibrary.load(), OutfitCatalog.load(), RecentLooks.load()).wait; // once, outside the clock of whichever test comes first
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => Directory.systemTemp.createTempSync('clothesly').path);
    // Location is refused, so the saved city is used.
    for (final name in const ['flutter.baseflow.com/geolocator', 'flutter.baseflow.com/geolocator_android']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => 1);
    }
    messenger.setMockMethodCallHandler(
        const MethodChannel('clothesly/reminder'), (call) async => call.method == 'status' ? {'minutes': 450, 'allowed': false} : null);
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      httpClient: MockClient(_internet),
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });

  setUp(() async {
    _online = true;
    final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'me', 'exp': expires})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': expires, //
      'user': {
        'id': 'me', 'aud': 'authenticated', 'email': 'alexandra.montgomery@example.com', 'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
      },
    }));
  });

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
    }, () => MockClient(_internet)), variant: reminderHere);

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
  }, () => MockClient(_internet)), variant: reminderHere);

  testWidgets('opens without internet, says so, and every tab still works', (tester) => http.runWithClient(() async {
    _online = false;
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
    _online = true;
    await tester.tap(tab(NavTab.home));
    await wait(tester, 20);
    expect(find.text('Try again'), findsNothing);
    await wait(tester, 60); // the other tabs' last tries
  }, () => MockClient(_internet)), variant: reminderHere);

  group('signed out', () {
    setUp(() => Supabase.instance.client.auth.signOut(scope: SignOutScope.local));

    testWidgets('a guest with the hinge of a foldable down the middle', (tester) => http.runWithClient(() async {
      tester.view.displayFeatures = const [
        DisplayFeature(bounds: Rect.fromLTWH(420, 0, 0, 720), type: DisplayFeatureType.fold, state: DisplayFeatureState.postureHalfOpened),
      ];
      await onScreen(tester, const Size(841, 720), 1, const ClotheslyApp(fromReminder: true));
      await look(tester);
      expect(tester.takeException(), isNull);
    }, () => MockClient(_internet)), variant: reminderHere);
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
    }, () => MockClient(_internet)), variant: reminderHere);

    testWidgets('Back goes to Today before it leaves', (tester) => http.runWithClient(() async {
      await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp());
      NavTab open() => tester.widget<ClotheslyBottomNav>(find.byType(ClotheslyBottomNav)).activeTab;
      await tester.tap(tab(NavTab.wardrobe));
      await wait(tester);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await wait(tester);
      expect(open(), NavTab.home);
      expect(await tester.binding.handlePopRoute(), isFalse); // Android closes the app
    }, () => MockClient(_internet)), variant: reminderHere);

    testWidgets('comes back to the same tab after Android closed it', (tester) => http.runWithClient(() async {
      await onScreen(tester, const Size(390, 844), 1, const ClotheslyApp());
      await tester.tap(tab(NavTab.wardrobe));
      await wait(tester);
      await tester.restartAndRestore();
      await wait(tester);
      expect(tester.widget<ClotheslyBottomNav>(find.byType(ClotheslyBottomNav)).activeTab, NavTab.wardrobe);
    }, () => MockClient(_internet)), variant: reminderHere);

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
    }, () => MockClient(_internet)), variant: reminderHere);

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
