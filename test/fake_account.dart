import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef Rows = List<Map<String, dynamic>>;

const ann = '11111111-1111-4111-8111-111111111111', ben = '22222222-2222-4222-8222-222222222222';

/// The account's side, with the rules of `supabase/migrations`: people reach
/// only their own rows and files, and an id can be used once.
class FakeAccount {
  final tables = <String, Rows>{
    'clothes': [],
    'saved_looks': [],
    'profiles': [
      for (final id in [ann, ben]) {'id': id, 'temp_sensitivity': 0.5, 'temp_unit': 'Celsius', 'location': 'Seattle, WA'},
    ],
  };
  final photos = <String, List<int>>{};
  final log = <String>[]; // "POST clothes", in the order they arrived

  bool online = true;
  bool notesEdits = true; // whether the `edited_at` migration was applied
  bool hasModel = true; // whether the 3D model's column was added
  bool sessionEnded = false; // the refresh token no longer works
  int loseAnswers = 0; // how many of the next changes are done, but not heard of
  Duration delay = Duration.zero;
  Completer<void>? gate; // changes wait here before they are answered
  http.Response? Function(http.Request request, String what)? refuse;

  static const rowsAtOnce = 1000; // "Max rows" of the live project

  Rows get clothes => tables['clothes']!;
  Rows get looks => tables['saved_looks']!;
  Map<String, dynamic> profile([String id = ann]) => tables['profiles']!.singleWhere((p) => p['id'] == id);
  Iterable<String> get changes => log.where((l) => !l.startsWith('GET'));

  /// A piece saved from another phone.
  Map<String, dynamic> add(String name, {String id = 'far', String owner = ann, String? photo}) {
    final row = <String, dynamic>{
      'id': id, 'user_id': owner, 'name': name, 'category': 'Top - Casual', 'image_url': photo, 'favorite': false,
      'weather_tags': <String>[], 'created_at': DateTime.utc(2026, 12, 1, 10, clothes.length).toIso8601String(), if (notesEdits) 'edited_at': <String, dynamic>{}, //
    };
    clothes.add(row);
    return row;
  }

  /// An edit from another phone.
  void edit(Map<String, dynamic> row, Map<String, dynamic> set, {DateTime? at}) {
    row.addAll(set);
    if (notesEdits) ((row['edited_at'] ??= <String, dynamic>{}) as Map).addAll(<String, dynamic>{for (final k in set.keys) k: (at ?? DateTime.now()).toUtc().toIso8601String()});
  }

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path, last = request.url.pathSegments.last;
    final storage = path.contains('/storage/');
    final what = '${request.method} ${storage ? 'photo' : last}';
    if (!online) throw const SocketException('offline');
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    log.add(what);
    http.Response json(Object? body, [int status = 200]) => http.Response(jsonEncode(body), status,
        request: request, headers: {'content-type': 'application/json; charset=utf-8'});
    if (refuse?.call(request, what) case final no?) return no;
    if (path.contains('/auth/')) {
      if (path.endsWith('/token')) {
        return sessionEnded
            ? json({'code': 'refresh_token_not_found', 'message': 'Invalid Refresh Token'}, 400)
            : json(session(_owner(request, anyToken: true) ?? ann));
      }
      return http.Response('', 204, request: request);
    }
    final me = _owner(request);
    if (me == 'expired') return json({'code': 'PGRST303', 'message': 'JWT expired'}, 401);

    if (last == 'delete_my_account') {
      if (photos.keys.any((p) => p.startsWith('$me/'))) return json({'code': '55000', 'message': 'delete the photos first'}, 500);
      for (final table in tables.values) {
        table.removeWhere((r) => r['user_id'] == me || r['id'] == me);
      }
      return http.Response('', 204, request: request);
    }
    final reply = storage ? _storage(request, me, json) : _rows(request, me, tables[last]!, json);
    if (request.method != 'GET') {
      await gate?.future;
      if (loseAnswers > 0) {
        loseAnswers--;
        throw const SocketException('connection reset');
      }
    }
    return reply;
  }

  String? _owner(http.Request request, {bool anyToken = false}) {
    if (anyToken) return (jsonDecode(request.body) as Map)['refresh_token'] as String?;
    final token = '${request.headers['Authorization'] ?? request.headers['authorization']}'.split(' ').last.split('.');
    if (token.length != 3) return null;
    final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(token[1])))) as Map;
    return (claims['exp'] as int) * 1000 < DateTime.now().millisecondsSinceEpoch ? 'expired' : claims['sub'] as String;
  }

  http.Response _storage(http.Request request, String? me, http.Response Function(Object?, [int]) json) {
    if (request.method == 'DELETE') {
      final paths = ((jsonDecode(request.body) as Map)['prefixes'] as List).cast<String>();
      return json([for (final p in paths) if (p.startsWith('$me/') && photos.remove(p) != null) {'name': p}]);
    }
    if (request.url.path.contains('/object/list/')) {
      return json([for (final p in photos.keys) if (p.startsWith('$me/')) {'name': p.split('/').last, 'id': p}]);
    }
    final path = request.url.path.split('/clothes/').last;
    if (!path.startsWith('$me/')) return json({'statusCode': '403', 'error': 'Unauthorized', 'message': 'row-level security'}, 400);
    if (request.method == 'GET') {
      final photo = photos[path];
      return photo == null
          ? json({'statusCode': '404', 'error': 'not_found', 'message': 'Object not found'}, 400)
          : http.Response.bytes(photo, 200, request: request, headers: {'content-type': 'image/jpeg'});
    }
    if (photos.containsKey(path)) return json({'statusCode': '409', 'error': 'Duplicate', 'message': 'The resource already exists'}, 400);
    final body = request.bodyBytes;
    final from = [for (var i = 0; i + 1 < body.length; i++) if (body[i] == 0xFF && body[i + 1] == 0xD8) i].first;
    final to = [for (var i = 0; i + 1 < body.length; i++) if (body[i] == 0xFF && body[i + 1] == 0xD9) i].last;
    photos[path] = body.sublist(from, to + 2);
    return json({'Key': 'clothes/$path', 'Id': path});
  }

  http.Response _rows(http.Request request, String? me, Rows table, http.Response Function(Object?, [int]) json) {
    final owner = identical(table, tables['profiles']) ? 'id' : 'user_id';
    final id = request.url.queryParameters['id'];
    final photo = request.url.queryParameters['image_url']?.substring(3); // after "eq."
    final found = [
      for (final r in table)
        if (r[owner] == me && (id == null || !id.startsWith('eq.') || r['id'] == id.substring(3)) && (photo == null || r['image_url'] == photo)) r,
    ];
    switch (request.method) {
      case 'GET':
        return json(_page(found, request.url.queryParameters));
      case 'DELETE':
        table.removeWhere(found.contains);
      case 'PATCH':
        for (final row in found) {
          final set = (jsonDecode(request.body) as Map).cast<String, dynamic>();
          if (!hasModel && set.containsKey('model') || set.containsKey('model_only_here')) return json({'code': 'PGRST204', 'message': 'no such column'}, 400);
          final times = set.remove('edited_at') as Map?, before = {...?row['edited_at'] as Map?};
          if (times != null && !notesEdits) return json({'code': 'PGRST204', 'message': 'no such column'}, 400);
          final changed = {for (final MapEntry(:key, :value) in set.entries) if (jsonEncode(row[key]) != jsonEncode(value)) key: value};
          edit(row, changed);
          for (final field in changed.keys) {
            final said = times?[field];
            if (said != null && said != before[field] && DateTime.parse(said as String).isBefore(DateTime.now())) (row['edited_at'] as Map)[field] = said;
          }
        }
      case 'POST':
        final sent = jsonDecode(request.body);
        final rows = [for (final r in sent is List ? sent : [sent]) (r as Map).cast<String, dynamic>()];
        // Many rows name their columns once; what one of them leaves out is null.
        final columns = request.url.queryParameters['columns']?.replaceAll('"', '').split(',') ?? const <String>[];
        if (columns.contains('favorite') && rows.any((r) => r['favorite'] == null)) {
          return json({'code': '23502', 'message': 'null value in column "favorite"'}, 400);
        }
        if (rows.any((r) => r[owner] != me)) return json({'code': '42501', 'message': 'row-level security'}, 403);
        if (rows.any((r) => table.any((t) => t['id'] == r['id']))) {
          return json({'code': '23505', 'message': 'duplicate key value'}, 409);
        }
        final added = [
          for (final r in rows)
            {if (identical(table, clothes)) 'favorite': false, if (notesEdits && !identical(table, looks)) 'edited_at': <String, dynamic>{}, ...r},
        ];
        table.addAll(added);
        return json(added, 201);
    }
    return json(found);
  }

  /// What a read gets: like the real server, at most a thousand rows whatever
  /// was asked, and without an order they come as they please.
  Rows _page(Rows found, Map<String, String> ask) {
    final after = ask['id']?.startsWith('gt.') ?? false ? ask['id']!.substring(3) : null;
    final rows = [for (final r in found) if (after == null || '${r['id']}'.compareTo(after) > 0) r]..shuffle(Random(found.length));
    if (ask['order']?.split('.') case [final by, ...final how]) {
      rows.sort((a, b) => '${a[by]}'.compareTo('${b[by]}') * (how.contains('desc') ? -1 : 1));
    }
    return rows.skip(int.parse(ask['offset'] ?? '0')).take(min(rowsAtOnce, int.parse(ask['limit'] ?? '$rowsAtOnce'))).toList();
  }

  static Map<String, Object> session(String id, {Duration left = const Duration(hours: 1)}) {
    final expires = DateTime.now().add(left).millisecondsSinceEpoch ~/ 1000;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    return {
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': id, 'exp': expires})}.x',
      'refresh_token': id, 'token_type': 'bearer', 'expires_in': left.inSeconds, 'expires_at': expires, //
      'user': {
        'id': id, 'aud': 'authenticated', 'email': '$id@example.com', 'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
      },
    };
  }

  static Future<void> signIn([String id = ann]) => Supabase.instance.client.auth.recoverSession(jsonEncode(session(id)));

  /// Connects the app to whatever [server] gives.
  static Future<void> connect(FakeAccount Function() server) {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    return Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      httpClient: MockClient((request) => server().answer(request)),
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  }
}
