import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/weather_service.dart';

/// For a screen that shows the forecast: loads it again once it has aged while
/// the screen stayed open, or "Now" would still be last night's in the morning.
/// That is on coming back to the app, and when the next forecast hours begin.
mixin KeepsUp<T extends StatefulWidget> on State<T> {
  late final AppLifecycleListener _life;
  Timer? _next;
  WeatherData? _shown;

  void loadAgain();

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _check, onPause: () => _next?.cancel());
  }

  @override
  void dispose() {
    _life.dispose();
    _next?.cancel();
    super.dispose();
  }

  void _check() {
    if (WeatherService.isOld) return loadAgain();
    if (_shown case final w?) keepUp(w);
  }

  /// Call with every forecast that is shown.
  void keepUp(WeatherData weather) {
    _shown = weather;
    final now = weather.today;
    _next?.cancel();
    _next = Timer(Duration(minutes: 180 - (now.hour % 3 * 60 + now.minute), seconds: 5), _check);
  }
}
