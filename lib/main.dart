import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models/cached_session_box.dart';
import 'state/auth_provider.dart';
import 'ui/theme/app_theme.dart';
import 'ui/router/app_router.dart';

// ---------------------------------------------------------------------------
// Supabase credentials
// ---------------------------------------------------------------------------
const String _supabaseUrl = 'https://cskgrjjyiwtplsoxhsme.supabase.co';
const String _supabaseAnonKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNza2dyamp5aXd0cGxzb3hoc21lIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODA0NzcwNTEsImV4cCI6MjA5NjA1MzA1MX0.tyuV8_jBtW-ySXkEbjx6QEXcvXLOUNYBvVVhyVOh100';

// ---------------------------------------------------------------------------
// Entry point
// ---------------------------------------------------------------------------

Future<void> main() async {
  // Required before any async platform calls.
  WidgetsFlutterBinding.ensureInitialized();
  await WebRTC.initialize();

  // --- Hive -----------------------------------------------------------
  // Initialise Hive and register all generated type adapters.
  await Hive.initFlutter();
  Hive.registerAdapter(CachedSessionBoxAdapter());
  
  // Open the auth box synchronously for Riverpod
  final authBox = await Hive.openBox<CachedSessionBox>('cachedSession');

  // --- Supabase -------------------------------------------------------
  await Supabase.initialize(
    url: _supabaseUrl,
    anonKey: _supabaseAnonKey,
  );

  // --- App ------------------------------------------------------------
  runApp(
    // ProviderScope is required by Riverpod; all providers live under it.
    ProviderScope(
      overrides: [
        authBoxProvider.overrideWithValue(authBox),
      ],
      child: const DuoflixApp(),
    ),
  );
}

// ---------------------------------------------------------------------------
// Root widget
// ---------------------------------------------------------------------------

class DuoflixApp extends ConsumerWidget {
  const DuoflixApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goRouter = ref.watch(goRouterProvider);

    return MaterialApp.router(
      title: 'Watch Together',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      routerConfig: goRouter,
    );
  }
}
