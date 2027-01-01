import 'dart:math';
import 'dart:ui' as ui;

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
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/hour_timeline.dart';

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
  await Scrollable.ensureVisible(it.evaluate().last, alignment: 0.5);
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
    await t.scrollUntilVisible(find.byType(HourTimeline), 200,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await t.ensureVisible(find.byType(HourTimeline));
    await _wait(t, 2);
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
    await t.ensureVisible(find.byType(LookPicture).first);
    await _wait(t, 2);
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

/// Down the page or sheet in front, stopping on the way, once all has arrived.
Future<void> _down(WidgetTester tester, Future<void> Function() stop) async {
  final down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
  final positions = [
    for (final e in down.evaluate())
      if (ModalRoute.of(e)?.isCurrent ?? true) ((e as StatefulElement).state as ScrollableState).position,
  ].where((p) => p.maxScrollExtent > 0).toList();
  final p = positions.firstOrNull?..jumpTo(0);
  await _wait(tester);
  await stop();
  if (p == null) return;
  final by = max(120.0, p.viewportDimension * 0.6);
  for (var i = 0; i < 60 && p.pixels < p.maxScrollExtent; i++) {
    p.jumpTo(min(p.pixels + by, p.maxScrollExtent));
    await _wait(tester, 10);
    await stop();
  }
}

Rect _onScreen(SemanticsNode node) {
  var rect = node.rect;
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    if (n.transform case final t?) rect = MatrixUtils.transformRect(t, rect);
  }
  return rect; // the tests' screens have one pixel to a point
}

/// What one page or sheet gets wrong, in words.
class _Audit {
  final WidgetTester tester;
  _Audit(this.tester);

  final wrong = <String>{};
  final _reached = <String>{}, _met = <String>{};
  final _read = <String>{}, _faint = <String>{};
  final _targets = <String, Size>{}; // as large as they get: at an edge they are cut

  Future<void> look({required bool colors}) async {
    final screen = Offset.zero & tester.view.physicalSize;
    final nodes = tester.semantics.simulatedAccessibilityTraversal().toList();
    for (final node in nodes) {
      final d = node.getSemanticsData(), said = _said(node);
      if (d.label.trim().isEmpty && d.value.trim().isEmpty && d.hint.trim().isEmpty && d.tooltip.trim().isEmpty) wrong.add('says nothing: $said');
      if (d.label.contains(RegExp('drag|swipe|pull', caseSensitive: false))) wrong.add('needs a finger to drag: $said');
      if (d.hasAction(SemanticsAction.scrollLeft) && d.flagsCollection.isImage) wrong.add('drags without saying how: $said');
      if ((d.hasAction(SemanticsAction.increase) || d.hasAction(SemanticsAction.decrease)) && d.value.isEmpty) wrong.add('changes without a value: $said');
      if (!d.hasAction(SemanticsAction.tap)) continue;
      // Can a finger get to it, somewhere down the page?
      final at = _onScreen(node).center;
      if (!screen.contains(at)) continue;
      final hit = HitTestResult();
      WidgetsBinding.instance.hitTestInView(hit, at, tester.view.viewId);
      final key = '${d.label}|${d.value}';
      if (d.label == 'Close' || _cutByItsRow(node)) continue; // the rest of the page behind a sheet
      if (d.flagsCollection.isImage) continue; // on a rail, behind the one in front: it shows beside it
      final size = _onScreen(node).size, was = _targets[key] ?? Size.zero;
      _targets[key] = Size(max(size.width, was.width), max(size.height, was.height));
      _met.add(key);
      if (hit.path.any((e) => e.target is RenderObject && (e.target as RenderObject).debugSemantics?.id == node.id)) _reached.add(key);
    }
    final unnamed = await labeledTapTargetGuideline.evaluate(tester);
    if (!unnamed.passed) wrong.add('no label: ${unnamed.reason}');
    if (colors) await _contrast();
    _words();
  }

  /// Flutter's own rule guesses the color of the words from the picture. Where
  /// it finds them faint, the color they were given decides.
  Future<void> _contrast() async {
    final rule = await textContrastGuideline.evaluate(tester);
    final faint = {if (!rule.passed) for (final m in RegExp('label: "([^"]*)"').allMatches(rule.reason!)) m[1]!};
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final (image, data) = (await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
      return (image, (await image.toByteData())!);
    }))!;
    for (final (words, box, p) in _texts()) {
      final seen = <int, int>{};
      for (var y = max(0, box.top.floor()); y < min(image.height, box.bottom); y++) {
        for (var x = max(0, box.left.floor()); x < min(image.width, box.right); x++) {
          final c = data.getUint32((y * image.width + x) * 4);
          seen[c] = (seen[c] ?? 0) + 1;
        }
      }
      final rgba = seen.entries.reduce((a, b) => b.value > a.value ? b : a).key;
      final behind = Color.fromARGB(255, rgba >> 24, rgba >> 16 & 255, rgba >> 8 & 255);
      var ink = p.text.style!.color!;
      for (RenderObject? o = p; o != null; o = o.parent) {
        if (o is RenderOpacity) ink = ink.withValues(alpha: ink.a * o.opacity);
        if (o is RenderAnimatedOpacity) ink = ink.withValues(alpha: ink.a * o.opacity.value);
      }
      final a = Color.alphaBlend(ink, behind).computeLuminance(), b = behind.computeLuminance();
      final contrast = (max(a, b) + 0.05) / (min(a, b) + 0.05);
      final large = p.text.style!.fontSize! >= 18 || p.text.style!.fontSize! >= 14 && p.text.style!.fontWeight!.value >= 700;
      if (contrast >= (large ? 3 : 4.5)) {
        _read.add(words);
      } else if (faint.any((f) => f.contains(words.split('\n').first))) {
        _faint.add('$words" ${contrast.toStringAsFixed(2)}');
      }
    }
    image.dispose();
  }

  /// At the end of a row that slides sideways, only part of a choice shows.
  static bool _cutByItsRow(SemanticsNode node) {
    final row = node.parent;
    if (row == null || !(row.getSemanticsData().hasAction(SemanticsAction.scrollLeft) || row.getSemanticsData().hasAction(SemanticsAction.scrollRight))) return false;
    final a = _onScreen(node), b = _onScreen(row);
    return a.left <= b.left + 1 || a.right >= b.right - 1;
  }

  /// The words on the screen, without what floats over them on frosted glass.
  Iterable<(String, Rect, RenderParagraph)> _texts() sync* {
    final screen = Offset.zero & tester.view.physicalSize;
    for (final e in find.byType(RichText).hitTestable().evaluate()) {
      final p = e.renderObject! as RenderParagraph;
      final words = p.text.toPlainText(includePlaceholders: false);
      if (words.trim().isEmpty || (p.text.style?.fontFamily ?? '').contains('Icons')) continue;
      if (e.findAncestorWidgetOfExactType<ClotheslyBottomNav>() != null || e.findAncestorWidgetOfExactType<BackdropFilter>() != null) continue;
      var box = MatrixUtils.transformRect(p.getTransformTo(null), Offset.zero & p.size);
      for (RenderObject child = p; child.parent != null; child = child.parent!) {
        if (child.parent!.describeApproximatePaintClip(child) case final clip?) {
          box = box.intersect(MatrixUtils.transformRect(child.parent!.getTransformTo(null), clip));
        }
      }
      if (box.isEmpty) continue;
      if (screen.overlaps(box)) yield (words, box, p);
    }
  }

  /// Words that end in dots, or stand on each other.
  void _words() {
    final all = _texts().toList();
    for (final (i, (words, box, p)) in all.indexed) {
      if (p.didExceedMaxLines) wrong.add('cut off: "$words"');
      for (final (others, theirs, _) in all.skip(i + 1)) {
        final both = box.intersect(theirs);
        if (both.width > 3 && both.height > 3) wrong.add('on each other: "$words" and "$others"');
      }
    }
  }

  List<String> get verdict => [
        ...wrong,
        for (final k in _met.difference(_reached)) 'out of reach: ${k.split('|').first}',
        for (final f in _faint) if (!_read.contains(f.split('"').first)) 'faint: "$f',
        for (final MapEntry(:key, :value) in _targets.entries)
          if (min(value.width, value.height) < (key.contains('. See why it was picked') ? 44 : 48)) 'small target: ${key.split('|').first} $value',
      ];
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

  void test(String name, Size size, double text, Future<void> Function(WidgetTester) body) => testWidgets(
        name,
        (tester) => http.runWithClient(() async {
          final semantics = tester.ensureSemantics();
          _phone(tester, size, text);
          await body(tester);
          expect(tester.takeException(), isNull);
          semantics.dispose();
          await tester.pumpWidget(const SizedBox());
          await _wait(tester, 100); // the photo cache tidies up later
        }, () => MockClient(sampleInternet)),
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );

  for (final (size, text) in const [(Size(412, 915), 1.0), (Size(412, 915), 2.0), (Size(360, 640), 2.0)]) {
    group('${size.width.round()} by ${size.height.round()}, text at ${(text * 100).round()}%:', () {
      for (final MapEntry(key: name, value: open) in _places.entries) {
        test(name, size, text, (tester) async {
          final audit = _Audit(tester);
          await open(tester);
          await _down(tester, () => audit.look(colors: text == 1));
          expect(audit.verdict, isEmpty);
        });
      }
    });
  }

  group('with a screen reader:', () {
    const phone = Size(412, 915);
    List<SemanticsNode> stops(WidgetTester tester) => tester.semantics.simulatedAccessibilityTraversal().toList();
    Iterable<String> labels(WidgetTester tester) => stops(tester).map((n) => n.label);

    // Every place there is a model to turn, and how it is named there. A piece has buttons for its sides.
    for (final (place, name) in const [
      ('Today', 'A model wearing '),
      ('A saved look', 'A model wearing White Tee, Khaki Chinos'),
      ('A look to try', 'A model wearing '),
      ('Your model', 'Your model: '),
    ]) {
      test('$place: the model turns without a drag, and says where it faces', phone, 1, (tester) async {
        await _places[place]!(tester);
        final model = find.semantics.byPredicate((n) => n.label.startsWith(name) && n.getSemanticsData().hasAction(SemanticsAction.increase));
        expect(model, findsOne);
        String faces() => model.evaluate().single.value;
        final front = faces();
        tester.semantics.increase(model);
        await _settle(tester);
        expect(faces(), isNot(front));
        tester.semantics.decrease(model);
        await _settle(tester);
        expect(faces(), front);
      });
    }

    test('a page says its name when it opens', phone, 1, (tester) async {
      for (final (place, name) in const [('Saved looks', 'Saved looks'), ('Piece', 'Burgundy Sweater'), ('Scan', 'Scan clothes'), ('Rail', 'Hoodie')]) {
        await _places[place]!(tester);
        expect(find.semantics.byPredicate((n) => n.flagsCollection.namesRoute && n.label.contains(name)), findsAny, reason: place);
      }
    });

    test('a sheet keeps the reader and the keyboard inside, and gives them back', phone, 1, (tester) async {
      await _app(tester);
      await _tap(tester, 'Wardrobe');
      final button = find.bySemanticsLabel('Add a piece');
      Focus.of(tester.element(find.descendant(of: button, matching: find.byType(GestureDetector)).first)).requestFocus();
      await _wait(tester, 2);
      final before = FocusManager.instance.primaryFocus;
      await _tap(tester, 'Add a piece');
      expect(labels(tester), contains('Scan with photos'));
      expect(labels(tester).any((l) => l.startsWith('Forecast')), isFalse);
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(ModalRoute.of(FocusManager.instance.primaryFocus!.context!), isA<PopupRoute<dynamic>>());
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(labels(tester), isNot(contains('Scan with photos')));
      expect(labels(tester).any((l) => l.startsWith('Forecast')), isTrue);
      expect(FocusManager.instance.primaryFocus, before);
    });

    test('what is wrong in a form is said, and the field gets the focus', phone, 1, (tester) async {
      await _page(tester, const SignInScreen());
      tester.takeAnnouncements();
      await _tap(tester, 'Sign in');
      expect(tester.takeAnnouncements().map((a) => a.message), contains('Email: Enter your email.'));
      expect(find.semantics.byPredicate((n) => n.label.startsWith('Email') && n.hint == 'Enter your email.' && n.flagsCollection.isFocused == ui.Tristate.isTrue), findsOne);
    });
  });
}
