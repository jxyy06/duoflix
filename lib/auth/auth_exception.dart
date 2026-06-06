/// Thrown by [AuthService] when anonymous sign-in fails permanently.
///
/// This is raised after all retry attempts are exhausted so callers can
/// distinguish a transient network hiccup (which is handled internally)
/// from a definitive, unrecoverable auth failure.
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => 'AuthException: $message';
}
