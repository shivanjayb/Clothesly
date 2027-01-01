import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/services/outfit_catalog.dart';
import 'package:shivanjay/services/outfit_photos.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the whole app needs around it in a test: the internet, a phone, and
/// someone signed in who has clothes, a saved look and answers.
bool online = true;

/// Clothes in the account besides the six named ones.
int moreClothes = 0;
bool photosOfClothes = false;

const _colours = ['Navy', 'White', 'Olive', 'Burgundy', 'Black', 'Khaki', 'Gray', 'Cream'];
const _kinds = [
  ('Tee', 'T-shirt - Casual'), ('Polo', 'T-shirt - Casual'), ('Shirt', 'Top - Formal'), ('Hoodie', 'Hoodie - Casual'),
  ('Sweater', 'Hoodie - Casual'), ('Denim Jacket', 'Outerwear - Casual'), ('Coat', 'Outerwear - Formal'), ('Jeans', 'Pants - Casual'),
  ('Shorts', 'Pants - Casual'), ('Dress', 'Dress - Casual'), ('Sneakers', 'Shoes - Casual'), ('Cap', 'Accessory'), //
];

Future<http.Response> sampleInternet(http.Request request) async {
  if (!online) throw http.ClientException('offline');
  http.Response json(Object body) => http.Response(jsonEncode(body), 200, request: request, headers: {'content-type': 'application/json'});
  List<Object> say(String v) => [{'value': v}];
  if (request.url.host == 'wttr.in') {
    return json({
      'current_condition': [
        {'temp_C': '11', 'FeelsLikeC': '9', 'windspeedKmph': '18', 'humidity': '82', 'weatherDesc': say('Patchy light rain with thunder')},
      ],
      'request': [{'query': 'Portland'}],
      'nearest_area': [{'areaName': say('Portland'), 'country': say(''), 'region': say(''), 'latitude': '45.5', 'longitude': '-122.6'}],
      'weather': [
        for (var d = 0; d < 3; d++)
          {
            'date': DateTime.now().add(Duration(days: d)).toIso8601String().substring(0, 10),
            'maxtempC': '14', 'mintempC': '8', 'uvIndex': '3', //
            'hourly': [
              for (var h = 0; h < 8; h++)
                {'time': '${h * 300}', 'tempC': '${8 + h}', 'chanceofrain': '70', 'weatherDesc': say('Patchy light rain with thunder')},
            ],
          },
      ],
    });
  }
  if (request.url.host.startsWith('air-quality')) return json({'current': {'us_aqi': 42}});
  final rows = switch (request.url.pathSegments.lastOrNull) {
    'profiles' => [
        {
          'id': 'me', 'full_name': 'Alexandra Montgomery-Fitzgerald', 'location': 'Portland', 'temp_unit': 'Fahrenheit',
          'birth_year': 1998, 'gender': 'woman', 'ethnicity': 'South Asian', 'job': 'Architect', 'height_cm': 178, 'weight_kg': 74.5,
          'face_shape': 'oval', 'skin_depth': 'brown', 'undertone': 'warm', 'body_shape': 'rectangle', 'wears': 'womenswear', //
        },
      ],
    'clothes' => [
        for (final (i, (name, category)) in const [
          ('Burgundy Sweater', 'Hoodie - Casual'), ('White Tee', 'T-shirt - Casual'), ('Navy Rain Jacket', 'Outerwear - Casual'),
          ('Khaki Chinos', 'Pants - Casual'), ('White Sneakers', 'Shoes - Casual'), ('Yellow Umbrella', 'Accessory'), //
        ].indexed)
          {'id': 's$i', 'user_id': 'me', 'name': name, 'category': category, 'image_url': null, 'weather_tags': ['any'], 'favorite': i == 0},
        for (var i = 0; i < moreClothes; i++)
          {
            'id': 'm$i', 'user_id': 'me', 'image_url': photosOfClothes ? 'https://photos.test/$i.jpg' : null, 'weather_tags': ['any'], 'favorite': i % 9 == 0, //
            'name': '${_colours[i % 8]} ${_kinds[i % 12].$1} $i', 'category': _kinds[i % 12].$2,
          },
      ],
    'saved_looks' => [
        {
          'id': 'l1', 'user_id': 'me', 'name': 'Rainy Monday', 'occasion': 'Office', 'created_at': '2026-12-20T12:00:00Z',
          'pieces': [
            {'id': 's1', 'name': 'White Tee', 'category': 'T-shirt - Casual', 'image_url': null},
            {'id': 's3', 'name': 'Khaki Chinos', 'category': 'Pants - Casual', 'image_url': null},
          ],
        },
      ],
    _ => <Object>[],
  };
  final one = request.headers['Accept']?.contains('vnd.pgrst.object') ?? false;
  return json(one && rows.isNotEmpty ? rows.first : rows);
}

Future<void> startWholeApp() async {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  await (PhotoLibrary.load(), OutfitCatalog.load(), RecentLooks.load()).wait; // once, outside the clock of whichever test comes first
  SharedPreferences.setMockInitialValues({});
  messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.createTempSync('clothesly').path);
  // Location is refused, so the saved city is used.
  for (final name in const ['flutter.baseflow.com/geolocator', 'flutter.baseflow.com/geolocator_android']) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => 1);
  }
  messenger.setMockMethodCallHandler(
      const MethodChannel('clothesly/reminder'), (call) async => call.method == 'status' ? {'minutes': 450, 'allowed': false} : null);
  await Supabase.initialize(
    url: 'https://example.supabase.co',
    anonKey: 'key',
    httpClient: MockClient(sampleInternet),
    authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
  );
}

Future<void> signInSample() async {
  online = true;
  final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  await Supabase.instance.client.auth.recoverSession(jsonEncode({
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'me', 'exp': expires})}.x',
    'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': expires, //
    'user': {
      'id': 'me', 'aud': 'authenticated', 'email': 'alexandra.montgomery@example.com', 'created_at': '2026-01-01T00:00:00Z',
      'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
    },
  }));
}
