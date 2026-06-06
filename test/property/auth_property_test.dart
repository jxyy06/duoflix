// Feature: watch-together, Property 1: Session persistence round trip
// Feature: watch-together, Property 2: Auth retry count does not exceed 3

import 'dart:io';

import 'package:glados/glados.dart';
import 'package:hive/hive.dart';
import 'package:test/test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import 'package:duoflix/models/cached_session_box.dart';
import 'package:duoflix/auth/auth_service.dart';
import 'package:duoflix/auth/auth_exception.dart';

/// **Validates: Requirements 1.3**
///
/// Property 1: Session persistence round trip
///
/// For any valid userId and sessionToken, storing them in the Session_Store
/// (Hive) and then reading them back SHALL produce the same userId and
/// sessionToken.
void main() {
  // Generator for non-empty alphanumeric strings (suitable for user IDs and
  // session tokens).
  final nonEmptyAlphanumeric = any.nonEmptyLetterOrDigits;

  group('Property 1: Session persistence round trip', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('hive_test_');
      Hive.init(tempDir.path);
      Hive.registerAdapter(CachedSessionBoxAdapter());
    });

    tearDown(() async {
      await Hive.close();
      await tempDir.delete(recursive: true);
    });

    Glados2(
      nonEmptyAlphanumeric,
      nonEmptyAlphanumeric,
      ExploreConfig(numRuns: 100),
    ).test(
      'stored userId and sessionToken round trip through Hive unchanged',
      (String userId, String sessionToken) async {
        // Arrange: a future expiry so the session is valid.
        final expiresAt = DateTime.now().add(const Duration(hours: 1));

        // Use a unique box name per invocation to avoid state leakage between
        // glados runs.
        final boxName = 'session_${userId.hashCode}_${sessionToken.hashCode}';
        final box = await Hive.openBox<CachedSessionBox>(boxName);

        try {
          // Act: write then read back.
          final written = CachedSessionBox()
            ..userId = userId
            ..sessionToken = sessionToken
            ..expiresAt = expiresAt;
          await box.put('session', written);

          final read = box.get('session');

          // Assert: round-trip preserves both fields exactly.
          expect(read, isNotNull,
              reason: 'Expected a value to be present after put()');
          expect(read!.userId, equals(userId),
              reason: 'userId must survive a Hive round trip');
          expect(read.sessionToken, equals(sessionToken),
              reason: 'sessionToken must survive a Hive round trip');
        } finally {
          await box.deleteFromDisk();
        }
      },
    );
  });

  group('Property 2: Auth retry count invariant', () {
    late Directory tempDir;
    late Box<CachedSessionBox> box;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('hive_test_auth_');
      Hive.init(tempDir.path);
      if (!Hive.isAdapterRegistered(0)) {
        Hive.registerAdapter(CachedSessionBoxAdapter());
      }
      box = await Hive.openBox<CachedSessionBox>('auth_test_box');
    });

    tearDown(() async {
      await box.deleteFromDisk();
      await Hive.close();
      await tempDir.delete(recursive: true);
    });

    Glados(any.intInRange(1, 10)).test(
      'sign-in retries exactly maxRetries times on constant failure',
      (int maxRetries) async {
        int callCount = 0;

        // Mock GoTrueClient that always throws
        final mockClient = _MockGoTrueClient(onSignIn: () async {
          callCount++;
          throw const supa.AuthException('Simulated network error');
        });

        final authService = SupabaseAuthService(
          box: box,
          authClient: mockClient,
        );

        // Should throw AuthException after maxRetries attempts
        await expectLater(
          () => authService.signInAnonymously(
            maxRetries: maxRetries,
            retryInterval: Duration.zero,
          ),
          throwsA(isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Unable to connect'),
          )),
        );

        expect(callCount, equals(maxRetries));
      },
    );
  });
}

class _MockGoTrueClient implements supa.GoTrueClient {
  final Future<supa.AuthResponse> Function() onSignIn;

  _MockGoTrueClient({required this.onSignIn});

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #signInAnonymously) {
      return onSignIn();
    }
    return super.noSuchMethod(invocation);
  }
}
