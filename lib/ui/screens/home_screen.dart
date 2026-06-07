import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:duoflix/state/room_provider.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _joinCodeController = TextEditingController();

  @override
  void dispose() {
    _joinCodeController.dispose();
    super.dispose();
  }

  void _handleCreateRoom() {
    ref.read(roomActionProvider.notifier).createRoom();
  }

  void _handleJoinRoom() {
    final code = _joinCodeController.text.trim();
    if (code.length == 6) {
      ref.read(roomActionProvider.notifier).joinRoom(code);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Room code must be exactly 6 characters.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Listen for room action errors
    ref.listen(roomActionProvider, (previous, next) {
      if (next.hasError) {
        final err = next.error;
        String message;
        if (err is SocketException ||
            err.toString().contains('SocketException') ||
            err.toString().contains('Connection timed out') ||
            err.toString().contains('ClientException')) {
          message = 'Cannot reach server. Check your internet connection\n'
              'or visit supabase.com to check if your project is active.';
        } else {
          message = err.toString().replaceAll('Exception: ', '');
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Theme.of(context).colorScheme.error,
            duration: const Duration(seconds: 6),
          ),
        );
      }
    });

    // Listen for successful room creation/join to navigate
    ref.listen(currentRoomProvider, (previous, next) {
      if (next != null) {
        context.go('/room/${next.roomCode}');
      }
    });

    final roomActionState = ref.watch(roomActionProvider);
    final isLoading = roomActionState.isLoading;

    return Scaffold(
      body: Stack(
        children: [
          // Background Elements
          Positioned(
            top: -100,
            right: -100,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Theme.of(context).primaryColor.withValues(alpha: 0.15),
              ),
            ).animate().fade(duration: 2000.ms),
          ),
          Positioned(
            bottom: -50,
            left: -50,
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.1),
              ),
            ).animate().fade(duration: 2000.ms, delay: 500.ms),
          ),

          // Main Content
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 32.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header
                    Text(
                      'DUOFLIX',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.displayLarge?.copyWith(
                            color: Colors.white,
                            letterSpacing: 2.0,
                          ),
                    ).animate().slideY(begin: -0.2, end: 0, duration: 600.ms, curve: Curves.easeOutBack).fadeIn(),
                    
                    const SizedBox(height: 8),
                    
                    Text(
                      'Watch Together. Anywhere.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: Theme.of(context).colorScheme.secondary,
                            letterSpacing: 1.0,
                          ),
                    ).animate().slideY(begin: -0.5, end: 0, duration: 600.ms, delay: 200.ms, curve: Curves.easeOut).fadeIn(),

                    const SizedBox(height: 64),

                    // Create Room Button
                    ElevatedButton(
                      onPressed: isLoading ? null : _handleCreateRoom,
                      child: isLoading 
                          ? const SizedBox(
                              height: 20, 
                              width: 20, 
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)
                            )
                          : const Text('Create a New Room'),
                    ).animate().slideY(begin: 0.2, duration: 600.ms, delay: 400.ms).fadeIn(),

                    const SizedBox(height: 32),
                    
                    // Divider
                    Row(
                      children: [
                        Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.1))),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0),
                          child: Text('OR', style: TextStyle(color: Colors.white.withValues(alpha: 0.5))),
                        ),
                        Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.1))),
                      ],
                    ).animate().fadeIn(delay: 500.ms),

                    const SizedBox(height: 32),

                    // Join Room Card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          children: [
                            Text(
                              'Have a code?',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              controller: _joinCodeController,
                              textCapitalization: TextCapitalization.characters,
                              textAlign: TextAlign.center,
                              maxLength: 6,
                              style: const TextStyle(fontSize: 24, letterSpacing: 8.0, fontWeight: FontWeight.bold),
                              decoration: const InputDecoration(
                                hintText: 'ENTER CODE',
                                counterText: '',
                              ),
                              enabled: !isLoading,
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: isLoading ? null : _handleJoinRoom,
                                child: const Text('Join Room'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ).animate().slideY(begin: 0.2, duration: 600.ms, delay: 600.ms).fadeIn(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
