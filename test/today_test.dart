import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shivanjay/main.dart';
import 'package:shivanjay/screens/home_screen.dart';
import 'package:shivanjay/services/database_service.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/local_store_io.dart' as disk;
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:shivanjay/services/sync.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/controls.dart';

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
    disk.memory = {};
    server = FakeAccount();
    who = who == ann ? ben : ann;
    server.profile(who)['location'] = 'Oslo';
    WeatherService.forget();
    LocationService.forget();
    Sync.restart();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (_) async => 0); // location is off
    return FakeAccount.signIn(who);
  });

  tearDown(() => disk.memory = null);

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
