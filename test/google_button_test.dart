import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shivanjay/services/auth_service.dart';
import 'package:shivanjay/theme/app_theme.dart';
import 'package:shivanjay/widgets/google_button.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Auth extends AuthService {
  _Auth({super.web});
  int opened = 0;

  @override
  Future<bool> signInWithGoogle() async {
    opened++;
    return true;
  }

  @override
  Future<void> closeGoogle() async {}
}

String get _session {
  final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return jsonEncode({
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'me', 'exp': expires})}.x',
    'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': expires, //
    'user': {
      'id': 'me', 'aud': 'authenticated', 'created_at': '2026-01-01T00:00:00Z',
      'app_metadata': <String, Object>{}, 'user_metadata': <String, Object>{}, //
    },
  });
}

/// What the phone does with the link Google's page ends on: trades its code for a session.
Future<void> comeBack() async {
  final auth = Supabase.instance.client.auth;
  final page = Uri.parse((await auth.getOAuthSignInUrl(provider: OAuthProvider.google, redirectTo: signInCallback)).url);
  expect(page.queryParameters['redirect_to'], signInCallback);
  await auth.getSessionFromUrl(Uri.parse('$signInCallback?code=from-google'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late int entered;

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    return Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'key',
      httpClient: MockClient((r) async =>
          http.Response(r.url.path.endsWith('/token') ? _session : '{}', 200, request: r, headers: {'content-type': 'application/json'})),
      authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
  });
  setUp(() => entered = 0);

  Future<_Auth> show(WidgetTester tester, Future<http.Response> Function(http.Request) reply, {bool enabled = true}) async {
    final auth = _Auth(web: MockClient(reply));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(body: GoogleButton(auth: auth, enabled: enabled, onSignedIn: () async => entered++)),
    ));
    return auth;
  }

  Future<http.Response> settings(bool google) async => http.Response(jsonEncode({'external': {'google': google}}), 200);

  Future<void> tap(WidgetTester tester) async {
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('says so while Google is switched off, instead of opening an error page', (tester) async {
    final auth = await show(tester, (_) => settings(false));
    await tap(tester);
    expect(auth.opened, 0);
    expect(find.textContaining("isn't available yet"), findsOneWidget);
  });

  testWidgets('says so offline', (tester) async {
    final auth = await show(tester, (_) => throw http.ClientException('offline'));
    await tap(tester);
    expect(auth.opened, 0);
    expect(find.textContaining('Check your connection'), findsOneWidget);
  });

  testWidgets('opens Google, stays usable, and goes on once signed in', (tester) async {
    final auth = await show(tester, (_) => settings(true));
    await tap(tester);
    expect(auth.opened, 1);
    expect(entered, 0);
    expect(find.text('Continue with Google'), findsOneWidget); // Google's page can be closed

    await tester.runAsync(comeBack);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(entered, 1);
  });

  testWidgets('shows a refusal only when it asked', (tester) async {
    await show(tester, (_) => settings(true));
    final client = Supabase.instance.client.auth;
    // ignore: invalid_use_of_internal_member
    void refuse() => client.notifyException(const AuthException('access_denied'));
    refuse();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining("didn't sign you in"), findsNothing);
    await tap(tester);
    refuse();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining("didn't sign you in"), findsOneWidget);
  });

  testWidgets('leaves an email sign-in to the form', (tester) async {
    await show(tester, (_) => settings(true), enabled: false);
    await tester.runAsync(comeBack);
    await tester.pump(const Duration(milliseconds: 50));
    expect(entered, 0);
  });

  test('Android and iPhone both open the way back into the app', () {
    final back = Uri.parse(signInCallback);
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:scheme="${back.scheme}" android:host="${back.host}"'));
    expect(File('ios/Runner/Info.plist').readAsStringSync(), contains('<string>${back.scheme}</string>'));
  });
}
