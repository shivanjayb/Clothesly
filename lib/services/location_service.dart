import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:geolocator/geolocator.dart';

import 'weather_service.dart';

/// Where the phone is right now.
class LocationService {
  static Future<({double lat, double lon})?> _asked = Future.value();
  static bool _refused = false;

  /// Whether they said no to sharing where the phone is.
  static bool get refused => _refused;
  static ({double lat, double lon})? _found;
  static DateTime _foundAt = DateTime(0);

  /// As if the app had just been opened.
  @visibleForTesting
  static void forget() {
    _asked = Future.value();
    _refused = false;
    _found = null;
  }

  /// The phone's position, or null when it's off or refused. Asks for
  /// permission once per launch, so moving between tabs never nags.
  static Future<({double lat, double lon})?> whereAmI() => _asked = _asked.then((_) => _find());

  static Future<({double lat, double lon})?> _find() async {
    if (_refused) return null;
    // Moving from Today to Forecast shouldn't wait for the position again.
    if (_found != null && DateTime.now().difference(_foundAt).inMinutes < 5) return _found;
    try {
      return await locate();
    } on WeatherException {
      _refused = true; // Profile's button asks again
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Asks for permission if needed. Throws [WeatherException] when refused.
  static Future<({double lat, double lon})> locate() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) {
      throw const WeatherException('Location access is off. Type your city instead.');
    }
    _refused = false;
    final pos = await _position();
    // Two decimals is about a kilometre: enough for weather, vaguer than a home.
    double about(double v) => (v * 100).round() / 100;
    _foundAt = DateTime.now();
    return _found = (lat: about(pos.latitude), lon: about(pos.longitude));
  }

  /// Cell and Wi-Fi answer fastest and are close enough for weather. Without
  /// them, a recent position will do, and then GPS itself.
  static Future<Position> _position() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 6)),
      );
    } on TimeoutException {
      final last = kIsWeb ? null : await Geolocator.getLastKnownPosition();
      if (last != null && DateTime.now().difference(last.timestamp).inHours < 6) return last;
      return Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
    }
  }
}
