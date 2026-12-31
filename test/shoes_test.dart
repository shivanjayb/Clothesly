import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/widgets/garment3d.dart';

void main() {
  testWidgets('every kind of shoe stands on the same floor, and only on the feet', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1250, 1500);
    addTearDown(tester.view.reset);
    const wide = 250, high = 500;
    const shoes = ['Red sneakers', 'Red sandals', 'Red flats', 'Red loafers', 'Red heels'];
    final key = GlobalKey();
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: key,
        child: Wrap(children: [
          for (final figure in Figure.values)
            for (final name in shoes)
              SizedBox(
                width: wide * 1.0,
                height: high * 1.0,
                child: DressedModel(items: [
                  {'name': name, 'category': 'Shoes - Casual'},
                ], who: BodyModel(figure: figure, skin: const Color(0xFFFFFFFF))),
              ),
        ]),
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
    for (final (row, figure) in Figure.values.indexed) {
      for (final (column, name) in shoes.indexed) {
        var first = high, last = 0;
        for (var y = 0; y < high; y++) {
          for (var x = 0; x < wide; x++) {
            final i = ((row * high + y) * wide * shoes.length + column * wide + x) * 4;
            if (data[i + 3] < 200 || data[i] < 90 || data[i] < 2 * data[i + 1] || data[i] < 2 * data[i + 2]) continue;
            if (y < first) first = y;
            last = y;
          }
        }
        expect(last, inInclusiveRange(high * .975, high), reason: '$name, ${figure.name}: on the floor');
        expect(first, greaterThan(high * .90), reason: '$name, ${figure.name}: nothing up the leg');
      }
    }
  });
}
