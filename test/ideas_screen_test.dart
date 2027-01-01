import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/screens/ideas_screen.dart';
import 'package:shivanjay/services/ai_service.dart';
import 'package:shivanjay/services/catalog.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/garment3d.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

WeatherData _weather(double temp) => WeatherData(
    temp: temp, condition: 'Overcast', description: '', cityName: 'Tokyo, Japan', rainChance: 0, country: 'Japan'); //

Map<String, dynamic> _piece(String name, String category) => {'id': name, 'name': name, 'category': category};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sent = <(String, Map<String, dynamic>)>[];
  var refuse = false;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.createTempSync('clothesly').path,
    );
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      httpClient: MockClient((request) async {
        final table = request.url.pathSegments.last;
        http.Response json(Object? body, int status) =>
            http.Response(jsonEncode(body), status, request: request, headers: {'content-type': 'application/json'});
        if (request.method != 'POST') return json(const <Object>[], 200);
        if (refuse) return json({'message': 'no', 'code': '55000'}, 500);
        final row = (jsonDecode(request.body) as Map).cast<String, dynamic>();
        sent.add((table, row));
        return json([{'id': 'n${sent.length}', 'created_at': '2026-05-04T09:00:00Z', ...row}], 201);
      }),
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
    await OutfitCatalog.load();
    await PhotoLibrary.load();
  });

  setUp(() {
    sent.clear();
    refuse = false;
  });

  Future<void> signIn() {
    final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    return Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'me', 'exp': expires})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': expires, //
      'user': {
        'id': 'me', 'aud': 'authenticated', 'email': 'me@example.com', 'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
      },
    }));
  }

  Future<void> wait(WidgetTester tester, [int frames = 10]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(WidgetTester tester,
      {double temp = 20, Occasion occasion = Occasion.everyday, Size size = const Size(390, 844), double text = 1}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
      home: IdeasScreen(weather: _weather(temp), occasion: occasion, about: const AboutYou(gender: Gender.woman)),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); // the collection was loaded outside the test's clock
    await wait(tester);
  }

  final cards = find.byType(LookPicture);
  Finder count(String words) => find.textContaining(RegExp('^\\d+ looks?$words\$'));
  Future<void> choose(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.widgetWithText(ChoicePill, label));
    await wait(tester, 4);
    await tester.tap(find.widgetWithText(ChoicePill, label));
    await wait(tester);
  }

  testWidgets('shows looks for today, and dresses only the cards in view', (tester) async {
    await show(tester);
    expect(count(' for Tokyo today'), findsOneWidget);
    final all = int.parse((tester.widget<Text>(count(' for Tokyo today')).data!).split(' ').first);
    expect(all, greaterThan(9));
    expect(cards.evaluate().length, inInclusiveRange(2, 8));
    await tester.tap(find.text('Any weather'));
    await wait(tester);
    expect(int.parse(tester.widget<Text>(count('')).data!.split(' ').first), greaterThan(all));
    await tester.fling(find.byType(CustomScrollView), const Offset(0, -4000), 6000);
    await wait(tester, 20);
    expect(cards.evaluate().length, inInclusiveRange(2, 14));
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens with the chosen occasion in view', (tester) async {
    await show(tester, occasion: Occasion.travel);
    final pill = tester.getRect(find.widgetWithText(ChoicePill, 'Travel'));
    expect(pill.left, greaterThanOrEqualTo(0));
    expect(pill.right, lessThanOrEqualTo(390));
  });

  testWidgets('a card names the piece its picture shows first', (tester) async {
    await show(tester, temp: 6);
    for (final card in cards.evaluate()) {
      final items = (card.widget as LookPicture).items;
      final coat = items.where((i) => Catalog.typeOf(i) == 'Outerwear').firstOrNull;
      if (coat == null || !LookPicture.onModel(items)) continue;
      expect(find.text('${coat['name']}'), findsWidgets);
    }
  });

  testWidgets('weddings can show the dress of one place', (tester) async {
    await show(tester);
    expect(find.text('See one place’s dress'), findsNothing);
    await choose(tester, 'Wedding');
    await tester.tap(find.text('See one place’s dress'));
    await wait(tester);
    expect(find.widgetWithText(ListRow, 'Japan'), findsOneWidget); // where they are comes first
    await tester.tap(find.widgetWithText(ListRow, 'Japan'));
    await wait(tester);
    expect(find.text('Dress from Japan'), findsOneWidget);
    expect(find.text('Right for today'), findsNothing); // tradition doesn't bend to the weather
    expect(cards, findsWidgets);
    await choose(tester, 'Office');
    expect(find.text('Right for today'), findsOneWidget);
  });

  testWidgets('says so when nothing suits the weather', (tester) async {
    await show(tester, temp: -30, occasion: Occasion.formal);
    expect(find.text('Nothing for this weather'), findsOneWidget);
    await tester.tap(find.text('Show any weather'));
    await wait(tester);
    expect(cards, findsWidgets);
  });

  // Before anyone signs in, because a session stays for the tests after it.
  testWidgets('a guest keeps a look on the phone', (tester) async {
    await show(tester);
    await tester.tap(cards.first);
    await wait(tester);
    await tester.tap(find.text('Save look'));
    await wait(tester);
    expect(find.text('Saved'), findsOneWidget);
    expect(sent, isEmpty);
    expect(await DatabaseService().getLooks(), hasLength(1));
  });

  testWidgets('a look can be saved, and its pieces added', (tester) async {
    await signIn();
    await show(tester);
    await tester.tap(cards.first);
    await wait(tester);
    // What the model can't wear, like a bag, isn't said to be on it.
    final worn = find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').startsWith('A model wearing'));
    for (final e in worn.evaluate()) {
      expect((e.widget as Semantics).properties.label, isNot(contains(RegExp(r'\b(bag|belt|watch|earrings|backpack)\b'))));
    }
    refuse = true;
    await tester.tap(find.text('Save look'));
    await wait(tester);
    expect(find.text("Couldn't save this look. Please try again."), findsOneWidget);
    expect(find.text('Saved'), findsNothing);
    refuse = false;
    await tester.tap(find.text('Save look'));
    await wait(tester);
    expect(find.text('Saved'), findsOneWidget);
    final (table, look) = sent.single;
    expect(table, 'saved_looks');
    expect((look['name'] as String).length, inInclusiveRange(1, 80));
    expect(look['occasion'], 'Everyday');
    expect(look['pieces'], hasLength(greaterThan(2)));

    await tester.ensureVisible(find.text('I own this'));
    await wait(tester, 4);
    await tester.tap(find.text('I own this'));
    await wait(tester);
    expect(find.text('In your wardrobe'), findsOneWidget);
    expect(sent.last.$1, 'clothes');
    expect(sent.last.$2['name'], (look['pieces'] as List).first['name']);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await show(tester, size: const Size(320, 568), text: 2, occasion: Occasion.wedding);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await wait(tester);
    await tester.tap(cards.first, warnIfMissed: false);
    await wait(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a look the model can’t wear whole hangs piece by piece', (tester) async {
    Future<void> pump(List<Map<String, dynamic>> items) =>
        tester.pumpWidget(MaterialApp(home: SizedBox(width: 200, height: 300, child: LookPicture(items: items))));
    await pump([_piece('White Shirt', 'Top - Casual'), _piece('Navy Kilt', 'Pants - Casual'), _piece('Black Heels', 'Shoes - Formal')]);
    expect(find.byType(DressedModel), findsNothing);
    expect(find.byType(GarmentView), findsNWidgets(3));
    await pump([_piece('White Shirt', 'Top - Casual'), _piece('Navy Chinos', 'Pants - Casual'), _piece('Black Heels', 'Shoes - Formal')]);
    expect(find.byType(DressedModel), findsOneWidget);
  });

  group('the one piece that is missing', () {
    Future<String> why(List<(String, String)> wardrobe, {double temp = 20, Occasion occasion = Occasion.everyday}) async =>
        (await AIService().predictClothes(
          weather: _weather(temp),
          wardrobe: [for (final (name, type) in wardrobe) _piece(name, '$type - ${occasion.style}')],
          occasion: occasion,
          style: occasion.style,
          now: DateTime(2026, 5, 4),
        )).reasoning;
    const tops = [('White T-shirt', 'T-shirt'), ('Navy polo shirt', 'Top')], pants = [('Blue jeans', 'Pants'), ('Beige chinos', 'Pants')];
    const shoes = [('White sneakers', 'Shoes')];

    test('is named with the outfits it really completes', () async {
      expect(await why([...tops, ...pants]), matches(RegExp(r'You have no shoes for this yet\. .+ would complete [234] outfits with your own clothes\.')));
      expect(await why([...tops, tops.first, ...shoes]), contains('You have no pants for this yet.'));
      expect(await why([...pants, ...shoes]), contains('You have no top for this yet.'));
      expect(await why([...tops, ...pants, ...shoes], temp: 3), contains('You have no warm layer for this yet.'));
    });

    test('is left unsaid when nothing, or more than one thing, is missing', () async {
      expect(await why([...tops, ...pants, ...shoes]), isNot(contains('would complete')));
      expect(await why(tops), isNot(contains('would complete')));
      expect(await why([tops.first, pants.first]), isNot(contains('would complete'))); // one outfit isn't "the most"
    });

    test('suits the plan and the weather', () async {
      const training = [('Black joggers', 'Pants'), ('Navy track pants', 'Pants')];
      expect(await why([...tops, ...training], occasion: Occasion.workout), contains('running shoes would complete'));
      // Shoes alone don't make jeans and chinos right for training.
      expect(await why([...tops, ...pants], occasion: Occasion.workout), isNot(contains('would complete')));
      final hot = await why([...tops, ...shoes], temp: 33);
      expect(hot, isNot(contains('wool')));
    });
  });
}
