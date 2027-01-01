import 'dart:convert';
import 'dart:math' show max;
import 'package:http/http.dart' as http;

import '../theme/app_theme.dart' show isSnowy;
import 'local_store.dart';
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
  final double? uv; // the highest still to come today
  final int? aqi; // US index
  final String? country, region; // for what people wear locally
  final List<HourlyForecast> hourly;
  final List<DailyForecast> daily;

  /// When this forecast was fetched, if it is an old one shown because a new
  /// one couldn't be had; null when it is fresh. "Now" is then what was
  /// forecast for this hour, not measured.
  final DateTime? savedAt;

  /// How far the clocks there are ahead of UTC; null when the service didn't
  /// say, and then the phone's own clock has to do.
  final Duration? ahead;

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
    this.savedAt,
    this.ahead,
  });

  /// The date and time there now: a city someone typed can be a day away.
  DateTime get today => _clock(ahead);

  /// The temperature to dress for: what it feels like, when that's known.
  double get wearTemp => feelsLike ?? temp;

  /// The likelier of rain and snow: its name and its chance. As likely as each
  /// other, it's the one coming down now.
  ({String name, int chance}) get falling => snowChance > rainChance || snowChance == rainChance && isSnowy(condition)
      ? (name: 'Snow', chance: snowChance.round())
      : (name: 'Rain', chance: rainChance.round());

  /// "Now" as measured, then the forecast hours that follow.
  late final List<HourlyForecast> timeline = [
    HourlyForecast(time: 'Now', temp: temp, condition: condition),
    ...hourly.skip(1),
  ];

  /// The UV index to dress for: 0 when fog or mist hides the sun all day.
  double get sun {
    bool dim(String sky) => RegExp('fog|mist').hasMatch(sky.toLowerCase());
    final light = hourly.skip(1).takeWhile((h) => h.time != '12 AM').where((h) => const {'9 AM', '12 PM', '3 PM'}.contains(h.time));
    return dim(condition) && light.every((h) => dim(h.condition)) ? 0 : uv ?? 0;
  }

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

DateTime _clock(Duration? ahead) => ahead == null ? DateTime.now() : DateTime.now().toUtc().add(ahead);

/// The day and the three hours that a forecast counts as now.
(int, int) _slot(Duration? ahead) => switch (_clock(ahead)) { final now => (now.day, now.hour ~/ 3) };

class WeatherService {
  static ({String key, DateTime at, (int, int) slot, WeatherData weather})? _latest;

  /// Whether the last forecast is worth fetching again.
  static bool get isOld => switch (_latest) {
        null => true,
        final l => DateTime.now().difference(l.at).inMinutes >= 10 || l.slot != _slot(l.weather.ahead),
      };
  static int _forgotten = 0; // an answer asked for before that isn't kept

  /// Weather where the phone is, or in the person's saved city when location
  /// is off. Kept for ten minutes so tabs agree and load at once. Offline it is
  /// the last forecast this phone had, with `savedAt` set.
  Future<WeatherData> getLocalWeather(String? savedCity, {bool refresh = false}) async {
    final forgotten = _forgotten;
    final city = (savedCity ?? '').trim();
    final saved = await _Saved.read();
    final asked = LocationService.whereAmI();
    var offline = false;
    final here = await asked.timeout(const Duration(seconds: 2), onTimeout: () async {
      // Without internet a position takes up to a quarter of a minute, and would be no use.
      offline = saved != null && await _unreachable(saved.key);
      return offline ? null : asked;
    });
    if (offline) {
      if (_read(saved!.data, saved.place, savedAt: saved.at) case final old?) return old;
      throw const UnreachableException();
    }
    if (here == null && city.isEmpty && (saved == null || LocationService.refused)) throw const NoPlaceException();
    final key = here != null
        ? '${here.lat},${here.lon}'
        : city.isNotEmpty
            ? city
            : saved!.key; // no position just now, so where the phone was last
    final latest = _latest;
    if (!refresh && latest != null && latest.key == key && !isOld) return latest.weather;
    // The map service knows city and state names better than weather stations.
    final place = here != null
        ? await placeAt(here.lat, here.lon).then<Place?>((p) => p, onError: (_) => null)
        : city.isEmpty
            ? saved?.place
            : null;
    try {
      final data = await _fetch(key);
      final weather = await _fresh(data, key, place);
      final now = DateTime.now();
      if (forgotten == _forgotten) {
        _latest = (key: key, at: now, slot: _slot(weather.ahead), weather: weather);
        _Saved(key, now, place, data).write().ignore();
      }
      return weather;
    } on WeatherException catch (e) {
      if (saved != null && (e is _NoAnswer || saved.key == key)) {
        final old = _read(saved.data, saved.place, savedAt: saved.at);
        if (old != null) return old;
      }
      rethrow;
    }
  }

  /// Forgets the last forecast, which says where someone was.
  static Future<void> forget() {
    _forgotten++;
    _latest = null;
    return LocalStore.delete(_Saved._name);
  }

  Future<bool> _unreachable(String key) => _fetch(key).then((_) => false, onError: (e) => e is UnreachableException);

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
  Future<WeatherData> getWeather(String location, {Place? place}) async =>
      _fresh(await _fetch(location), location, place);

  Future<Map<String, dynamic>> _fetch(String location) async {
    final query = Uri.encodeComponent(location.trim()).replaceAll('%20', '+').replaceAll('%2C', ',');
    if (query.isEmpty) throw const WeatherException('Set a city in Profile to see your weather.');

    final http.Response response;
    try {
      response = await http.get(Uri.parse('https://wttr.in/$query?format=j1')).timeout(const Duration(seconds: 12));
    } catch (_) {
      throw const UnreachableException();
    }
    if (response.statusCode >= 500) {
      throw _NoAnswer("The weather service has no answer for “$location” right now. Try again, or check the city in Profile.");
    }
    if (response.statusCode != 200) {
      throw WeatherException("Couldn't find weather for “$location”. Check the city in Profile.");
    }
    try {
      return json.decode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw _NoAnswer("Couldn't read the forecast for “$location”. Try again.");
    }
  }

  Future<WeatherData> _fresh(Map<String, dynamic> data, String location, Place? place) async {
    final area = (data['nearest_area'] as List?)?.firstOrNull;
    return _read(data, place, aqi: await _airQuality(area?['latitude'], area?['longitude'])) ??
        (throw WeatherException("Couldn't read the forecast for “$location”. Try again."));
  }

  /// Turns the service's answer into a forecast from this hour on; null when it
  /// can't, or when an old answer doesn't reach today.
  static WeatherData? _read(Map<String, dynamic> data, Place? place, {int? aqi, DateTime? savedAt}) {
    try {
      final area = data['nearest_area'][0];
      dynamic current = data['current_condition'][0];
      final ahead = _ahead(current as Map, savedAt ?? DateTime.now());
      final now = _clock(ahead);
      final nowSlot = (now.hour ~/ 3) * 3;
      var days = data['weather'] as List;
      // An answer from before midnight there still starts with yesterday.
      final today = now.toIso8601String().substring(0, 10);
      final left = days.skipWhile((d) => d['date'] != today).toList();
      if (left.isNotEmpty) days = left;
      if (savedAt != null) {
        if (left.isEmpty) return null;
        final hour = (days.first['hourly'] as List).firstWhere((h) => int.parse(h['time']) ~/ 100 == nowSlot);
        current = {...hour as Map, 'temp_C': hour['tempC']};
      }

      // Hourly: the next 24 hours from the current 3-hour slot (rolls into tomorrow).
      // Rain chance = today's remaining peak, so the evening doesn't hide a wet morning.
      final hourly = <HourlyForecast>[];
      var rainChance = 0.0, snowChance = 0.0;
      double? uv; // likewise: noon's sun is no reason for sunglasses at night
      for (var day = 0; day < days.length && hourly.length < 8; day++) {
        for (final h in days[day]['hourly'] as List) {
          final hour24 = int.parse(h['time']) ~/ 100;
          if (day == 0 && hour24 < nowSlot) continue;
          if (hourly.length >= 8) break;
          if (day == 0) {
            rainChance = max(rainChance, double.tryParse('${h['chanceofrain']}') ?? 0);
            snowChance = max(snowChance, double.tryParse('${h['chanceofsnow']}') ?? 0);
            if (double.tryParse('${h['uvIndex']}') case final sun?) uv = max(uv ?? 0, sun);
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
        uv: uv ?? double.tryParse('${days[0]['uvIndex'] ?? current['uvIndex']}'),
        aqi: aqi,
        country: place?.country ?? named('country'),
        region: place?.region ?? named('region'),
        hourly: hourly,
        daily: daily,
        savedAt: savedAt,
        ahead: ahead,
      );
    } catch (_) {
      return null;
    }
  }

  /// From the two times in an answer, the place's own and UTC's: "2026-12-31
  /// 09:05 AM" and "05:05 PM". The second has no date, and clocks go from 12
  /// hours behind to 14 ahead, so the one that fits when it was [asked] counts.
  static Duration? _ahead(Map current, DateTime asked) {
    int? minutes(Object? clock) {
      final m = RegExp(r'(\d+):(\d+) ([AP])M$').firstMatch('$clock');
      return m == null ? null : (int.parse(m[1]!) % 12 + (m[3] == 'P' ? 12 : 0)) * 60 + int.parse(m[2]!);
    }

    final said = '${current['localObsDateTime']}';
    final there = minutes(said), utc = minutes(current['observation_time']);
    final day = there == null ? null : DateTime.tryParse('${said.split(' ').first}T00:00:00Z');
    if (day == null || utc == null) return null;
    Duration off(int by) => day.add(Duration(minutes: there! - by)).difference(asked).abs();
    final by = (there! - utc) % 1440;
    return Duration(minutes: by > 840 || (by >= 720 && off(by - 1440) < off(by)) ? by - 1440 : by);
  }
}

class WeatherException implements Exception {
  final String message;
  const WeatherException(this.message);
  @override
  String toString() => message;
}

/// The service couldn't be reached or had nothing to say, which is no reason to
/// doubt the city.
class _NoAnswer extends WeatherException {
  const _NoAnswer(super.message);
}

class UnreachableException extends _NoAnswer {
  const UnreachableException() : super("Couldn't reach the weather service. Check your connection.");
}

/// The last answer of the weather service, for opening the app offline.
class _Saved {
  static const _name = 'forecast';

  final String key;
  final DateTime at;
  final Place? place;
  final Map<String, dynamic> data;
  const _Saved(this.key, this.at, this.place, this.data);

  Future<void> write() => LocalStore.write(_name, {
        'key': key,
        'at': at.toIso8601String(),
        if (place case final p?) 'place': {'city': p.city, 'region': p.region, 'country': p.country},
        'data': data,
      });

  static Future<_Saved?> read() async {
    try {
      final doc = await LocalStore.read(_name) as Map;
      final place = doc['place'] as Map?;
      return _Saved(
        doc['key'] as String,
        DateTime.parse(doc['at'] as String),
        place == null
            ? null
            : (city: place['city'] as String, region: place['region'] as String?, country: place['country'] as String?),
        (doc['data'] as Map).cast(),
      );
    } catch (_) {
      return null; // none, or damaged
    }
  }
}

/// Location is off and no city was saved, so there is nowhere to look up.
class NoPlaceException extends WeatherException {
  const NoPlaceException() : super('Turn on location, or set your city in Profile.');
}
