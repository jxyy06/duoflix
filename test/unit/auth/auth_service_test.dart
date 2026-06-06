import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import 'package:duoflix/models/cached_session_box.dart';
import 'package:duoflix/auth/auth_service.dart';
import 'package:duoflix/auth/auth_exception.dart';

void main() {
  group('AuthService Unit Tests', () {
    late Directory tempDir;
    late Box<CachedSessionBox> box;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('hive_test_auth_unit_');
      Hive.init(tempDir.path);
      if (!Hive.isAdapterRegistered(0)) {
        Hive.registerAdapter(CachedSessionBoxAdapter());
      }
      box = await Hive.openBox<CachedSessionBox>('auth_unit_test_box');
    });

    tearDown(() async {
      await box.deleteFromDisk();
      await Hive.close();
      await tempDir.delete(recursive: true);
    });

    test('loadCachedSession returns session when valid', () async {
      final mockClient = _MockGoTrueClient(onSignIn: () async => throw UnimplementedError());
      final authService = SupabaseAuthService(box: box, authClient: mockClient);
      
      final expiresAt = DateTime.now().add(const Duration(hours: 1));
      await authService.persistSession(
        CachedSession(
          userId: 'user123',
          sessionToken: 'token123',
          expiresAt: expiresAt,
        ),
      );

      final session = await authService.loadCachedSession();
      expect(session, isNotNull);
      expect(session!.userId, 'user123');
      expect(session.sessionToken, 'token123');
    });

    test('loadCachedSession returns null when expired', () async {
      final mockClient = _MockGoTrueClient(onSignIn: () async => throw UnimplementedError());
      final authService = SupabaseAuthService(box: box, authClient: mockClient);
      
      final expiresAt = DateTime.now().subtract(const Duration(hours: 1));
      await authService.persistSession(
        CachedSession(
          userId: 'user123',
          sessionToken: 'token123',
          expiresAt: expiresAt,
        ),
      );

      final session = await authService.loadCachedSession();
      expect(session, isNull);
    });

    test('signInAnonymously throws AuthException with permanent message on retry exhaustion', () async {
      int callCount = 0;
      final mockClient = _MockGoTrueClient(onSignIn: () async {
        callCount++;
        throw const supa.AuthException('Simulated network error');
      });

      final authService = SupabaseAuthService(
        box: box,
        authClient: mockClient,
      );

      await expectLater(
        () => authService.signInAnonymously(
          maxRetries: 3,
          retryInterval: Duration.zero,
        ),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('Unable to connect'),
        )),
      );
      
      expect(callCount, 3);
    });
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
