import 'dart:convert';
import 'package:http/http.dart' as http;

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
  final double rainChance;
  final double? windKmh; // null when the station doesn't report it
  final List<HourlyForecast> hourly;
  final List<DailyForecast> daily;

  WeatherData({
    required this.temp,
    required this.condition,
    required this.description,
    required this.cityName,
    this.rainChance = 0.0,
    this.windKmh,
    this.hourly = const [],
    this.daily = const [],
  });

  /// "Now" as measured, then the forecast hours that follow.
  late final List<HourlyForecast> timeline = [
    HourlyForecast(time: 'Now', temp: temp, condition: condition),
    ...hourly.skip(1),
  ];
}

class WeatherService {
  /// Reverse-geocodes coordinates to a city name. Throws if none is found.
  Future<String> getPreciseCityName(double lat, double lon) async {
    final url = Uri.parse('https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon&zoom=10&addressdetails=1');
    final response = await http.get(url, headers: {'User-Agent': 'Clothesly_App'});
    if (response.statusCode == 200) {
      final addr = json.decode(response.body)['address'];
      final name = addr?['city'] ?? addr?['town'] ?? addr?['village'] ?? addr?['suburb'] ?? addr?['state'];
      if (name is String && name.isNotEmpty) return name;
    }
    throw const WeatherException("Couldn't work out your city from GPS.");
  }

  /// Fetches current conditions and a 3-day forecast. Throws [WeatherException]
  /// on any failure: never returns made-up weather.
  Future<WeatherData> getWeather(String location) async {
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
      var rainChance = 0.0;
      final days = data['weather'] as List;
      for (var day = 0; day < days.length && hourly.length < 8; day++) {
        for (final h in days[day]['hourly'] as List) {
          final hour24 = int.parse(h['time']) ~/ 100;
          if (day == 0 && hour24 < nowSlot) continue;
          if (hourly.length >= 8) break;
          if (day == 0) {
            final chance = double.tryParse('${h['chanceofrain']}') ?? 0;
            if (chance > rainChance) rainChance = chance;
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
      final requested = data['request'][0]['query'] as String?;
      final areaName = '${area['areaName'][0]['value']}, ${area['country'][0]['value']}';
      final cityName = (requested == null || requested.startsWith('Lat ')) ? areaName : requested;

      return WeatherData(
        temp: double.parse(current['temp_C']),
        condition: (current['weatherDesc'][0]['value'] as String).trim(),
        description: 'Feels like ${current['FeelsLikeC']}°C',
        cityName: cityName,
        rainChance: rainChance,
        windKmh: double.tryParse('${current['windspeedKmph']}'),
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
