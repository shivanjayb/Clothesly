import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/screens/looks_screen.dart';
import 'package:shivanjay/screens/piece_screen.dart';
import 'package:shivanjay/screens/rail_screen.dart';
import 'package:shivanjay/screens/wardrobe_screen.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/garment.dart';
import 'package:shivanjay/widgets/garment3d.dart';
import 'package:shivanjay/widgets/rail.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps clothes and looks the way the database does.
class _Server {
  bool refuseWrites = false;
  int hearts = 0; // favorite changes asked for
  final clothes = <Map<String, Object?>>[
    for (final (i, (name, category, tags)) in const [
      ('White Tee', 'T-shirt - Casual', ['warm']), ('Black Tee', 'T-shirt - Casual', ['warm']),
      ('Navy Wool Coat', 'Outerwear - Formal', ['cold', 'rainy']), ('Khaki Chinos', 'Pants - Casual', ['warm']),
      ('Denim Shorts', 'Pants - Casual', ['warm']), ('Navy Joggers', 'Pants - Sporty', ['warm']),
      ('White Sneakers', 'Shoes - Casual', ['warm']), ('Yellow Umbrella', 'Accessory', ['any']), //
    ].indexed)
      {'id': 's$i', 'user_id': 'me', 'name': name, 'category': category, 'image_url': null, 'weather_tags': tags, 'favorite': false},
  ];
  final looks = <Map<String, Object?>>[
    {
      'id': 'l1', 'user_id': 'me', 'name': 'Rainy Monday', 'occasion': 'Office', 'created_at': '2026-12-20T12:00:00Z',
      'pieces': [
        {'id': 's0', 'name': 'White Tee', 'category': 'T-shirt - Casual', 'image_url': null},
        {'id': 's3', 'name': 'Khaki Chinos', 'category': 'Pants - Casual', 'image_url': null},
      ],
    },
  ];

  Future<http.Response> answer(http.Request request) async {
    http.Response json(Object? body, [int status = 200]) =>
        http.Response(jsonEncode(body), status, request: request, headers: {'content-type': 'application/json'});
    final rows = switch (request.url.pathSegments.last) { 'clothes' => clothes, 'saved_looks' => looks, _ => <Map<String, Object?>>[] };
    if (request.method == 'GET') return json(rows);
    final change = request.body.isEmpty ? <String, Object?>{} : (jsonDecode(request.body) as Map).cast<String, Object?>();
    if (change.containsKey('favorite') && request.method == 'PATCH') hearts++;
    if (refuseWrites) return json({'message': 'no', 'code': '55000'}, 500);
    final id = request.url.queryParameters['id']?.replaceFirst('eq.', '');
    switch (request.method) {
      case 'PATCH':
        rows.firstWhere((r) => r['id'] == id).addAll(change);
      case 'DELETE':
        rows.removeWhere((r) => r['id'] == id);
      case 'POST':
        rows.insert(0, {'id': 'n${rows.length}', 'favorite': false, ...change});
    }
    return json([{'id': id}]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;

  setUpAll(PhotoLibrary.load);
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.createTempSync('clothesly').path,
    );
    return Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      httpClient: MockClient((request) => server.answer(request)),
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });

  setUp(() async {
    server = _Server();
    final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'me', 'exp': expires})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': expires, //
      'user': {
        'id': 'me', 'aud': 'authenticated', 'email': 'me@example.com', 'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
      },
    }));
  });

  /// Lets answers arrive and movements finish. The dot never stops pulsing, so
  /// there is nothing to settle.
  Future<void> wait(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(WidgetTester tester, {Size size = const Size(390, 844), double text = 1, ValueChanged<NavTab>? onNavTap, bool still = false}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), disableAnimations: still),
        child: child!,
      ),
      home: Scaffold(body: WardrobeScreen(key: UniqueKey(), onNavTap: onNavTap ?? (_) {})),
    ));
    await wait(tester);
    // The filter is remembered between visits, so every test starts from All.
    await reveal(tester, find.widgetWithText(ChoicePill, 'All'));
    await tester.tap(find.widgetWithText(ChoicePill, 'All'));
    await wait(tester);
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await wait(tester);
    for (var i = 0; i < 8 && find.bySemanticsLabel(RegExp('^Go to T-shirt')).evaluate().isEmpty &&
        find.bySemanticsLabel(RegExp('^T-shirt, .*Opens')).evaluate().isEmpty; i++) {
      await tester.fling(find.byType(PageView), const Offset(300, 0), 900);
      await wait(tester);
    }
    if (find.bySemanticsLabel(RegExp('^Go to T-shirt')).evaluate().isNotEmpty) {
      await tester.tap(find.bySemanticsLabel(RegExp('^Go to T-shirt')));
      await wait(tester);
    }
  }

  Finder wall(String type) => find.bySemanticsLabel(RegExp('^$type, .*Opens the rail'));

  testWidgets('walls change with the pills and with a swipe', (tester) async {
    await show(tester);
    expect(wall('T-shirt'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to Outerwear, 1 piece'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Go to Outerwear, 1 piece'));
    await wait(tester);
    expect(wall('Outerwear'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to T-shirt, 2 pieces'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to Pants, 3 pieces'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 900);
    await wait(tester);
    expect(wall('Pants'), findsOneWidget);
  });

  testWidgets('a filter shows its pieces and walks to their wall', (tester) async {
    await show(tester);
    await reveal(tester, find.widgetWithText(ChoicePill, 'Pants'));
    await tester.tap(find.widgetWithText(ChoicePill, 'Pants'));
    await wait(tester);
    expect(find.widgetWithText(GarmentCard, 'Khaki Chinos'), findsOneWidget);
    expect(find.widgetWithText(GarmentCard, 'White Tee'), findsNothing);
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await wait(tester);
    expect(wall('Pants'), findsOneWidget);
  });

  testWidgets('a wall opens its rail, and the front piece opens its page', (tester) async {
    await show(tester);
    await tester.tap(wall('T-shirt'));
    await wait(tester);
    expect(find.byType(RailScreen), findsOneWidget);
    expect(find.text('2 pieces'), findsOneWidget);
    expect(find.byType(PageDots), findsOneWidget);
    expect(find.text('Warm days'), findsOneWidget);

    await tester.fling(find.byType(Rail), const Offset(-200, 0), 600);
    await wait(tester);
    expect(find.text('Black Tee'), findsOneWidget);

    await tester.tap(find.text('See this piece'));
    await wait(tester);
    expect(find.byType(PieceScreen), findsOneWidget);
    expect(find.text('Black Tee'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('3D model, not your exact piece'), findsOneWidget);
    expect(find.text('Photo'), findsNothing);
  });

  testWidgets('a piece turns with a finger and with F, S and B', (tester) async {
    await show(tester);
    await openCard(tester, 'White Tee');
    await wait(tester);
    double turn() => (tester.widget<SideSwitch>(find.byType(SideSwitch)).turn).value;
    expect(turn(), 0);
    await tester.drag(find.byType(GarmentView).first, const Offset(120, 0), warnIfMissed: false); // the room around it takes the drag
    await tester.pump();
    expect(turn(), greaterThan(0.8));
    await tester.tap(find.bySemanticsLabel('Show the back'));
    await wait(tester, 24);
    expect(cos(turn()), closeTo(-1, 0.01));
    await tester.tap(find.bySemanticsLabel('Show the front'));
    await wait(tester, 24);
    expect(cos(turn()), closeTo(1, 0.01));
  });

  testWidgets('a piece without a model does not pretend to turn', (tester) async {
    await show(tester);
    await openCard(tester, 'Yellow Umbrella');
    await wait(tester);
    expect(find.byType(SideSwitch), findsNothing);
    expect(find.text('Drag to turn'), findsNothing);
    expect(find.text('Drawing, not your exact piece'), findsOneWidget);
  });

  testWidgets('a favorite shows at once, stays when saved and rolls back when not', (tester) async {
    await show(tester);
    final heart = find.bySemanticsLabel('Favorite White Tee');
    bool on() => tester.widget<IconCircleButton>(find.ancestor(of: heart, matching: find.byType(IconCircleButton)).first).selected!;
    await reveal(tester, heart);
    await tester.tap(heart);
    await tester.pump();
    expect(on(), isTrue);
    await wait(tester);
    expect(server.clothes.first['favorite'], isTrue);

    server.refuseWrites = true;
    await tester.tap(heart);
    await tester.pump(Duration.zero);
    await wait(tester);
    expect(on(), isTrue);
    expect(find.textContaining("Couldn't save your favorite"), findsOneWidget);
  });

  testWidgets('quick taps on a heart end on the last one', (tester) async {
    await show(tester);
    final heart = find.bySemanticsLabel('Favorite White Tee');
    await reveal(tester, heart);
    for (var i = 0; i < 3; i++) {
      await tester.tap(heart);
    }
    await wait(tester);
    expect(server.clothes.first['favorite'], isTrue);
    expect(server.hearts, lessThanOrEqualTo(3));
  });

  testWidgets('a removed piece can be brought back, heart and all', (tester) async {
    server.clothes[0]['favorite'] = true;
    await show(tester);
    await openCard(tester, 'White Tee');
    await wait(tester);
    await reveal(tester, find.text('Remove'));
    await tester.tap(find.text('Remove'));
    await wait(tester);
    await tester.tap(find.text('Remove from wardrobe'));
    await wait(tester);
    expect(find.byType(PieceScreen), findsNothing);
    expect(server.clothes.any((c) => c['name'] == 'White Tee'), isFalse);
    expect(find.text('Removed “White Tee”'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await wait(tester);
    expect(server.clothes.firstWhere((c) => c['name'] == 'White Tee')['favorite'], isTrue);
  });

  testWidgets('a piece that could not be removed is still there', (tester) async {
    await show(tester);
    await openCard(tester, 'White Tee');
    await wait(tester);
    server.refuseWrites = true;
    await reveal(tester, find.text('Remove'));
    await tester.tap(find.text('Remove'));
    await wait(tester);
    await tester.tap(find.text('Remove from wardrobe'));
    await wait(tester);
    expect(find.textContaining("Couldn't remove"), findsOneWidget);
    expect(find.widgetWithText(GarmentCard, 'White Tee'), findsOneWidget);
  });

  testWidgets('removing the last piece of a type leaves its rail', (tester) async {
    await show(tester);
    await tester.tap(find.bySemanticsLabel('Go to Outerwear, 1 piece'));
    await wait(tester);
    await tester.tap(wall('Outerwear'));
    await wait(tester);
    await tester.tap(find.text('See this piece'));
    await wait(tester);
    await reveal(tester, find.text('Remove'));
    await tester.tap(find.text('Remove'));
    await wait(tester);
    await tester.tap(find.text('Remove from wardrobe'));
    await wait(tester);
    expect(find.byType(RailScreen), findsNothing);
    expect(find.byType(WardrobeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a piece is edited in place and added from the plus', (tester) async {
    await show(tester);
    await openCard(tester, 'White Tee');
    await wait(tester);
    await reveal(tester, find.text('Edit'));
    await tester.tap(find.text('Edit'));
    await wait(tester);
    await tester.enterText(find.byType(TextField), 'Cream Tee');
    await reveal(tester, find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await wait(tester);
    expect(find.text('Changes saved'), findsOneWidget);
    expect(find.text('Cream Tee'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back'));
    await wait(tester);

    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await wait(tester);
    await tester.tap(find.bySemanticsLabel('Add a piece'));
    await wait(tester);
    expect(find.text('Scan with photos'), findsOneWidget);
    await tester.tap(find.text('Add one by hand'));
    await wait(tester);
    expect(find.text('Add a photo'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Olive Jacket');
    await reveal(tester, find.text('Add to wardrobe'));
    await tester.tap(find.text('Add to wardrobe'));
    await wait(tester);
    expect(find.text('Added to your wardrobe'), findsOneWidget);
    expect(server.clothes.first['name'], 'Olive Jacket');
  });

  testWidgets('back asks before it throws away what was typed', (tester) async {
    await show(tester, size: const Size(390, 1200));
    Future<void> open() async {
      await tester.tap(find.bySemanticsLabel('Add a piece'));
      await wait(tester);
      await tester.tap(find.text('Add one by hand'));
      await wait(tester);
    }

    await open();
    await tester.binding.handlePopRoute();
    await wait(tester);
    expect(find.text('Add a photo'), findsNothing, reason: 'nothing was typed');

    await open();
    await tester.enterText(find.byType(TextField), 'Olive Jacket');
    await tester.binding.handlePopRoute();
    await wait(tester);
    expect(find.text('Discard this piece?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await wait(tester);
    expect(find.text('Olive Jacket'), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await wait(tester);
    await tester.flingFrom(tester.getTopLeft(find.text('Add a piece').last) - const Offset(-150, 24), const Offset(0, 600), 2000); // by its handle
    await wait(tester);
    expect(find.text('Discard this piece?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await wait(tester);
    expect(find.text('Olive Jacket'), findsOneWidget);

    await tester.tapAt(const Offset(200, 5)); // beside the sheet
    await wait(tester);
    await tester.tap(find.text('Discard'));
    await wait(tester);
    expect(find.text('Add a photo'), findsNothing);
  });

  testWidgets('photos to choose from are told apart without a connection', (tester) async {
    await show(tester);
    await tester.tap(find.bySemanticsLabel('Add a piece'));
    await wait(tester);
    await tester.tap(find.text('Add one by hand'));
    await wait(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); // the library, loaded outside the test's clock
    await wait(tester);
    final photos = tester.widgetList<GarmentPicture>(find.byType(GarmentPicture)).where((p) => p.imageUrl?.startsWith('http') ?? false);
    expect(photos.map((p) => p.name).toSet(), hasLength(greaterThan(3)), reason: 'without a connection their drawings differ');
  });

  testWidgets('saved looks open, and are deleted only when asked twice', (tester) async {
    await show(tester);
    await reveal(tester, find.text('Saved looks'));
    await tester.tap(find.text('Saved looks'));
    await wait(tester);
    expect(find.text('Rainy Monday'), findsOneWidget);
    expect(find.text('Office, Dec 20, 2026'), findsOneWidget);
    await tester.tap(find.text('Rainy Monday'));
    await wait(tester);
    expect(find.widgetWithText(GarmentCard, 'Khaki Chinos'), findsOneWidget);
    await reveal(tester, find.text('Delete look'));
    await tester.tap(find.text('Delete look'));
    await wait(tester);
    expect(server.looks, hasLength(1));
    await tester.tap(find.text('Delete look'));
    await wait(tester);
    expect(server.looks, isEmpty);
    expect(find.text('No saved looks yet'), findsOneWidget);
  });

  testWidgets('with no looks, the next step is Today', (tester) async {
    server.looks.clear();
    NavTab? to;
    await show(tester, onNavTap: (tab) => to = tab);
    await reveal(tester, find.text('Saved looks'));
    await tester.tap(find.text('Saved looks'));
    await wait(tester);
    await tester.tap(find.text('Go to Today'));
    await wait(tester);
    expect(find.byType(LooksScreen), findsNothing);
    expect(to, NavTab.home);
  });

  for (final still in [false, true]) {
    testWidgets('fits a small phone with text twice the size${still ? ', without motion' : ''}', (tester) async {
      await show(tester, size: const Size(320, 568), text: 2, still: still);
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      for (var y = 0.0; y < page.maxScrollExtent; y += 300) {
        page.jumpTo(y);
        await tester.pump(const Duration(milliseconds: 100));
      }
      page.jumpTo(0);
      await wait(tester);
      await reveal(tester, wall('T-shirt'));
      await tester.tap(wall('T-shirt'));
      await wait(tester);
      await reveal(tester, find.text('See this piece'));
      await tester.tap(find.text('See this piece'));
      await wait(tester);
      await reveal(tester, find.text('Edit'));
      expect(find.byType(PieceScreen), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await wait(tester);
      await reveal(tester, find.text('Save changes'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('looks fit a small phone with text twice the size${still ? ', without motion' : ''}', (tester) async {
      await show(tester, size: const Size(320, 568), text: 2, still: still);
      await reveal(tester, find.text('Saved looks'));
      await tester.tap(find.text('Saved looks'));
      await wait(tester);
      await reveal(tester, find.text('Rainy Monday'));
      await tester.tap(find.text('Rainy Monday'));
      await wait(tester);
      await reveal(tester, find.text('Delete look'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('guests keep a wardrobe on the phone, and hear how to keep it in an account', (tester) async {
    await tester.runAsync(() => Supabase.instance.client.auth.signOut(scope: SignOutScope.local));
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Scaffold(body: WardrobeScreen(onNavTap: (_) {}))));
    await wait(tester);
    expect(find.text('Your wardrobe is empty'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Saved looks', skipOffstage: false), findsOneWidget); // looks can be kept before any clothes
    await tester.tap(find.bySemanticsLabel('Add a piece').first);
    await wait(tester);
    await tester.tap(find.text('Add one by hand'));
    await wait(tester);
    await tester.enterText(find.byType(TextField), 'Navy Tee');
    await reveal(tester, find.text('Add to wardrobe'));
    await tester.tap(find.text('Add to wardrobe'));
    await wait(tester);
    await reveal(tester, find.text('Saved on this phone. Sign in to keep it in an account too.'));
    await reveal(tester, find.widgetWithText(GarmentCard, 'Navy Tee'));
    expect(server.clothes.any((c) => c['name'] == 'Navy Tee'), isFalse);
  });

  group('what goes with a piece', () {
    Map<String, dynamic> piece(String name, String category) => {'id': name, 'name': name, 'category': category};
    final tee = piece('Coral Tee', 'T-shirt - Casual');

    test('other parts of the outfit, in quiet colors', () {
      final owned = [
        tee, piece('White Tee', 'T-shirt - Casual'), piece('Navy Chinos', 'Pants - Casual'), piece('White Sneakers', 'Shoes - Casual'), //
      ];
      expect(pairsWith(tee, owned).map((p) => p['name']), ['Navy Chinos', 'White Sneakers']);
    });

    test('never a clash, a dress under a top, or a guess', () {
      expect(
        pairsWith(tee, [
          piece('Emerald Trousers', 'Pants - Casual'), piece('Navy Midi Dress', 'Dress - Casual'), piece('Old trousers', 'Pants - Casual'), //
        ]),
        isEmpty,
      );
      expect(pairsWith(piece('Lucky top', 'Top - Casual'), [piece('Navy Chinos', 'Pants - Casual')]), isEmpty);
    });

    test('a color is only named when the piece names it', () {
      expect(colourOf(piece('Grey Hoodie', 'Hoodie'))!.name, 'Gray');
      expect(colourOf(piece('Tank top', 'Top')), isNull);
      expect(weatherOf({'weather_tags': ['cold', 'rainy']}), 'Cold or rainy days');
      expect(weatherOf({'weather_tags': ['any']}), 'Any weather');
      expect(weatherOf({}), isNull);
    });
  });
}

/// Brings something on the page into view, clear of its edges.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  final page = find.byType(Scrollable);
  for (var i = 0; i < 30 && finder.evaluate().isEmpty; i++) {
    await tester.drag(page.first, const Offset(0, -200), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
  }
  await Scrollable.ensureVisible(tester.element(finder.first), alignment: 0.5);
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> openCard(WidgetTester tester, String name) async {
  final card = find.widgetWithText(GarmentCard, name);
  await reveal(tester, card);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.tap(card);
}
