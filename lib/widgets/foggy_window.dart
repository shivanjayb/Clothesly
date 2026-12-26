import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/app_theme.dart';
import 'scene_painter.dart';

/// The weather outside, shared by every screen. Screens that load the weather
/// call [show]; the window behind them changes to match.
class WindowWeather {
  static final ValueNotifier<SceneKind> kind = ValueNotifier(SceneKind.cloudy);

  /// Counts the times the pane has been cleared to show new weather.
  static final ValueNotifier<int> clearings = ValueNotifier(0);

  static void show(String condition) {
    final next = sceneFor(condition);
    if (next == kind.value && clearings.value > 0) return;
    kind.value = next;
    clearings.value++;
  }
}

/// A fogged window with the weather behind it; [child] sits on the glass.
///
/// When the weather changes the whole pane clears, shows the garden, and mists
/// up again. Drops slide down and leave clear trails that fog over too, and
/// dragging a finger anywhere wipes the fog. Touches still reach [child]. With Reduce
/// Motion on, the pane holds still.
class FoggyWindow extends StatefulWidget {
  final Widget child;
  const FoggyWindow({super.key, required this.child});

  @override
  State<FoggyWindow> createState() => _FoggyWindowState();
}

class _FoggyWindowState extends State<FoggyWindow> with SingleTickerProviderStateMixin {
  static Future<ui.FragmentProgram>? _program;
  static const _frame = Duration(milliseconds: 32); // ~30 fps is plenty for water

  final _pane = _PaneState();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    WindowWeather.clearings.addListener(_pane.clear);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (still && _ticker.isActive) {
      _ticker.stop();
      _pane.clearWipes();
    } else if (!still && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = elapsed - _last;
    if (dt < _frame) return;
    _last = elapsed;
    // Slow phones still get real time; a longer gap means the app was away, so don't jump.
    _pane.advance(min(dt.inMicroseconds / 1e6, 0.25));
  }

  @override
  void dispose() {
    WindowWeather.clearings.removeListener(_pane.clear);
    _ticker.dispose();
    _pane.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: (e) {
        if (_ticker.isActive) _pane.wipe(e.localPosition, e.localPosition - e.localDelta);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: RepaintBoundary(
              child: ValueListenableBuilder<SceneKind>(
                valueListenable: WindowWeather.kind,
                builder: (context, kind, _) => AnimatedSwitcher(
                  duration: Motion.of(context, const Duration(milliseconds: 1200)),
                  layoutBuilder: (current, previous) =>
                      Stack(fit: StackFit.expand, children: [...previous, ?current]),
                  child: _Pane(
                    key: ValueKey(kind),
                    kind: kind,
                    state: _pane,
                    program: _program ??= ui.FragmentProgram.fromAsset('shaders/foggy_glass.frag'),
                  ),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// Clock and wipe marks for one window; notifies once per drawn frame.
class _PaneState extends ChangeNotifier {
  static const _refog = 5.0; // seconds until a wiped streak is foggy again

  double time = 40; // start mid-storm, with trails already on the glass
  final _wipes = <({Offset from, Offset to, double at})>[];

  double _cleared = 40;

  /// Start the pane clear, as if someone had just wiped all of it.
  void clear() => _cleared = time;

  /// How much of the pane is free of fog: clears fast, mists over slowly.
  double get openness {
    final t = time - _cleared;
    final rise = Curves.easeOutCubic.transform((t / 0.7).clamp(0, 1));
    final fall = Curves.easeInOut.transform(((t - 1.8) / 5.2).clamp(0, 1));
    return rise * (1 - fall);
  }

  bool get wiped => _wipes.isNotEmpty;

  void advance(double seconds) {
    time += seconds;
    _wipes.removeWhere((w) => time - w.at > _refog);
    notifyListeners();
  }

  void wipe(Offset to, Offset from) {
    if (_wipes.length >= 240) _wipes.removeAt(0);
    _wipes.add((from: from, to: to, at: time));
  }

  void clearWipes() {
    _wipes.clear();
    _cleared = time - 60;
    notifyListeners();
  }

  /// The wipe mask at [scale] of the pane: white where the glass is clear.
  ui.Image mask(Size size, double scale) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    for (final w in _wipes) {
      final left = 1 - (time - w.at) / _refog;
      canvas.drawLine(
        w.from,
        w.to,
        Paint()
          ..color = Colors.white.withValues(alpha: left.clamp(0, 1))
          ..blendMode = BlendMode.lighten
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 68 * (0.55 + 0.45 * left)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync((size.width * scale).ceil(), (size.height * scale).ceil());
    picture.dispose();
    return image;
  }
}

class _Pane extends StatefulWidget {
  final SceneKind kind;
  final _PaneState state;
  final Future<ui.FragmentProgram> program;
  const _Pane({super.key, required this.kind, required this.state, required this.program});

  @override
  State<_Pane> createState() => _PaneWidgetState();
}

class _PaneWidgetState extends State<_Pane> {
  SceneImages? _scene;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final scene = await SceneImages.of(widget.kind);
    if (!mounted) return;
    setState(() => _scene = scene);
    try {
      final program = await widget.program;
      if (mounted) setState(() => _shader = program.fragmentShader());
    } catch (_) {
      // No shader support here: the still, fogged scene is the fallback.
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sky = Sky.of(widget.kind);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: sky.gradient),
      child: _scene == null
          ? const SizedBox.expand()
          : CustomPaint(size: Size.infinite, painter: _PanePainter(sky, _scene!, _shader, widget.state)),
    );
  }
}

class _PanePainter extends CustomPainter {
  final Sky sky;
  final SceneImages scene;
  final ui.FragmentShader? shader;
  final _PaneState state;
  _PanePainter(this.sky, this.scene, this.shader, this.state) : super(repaint: state);

  static ui.Image? _noWipe;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final shader = this.shader;
    if (shader == null) {
      paintImage(canvas: canvas, rect: Offset.zero & size, image: scene.fogged, fit: BoxFit.cover);
      return;
    }
    final mask = state.wiped ? state.mask(size, 0.25) : (_noWipe ??= _blank());
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, state.time)
      ..setFloat(3, sky.drops)
      ..setFloat(4, sky.frost)
      ..setFloat(5, state.openness)
      ..setImageSampler(0, scene.sharp)
      ..setImageSampler(1, scene.fogged)
      ..setImageSampler(2, mask);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    if (!identical(mask, _noWipe)) mask.dispose(); // the recorded picture keeps its own reference
  }

  static ui.Image _blank() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    return recorder.endRecording().toImageSync(1, 1);
  }

  @override
  bool shouldRepaint(_PanePainter old) => old.shader != shader || old.scene != scene;
}
