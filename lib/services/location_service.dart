import 'package:geolocator/geolocator.dart';

import 'weather_service.dart';

/// Where the phone is right now.
class LocationService {
  static Future<({double lat, double lon})?> _asked = Future.value();
  static bool _refused = false;

  /// The phone's position, or null when it's off or refused. Asks for
  /// permission once per launch, so moving between tabs never nags.
  static Future<({double lat, double lon})?> whereAmI() => _asked = _asked.then((_) => _find());

  static Future<({double lat, double lon})?> _find() async {
    if (_refused) return null;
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
    Position pos;
    try {
      pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 10)),
      );
    } catch (_) {
      // Indoors or just switched on: where the phone last was beats a saved city.
      final last = await Geolocator.getLastKnownPosition();
      if (last == null || DateTime.now().difference(last.timestamp).inHours >= 6) rethrow;
      pos = last;
    }
    // Two decimals is about a kilometre: enough for weather, vaguer than a home.
    double about(double v) => (v * 100).round() / 100;
    return (lat: about(pos.latitude), lon: about(pos.longitude));
  }
}
