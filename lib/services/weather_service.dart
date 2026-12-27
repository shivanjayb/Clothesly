import 'dart:convert';
import 'dart:math' show max;
import 'package:http/http.dart' as http;

import 'location_service.dart';

typedef Place = ({String city, String? region, String? country});

class HourlyForecast {
  final String time;
  final double temp;
  final String condition;

  HourlyForecast({required this.time, required this.temp, required this.condition});
}

class DailyForecast {
  final String day;
  final double maxTemp;
  final double minTemp;
  final String condition;

  DailyForecast({required this.day, required this.maxTemp, required this.minTemp, required this.condition});
}

class WeatherData {
  final double temp;
  final String condition;
  final String description;
  final String cityName;
  final double rainChance, snowChance; // percent, the highest still to come today
  final double? windKmh; // null when the station doesn't report it, like the four below
  final double? feelsLike; // Celsius, with wind and humidity counted in
  final double? humidity; // percent
  final double? uv;
  final int? aqi; // US index
  final String? country, region; // for what people wear locally
  final List<HourlyForecast> hourly;
  final List<DailyForecast> daily;

  WeatherData({
    required this.temp,
    required this.condition,
    required this.description,
    required this.cityName,
    this.rainChance = 0.0,
    this.snowChance = 0.0,
    this.windKmh,
    this.feelsLike,
    this.humidity,
    this.uv,
    this.aqi,
    this.country,
    this.region,
    this.hourly = const [],
    this.daily = const [],
  });

  /// The temperature to dress for: what it feels like, when that's known.
  double get wearTemp => feelsLike ?? temp;

  /// The likelier of rain and snow: its name and its chance.
  ({String name, int chance}) get falling => snowChance > rainChance
      ? (name: 'Snow', chance: snowChance.round())
      : (name: 'Rain', chance: rainChance.round());

  /// "Now" as measured, then the forecast hours that follow.
  late final List<HourlyForecast> timeline = [
    HourlyForecast(time: 'Now', temp: temp, condition: condition),
    ...hourly.skip(1),
  ];

  /// The coldest and warmest forecast hours still to come today, or null late
  /// in the evening. Someone leaving now is dressed for these too.
  ({HourlyForecast coldest, HourlyForecast warmest})? get laterToday {
    final ahead = hourly.skip(1).takeWhile((h) => h.time != '12 AM').toList();
    if (ahead.isEmpty) return null;
    return (
      coldest: ahead.reduce((a, b) => b.temp < a.temp ? b : a),
      warmest: ahead.reduce((a, b) => b.temp > a.temp ? b : a),
    );
  }
}

class WeatherService {
  static ({String key, DateTime at, WeatherData weather})? _latest;

  /// Weather where the phone is, or in the person's saved city when location
  /// is off. Kept for ten minutes so tabs agree and load at once.
  Future<WeatherData> getLocalWeather(String? savedCity, {bool refresh = false}) async {
    final here = await LocationService.whereAmI();
    final city = (savedCity ?? '').trim();
    if (here == null && city.isEmpty) throw const NoPlaceException();
    final key = here == null ? city : '${here.lat},${here.lon}';
    final latest = _latest;
    if (!refresh && latest != null && latest.key == key && DateTime.now().difference(latest.at).inMinutes < 10) {
      return latest.weather;
    }
    // The map service knows city and state names better than weather stations.
    final place = here == null ? null : await placeAt(here.lat, here.lon).then<Place?>((p) => p, onError: (_) => null);
    final weather = await getWeather(key, place: place);
    _latest = (key: key, at: DateTime.now(), weather: weather);
    return weather;
  }

  /// Names the place at a position. Throws if none is found.
  Future<Place> placeAt(double lat, double lon) async {
    final url = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon&zoom=10&addressdetails=1&accept-language=en');
    final response = await http.get(url, headers: {'User-Agent': 'Clothesly_App'}).timeout(const Duration(seconds: 8));
    if (response.statusCode == 200) {
      final addr = json.decode(response.body)['address'];
      final name = addr?['city'] ?? addr?['town'] ?? addr?['village'] ?? addr?['suburb'] ?? addr?['state'];
      if (name is String && name.isNotEmpty) {
        return (city: name, region: addr['state'] as String?, country: addr['country'] as String?);
      }
    }
    throw const WeatherException("Couldn't work out your city from GPS.");
  }

  /// Pollution now, on the US index; null when it can't be fetched, because
  /// the weather is still worth showing without it.
  Future<int?> _airQuality(Object? lat, Object? lon) async {
    if (lat == null || lon == null) return null;
    try {
      final response = await http
          .get(Uri.parse('https://air-quality-api.open-meteo.com/v1/air-quality?latitude=$lat&longitude=$lon&current=us_aqi'))
          .timeout(const Duration(seconds: 6));
      return (json.decode(response.body)['current']['us_aqi'] as num?)?.round();
    } catch (_) {
      return null;
    }
  }

  /// Fetches current conditions and a 3-day forecast. Throws [WeatherException]
  /// on any failure: never returns made-up weather.
  Future<WeatherData> getWeather(String location, {Place? place}) async {
    final query = location.trim().replaceAll(' ', '+');
    if (query.isEmpty) throw const WeatherException('Set a city in Profile to see your weather.');

    final http.Response response;
    try {
      response = await http.get(Uri.parse('https://wttr.in/$query?format=j1')).timeout(const Duration(seconds: 12));
    } catch (_) {
      throw const WeatherException("Couldn't reach the weather service. Check your connection.");
    }
    if (response.statusCode != 200) {
      throw WeatherException("Couldn't find weather for “$location”. Check the city in Profile.");
    }

    try {
      final data = json.decode(response.body);
      final current = data['current_condition'][0];
      final area = data['nearest_area'][0];

      // Hourly: the next 24 hours from the current 3-hour slot (rolls into tomorrow).
      // Rain chance = today's remaining peak, so the evening doesn't hide a wet morning.
      final nowSlot = (DateTime.now().hour ~/ 3) * 3;
      final hourly = <HourlyForecast>[];
      var rainChance = 0.0, snowChance = 0.0;
      final days = data['weather'] as List;
      for (var day = 0; day < days.length && hourly.length < 8; day++) {
        for (final h in days[day]['hourly'] as List) {
          final hour24 = int.parse(h['time']) ~/ 100;
          if (day == 0 && hour24 < nowSlot) continue;
          if (hourly.length >= 8) break;
          if (day == 0) {
            rainChance = max(rainChance, double.tryParse('${h['chanceofrain']}') ?? 0);
            snowChance = max(snowChance, double.tryParse('${h['chanceofsnow']}') ?? 0);
          }
          final suffix = hour24 >= 12 ? 'PM' : 'AM';
          final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
          hourly.add(HourlyForecast(
            time: '$hour12 $suffix',
            temp: double.parse(h['tempC']),
            condition: (h['weatherDesc'][0]['value'] as String).trim(),
          ));
        }
      }

      // Daily: Today, Tomorrow, then the weekday name.
      const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
      final daily = <DailyForecast>[];
      for (var i = 0; i < days.length; i++) {
        final d = days[i];
        final date = DateTime.tryParse('${d['date']}');
        final label = i == 0 ? 'Today' : i == 1 ? 'Tomorrow' : (date != null ? weekdays[date.weekday - 1] : 'Day ${i + 1}');
        daily.add(DailyForecast(
          day: label,
          maxTemp: double.parse(d['maxtempC']),
          minTemp: double.parse(d['mintempC']),
          condition: (d['hourly'][4]['weatherDesc'][0]['value'] as String).trim(), // midday
        ));
      }

      // wttr.in echoes coordinate lookups as "Lat 47.60 and Lon -122.33"; show the place name instead.
      final requested = (data['request'] as List?)?.firstOrNull?['query'] as String?;
      String? named(String k) {
        final v = (area[k] as List?)?.firstOrNull?['value'] as String?;
        return v == null || v.isEmpty ? null : v;
      }

      final areaName = [named('areaName'), named('country')].nonNulls.join(', ');
      final cityName = place != null
          ? [place.city, place.country].nonNulls.join(', ')
          : (requested == null || requested.startsWith('Lat ')) ? areaName : requested;

      return WeatherData(
        temp: double.parse(current['temp_C']),
        condition: (current['weatherDesc'][0]['value'] as String).trim(),
        description: 'Feels like ${current['FeelsLikeC']}°C',
        cityName: cityName,
        rainChance: rainChance,
        snowChance: snowChance,
        windKmh: double.tryParse('${current['windspeedKmph']}'),
        feelsLike: double.tryParse('${current['FeelsLikeC']}'),
        humidity: double.tryParse('${current['humidity']}'),
        // Today's peak, because the sun at breakfast says little about noon.
        uv: double.tryParse('${days[0]['uvIndex'] ?? current['uvIndex']}'),
        aqi: await _airQuality(area['latitude'], area['longitude']),
        country: place?.country ?? named('country'),
        region: place?.region ?? named('region'),
        hourly: hourly,
        daily: daily,
      );
    } catch (_) {
      throw WeatherException("Couldn't read the forecast for “$location”. Try again.");
    }
  }
}

class WeatherException implements Exception {
  final String message;
  const WeatherException(this.message);
  @override
  String toString() => message;
}

/// Location is off and no city was saved, so there is nowhere to look up.
class NoPlaceException extends WeatherException {
  const NoPlaceException() : super('Turn on location, or set your city in Profile.');
}
