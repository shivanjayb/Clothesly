import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shivanjay/main.dart';
import 'package:shivanjay/screens/about_you_screen.dart';
import 'package:shivanjay/screens/create_account_screen.dart';
import 'package:shivanjay/screens/ideas_screen.dart';
import 'package:shivanjay/screens/looks_screen.dart';
import 'package:shivanjay/screens/piece_screen.dart';
import 'package:shivanjay/screens/rail_screen.dart';
import 'package:shivanjay/screens/scan_screen.dart';
import 'package:shivanjay/screens/signin_screen.dart';
import 'package:shivanjay/screens/style_setup_screen.dart';
import 'package:shivanjay/screens/your_model_screen.dart';
import 'package:shivanjay/services/garment_reader.dart';
import 'package:shivanjay/services/garment_reader_queue.dart';
import 'package:shivanjay/services/location_service.dart';
import 'package:shivanjay/services/photo_analysis.dart' show PhotoProblem;
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/weather_service.dart';
import 'package:shivanjay/theme/app_theme.dart';

import 'whole_app.dart';

/// Every page and sheet, for people who listen to the screen, need large text
/// or can't swipe.

final _photo = () {
  final p = img.Image(width: 60, height: 80);
  img.fill(p, color: img.ColorRgb8(40, 60, 120));
  return img.encodeJpg(p);
}();

class _Reader implements GarmentReader {
  final _answers = <Object>[
    [
      FoundPiece(photo: _photo, type: 'T-shirt', kind: 't-shirt', colour: 'White', sure: 0.95),
      FoundPiece(photo: _photo, type: 'Pants', kind: 'jeans', colour: 'Navy', maybe: const ['Navy', 'Black'], sure: 0.5),
    ],
    const PhotoProblem('No clothes found in this photo. Try one in daylight.'),
  ];
  @override
  bool get supported => true;
  @override
  Future<List<FoundPiece>> read(Uint8List file) async {
    final a = _answers.removeAt(0);
    return a is List<FoundPiece> ? a : throw a;
  }
}

typedef _Open = Future<void> Function(WidgetTester);

Future<void> _wait(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Files, such as the 3D pictures, are read in real time.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await _wait(tester, 2);
  }
}

Future<void> _app(WidgetTester tester) async {
  await tester.pumpWidget(const ClotheslyApp());
  await _settle(tester);
}

Future<void> _page(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(MaterialApp(key: UniqueKey(), theme: AppTheme.theme, home: const Scaffold()));
  tester.state<NavigatorState>(find.byType(Navigator)).push(CupertinoPageRoute<void>(builder: (_) => page));
  await _settle(tester);
}

Future<void> _tap(WidgetTester tester, String label) async {
  final it = find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}'));
  if (it.evaluate().isEmpty) {
    await tester.scrollUntilVisible(it, 200, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last, maxScrolls: 80);
  }
  await tester.ensureVisible(it.last);
  await _wait(tester, 2);
  await tester.tap(it.last);
  await _settle(tester);
}

final _rain = WeatherData(
    temp: 11, condition: 'Light rain', description: '', cityName: 'Portland, Oregon', rainChance: 70, country: 'United States');

Future<void> _closetPage(WidgetTester tester, Widget Function(Closet) page) async {
  final closet = Closet();
  final loading = closet.load();
  await _settle(tester);
  await loading;
  await _page(tester, page(closet));
}

Future<void> _scan(WidgetTester tester) async {
  final queue = ScanQueue(reader: _Reader());
  await _page(tester, ScanScreen(queue: queue));
  await tester.runAsync(() => queue.add([_photo, _photo]));
  await _settle(tester);
}

const _profile = {'full_name': 'Alexandra', 'temp_unit': 'Celsius', 'gender': 'woman', 'height_cm': 170};

final _places = <String, _Open>{
  'Today': _app,
  'Today, later': (t) async {
    await _app(t);
    t.semantics.increase(find.semantics.byLabel('Hour'));
    await _settle(t);
  },
  'Today, ideas': (t) async {
    await _app(t);
    await _tap(t, 'Ideas');
  },
  'Today without weather': (t) async {
    online = false;
    WeatherService.forget();
    await _app(t);
  },
  'Forecast': (t) async {
    await _app(t);
    await _tap(t, 'Forecast');
  },
  'Wardrobe': (t) async {
    await _app(t);
    await _tap(t, 'Wardrobe');
  },
  'Add clothes': (t) async {
    await _app(t);
    await _tap(t, 'Wardrobe');
    await _tap(t, 'Add a piece');
  },
  'Profile': (t) async {
    await _app(t);
    await _tap(t, 'Profile');
  },
  'Reminder time': (t) async {
    await _app(t);
    await _tap(t, 'Profile');
    await _tap(t, 'Time');
  },
  'Sign out': (t) async {
    await _app(t);
    await _tap(t, 'Profile');
    await _tap(t, 'Sign out');
  },
  'Add a piece': (t) async {
    await _app(t);
    await _tap(t, 'Add a piece to your wardrobe');
  },
  'Add a piece without a name': (t) async {
    await _app(t);
    await _tap(t, 'Add a piece to your wardrobe');
    await _tap(t, 'Add to wardrobe');
  },
  'Rail': (t) => _closetPage(t, (c) => RailScreen(closet: c, type: 'Hoodie')),
  'Piece': (t) => _closetPage(t, (c) => PieceScreen(closet: c, item: c.pieces.first)),
  'Edit a piece': (t) async {
    await _closetPage(t, (c) => PieceScreen(closet: c, item: c.pieces.first));
    await _tap(t, 'Edit');
  },
  'Remove a piece': (t) async {
    await _closetPage(t, (c) => PieceScreen(closet: c, item: c.pieces.first));
    await _tap(t, 'Remove from wardrobe');
  },
  'Saved looks': (t) => _page(t, LooksScreen(onToday: () {})),
  'A saved look': (t) async {
    await _page(t, LooksScreen(onToday: () {}));
    await _tap(t, 'Rainy Monday');
  },
  'Looks to try': (t) => _page(t, IdeasScreen(weather: _rain)),
  'A look to try': (t) async {
    await _page(t, IdeasScreen(weather: _rain));
    await t.tap(find.byType(LookPicture).first);
    await _settle(t);
  },
  'Places': (t) async {
    await _page(t, IdeasScreen(weather: _rain));
    await _tap(t, 'Festival');
    await _tap(t, 'See one place');
  },
  'Scan': (t) => _page(t, const ScanScreen()),
  'Scan with pieces': _scan,
  'What is this?': (t) async {
    await _scan(t);
    await _tap(t, 'Navy jeans');
  },
  'Where does one end?': (t) async {
    await _scan(t);
    await _tap(t, 'Navy jeans');
    await _tap(t, 'These are two pieces');
  },
  'Leave a scan': (t) async {
    await _scan(t);
    await _tap(t, 'Back');
  },
  for (final step in AboutStep.values) 'About you: ${step.name}': (t) => _page(t, AboutYouScreen(profile: _profile, only: step)),
  'About you, the first': (t) => _page(t, AboutYouScreen(onDone: (_) {})),
  'Your style': (t) => _page(t, const StyleSetupScreen(step: (7, 8))),
  'Your style by hand': (t) async {
    await _page(t, const StyleSetupScreen(
        initial: StyleProfile(face: FaceShape.oval, depth: SkinDepth.brown, undertone: Undertone.warm, body: BodyShape.oval, wears: Wears.both)));
    await _tap(t, 'Not quite right?');
  },
  'Your model': (t) => _page(t, const YourModelScreen()),
  'Sign in': (t) => _page(t, const SignInScreen()),
  'Sign in with nothing': (t) async {
    await _page(t, const SignInScreen());
    await _tap(t, 'Sign in');
  },
  'Create account': (t) => _page(t, const CreateAccountScreen()),
};

void _phone(WidgetTester tester, Size size, double text) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 24, bottom: 24)
    ..viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  LocationService.forget();
}

/// Down the page or sheet in front, stopping on the way.
Future<void> _down(WidgetTester tester, Future<void> Function() stop) async {
  final down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
  final positions = [
    for (final e in down.evaluate())
      if (ModalRoute.of(e)?.isCurrent ?? true) ((e as StatefulElement).state as ScrollableState).position,
  ].where((p) => p.maxScrollExtent > 0).toList();
  await stop();
  if (positions.isEmpty) return;
  final p = positions.first;
  final by = max(120.0, p.viewportDimension * 0.6);
  for (var i = 0; i < 40 && p.pixels < p.maxScrollExtent; i++) {
    p.jumpTo(min(p.pixels + by, p.maxScrollExtent));
    await _wait(tester, 4);
    await stop();
  }
}

/// What a screen reader says at one stop.
String _said(SemanticsNode node) {
  final d = node.getSemanticsData(), f = d.flagsCollection;
  return [
    if (f.isHeader) 'heading',
    if (d.role != SemanticsRole.none) d.role.name,
    '"${d.label}"',
    if (d.value.isNotEmpty) 'value "${d.value}"',
    if (d.hint.isNotEmpty) 'hint "${d.hint}"',
    if (f.isButton) 'button',
    if (f.isSlider) 'slider',
    if (f.isImage) 'image',
    if (f.isLink) 'link',
    if (f.isTextField) 'field',
    if (f.isLiveRegion) 'live',
    if ('${f.isSelected}' != 'Tristate.none') 'selected ${f.isSelected.name}',
    if ('${f.isToggled}' != 'Tristate.none') 'on ${f.isToggled.name}',
    if ('${f.isEnabled}' == 'Tristate.isFalse') 'off',
    for (final a in SemanticsAction.values) if (d.hasAction(a) && !const {SemanticsAction.focus, SemanticsAction.didGainAccessibilityFocus, SemanticsAction.didLoseAccessibilityFocus}.contains(a)) '+${a.name}',
    '${node.rect.width.round()}x${node.rect.height.round()}',
  ].join(' ').replaceAll('\n', ' | ');
}

void main() {
  setUpAll(() async {
    await startWholeApp();
    final font = FontLoader(AppText.family);
    for (final weight in [400, 500, 600, 700, 800]) {
      font.addFont(rootBundle.load('assets/fonts/HankenGrotesk-$weight.ttf'));
    }
    final icons = FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'));
    await (font.load(), icons.load()).wait;
  });
  setUp(signInSample);

  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final out = File(Platform.environment['DUMP'] ?? '/dev/null')..writeAsStringSync('');
  final only = Platform.environment['ONLY'];
  void say(String s) => out.writeAsStringSync('$s\n', mode: FileMode.append);

  for (final MapEntry(key: name, value: open) in _places.entries) {
    if (only != null && !name.contains(RegExp(only))) continue;
    testWidgets('spoken: $name', (tester) => http.runWithClient(() async {
      final semantics = tester.ensureSemantics();
      _phone(tester, const Size(412, 915), 1);
      await open(tester);
      say('\n===== $name');
      final heard = <String>{};
      await _down(tester, () async {
        for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
          final s = _said(node);
          if (heard.add(s)) say(s);
        }
        for (final (rule, g) in [('48', androidTapTargetGuideline), ('44', iOSTapTargetGuideline), ('label', labeledTapTargetGuideline), ('contrast', textContrastGuideline)]) {
          final r = await g.evaluate(tester);
          if (!r.passed && heard.add('$rule ${r.reason}')) say('!! $rule: ${r.reason}');
        }
      });
      say('error: ${tester.takeException()}');
      semantics.dispose();
      await _wait(tester, 60);
    }, () => MockClient(sampleInternet)), variant: android);
  }
}
