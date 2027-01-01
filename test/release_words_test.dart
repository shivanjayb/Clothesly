import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shivanjay/main.dart';
import 'package:shivanjay/services/local_store.dart';
import 'package:shivanjay/services/weather_service.dart';

import 'whole_app.dart';

// release_check.py finds its way through the release build by the words a screen
// reader hears. This walks the same way as a guest on a screen of the same size,
// so a changed word fails here, and not after half an hour on GitHub.

const _dpr = 2.625;

// Only a real phone, or a weather service that is down, shows these.
const _elsewhere = {r'^Weather unavailable', r'^Forecast unavailable', r'^Add \d+ pieces?$', r'^Read again$'};

/// What is in sight, the way Android would describe it, and everything seen so far.
List<(String, Rect)> _look(WidgetTester t, Set<String> seen) {
  final found = <(String, Rect)>[];
  void walk(SemanticsNode node, Matrix4 from) {
    final data = node.getSemanticsData();
    final at = node.transform == null ? from : from.multiplied(node.transform!);
    final words = [data.label, data.value, data.hint].where((s) => s.isNotEmpty).join(' ').replaceAll('\n', ' ');
    if (!data.flagsCollection.isHidden) {
      final place = MatrixUtils.transformRect(at, node.rect);
      if (words.isNotEmpty) found.add((words, place));
      if (data.flagsCollection.isTextField) found.add(('android.widget.EditText', place));
    }
    for (final child in node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)) {
      walk(child, at);
    }
  }

  walk(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!, Matrix4.identity());
  seen.addAll([for (final (words, _) in found) words]);
  return found;
}

Future<void> _settle(WidgetTester t, [int turns = 8]) async {
  for (var i = 0; i < turns; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    for (var j = 0; j < 3; j++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }
}

void main() {
  setUpAll(startWholeApp);

  testWidgets('a guest finds every word that the check of the release build looks for', (t) => http.runWithClient(() async {
    t.view.devicePixelRatio = _dpr;
    t.view.physicalSize = const Size(1080, 2400);
    t.view.padding = t.view.viewPadding = const FakeViewPadding(top: 136, bottom: 63);
    addTearDown(t.view.reset);
    final reader = t.ensureSemantics();
    final seen = <String>{};

    Future<void> press(String words, {bool top = false}) async {
      final found = [for (final (said, place) in _look(t, seen)) if (said == words) place]..sort((a, b) => a.top.compareTo(b.top));
      expect(found, isNotEmpty, reason: '"$words" is not on the page');
      await t.tapAt((top ? found.first : found.last).center / _dpr);
      await _settle(t);
      _look(t, seen);
    }

    Future<void> scrollTo(String start) async {
      var before = '';
      for (var i = 0; i < 25; i++) {
        final now = _look(t, seen);
        final found = now.where((n) => n.$1.startsWith(start));
        if (found.any((n) => n.$2.center.dy > 192 && n.$2.center.dy < 2016)) return;
        if ('$now' == before && found.isNotEmpty) return; // the page ends here
        before = '$now';
        final finger = await t.startGesture(const Offset(10, 640));
        for (var moved = 0; moved < 270; moved += 27) {
          await finger.moveBy(const Offset(0, -27));
          await t.pump(const Duration(milliseconds: 60));
        }
        await t.pump(const Duration(milliseconds: 300)); // or the page runs on, and a tap only stops it
        await finger.up();
        await _settle(t, 3);
      }
      fail('Scrolled to the end without "$start"');
    }

    online = true;
    await t.pumpWidget(const ClotheslyApp());
    await _settle(t);
    await scrollTo('Browse as a guest');
    await press('Browse as a guest');

    // The emulator may not know where it is: then the city comes first.
    await scrollTo('Set my city');
    await press('Set my city');
    await press('android.widget.EditText');
    t.testTextInput.enterText('Seattle');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await _settle(t, 20);
    await press('Today');
    expect(seen, contains('WEAR TODAY'));

    await press('Forecast');
    await press('Wardrobe');
    await scrollTo('Load a sample wardrobe');
    await press('Load a sample wardrobe');
    await _settle(t);
    expect(_look(t, seen).where((n) => RegExp(r'^\d+ pieces?\. ').hasMatch(n.$1)), isNotEmpty, reason: 'the number of clothes');
    await press('Add a piece', top: true);
    await press('Scan with photos');
    await t.binding.handlePopRoute();
    await _settle(t);

    await press('Profile');
    await scrollTo('Tell me when to get dressed');
    await press('Wardrobe');
    await press('Profile');
    await scrollTo('Set up my style');
    await press('Set up my style');
    await press('Add a photo', top: true);
    await press('Cancel');
    await scrollTo('Your body');

    online = false;
    // A closed app keeps only what is in its files.
    final saved = await LocalStore.read('forecast');
    await WeatherService.forget();
    await LocalStore.write('forecast', saved);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(ClotheslyApp(key: UniqueKey(), guest: true));
    await _settle(t, 15);
    await scrollTo('Saved forecast from');
    online = true;

    final script = File('.github/scripts/release_check.py').readAsStringSync();
    final wanted = {
      for (final quoted in RegExp(r'"(\^[A-Z\\][^"{}]*)"').allMatches(script)) //
        ...quoted[1]!.replaceAll(r'\\', r'\').split('|'),
      'Everything is kept on this phone',
    }.difference(_elsewhere);
    expect(wanted.length, greaterThan(20), reason: 'the words could not be read from release_check.py: $wanted');
    expect([for (final words in wanted) if (!seen.any(RegExp(words).hasMatch)) words], isEmpty, reason: 'nothing on the pages says this');
    reader.dispose();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1)); // what still waits for an answer gives up
  }, () => MockClient(sampleInternet)), timeout: const Timeout(Duration(minutes: 5)));
}
