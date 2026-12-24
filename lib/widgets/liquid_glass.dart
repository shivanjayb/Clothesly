import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Glass that bends what is behind it, the way a thick, rounded pane does.
///
/// Phones draw it with `shaders/liquid_glass.frag`. Where that can't run (web,
/// widget tests) or hasn't loaded yet, only [fallback] is drawn behind [child].
///
/// It reads the screen, so it costs a pass on every frame. Use it for things
/// that float over content; a pane on the fogged window has nothing to bend.
/// Don't put it under an `Opacity`: there it can't see what is behind it.
class LiquidGlass extends StatefulWidget {
  final double radius;

  /// Width of the rounded rim that bends the light.
  final double bevel;

  /// How far the rim throws the light.
  final double bend;
  final double zoom;

  /// Colour fringe at the rim, from 0.
  final double split;
  final double blur;

  /// Keeps bright content behind the glass dark enough for text on top.
  final bool readable;
  final Widget? fallback;
  final Widget? child;

  const LiquidGlass({
    super.key,
    required this.radius,
    this.bevel = 14,
    this.bend = 16,
    this.zoom = 1,
    this.split = 0,
    this.blur = 0,
    this.readable = false,
    this.fallback,
    this.child,
  });

  /// Same limit as `kMaxLuma` in `foggy_glass.frag`: one set of text colours works on both.
  static const maxLuma = 0.085;

  static ui.FragmentProgram? _program;
  static Future<void>? _loading;

  /// Whether this device can bend light.
  static bool get supported => ui.ImageFilter.isShaderFilterSupported;

  /// Loads the shader; call before the first frame so glass never changes its look.
  static Future<void> load() => _loading ??= () async {
        if (!supported) return;
        try {
          _program = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
        } catch (e) {
          debugPrint('Liquid glass is off: $e'); // the fallback stays
        }
      }();

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass> {
  ui.FragmentShader? _shader = LiquidGlass._program?.fragmentShader();

  @override
  void initState() {
    super.initState();
    if (_shader != null || !LiquidGlass.supported) return;
    LiquidGlass.load().then((_) {
      if (mounted) setState(() => _shader = LiquidGlass._program?.fragmentShader());
    });
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Stack(
        children: [
          // A sibling, so that the lens reads the blurred result.
          if (widget.blur > 0)
            Positioned.fill(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: widget.blur, sigmaY: widget.blur),
                child: const SizedBox.expand(), // without a child it paints nothing
              ),
            ),
          if (shader != null)
            Positioned.fill(child: _Bend(shader: shader, glass: widget))
          else if (widget.fallback != null)
            Positioned.fill(child: widget.fallback!),
          ?widget.child,
        ],
      ),
    );
  }
}

class _Bend extends LeafRenderObjectWidget {
  final ui.FragmentShader shader;
  final LiquidGlass glass;
  const _Bend({required this.shader, required this.glass});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBend(shader, glass);

  @override
  void updateRenderObject(BuildContext context, _RenderBend object) => object
    ..shader = shader
    ..glass = glass
    ..markNeedsPaint();
}

class _RenderBend extends RenderBox {
  ui.FragmentShader shader;
  LiquidGlass glass;
  _RenderBend(this.shader, this.glass);

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    context.addLayer(_BendLayer(shader, glass, offset & size));
  }
}

/// The shader works in screen pixels, so it has to know where the glass is.
/// Scrolling and transitions move layers without painting them again; only here,
/// as the frame is put together, is the position certain.
class _BendLayer extends Layer {
  final ui.FragmentShader shader;
  final LiquidGlass glass;
  final Rect rect;
  _BendLayer(this.shader, this.glass, this.rect);

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  bool findAnnotations<S extends Object>(AnnotationResult<S> result, Offset localPosition, {required bool onlyFirst}) => false;

  @override
  void addToScene(ui.SceneBuilder builder) {
    final chain = <Layer>[this];
    while (chain.last.parent != null) {
      chain.add(chain.last.parent!);
    }
    final toScreen = Matrix4.identity();
    for (var i = chain.length - 1; i > 0; i--) {
      (chain[i] as ContainerLayer).applyTransform(chain[i - 1], toScreen);
    }
    final r = MatrixUtils.transformRect(toScreen, rect);
    final scale = r.height / rect.height;
    shader
      ..setFloat(2, r.left)
      ..setFloat(3, r.top)
      ..setFloat(4, r.right)
      ..setFloat(5, r.bottom)
      ..setFloat(6, glass.radius * scale)
      ..setFloat(7, glass.bevel * scale)
      ..setFloat(8, glass.bend * scale)
      ..setFloat(9, glass.zoom)
      ..setFloat(10, glass.split)
      ..setFloat(11, glass.readable ? LiquidGlass.maxLuma : 0);
    builder.pushBackdropFilter(ui.ImageFilter.shader(shader, filterQuality: FilterQuality.low));
    builder.pop();
  }
}

/// Light catching the cut edge of the glass: brightest at the top left, with a
/// weaker echo where it leaves at the bottom right.
class GlassRim extends CustomPainter {
  final BorderRadius radius;
  final double strength;
  const GlassRim(this.radius, {this.strength = 1});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = radius.toRRect(rect);
    Shader light(double lit, double dim, double echo) => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, 0.35, 0.7, 1],
          colors: [
            for (final a in [lit, dim, dim, echo]) Colors.white.withValues(alpha: a * strength),
          ],
        ).createShader(rect);
    // The rounded rim glows softly inside a crisp edge.
    canvas.drawRRect(
      shape.deflate(2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..shader = light(0.07, 0.01, 0.05),
    );
    canvas.drawRRect(
      shape.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = light(0.6, 0.16, 0.36),
    );
  }

  @override
  bool shouldRepaint(GlassRim old) => old.radius != radius || old.strength != strength;
}
