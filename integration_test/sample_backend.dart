import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Stands in for the internet on a real device: the app's own HTTPS calls are
/// answered by a small server inside the test, with sample weather and clothes.
class SampleBackend extends HttpOverrides {
  SampleBackend._(this._port);
  final int _port;

  static Future<SampleBackend> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_answer);
    // A signed-in session, stored the way supabase_flutter stores its own.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sb-cmfllxmnkyepzgvzwuub-auth-token', jsonEncode(_session));
    return SampleBackend._(server.port);
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)
    ..findProxy = ((_) => 'DIRECT')
    ..connectionFactory = (_, _, _) => Socket.startConnect(InternetAddress.loopbackIPv4, _port);

  static final _expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 360000;
  static String _part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  static const _user = {
    'id': 'sample', 'aud': 'authenticated', 'role': 'authenticated', 'email': 'sam@example.com',
    'app_metadata': <String, Object>{}, 'user_metadata': {'full_name': 'Sam Rivera'}, 'created_at': '2026-01-01T00:00:00Z', //
  };
  static final _session = {
    'access_token': '${_part({'alg': 'HS256', 'typ': 'JWT'})}.${_part({'sub': 'sample', 'exp': _expires})}.sample',
    'refresh_token': 'sample', 'token_type': 'bearer', 'expires_in': 360000, 'expires_at': _expires, 'user': _user, //
  };

  static final _profile = <String, Object?>{
    'id': 'sample', 'full_name': 'Sam Rivera', 'temp_sensitivity': 0.5, 'temp_unit': 'Celsius', 'location': 'Portland',
    'face_shape': 'oval', 'skin_depth': 'brown', 'undertone': 'warm', 'body_shape': 'rectangle', 'wears': 'menswear', //
  };
  static final _clothes = [
    for (final (i, (name, category)) in const [
      ('Burgundy Sweater', 'Hoodie - Casual'), ('White Tee', 'T-shirt - Casual'), ('Green Overshirt', 'Top - Casual'),
      ('Navy Rain Jacket', 'Outerwear - Casual'), ('Khaki Chinos', 'Pants - Casual'), ('Denim Shorts', 'Pants - Casual'),
      ('Brown Boots', 'Shoes - Casual'), ('Yellow Umbrella', 'Accessory'), ('Orange Beanie', 'Accessory'), //
    ].indexed)
      {'id': 's$i', 'user_id': 'sample', 'name': name, 'category': category, 'image_url': null},
  ];

  static List<Object> _is(String v) => [{'value': v}];
  static Map<String, Object> _weather(String city) => {
        'current_condition': [
          {'temp_C': '11', 'FeelsLikeC': '9', 'windspeedKmph': '18', 'humidity': '82', 'weatherDesc': _is('Light rain')},
        ],
        'request': [
          {'query': city},
        ],
        'request': [
          {'query': city},
        ],
        'nearest_area': [
          {'areaName': _is(city), 'country': _is(''), 'region': _is(''), 'latitude': '47.61', 'longitude': '-122.33'},
        ],
        'weather': [
          for (var d = 0; d < 3; d++)
            {
              'date': DateTime.now().add(Duration(days: d)).toIso8601String().substring(0, 10),
              'maxtempC': '${14 + d * 2}',
              'mintempC': '${8 + d}',
              'uvIndex': '3',
              'hourly': [
                for (var h = 0; h < 8; h++)
                  {
                    'time': '${h * 300}',
                    'tempC': '${const [8, 9, 10, 12, 14, 13, 11, 9][h] + d}',
                    'chanceofrain': d == 0 ? '70' : '20',
                    'weatherDesc': _is(const ['Light rain', 'Overcast', 'Partly cloudy', 'Clear'][(h ~/ 2 + d) % 4]),
                  },
              ],
            },
        ],
      };

  static Future<void> _answer(HttpRequest request) async {
    final host = request.headers.host ?? '';
    final path = request.uri.path;
    final body = await utf8.decodeStream(request);
    Object reply = const <Object>[];
    if (host == 'wttr.in') {
      reply = _weather(Uri.decodeComponent(path.substring(1)).replaceAll('+', ' '));
    } else if (host.startsWith('nominatim')) {
      reply = {'address': {'city': 'Seattle', 'state': 'Washington', 'country': 'United States'}};
    } else if (host.startsWith('air-quality')) {
      reply = {'current': {'us_aqi': 42}};
    } else if (path.contains('/auth/')) {
      reply = path.endsWith('/user') ? _user : _session;
    } else if (path.endsWith('/profiles')) {
      if (request.method == 'GET') {
        reply = [_profile];
      } else {
        _profile.addAll((jsonDecode(body) as Map).cast());
        reply = [{'id': 'sample'}]; // the app asks which rows it changed
      }
    } else if (path.endsWith('/clothes')) {
      reply = _clothes;
    }
    request.response
      ..statusCode = host == 'images.unsplash.com' ? HttpStatus.notFound : HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(reply));
    await request.response.close();
  }
}
