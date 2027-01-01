import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'garment_reader_queue.dart' show ScanQueue;
import 'local_store.dart';
import 'outfit_catalog.dart' show RecentLooks;
import 'own_photos.dart';
import 'reminder.dart';
import 'sync.dart';
import 'weather_service.dart';

const supabaseUrl = 'https://cmfllxmnkyepzgvzwuub.supabase.co';
const supabaseKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNtZmxseG1ua3llcHpndnp3dXViIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzcxOTA0NTcsImV4cCI6MjA5Mjc2NjQ1N30.sWd8Q5m_-u4976ypHkTEILtDAS1GM61-55QG7_9qGXM'; // public by design: the database's own rules guard the data

/// Where Google's page sends people back to. The same address is in
/// `AndroidManifest.xml`, `Info.plist` and Supabase's list of redirect URLs.
const signInCallback = 'io.github.shivanjayb.clothesly://signed-in';

class AuthService {
  final http.Client? web; // for tests
  AuthService({this.web});

  SupabaseClient get client => Supabase.instance.client;

  /// Sign up with email and password
  Future<AuthResponse> signUp(String email, String password) async {
    return await client.auth.signUp(
      email: email,
      password: password,
    );
  }

  /// Sign in with email and password
  Future<AuthResponse> signIn(String email, String password) async {
    return await client.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  /// Whether Google sign-in is switched on in Supabase. Opening Google's page
  /// while it is off would strand people on an error.
  Future<bool> googleIsOn() async {
    final reply = await (web?.get ?? http.get)(Uri.parse('$supabaseUrl/auth/v1/settings'), headers: {'apikey': supabaseKey})
        .timeout(const Duration(seconds: 10));
    if (reply.statusCode != 200) throw http.ClientException('settings: ${reply.statusCode}');
    return ((jsonDecode(reply.body) as Map)['external'] as Map?)?['google'] == true;
  }

  /// Opens Google's page. The session arrives later, through `onAuthStateChange`.
  Future<bool> signInWithGoogle() => client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? null : signInCallback,
        authScreenLaunchMode: LaunchMode.inAppBrowserView,
        queryParams: {'prompt': 'select_account'}, // else signing out would never let you switch
      );

  /// iPhone leaves the page open over the app; elsewhere there is nothing to close.
  Future<void> closeGoogle() async {
    try {
      if (await supportsCloseForLaunchMode(LaunchMode.inAppBrowserView)) await closeInAppWebView();
    } catch (_) {}
  }

  /// Signs out and clears the account's things from this phone, also what
  /// wasn't sent yet: ask first when `Sync.finish` says something waits.
  Future<void> signOut() async {
    final id = client.auth.currentUser?.id;
    if (id != null) await Sync.emptyBin().onError((_, _) {});
    final leaving = client.auth.signOut(); // forgets the session at once, then tells the server
    leaving.ignore();
    if (id != null) await Sync.forget(id);
    await _forgetTraces();
    try {
      await leaving.timeout(const Duration(seconds: 2));
    } catch (_) {
      if (client.auth.currentUser != null) rethrow; // offline this phone has forgotten it all the same
    }
  }

  /// Deletes everything people kept on this phone, whoever they are.
  static Future<void> forgetPhone() async {
    await Sync.forgetAll();
    await _forgetTraces();
  }

  /// What someone leaves besides their wardrobe: where they were, what they were
  /// shown, clothes they were still scanning, what a photo was for, and when
  /// they want to be reminded.
  static Future<void> _forgetTraces() async {
    if (Reminder.available) Reminder.turnOff().ignore();
    await WeatherService.forget();
    await RecentLooks.forget();
    await ScanQueue.throwAway();
    await LocalStore.delete('photo_use'); // of `photo_picker.dart`
    await LocalStore.delete('guest'); // the next person is asked again
  }

  /// Deletes the account with everything saved in it, then signs out. Photos go
  /// first: the database refuses to delete an account that still has some.
  Future<void> deleteAccount() async {
    final me = await Sync.current();
    await me.pause(); // or a waiting photo could still go up
    try {
      await OwnPhotos.deleteAll(client.auth.currentUser!.id);
      await client.rpc('delete_my_account');
    } catch (_) {
      me.resume();
      rethrow;
    }
    try {
      await signOut();
    } catch (_) {
      // The account is gone and this phone has already forgotten it.
    }
  }

  /// Get current user
  User? get currentUser => client.auth.currentUser;

  /// Get current session
  Session? get currentSession => client.auth.currentSession;
}
