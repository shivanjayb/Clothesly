import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The weather outside the showroom. Screens that load a forecast say what it
/// is, and the daylight on every wall follows.
class WindowWeather {
  static final ValueNotifier<SceneKind> kind = ValueNotifier(SceneKind.cloudy);
  static void show(String condition) => kind.value = sceneFor(condition);
}

/// The plain wall behind every page.
class Showroom extends StatelessWidget {
  final Widget child;
  const Showroom({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ColoredBox(color: AppColors.canvas, child: child);
}

/// A piece of the showroom itself: wall, skirting and floor, melting into the
/// page below. [child] hangs on the wall.
class RoomStage extends StatelessWidget {
  final double height;
  final Widget child;
  const RoomStage({super.key, required this.height, required this.child});

  @override
  Widget build(BuildContext context) {
    // Pages keep to a column; the room runs on to both edges of a wide window.
    return SizedBox(
      height: height,
      child: LayoutBuilder(builder: (context, box) {
        final screen = MediaQuery.sizeOf(context).width;
        final bleed = ((screen - box.maxWidth) / 2).clamp(0.0, double.infinity);
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            Positioned(left: -bleed, right: -bleed, top: 0, bottom: 0, child: const ExcludeSemantics(child: _Wall())),
            child,
          ],
        );
      }),
    );
  }
}

class _Wall extends StatelessWidget {
  const _Wall();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: WindowWeather.kind,
        builder: (context, kind, _) {
          final light = Daylight.of(kind);
          return AnimatedSwitcher(
            duration: Motion.of(context, const Duration(milliseconds: 900)),
            layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
            child: RepaintBoundary(
              key: ValueKey(kind),
              child: Image.asset(
                'assets/showroom/room_${light.sun ? 'sun' : 'soft'}.webp',
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                color: light.tint,
                colorBlendMode: BlendMode.modulate,
                gaplessPlayback: true,
              ),
            ),
          );
        },
      );
}
