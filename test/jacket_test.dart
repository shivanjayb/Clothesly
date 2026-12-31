import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/services/style_rules.dart';
import 'package:shivanjay/widgets/garment.dart';
import 'package:shivanjay/widgets/garment3d.dart';

void main() {
  test('black is black, and navy and charcoal are something else', () {
    final [black, navy, charcoal] = [for (final n in ['Black', 'Navy', 'Charcoal']) garmentColor('$n raincoat', 'Outerwear')];
    double tint(Color c) => max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    expect(tint(black), lessThan(0.02)); // it used to be a dark blue
    expect(tint(navy), greaterThan(0.2));
    expect(charcoal.computeLuminance(), greaterThan(black.computeLuminance() * 3));
    expect(styleColorIn('Black raincoat')!.color, black);
  });

  testWidgets('a shirt shows at the neck of a jacket and nowhere else', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1500);
    addTearDown(tester.view.reset);
    Map<String, dynamic> piece(String name, String type) => {'name': name, 'category': '$type - Casual'};
    const wide = 200.0, high = 300.0;
    final bodies = [
      for (final f in Figure.values)
        for (final (shape, size) in const [(BodyShape.rectangle, 0.0), (BodyShape.rectangle, -1.0), (BodyShape.oval, 1.5)])
          BodyModel(figure: f, shape: shape, size: size),
    ];
    for (final jacket in ['Green bomber jacket', 'Denim jacket', 'Green puffer jacket']) {
      for (final top in [piece('Red shirt', 'Top'), piece('Red tee', 'T-shirt')]) {
        final key = GlobalKey();
        await tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: key,
            child: Wrap(children: [
              for (final who in bodies)
                for (final turn in [0.0, pi / 3, pi / 2, pi])
                  SizedBox(
                    width: wide,
                    height: high,
                    child: DressedModel(
                      items: [top, piece('White chinos', 'Pants'), piece(jacket, 'Outerwear')],
                      who: who,
                      turn: ValueNotifier(turn),
                    ),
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
        var neck = 0, poking = 0, behind = 0;
        for (var i = 0; i < data.length; i += 4) {
          if (data[i + 3] < 200 || data[i] < 90 || data[i] < 2 * data[i + 1] || data[i] < 2 * data[i + 2]) continue;
          final down = (i ~/ 4 ~/ 1600 % high) / high;
          down < 0.33 ? neck++ : poking++;
          if (down < 0.33 && down > 0.175 && i ~/ 4 % 1600 ~/ wide % 4 == 3) behind++; // seen from the back
        }
        // A puffer is done up to the chin.
        if (!jacket.contains('puffer')) expect(neck, greaterThan(500), reason: '$jacket over ${top['name']}');
        expect(behind, lessThan(30), reason: '$jacket over ${top['name']}');
        expect(poking, 0, reason: '$jacket over ${top['name']}');
      }
    }
  });
}
