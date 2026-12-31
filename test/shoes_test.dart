import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/widgets/garment3d.dart';

/// Draws the cells next to each other.
Future<List<_Cell>> _drawn(WidgetTester tester, int wide, int high, int across, List<Widget> cells) async {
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
  // The pictures come in one by one: until two photos in a row are the same.
  var before = Uint8List(0);
  for (var tries = 0;; tries++) {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    final data = await _photo(tester, key);
    final drawn = [for (var n = 0; n < cells.length; n++) _Cell(data, wide * across, wide, high, n % across * wide, n ~/ across * high)];
    if (drawn.every((c) => c.red.isNotEmpty) && listEquals(before, data)) return drawn;
    if (tries > 60) fail('Some pictures never came.');
    before = data;
  }
}

Future<Uint8List> _photo(WidgetTester tester, GlobalKey key) async => (await tester.runAsync(() async {
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      return (await image.toByteData())!.buffer.asUint8List();
    }))!;

/// One of them: where [data], [across] wide, shows it.
class _Cell {
  final Uint8List data;
  final int across, wide, high, left, top;
  _Cell(this.data, this.across, this.wide, this.high, this.left, this.top);

  (int, int, int, int) at(int x, int y) {
    final i = ((top + y) * across + left + x) * 4;
    return (data[i], data[i + 1], data[i + 2], data[i + 3]);
  }

  bool _isRed(int x, int y) => switch (at(x, y)) { (final r, final g, final b, final a) => a >= 200 && r >= 90 && r >= 2 * g && r >= 2 * b };
  bool _isDark(int x, int y) => switch (at(x, y)) { (final r, _, _, final a) => a >= 250 && r < 60 };

  /// The heights at which something red is.
  late final red = [
    for (var y = 0; y < high; y++)
      if ([for (var x = 0; x < wide; x++) x].any((x) => _isRed(x, y))) y,
  ];

  /// The top of the shelf: dark all the way across.
  late final board = [for (var y = 0; y < high; y++) y].firstWhere((y) => [for (var x = wide ~/ 12; x < wide * 11 ~/ 12; x++) x].every((x) => _isDark(x, y)));

  /// How much is on the wall at this height, without the wires of the shelf.
  int solid(int y) => [for (var x = wide ~/ 10; x < wide * 9 ~/ 10; x++) x].where((x) => at(x, y).$4 >= 250).length;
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
      final drawn = await _drawn(tester, 250, high, starts.length, [
        for (final (name, who) in cells) DressedModel(items: [_piece(name, 'Shoes')], who: who),
      ]);
      for (final (i, (name, who)) in cells.indexed) {
        final where = '$name, ${figure.name} ${who.shape?.name} ${who.size}';
        final (from, to) = starts[name]!;
        expect(drawn[i].red.last, inInclusiveRange(high * .975, high), reason: '$where: on the floor');
        expect(drawn[i].red.first, inInclusiveRange(high * from, high * to), reason: '$where: how far up the leg');
      }
    }
  });

  testWidgets('what stands on the shelf touches it, from every side and in every box', (tester) async {
    const names = ['Red sneakers', 'Red sandals', 'Red loafers', 'Red flats', 'Red heels', 'Red ankle boots', 'Red knee-high boots'];
    for (final (wide, high) in const [(300, 380), (300, 220), (150, 300)]) {
      final cells = [
        for (final name in names)
          for (final angle in const [0.0, -.35, 1.57, 2.7, 4.4]) (name, angle),
      ];
      final drawn = await _drawn(tester, wide, high, 5, [
        for (final (name, angle) in cells) GarmentView(item: _piece(name, 'Shoes'), angle: angle),
      ]);
      for (final (i, (name, angle)) in cells.indexed) {
        final where = '$name at $angle, $wide by $high', board = drawn[i].board;
        expect(max(drawn[i].solid(board - 1), drawn[i].solid(board - 2)), greaterThan(8), reason: '$where: on the board, and not in front of it');
        expect(board, inInclusiveRange((high * .72).floor(), high - 7), reason: where);
        expect(drawn[i].red.first, greaterThanOrEqualTo(GarmentView.hook), reason: '$where: below the rail');
      }
    }
  });

  // Last, because pictures still on their way when a test ends never arrive in the next.
  testWidgets('trousers go over boots, from every side', (tester) async {
    const high = 500;
    final cells = [
      for (final figure in Figure.values)
        for (final name in const ['Red ankle boots', 'Red knee-high boots'])
          for (final (shape, size) in bodies)
            for (final angle in const [0.0, 1.57, 3.14, 4.0]) (name, BodyModel(figure: figure, shape: shape, size: size), angle),
    ];
    final drawn = await _drawn(tester, 250, high, 12, [
      for (final (name, who, angle) in cells)
        DressedModel(items: [_piece(name, 'Shoes'), _piece('Blue jeans', 'Pants')], who: who, turn: AlwaysStoppedAnimation(angle)),
    ]);
    for (final (i, (name, who, angle)) in cells.indexed) {
      final where = '$name, ${who.figure.name} ${who.shape?.name}, $angle';
      expect(drawn[i].red.first, greaterThan(high * .92), reason: '$where: no shaft beside the leg');
      expect(drawn[i].red.last, greaterThan(high * .95), reason: '$where: but the boot below it');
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
