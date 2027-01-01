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
    'face_shape': 'oval', 'skin_depth': 'brown', 'undertone': 'warm', 'body_shape': 'rectangle', 'wears': 'menswear',
    'birth_year': 1998, 'gender': 'man', 'ethnicity': 'South Asian', 'job': 'Architect', 'height_cm': 178, 'weight_kg': 74.5, //
  };
  static Map<String, Object?> get profile => _profile;

  static final _clothes = <Map<String, Object?>>[
    for (final (i, (name, category)) in const [
      ('Burgundy Sweater', 'Hoodie - Casual'), ('White Tee', 'T-shirt - Casual'), ('Green Overshirt', 'Top - Casual'),
      ('Navy Rain Jacket', 'Outerwear - Casual'), ('Khaki Chinos', 'Pants - Casual'), ('Denim Shorts', 'Pants - Casual'),
      ('Brown Boots', 'Shoes - Casual'), ('Yellow Umbrella', 'Accessory'), ('Orange Beanie', 'Accessory'),
      ('Gray Hoodie', 'Hoodie - Casual'), ('Blue Oxford Shirt', 'Top - Formal'), ('Black Trousers', 'Pants - Formal'),
      ('White Sneakers', 'Shoes - Casual'), ('Navy Tee', 'T-shirt - Casual'), //
    ].indexed)
      {
        'id': 's$i', 'user_id': 'sample', 'name': name, 'category': category, 'image_url': null, 'weather_tags': <String>[],
        'favorite': i == 0, 'created_at': '2026-01-01T00:00:00Z', //
      },
  ];
  static List<Map<String, Object?>> get clothes => _clothes;

  /// Outfits kept so far, newest first.
  static final looks = <Map<String, Object?>>[];
  static int _added = 0;

  /// One request to a table, answered the way the real one does: the rows it
  /// read, added, changed or removed.
  static List<Map<String, Object?>> _rows(HttpRequest request, String body, List<Map<String, Object?>> table) {
    final id = request.uri.queryParameters['id']?.substring(3); // "eq.s1"
    final found = [for (final row in table) if (id == null || row['id'] == id) row];
    if (request.method == 'GET') return found;
    if (request.method == 'DELETE') {
      if (id == null) throw const FormatException('would remove every row');
      table.removeWhere(found.contains);
      return found;
    }
    final sent = jsonDecode(body);
    final rows = [for (final row in sent is List ? sent : [sent]) (row as Map).cast<String, Object?>()];
    if (request.method == 'PATCH') {
      if (id == null) throw const FormatException('would change every row');
      for (final row in found) {
        row.addAll(rows.single);
      }
      return found;
    }
    final added = [
      for (final row in rows)
        {
          'id': 'n${++_added}', 'user_id': 'sample', 'created_at': DateTime.now().toUtc().toIso8601String(),
          if (table == _clothes) 'favorite': false,
          ...row, //
        },
    ];
    table.insertAll(0, added);
    return added;
  }

  /// The database refuses these too.
  static bool _isLook(Map<String, Object?> look) =>
      look['name'].toString().length <= 80 &&
      (look['name'] as String).isNotEmpty &&
      (look['occasion'] ?? '').toString().length <= 40 &&
      (look['pieces'] as List).isNotEmpty &&
      (look['pieces'] as List).length <= 12;

  static List<Object> _is(String v) => [{'value': v}];
  static Map<String, Object> _weather(String city) => {
        'current_condition': [
          {'temp_C': '11', 'FeelsLikeC': '9', 'windspeedKmph': '18', 'humidity': '82', 'weatherDesc': _is('Light rain')},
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

  static bool accountDeleted = false;

  /// Photos uploaded so far, by path. Only the person signed in gets them back.
  static final photos = <String, List<int>>{};

  static Future<void> _photo(HttpRequest request, String path, List<int> bytes) async {
    final name = path.split('/clothes/').last;
    final reply = request.response;
    if (request.method == 'POST') {
      // The upload is a form: the photo is what's between the JPEG markers.
      int find(int a, int b, {required bool last}) {
        final at = [for (var i = 0; i + 1 < bytes.length; i++) if (bytes[i] == a && bytes[i + 1] == b) i];
        return last ? at.last : at.first;
      }

      photos[name] = bytes.sublist(find(0xFF, 0xD8, last: false), find(0xFF, 0xD9, last: true) + 2);
      reply.headers.contentType = ContentType.json;
      reply.write(jsonEncode({'Key': 'clothes/$name', 'Id': 'sample'}));
    } else if (photos[name] case final photo? when request.headers.value('authorization')?.startsWith('Bearer ') ?? false) {
      reply.headers.contentType = ContentType('image', 'jpeg');
      reply.add(photo);
    } else {
      reply.statusCode = HttpStatus.notFound;
    }
    await reply.close();
  }

  static Future<void> _answer(HttpRequest request) async {
    final host = request.headers.host ?? '';
    final path = request.uri.path;
    final bytes = await request.fold(<int>[], (all, part) => all..addAll(part));
    final photoList = path.endsWith('/object/list/clothes');
    final photoRemoval = path.endsWith('/object/clothes') && request.method == 'DELETE';
    if (path.contains('/storage/v1/object/') && !photoList && !photoRemoval) return _photo(request, path, bytes);
    final body = utf8.decode(bytes);
    Object reply = const <Object>[];
    var status = host == 'images.unsplash.com' ? HttpStatus.notFound : HttpStatus.ok;
    if (photoList) {
      final folder = '${(jsonDecode(body) as Map)['prefix']}/';
      reply = [for (final p in photos.keys) if (p.startsWith(folder)) {'name': p.substring(folder.length), 'id': p}];
    } else if (photoRemoval) {
      final paths = ((jsonDecode(body) as Map)['prefixes'] as List).cast<String>();
      reply = [for (final p in paths) if (photos.remove(p) != null) {'name': p, 'id': p}];
    } else if (path.endsWith('/rpc/delete_my_account')) {
      accountDeleted = photos.isEmpty; // the real one refuses while photos are left
    } else if (host == 'wttr.in') {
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
      reply = _rows(request, body, _clothes);
    } else if (path.endsWith('/saved_looks')) {
      if (request.method == 'POST' && !_isLook((jsonDecode(body) as Map).cast())) {
        status = HttpStatus.badRequest;
        reply = {'code': '23514', 'message': 'that is not a look'};
      } else {
        reply = _rows(request, body, looks);
      }
    }
    // Asking for a single row gets that row, not a list of one.
    if (reply is List && (request.headers.value('accept') ?? '').contains('vnd.pgrst.object')) {
      if (reply.length == 1) {
        reply = reply.single as Object;
      } else {
        status = HttpStatus.notAcceptable;
        reply = <String, Object>{'code': 'PGRST116', 'message': 'not one row', 'details': 'The result contains ${reply.length} rows'};
      }
    }
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(reply));
    await request.response.close();
  }
}
