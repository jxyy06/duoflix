import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:duoflix/models/cached_session_box.dart';
import 'package:duoflix/auth/auth_service.dart';

// Provides the synchronously opened Hive box from main.dart
final authBoxProvider = Provider<Box<CachedSessionBox>>((ref) {
  throw UnimplementedError('authBoxProvider must be overridden in main.dart');
});

// Provides the SupabaseAuthService instance
final authServiceProvider = Provider<AuthService>((ref) {
  final box = ref.watch(authBoxProvider);
  return SupabaseAuthService(box: box);
});

// Manages the authentication state (returns AuthResult if logged in)
final authStateProvider = AsyncNotifierProvider<AuthNotifier, AuthResult?>(() {
  return AuthNotifier();
});

class AuthNotifier extends AsyncNotifier<AuthResult?> {
  @override
  Future<AuthResult?> build() async {
    // Attempt to load cached session on startup
    final authService = ref.watch(authServiceProvider);
    final cached = await authService.loadCachedSession();
    
    if (cached != null) {
      return AuthResult(
        userId: cached.userId,
        sessionToken: cached.sessionToken,
        expiresAt: cached.expiresAt,
      );
    }
    
    return null;
  }

  /// Explicitly trigger anonymous sign in
  Future<void> signInAnonymously() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final authService = ref.read(authServiceProvider);
      final result = await authService.signInAnonymously();
      
      // Persist the new session
      final session = CachedSession(
        userId: result.userId,
        sessionToken: result.sessionToken,
        expiresAt: result.expiresAt,
      );
      await authService.persistSession(session);
      
      return result;
    });
  }
}
