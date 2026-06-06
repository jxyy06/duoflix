// ignore_for_file: unused_import
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:duoflix/state/auth_provider.dart';
import 'package:duoflix/ui/screens/splash_screen.dart';
import 'package:duoflix/ui/screens/home_screen.dart';
import 'package:duoflix/ui/screens/room_screen.dart';

final goRouterProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authStateProvider);

  return GoRouter(
    initialLocation: '/splash',
    redirect: (context, state) {
      final isSplash = state.matchedLocation == '/splash';
      
      // If auth state is still loading, stay on splash
      if (authState.isLoading) {
        return isSplash ? null : '/splash';
      }

      // If auth loaded and we have a user, ensure we are not on splash
      if (authState.hasValue && authState.value != null) {
        if (isSplash) return '/'; // Go home
        return null; // Stay where they are
      }

      // If auth failed or no user (should not happen with anon auth, but just in case), 
      // they might stay on splash displaying an error, handled by the UI.
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/',
        name: 'home',
        builder: (context, state) => const HomeScreen(),
        routes: [
          GoRoute(
            path: 'room/:id',
            name: 'room',
            builder: (context, state) {
              final roomId = state.pathParameters['id']!;
              return RoomScreen(roomCode: roomId);
            },
          ),
        ],
      ),
    ],
  );
});
