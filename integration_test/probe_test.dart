import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shivanjay/widgets/bottom_nav.dart';
import 'package:shivanjay/widgets/foggy_window.dart';
import 'package:shivanjay/widgets/liquid_glass.dart';

// Temporary: which piece of glass brings the emulator down?
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('probe', (tester) async {
    await LiquidGlass.load();
    debugPrint('PROBE supported ${LiquidGlass.supported}');
    final paint = Row(children: [for (var i = 0; i < 20; i++) Expanded(child: ColoredBox(color: i.isEven ? Colors.red : Colors.blue, child: const SizedBox.expand()))]);
    Widget at(Widget child) => Center(child: SizedBox(width: 340, height: 68, child: child));
    Future<void> step(String name, Widget body) async {
      debugPrint('PROBE start $name');
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: body)));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      debugPrint('PROBE ok $name');
    }

    Widget over(Widget glass) => Stack(children: [paint, at(glass)]);
    Widget many(CustomPainter p) => Stack(children: [
          paint,
          Column(children: [for (var i = 0; i < 9; i++) Expanded(child: Padding(padding: const EdgeInsets.all(8), child: CustomPaint(painter: p, child: const SizedBox.expand())))]),
        ]);
    await step('bend', over(const LiquidGlass(radius: 34)));
    await step('bend+blur', over(const LiquidGlass(radius: 34, blur: 6, readable: true)));
    await step('bend split', over(const LiquidGlass(radius: 34, split: 0.08, zoom: 1.08)));
    await step('window+nav', FoggyWindow(child: Center(child: ClotheslyBottomNav(activeTab: NavTab.home, onTap: (_) {}))));
    await step('mesh rims', many(GlassRim(BorderRadius.circular(34))));
    for (var i = 0; i < 6; i++) {
      await step('gradient rims $i', many(const _OldRim()));
      await step('between $i', paint);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}

class _OldRim extends CustomPainter {
  const _OldRim();
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = BorderRadius.circular(34).toRRect(rect);
    Shader light(double a, double b, double c) => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, 0.35, 0.7, 1],
          colors: [for (final x in [a, b, b, c]) Colors.white.withValues(alpha: x)],
        ).createShader(rect);
    canvas.drawRRect(shape.deflate(2), Paint()..style = PaintingStyle.stroke..strokeWidth = 3..shader = light(0.07, 0.01, 0.05));
    canvas.drawRRect(shape.deflate(0.5), Paint()..style = PaintingStyle.stroke..strokeWidth = 1..shader = light(0.6, 0.16, 0.36));
  }

  @override
  bool shouldRepaint(_OldRim old) => true;
}
