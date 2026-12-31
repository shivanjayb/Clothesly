import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/widgets/garment3d.dart';

/// Draws the cells in rows and gives the rows of each on which something red
/// is, and of the red the leftmost and rightmost point there.
Future<List<Map<int, (int, int)>>> _red(WidgetTester tester, int wide, int high, int across, List<Widget> cells) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(wide * across * 1.0, high * (cells.length / across).ceil() * 1.0);
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(Directionality(
    textDirection: TextDirection.ltr,
    child: RepaintBoundary(
      key: key,
      child: Wrap(children: [for (final c in cells) SizedBox(width: wide * 1.0, height: high * 1.0, child: c)]),
    ),
  ));
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump();
  }
  final Uint8List data = (await tester.runAsync(() async {
    final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
    return (await image.toByteData())!.buffer.asUint8List();
  }))!;
  return [
    for (var n = 0; n < cells.length; n++)
      () {
        final rows = <int, (int, int)>{};
        for (var y = 0; y < high; y++) {
          for (var x = 0; x < wide; x++) {
            final i = ((n ~/ across * high + y) * wide * across + n % across * wide + x) * 4;
            if (data[i + 3] < 200 || data[i] < 90 || data[i] < 2 * data[i + 1] || data[i] < 2 * data[i + 2]) continue;
            rows[y] = (min(x, rows[y]?.$1 ?? x), x);
          }
        }
        return rows;
      }(),
  ];
}

Map<String, dynamic> _piece(String name, String type) => {'name': name, 'category': '$type - Casual'};

void main() {
  // How far down the picture each starts: boots go up the leg, the rest doesn't.
  const starts = {
    'Red sneakers': (.90, 1.0), 'Red sandals': (.90, 1.0), 'Red flats': (.90, 1.0), 'Red loafers': (.90, 1.0), 'Red heels': (.90, 1.0), //
    'Red ankle boots': (.865, .90), 'Red knee-high boots': (.74, .79),
  };
  // Bodies are bent to these, and shoes and boots with them.
  const bodies = [(BodyShape.rectangle, 0.0), (BodyShape.triangle, 1.0), (BodyShape.invertedTriangle, -1.0)];

  testWidgets('every kind of shoe stands on the same floor, and goes no further up than it should', (tester) async {
    const high = 500;
    for (final figure in Figure.values) {
      final cells = [
        for (final (shape, size) in bodies)
          for (final name in starts.keys) (name, BodyModel(figure: figure, shape: shape, size: size, skin: const Color(0xFFFFFFFF))),
      ];
      final red = await _red(tester, 250, high, starts.length, [
        for (final (name, who) in cells) DressedModel(items: [_piece(name, 'Shoes')], who: who),
      ]);
      for (final (i, (name, who)) in cells.indexed) {
        final where = '$name, ${figure.name} ${who.shape?.name} ${who.size}';
        final (from, to) = starts[name]!;
        expect(red[i].keys.last, inInclusiveRange(high * .975, high), reason: '$where: on the floor');
        expect(red[i].keys.first, inInclusiveRange(high * from, high * to), reason: '$where: how far up the leg');
      }
    }
  });

  testWidgets('trousers go over boots, from every side', (tester) async {
    const high = 500;
    final cells = [
      for (final figure in Figure.values)
        for (final name in const ['Red ankle boots', 'Red knee-high boots'])
          for (final (shape, size) in bodies)
            for (final angle in const [0.0, 1.57, 3.14, 4.0]) (name, BodyModel(figure: figure, shape: shape, size: size), angle),
    ];
    final red = await _red(tester, 250, high, 12, [
      for (final (name, who, angle) in cells)
        DressedModel(items: [_piece(name, 'Shoes'), _piece('Blue jeans', 'Pants')], who: who, turn: AlwaysStoppedAnimation(angle)),
    ]);
    for (final (i, (name, who, angle)) in cells.indexed) {
      final where = '$name, ${who.figure.name} ${who.shape?.name}, $angle';
      expect(red[i].keys.first, greaterThan(high * .92), reason: '$where: no shaft beside the leg');
      expect(red[i].keys.last, greaterThan(high * .95), reason: '$where: but the boot below it');
    }
  });

  testWidgets('what stands on the shelf touches it, from every side and in every box', (tester) async {
    const names = ['Red sneakers', 'Red loafers', 'Red flats', 'Red heels', 'Red ankle boots', 'Red knee-high boots'];
    for (final (wide, high) in const [(300, 380), (300, 220), (150, 300)]) {
      final cells = [
        for (final name in names)
          for (final angle in const [0.0, -.35, 1.57, 2.7, 4.4]) (name, angle),
      ];
      final red = await _red(tester, wide, high, 5, [
        for (final (name, angle) in cells) GarmentView(item: _piece(name, 'Shoes'), angle: angle),
      ]);
      final boards = <String, Set<int>>{};
      for (final (i, (name, angle)) in cells.indexed) {
        // Its sole is dark, and the lowest red is right above that.
        final low = red[i].keys.last;
        (boards[name] ??= {}).add(low);
        expect(low, inInclusiveRange(high * .72 - 16, high - 10), reason: '$name at $angle, $wide by $high');
        expect(red[i].keys.first, greaterThanOrEqualTo(GarmentView.hook), reason: '$name at $angle, $wide by $high: below the rail');
      }
      for (final MapEntry(key: name, value: rows) in boards.entries) {
        expect(rows.reduce(max) - rows.reduce(min), lessThan(high * .045), reason: '$name stays where it is as it turns, $wide by $high');
      }
    }
  });

  test('the app lifts the model by the heel it was given in Blender', () {
    Map<String, double> read(String file, String line) {
      final text = RegExp('$line.*?\\{(.*?)\\}').firstMatch(File(file).readAsStringSync())!.group(1)!;
      return {for (final m in RegExp(r"'(\w+)': ([\d.]+)").allMatches(text)) m.group(1)!: double.parse(m.group(2)!)};
    }

    final made = read('tool/showroom/worn.py', r'\nDROP = ');
    expect(made.remove('arch'), made['pump'], reason: 'the feet in a pump');
    expect(read('lib/widgets/garment3d.dart', 'static const _heel = '), made);
  });
}
