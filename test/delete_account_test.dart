import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shivanjay/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Answers like the server: at most 100 files a page, and no account deletion
/// while photos are left.
class _Server {
  final photos = [for (var i = 0; i < 130; i++) '$i.jpg'];
  bool account = true, online = true, stuck = false;

  Future<http.Response> answer(http.Request request) async {
    http.Response json(Object? body, [int status = 200]) =>
        http.Response(jsonEncode(body), status, request: request, headers: {'content-type': 'application/json'});
    final path = request.url.path;
    if (!online) throw http.ClientException('offline');
    if (path.endsWith('/object/list/clothes')) {
      final asked = jsonDecode(request.body) as Map;
      expect(asked['prefix'], 'me');
      return json([for (final name in photos.take(asked['limit'] as int)) {'name': name, 'id': name}]);
    }
    if (path.endsWith('/object/clothes') && request.method == 'DELETE') {
      final asked = ((jsonDecode(request.body) as Map)['prefixes'] as List).cast<String>();
      expect(asked, everyElement(startsWith('me/')));
      if (stuck) return json([]);
      photos.removeWhere((name) => asked.contains('me/$name'));
      return json([for (final name in asked) {'name': name, 'id': name}]);
    }
    if (path.endsWith('/rpc/delete_my_account')) {
      if (photos.isNotEmpty) return json({'message': 'delete the photos first', 'code': '55000'}, 500);
      account = false;
      return http.Response('', 204, request: request);
    }
    return json({'msg': 'User not found'}, 403); // signing out of an account that's gone
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    // Signing out also clears this phone's copies of the photos.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.createTempSync('clothesly').path,
    );
    return Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'key',
        httpClient: MockClient((request) => server.answer(request)),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });

  setUp(() async {
    server = _Server();
    final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'me', 'exp': expires})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': expires, //
      'user': {
        'id': 'me', 'aud': 'authenticated', 'email': 'me@example.com', 'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
      },
    }));
  });

  test('deletes every photo, then the account, then signs out', () async {
    await AuthService().deleteAccount();
    expect(server.photos, isEmpty);
    expect(server.account, isFalse);
    expect(AuthService().currentUser, isNull);
  });

  test('fails loudly and stays signed in when photos cannot be deleted', () async {
    server.stuck = true;
    await expectLater(AuthService().deleteAccount(), throwsStateError);
    expect(server.account, isTrue);
    expect(AuthService().currentUser, isNotNull);
  });

  test('stays signed in when offline', () async {
    server.online = false;
    await expectLater(AuthService().deleteAccount(), throwsA(anything));
    expect(AuthService().currentUser, isNotNull);
  });
}
