import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:shivanjay/services/body_model.dart';
import 'package:shivanjay/services/style_profile.dart';
import 'package:shivanjay/widgets/garment3d.dart';

/// On its own, because it needs pictures that haven't been read yet.
void main() {
  testWidgets('a picture standing in for one still to come is bent for its own angle', (tester) async {
    final turn = ValueNotifier(0.0), key = GlobalKey();
    addTearDown(turn.dispose);
    await tester.pumpWidget(Center(
      child: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: 300,
          height: 600,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: DressedModel(
              items: const [{'name': 'Navy Tee', 'category': 'T-shirt - Casual'}],
              turn: turn,
              who: const BodyModel(shape: BodyShape.oval, size: 1.5),
            ),
          ),
        ),
      ),
    ));
    Future<Uint8List> picture(double angle) async {
      turn.value = angle;
      await tester.pump();
      return (await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        return (await image.toByteData())!.buffer.asUint8List();
      }))!;
    }

    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    // Read so far: the front and two pictures to each side of it, 15 degrees apart.
    final early = await picture(pi / 2), itself = await picture(pi / 6);
    expect(itself.where((b) => b > 0).length, greaterThan(20000));
    final other = [for (var i = 0; i < early.length; i++) if ((early[i] - itself[i]).abs() > 24) i].length;
    expect(other, lessThan(300));
  });
}
