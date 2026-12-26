import 'package:supabase_flutter/supabase_flutter.dart';

import 'own_photos.dart';

class AuthService {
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

  /// Sign out
  Future<void> signOut() async {
    await client.auth.signOut();
    OwnPhotos.forget().ignore();
  }

  /// Deletes the account with everything saved in it, then signs out. Photos go
  /// first: the database refuses to delete an account that still has some.
  Future<void> deleteAccount() async {
    await OwnPhotos.deleteAll(client.auth.currentUser!.id);
    await client.rpc('delete_my_account');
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
