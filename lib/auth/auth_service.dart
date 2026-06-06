import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import '../models/cached_session_box.dart';
import 'auth_exception.dart';

// ---------------------------------------------------------------------------
// Domain models
// ---------------------------------------------------------------------------

/// The result of a successful anonymous sign-in.
class AuthResult {
  const AuthResult({
    required this.userId,
    required this.sessionToken,
    required this.expiresAt,
  });

  final String userId;
  final String sessionToken;
  final DateTime expiresAt;
}

// ---------------------------------------------------------------------------
// Abstract interface
// ---------------------------------------------------------------------------

/// Service responsible for anonymous Supabase authentication and local
/// session caching via Hive.
abstract class AuthService {
  /// Authenticate anonymously, retrying up to [maxRetries] times with
  /// [retryInterval] between attempts.
  ///
  /// Throws [AuthException] with the permanent failure message after all
  /// attempts are exhausted.
  Future<AuthResult> signInAnonymously({
    int maxRetries = 3,
    Duration retryInterval = const Duration(seconds: 5),
  });

  /// Load the cached session from the Hive box.
  ///
  /// Returns `null` if no session is stored or the stored session has expired
  /// (i.e. [CachedSession.isValid] is `false`).
  Future<CachedSession?> loadCachedSession();

  /// Persist [session] to the Hive box, overwriting any existing entry.
  Future<void> persistSession(CachedSession session);
}

// ---------------------------------------------------------------------------
// Concrete Supabase implementation
// ---------------------------------------------------------------------------

/// Supabase-backed implementation of [AuthService].
///
/// Uses `Supabase.instance.client.auth.signInAnonymously()` for authentication
/// and a Hive box (key `'cachedSession'`) for local session persistence.
class SupabaseAuthService implements AuthService {
  SupabaseAuthService({
    required Box<CachedSessionBox> box,
    supa.GoTrueClient? authClient,
  })  : _box = box,
        _authClient = authClient ?? supa.Supabase.instance.client.auth;

  static const String _permanentFailureMessage =
      'Unable to connect. Please check your connection and restart the app.';

  static const String _sessionKey = 'cachedSession';

  final Box<CachedSessionBox> _box;
  final supa.GoTrueClient _authClient;

  // -------------------------------------------------------------------------
  // signInAnonymously
  // -------------------------------------------------------------------------

  @override
  Future<AuthResult> signInAnonymously({
    int maxRetries = 3,
    Duration retryInterval = const Duration(seconds: 5),
  }) async {
    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        final response = await _authClient.signInAnonymously();

        final session = response.session;
        final user = response.user;

        if (session == null || user == null) {
          throw const AuthException('Sign-in returned null session or user.');
        }

        return AuthResult(
          userId: user.id,
          sessionToken: session.accessToken,
          expiresAt: session.expiresAt != null
              ? DateTime.fromMillisecondsSinceEpoch(
                  session.expiresAt! * 1000,
                  isUtc: true,
                )
              : DateTime.now().toUtc().add(const Duration(hours: 1)),
        );
      } catch (e) {
        // Wait before the next attempt (but not after the final one).
        if (attempt < maxRetries - 1) {
          await Future<void>.delayed(retryInterval);
        } else {
          // All attempts exhausted — surface the permanent failure message.
          throw const AuthException(_permanentFailureMessage);
        }
      }
    }

    throw AuthException(_permanentFailureMessage);
  }

  // -------------------------------------------------------------------------
  // loadCachedSession
  // -------------------------------------------------------------------------

  @override
  Future<CachedSession?> loadCachedSession() async {
    final boxEntry = _box.get(_sessionKey);
    if (boxEntry == null) return null;

    final session = CachedSession.fromBox(boxEntry);
    if (!session.isValid) return null;

    return session;
  }

  // -------------------------------------------------------------------------
  // persistSession
  // -------------------------------------------------------------------------

  @override
  Future<void> persistSession(CachedSession session) async {
    final boxEntry = CachedSessionBox()
      ..userId = session.userId
      ..sessionToken = session.sessionToken
      ..expiresAt = session.expiresAt;

    await _box.put(_sessionKey, boxEntry);
  }
}
