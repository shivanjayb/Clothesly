import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shivanjay/main.dart';
import 'package:shivanjay/screens/forecast_screen.dart';
import 'package:shivanjay/screens/home_screen.dart';
import 'package:shivanjay/screens/signin_screen.dart';
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/controls.dart';
import 'package:shivanjay/widgets/links.dart';
import 'package:shivanjay/widgets/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_account.dart';
import 'saved_forecast_test.dart' show forecastAnswer;

/// Gives back a photo Android took just before it closed the app.
class _LostPhoto extends ImagePickerPlatform {
  final Uint8List photo;
  _LostPhoto(this.photo);

  @override
  Future<LostDataResponse> getLostData() async =>
      LostDataResponse(file: XFile.fromData(photo), files: [XFile.fromData(photo)], type: RetrieveType.image);
}

void main() {
  late FakeAccount server;
  var who = ben; // someone else each time, because Today keeps what a person chose there

  setUpAll(() async {
    await FakeAccount.connect(() => server);
    await (PhotoLibrary.load(), OutfitCatalog.load(), RecentLooks.load()).wait;
  });
  setUp(() {
    server = FakeAccount();
    who = who == ann ? ben : ann;
    server.profile(who)['location'] = 'Oslo';
    WeatherService.forget();
    LocationService.forget();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (_) async => 0); // location is off
    return FakeAccount.signIn(who);
  });

  Future<void> wait(WidgetTester tester, [int frames = 14]) async {
    for (var i = 0; i < frames; i++) {
      if (i.isOdd) await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); // loaded outside the test's clock
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  http.Client net() => MockClient((r) async => http.Response(r.url.host == 'wttr.in' ? forecastAnswer(now: 18) : '{}', 200));

  Future<void> today(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox()); // as when another tab was open
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Scaffold(body: HomeScreen(onNavTap: (_) {}))));
    await wait(tester);
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  bool ideas(WidgetTester tester) => tester.widget<AppSegmented<bool>>(find.byType(AppSegmented<bool>, skipOffstage: false)).value;

  Future<void> add(List<(String, String)> pieces) async {
    for (final (name, category) in pieces) {
      await DatabaseService().addCloth(name: name, category: category, weatherTags: const []);
    }
  }

  group('their own clothes come first', () {
    testWidgets('also when they were added after Today was first opened', (tester) => http.runWithClient(() async {
      await today(tester);
      expect(ideas(tester), isTrue);
      await add([('Grey Tee', 'T-shirt - Casual'), ('Navy Jeans', 'Pants - Casual')]);
      await today(tester);
      expect(ideas(tester), isFalse);
      await end(tester);
    }, net));

    testWidgets('but not before they make a whole outfit', (tester) => http.runWithClient(() async {
      await add([('Grey Tee', 'T-shirt - Casual'), ('White Sneakers', 'Shoes - Casual')]);
      await today(tester);
      expect(ideas(tester), isTrue, reason: 'a tee and shoes leave out the trousers');
      await end(tester);
    }, net));

    testWidgets('and a dress is one, whatever shoes go with it', (tester) => http.runWithClient(() async {
      await add([('Red Wrap Dress', 'Dress - Casual'), ('Black Heels', 'Shoes - Casual')]);
      await today(tester);
      expect(ideas(tester), isFalse);
      await end(tester);
    }, net));

    testWidgets('unless they chose Ideas themselves', (tester) => http.runWithClient(() async {
      await add([('Grey Tee', 'T-shirt - Casual'), ('Navy Jeans', 'Pants - Casual')]);
      await today(tester);
      expect(ideas(tester), isFalse);
      tester.widget<AppSegmented<bool>>(find.byType(AppSegmented<bool>, skipOffstage: false)).onChanged(true);
      await wait(tester);
      await today(tester);
      expect(ideas(tester), isTrue);
      await end(tester);
    }, net));
  });

  group('what was kept before', () {
    IconCircleButton heart(WidgetTester tester) => tester.widget(find.byWidgetPredicate(
        (w) => w is IconCircleButton && w.semanticLabel.contains('look'), skipOffstage: false));
    AppButton own(WidgetTester tester) => tester.widget(find.byWidgetPredicate(
        (w) => w is AppButton && const ['I own this', 'In your wardrobe'].contains(w.label), skipOffstage: false));

    testWidgets('still has its heart after another tab', (tester) => http.runWithClient(() async {
      await add([('Grey Tee', 'T-shirt - Casual'), ('Navy Jeans', 'Pants - Casual')]);
      await today(tester);
      heart(tester).onPressed!();
      await wait(tester);
      await today(tester);
      expect(heart(tester).semanticLabel, 'Remove from saved looks', reason: 'a second tap would keep the same look twice');
      heart(tester).onPressed!();
      await wait(tester);
      expect(heart(tester).semanticLabel, 'Save this look');
      expect(await DatabaseService().getLooks(), isEmpty);
      await end(tester);
    }, net));

    testWidgets('is not offered to the wardrobe again', (tester) => http.runWithClient(() async {
      await today(tester);
      expect(own(tester).label, 'I own this');
      own(tester).onPressed!();
      await wait(tester);
      await today(tester);
      expect(own(tester).label, 'In your wardrobe');
      expect(await DatabaseService().getClothes(), hasLength(1));
      await end(tester);
    }, net));
  });

  group('a screen left open', () {
    var degrees = 18;
    http.Client changing() => MockClient((r) async => http.Response(r.url.host == 'wttr.in' ? forecastAnswer(now: degrees) : '{}', 200));

    for (final (name, screen) in [('Today', HomeScreen(onNavTap: (_) {})), ('Forecast', ForecastScreen(onNavTap: (_) {}))]) {
      testWidgets('$name shows the weather of the morning after', (tester) => http.runWithClient(() async {
        degrees = 18;
        await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Scaffold(body: screen)));
        await wait(tester);
        expect(find.text('18°'), findsWidgets);
        for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        degrees = 7;
        await WeatherService.forget(); // as if hours had passed
        for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await wait(tester);
        expect(find.text('18°'), findsNothing);
        expect(find.text('7°'), findsWidgets);
        degrees = 25;
        await WeatherService.forget();
        await tester.pump(const Duration(hours: 3)); // never closed, and the next hours begin
        await wait(tester);
        expect(find.text('25°'), findsWidgets);
        await end(tester);
      }, changing));
    }
  });

  testWidgets('someone who chose to browse isn’t asked to sign in at every start', (tester) => http.runWithClient(() async {
    await tester.runAsync(Supabase.instance.client.auth.signOut);
    await tester.runAsync(AuthService.forgetPhone);
    Sync.restart(); // the sign-out was another day
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, onGenerateRoute: namedPage, home: const SignInScreen()));
    await wait(tester);
    expect(await DatabaseService.guestIsHere(), isFalse);
    tester.widget<TextLink>(find.widgetWithText(TextLink, 'Browse as a guest', skipOffstage: false)).onTap();
    await wait(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(await DatabaseService.guestIsHere(), isTrue);
    await end(tester);
  }, net));

  testWidgets('a city typed in Profile counts when they go straight back to Today', (tester) => http.runWithClient(() async {
    server.profile(who)['location'] = null;
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: const MainShell()));
    await wait(tester);
    expect(find.text('Where are you?'), findsOneWidget);
    await tester.tap(find.text('Profile'));
    await wait(tester, 24);
    final city = find.byWidgetPredicate((w) => w is AppTextField && w.label == 'City', skipOffstage: false);
    await tester.enterText(find.descendant(of: city, matching: find.byType(EditableText, skipOffstage: false), skipOffstage: false), 'Oslo');
    await tester.tap(find.text('Today'));
    await wait(tester, 24);
    expect(server.profile(who)['location'], 'Oslo');
    expect(find.text('Where are you?'), findsNothing);
    expect(find.text('18°'), findsWidgets);
    await end(tester);
  }, net));

  test('a look kept from Today is called after its clothes', () {
    Map<String, dynamic> piece(String name, String type) => {'name': name, 'category': '$type - Casual'};
    final boots = piece('Brown boots', 'Shoes'), jeans = piece('Black jeans', 'Pants');
    expect(SavedLook.nameFor([piece('Gray turtleneck', 'Top'), jeans, boots]), 'Gray turtleneck, Black jeans');
    expect(SavedLook.nameFor([piece('My ${'very ' * 15}old top', 'Top'), jeans, boots]), 'Black jeans', reason: 'the database takes 80 letters');
    expect(SavedLook.nameFor([boots]), 'Brown boots');
    expect(SavedLook.nameFor([piece('My ${'very ' * 15}old top', 'Top')]), isNull);
  });

  testWidgets('“Set my city” opens Profile where the city goes', (tester) => http.runWithClient(() async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server.profile(who)['location'] = null;
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: const MainShell()));
    await wait(tester);
    await tester.tap(find.text('Set my city'));
    await wait(tester, 24);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280); // the keyboard
    await wait(tester, 8);
    final city = find.byWidgetPredicate((w) => w is AppTextField && w.label == 'City');
    expect(city.hitTestable(), findsOneWidget, reason: 'it is on the screen');
    expect(tester.getRect(find.descendant(of: city, matching: find.byType(EditableText))).bottom, lessThan(640 - 280), reason: 'above the keyboard');
    tester.testTextInput.enterText('Oslo'); // its keyboard is open
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await wait(tester);
    expect(server.profile(who)['location'], 'Oslo');
    await end(tester);
  }, net));

  testWidgets('a photo Android brought back shows on Today once it is saved', (tester) => http.runWithClient(() async {
    final photo = img.Image(width: 30, height: 40);
    img.fill(photo, color: img.ColorRgb8(30, 40, 80));
    ImagePickerPlatform.instance = _LostPhoto(img.encodeJpg(photo));
    await add([('Grey Tee', 'T-shirt - Casual')]);
    await LocalStore.write('photo_use', {'use': 'piece', 'piece': null});
    await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: const MainShell()));
    await wait(tester);
    expect(find.text('Add a piece'), findsWidgets);
    expect(ideas(tester), isTrue);
    // What the sheet does when Save is pressed.
    await add([('Navy Jeans', 'Pants - Casual')]);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop(true);
    await wait(tester, 24);
    expect(ideas(tester), isFalse, reason: 'Today still shows what it had before the photo was saved');
    await end(tester);
  }, net));
}
