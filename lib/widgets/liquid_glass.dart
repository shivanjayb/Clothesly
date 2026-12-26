import 'dart:math' as math;
import 'dart:typed_data';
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
///
/// Drawn as a mesh with a colour at each point, not with a `Gradient`: those
/// crash Flutter on software OpenGL (Android emulators and Google Play's test
/// devices, flutter/flutter#197912), and the rim is on nearly every control.
class GlassRim extends CustomPainter {
  final BorderRadius radius;
  final double strength;
  const GlassRim(this.radius, {this.strength = 1});

  /// From the outside in: a crisp line of light, then a soft glow on the
  /// rounded rim. Each is (depth, share of the line, share of the glow).
  static const _rings = [(0.0, 0.0, 0.0), (0.25, 1.0, 0.0), (0.9, 1.0, 0.0), (1.2, 0.0, 1.0), (2.4, 0.0, 1.0), (3.6, 0.0, 0.0)];
  static const _arc = 10; // steps round a corner
  static const _side = 6; // steps along a side

  /// `lit` at the top left, `dim` between 35% and 70%, `echo` at the bottom right.
  static double _light(double t, double lit, double dim, double echo) => t < 0.35
      ? ui.lerpDouble(lit, dim, t / 0.35)!
      : t < 0.7
          ? dim
          : ui.lerpDouble(dim, echo, (t - 0.7) / 0.3)!;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0 || size.isEmpty) return;
    final shape = radius.toRRect(Offset.zero & size).scaleRadii();
    // Clockwise from the left end of the top left corner.
    final corners = [
      (shape.tlRadiusX, Offset(shape.tlRadiusX, shape.tlRadiusX)),
      (shape.trRadiusX, Offset(size.width - shape.trRadiusX, shape.trRadiusX)),
      (shape.brRadiusX, Offset(size.width - shape.brRadiusX, size.height - shape.brRadiusX)),
      (shape.blRadiusX, Offset(shape.blRadiusX, size.height - shape.blRadiusX)),
    ];
    // Where the edge is, and which way is out.
    final edge = <(Offset, Offset)>[];
    for (var c = 0; c < 4; c++) {
      final (r, centre) = corners[c];
      for (var i = 0; i <= _arc; i++) {
        final out = Offset.fromDirection(math.pi * (1 + (c + i / _arc) / 2));
        edge.add((centre + out * r, out));
      }
      final (nextR, nextCentre) = corners[(c + 1) % 4];
      final out = edge.last.$2;
      final to = nextCentre + out * nextR;
      final from = edge.last.$1;
      for (var i = 1; i < _side; i++) {
        edge.add((Offset.lerp(from, to, i / _side)!, out));
      }
    }

    final n = edge.length;
    final points = Float32List(n * _rings.length * 2);
    final colors = Int32List(n * _rings.length);
    final triangles = Uint16List(n * (_rings.length - 1) * 6);
    final diagonal = size.width * size.width + size.height * size.height;
    var v = 0, t = 0;
    for (var ring = 0; ring < _rings.length; ring++) {
      final (depth, line, glow) = _rings[ring];
      for (var i = 0; i < n; i++) {
        final (at, out) = edge[i];
        final p = at - out * depth;
        final along = ((p.dx * size.width + p.dy * size.height) / diagonal).clamp(0.0, 1.0);
        final alpha = line * _light(along, 0.6, 0.16, 0.36) + glow * _light(along, 0.07, 0.01, 0.05);
        points[v * 2] = p.dx;
        points[v * 2 + 1] = p.dy;
        colors[v++] = Colors.white.withValues(alpha: (alpha * strength).clamp(0, 1)).toARGB32();
        if (ring == 0) continue;
        final a = (ring - 1) * n + i, b = (ring - 1) * n + (i + 1) % n;
        for (final corner in [a, b, a + n, b, b + n, a + n]) {
          triangles[t++] = corner;
        }
      }
    }
    final mesh = ui.Vertices.raw(ui.VertexMode.triangles, points, colors: colors, indices: triangles);
    canvas.drawVertices(mesh, BlendMode.dst, Paint());
    mesh.dispose();
  }

  @override
  bool shouldRepaint(GlassRim old) => old.radius != radius || old.strength != strength;
}
