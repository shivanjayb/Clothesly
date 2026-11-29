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
  final List<HourlyForecast> hourly;
  final List<DailyForecast> daily;

  WeatherData({
    required this.temp,
    required this.condition,
    required this.description,
    required this.cityName,
    this.rainChance = 0.0,
    this.hourly = const [],
    this.daily = const [],
  });
}

class WeatherService {
  Future<String> getPreciseCityName(double lat, double lon) async {
    try {
      final url = Uri.parse('https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon&zoom=10&addressdetails=1');
      final response = await http.get(url, headers: {'User-Agent': 'Clothesly_App'});
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final addr = data['address'];
        return addr['city'] ?? addr['town'] ?? addr['village'] ?? addr['suburb'] ?? addr['state'] ?? 'Unknown';
      }
    } catch (_) {}
    return 'Unknown';
  }

  Future<WeatherData> getWeather(String location) async {
    try {
      final query = location.trim().replaceAll(' ', '');
      final url = Uri.parse('https://wttr.in/$query?format=j1');
      final response = await http.get(url);
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final current = data['current_condition'][0];
        final area = data['nearest_area'][0];
        
        // Parse hourly (next 8 slots)
        List<HourlyForecast> hourly = [];
        final todayHourly = data['weather'][0]['hourly'];
        for (var h in todayHourly) {
          final timeRaw = int.parse(h['time']) ~/ 100;
          final suffix = timeRaw >= 12 ? 'PM' : 'AM';
          final hour = timeRaw % 12 == 0 ? 12 : timeRaw % 12;
          
          hourly.add(HourlyForecast(
            time: '$hour $suffix',
            temp: double.parse(h['tempC']),
            condition: h['weatherDesc'][0]['value'],
          ));
        }

        // Parse daily (wttr.in gives 3 days)
        List<DailyForecast> daily = [];
        final days = ['Today', 'Tomorrow', 'Day After'];
        for (int i = 0; i < data['weather'].length; i++) {
          final d = data['weather'][i];
          daily.add(DailyForecast(
            day: days[i],
            maxTemp: double.parse(d['maxtempC']),
            minTemp: double.parse(d['mintempC']),
            condition: d['hourly'][4]['weatherDesc'][0]['value'], // Mid-day condition
          ));
        }
        
        // wttr.in echoes coordinate lookups as "Lat 47.60 and Lon -122.33"; show the place name instead.
        final query = data['request'][0]['query'] as String?;
        final areaName = '${area['areaName'][0]['value']}, ${area['country'][0]['value']}';
        final cityName = (query == null || query.startsWith('Lat ')) ? areaName : query;
        
        return WeatherData(
          temp: double.parse(current['temp_C']),
          condition: current['weatherDesc'][0]['value'],
          description: 'Feels like ${current['FeelsLikeC']}°C',
          cityName: cityName,
          rainChance: double.parse(data['weather'][0]['hourly'][0]['chanceofrain'] ?? '0'),
          hourly: hourly,
          daily: daily,
        );
      }
    } catch (e) {
      print('Weather error: $e');
    }
    // Fallback
    return WeatherData(
      temp: 25, 
      condition: 'Clear', 
      description: 'Feels like 27°C',
      cityName: location,
    );
  }
}
