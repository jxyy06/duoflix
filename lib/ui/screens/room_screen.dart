import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:duoflix/state/room_provider.dart';
import 'package:duoflix/state/webrtc_provider.dart';
import 'package:duoflix/state/video_sync_provider.dart';
import 'package:duoflix/state/auth_provider.dart';

class RoomScreen extends ConsumerWidget {
  const RoomScreen({super.key, required this.roomCode});

  final String roomCode;

  void _handleLeaveRoom(BuildContext context, WidgetRef ref) {
    ref.read(roomActionProvider.notifier).leaveRoom();
    context.go('/');
  }

  void _handleCopyCode(BuildContext context) {
    Clipboard.setData(ClipboardData(text: roomCode));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Room code copied to clipboard!')),
    );
  }

  Future<void> _handleSelectFile(WidgetRef ref) async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp4'],
    );
    if (result != null && result.files.single.path != null) {
      ref.read(videoSyncProvider.notifier).selectLocalFile(result.files.single.path!);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final webrtcState = ref.watch(webrtcProvider);
    final videoSync   = ref.watch(videoSyncProvider).value;
    final currentRoom = ref.watch(currentRoomProvider);
    final authState   = ref.watch(authStateProvider).value;

    final isHost      = currentRoom != null && authState != null &&
                        currentRoom.hostId == authState.userId;

    // HOST: watch for participant detection Realtime events.
    // This drives the participantCount in webrtcState and updates room status.
    if (isHost) {
      ref.watch(participantDetectionProvider);
    }

    // True once the peer WebRTC stream is received (not just participant DB insert).
    final bool peerConnected =
        webrtcState.hasValue &&
        webrtcState.value!.remoteRenderer.srcObject != null;

    // Participant detected in DB but WebRTC not yet negotiated.
    final bool participantDetectedInDb =
        isHost && (webrtcState.value?.participantCount ?? 0) > 0;

    final isWatching = videoSync?.controller != null;

    debugPrint('[RoomScreen] build — isHost=$isHost, peerConnected=$peerConnected, '
        'participantDetectedInDb=$participantDetectedInDb, isWatching=$isWatching');

    ref.listen<AsyncValue<WebRtcState>>(webrtcProvider, (previous, next) {
      if (next.value?.peerLeft == true) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            backgroundColor: Theme.of(context).colorScheme.surface,
            title: const Text('Call Ended', style: TextStyle(color: Colors.white)),
            content: const Text('Your friend has left the room.', style: TextStyle(color: Colors.white70)),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop(); // Dismiss dialog
                  _handleLeaveRoom(context, ref); // Navigate home
                },
                child: const Text('OK', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      }
    });

    if (webrtcState.hasError && !webrtcState.isLoading) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 60),
                const SizedBox(height: 16),
                Text(
                  'WebRTC Error:',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 8),
                Text(
                  webrtcState.error.toString(),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.redAccent),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => ref.invalidate(webrtcProvider),
                  child: const Text('Retry'),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => _handleLeaveRoom(context, ref),
                  child: const Text('Leave Room', style: TextStyle(color: Colors.white54)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            _buildHeader(context, ref),
            
            // Main Content Area
            Expanded(
              child: Stack(
                children: [
                  // 1. If Watching, show Movie Player
                  if (isWatching)
                    Positioned.fill(
                      child: _buildVideoPlayer(context, ref, videoSync!.controller!),
                    ),

                  // 2. If NOT watching, show WebRTC full screen or Waiting
                  if (!isWatching && webrtcState.hasValue)
                    Positioned.fill(
                      child: webrtcState.value!.remoteRenderer.srcObject != null
                        ? RTCVideoView(
                            webrtcState.value!.remoteRenderer,
                            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                          )
                        : const Center(child: CircularProgressIndicator()),
                    ),

                  // 3. Waiting / Connecting Overlay (if no remote stream yet & not watching)
                  if (!isWatching && !peerConnected)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.5),
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Icon pulses while waiting, spins while connecting
                              Container(
                                width: 120,
                                height: 120,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Theme.of(context).colorScheme.surface,
                                  border: Border.all(
                                    color: participantDetectedInDb
                                        ? Theme.of(context).primaryColor
                                        : Theme.of(context).primaryColor.withValues(alpha: 0.5),
                                    width: 2,
                                  ),
                                ),
                                child: participantDetectedInDb
                                    ? const CircularProgressIndicator(strokeWidth: 2, color: Colors.white70)
                                    : const Icon(Icons.videocam_off, size: 48, color: Colors.white54),
                              ).animate(onPlay: (controller) => controller.repeat(reverse: true))
                               .scale(
                                 begin: const Offset(0.95, 0.95),
                                 end: const Offset(1.05, 1.05),
                                 duration: 1500.ms,
                               ),

                              const SizedBox(height: 24),

                              // Status message changes based on detection state
                              if (isHost && participantDetectedInDb) ...[
                                Text(
                                  'Friend is connecting...',
                                  style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.greenAccent),
                                ).animate().fadeIn(),
                                const SizedBox(height: 8),
                                Text(
                                  'Setting up video call, please wait.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ).animate().fadeIn(delay: 200.ms),
                              ] else if (!isHost) ...[
                                Text(
                                  'Connecting to host...',
                                  style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.greenAccent),
                                ).animate().fadeIn(delay: 500.ms),
                                const SizedBox(height: 8),
                                Text(
                                  'Setting up video call, please wait.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ).animate().fadeIn(delay: 700.ms),
                              ] else ...[
                                Text(
                                  'Waiting for someone to join...',
                                  style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white70),
                                ).animate().fadeIn(delay: 500.ms),
                                const SizedBox(height: 8),
                                Text(
                                  'Share the code $roomCode with your friend.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ).animate().fadeIn(delay: 700.ms),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),

                  // 4. Remote Video PiP (if watching movie)
                  if (isWatching && webrtcState.hasValue && webrtcState.value!.remoteRenderer.srcObject != null)
                    Positioned(
                      top: 16,
                      right: 16,
                      width: 120,
                      height: 160,
                      child: _buildPiP(context, webrtcState.value!.remoteRenderer, false),
                    ),

                  // 5. Local Video PiP (Always floating if we have a stream)
                  if (webrtcState.hasValue && webrtcState.value!.localRenderer.srcObject != null)
                    Positioned(
                      bottom: isWatching ? 100 : 24, // Lift it up if controls are visible
                      right: 16,
                      width: 120,
                      height: 160,
                      child: _buildPiP(context, webrtcState.value!.localRenderer, true),
                    ),

                  // 6. Select Movie Prompt Overlay (if not watching but peer is connected)
                  if (!isWatching && webrtcState.hasValue && webrtcState.value!.remoteRenderer.srcObject != null)
                    Positioned.fill(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.all(32),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (videoSync?.peerHasSelectedFile == true) ...[
                                const Icon(Icons.movie, color: Colors.greenAccent, size: 48).animate().shake(),
                                const SizedBox(height: 16),
                                const Text('Your friend selected a file!', style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                const Text('Select the same .mp4 file to start.'),
                              ] else ...[
                                const Icon(Icons.movie, color: Colors.white70, size: 48),
                                const SizedBox(height: 16),
                                const Text('Ready to watch?'),
                              ],
                              const SizedBox(height: 24),
                              ElevatedButton.icon(
                                onPressed: () => _handleSelectFile(ref),
                                icon: const Icon(Icons.folder),
                                label: const Text('Select MP4 File'),
                              )
                            ],
                          ),
                        ),
                      ).animate().fadeIn().slideY(begin: 0.2, curve: Curves.easeOutBack),
                    ),
                ],
              ),
            ),
            
            // Bottom Controls (End call) - Only show if not watching (watching has its own controls)
            if (!isWatching)
              Container(
                padding: const EdgeInsets.all(24.0),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Colors.black, Colors.black.withValues(alpha: 0.0)],
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FloatingActionButton(
                      heroTag: 'mic',
                      onPressed: () => ref.read(webrtcProvider.notifier).toggleMic(),
                      backgroundColor: webrtcState.value?.isMicOn == true ? Theme.of(context).colorScheme.surface : Theme.of(context).colorScheme.error,
                      elevation: 0,
                      shape: const CircleBorder(),
                      child: Icon(webrtcState.value?.isMicOn == true ? Icons.mic : Icons.mic_off, color: Colors.white, size: 28),
                    ).animate().scale(delay: 800.ms, duration: 400.ms, curve: Curves.easeOutBack),
                    const SizedBox(width: 16),
                    FloatingActionButton(
                      heroTag: 'cam',
                      onPressed: () => ref.read(webrtcProvider.notifier).toggleCamera(),
                      backgroundColor: webrtcState.value?.isCameraOn == true ? Theme.of(context).colorScheme.surface : Theme.of(context).colorScheme.error,
                      elevation: 0,
                      shape: const CircleBorder(),
                      child: Icon(webrtcState.value?.isCameraOn == true ? Icons.videocam : Icons.videocam_off, color: Colors.white, size: 28),
                    ).animate().scale(delay: 800.ms, duration: 400.ms, curve: Curves.easeOutBack),
                    const SizedBox(width: 16),
                    FloatingActionButton(
                      heroTag: 'end',
                      onPressed: () => _handleLeaveRoom(context, ref),
                      backgroundColor: Theme.of(context).colorScheme.error,
                      elevation: 0,
                      shape: const CircleBorder(),
                      child: const Icon(Icons.call_end, color: Colors.white, size: 28),
                    ).animate().scale(delay: 800.ms, duration: 400.ms, curve: Curves.easeOutBack),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios, color: Colors.white),
            onPressed: () => _handleLeaveRoom(context, ref),
          ),
          GestureDetector(
            onTap: () => _handleCopyCode(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lock, size: 16, color: Colors.white70),
                  const SizedBox(width: 8),
                  Text(roomCode, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 2.0)),
                  const SizedBox(width: 8),
                  const Icon(Icons.copy, size: 16, color: Colors.white70),
                ],
              ),
            ),
          ).animate().fadeIn().slideY(begin: -0.5, duration: 400.ms, curve: Curves.easeOutBack),
          IconButton(icon: const Icon(Icons.more_vert, color: Colors.white), onPressed: () {}),
        ],
      ),
    );
  }

  Widget _buildPiP(BuildContext context, RTCVideoRenderer renderer, bool mirror) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).primaryColor, width: 2),
        color: Colors.black,
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 8, offset: const Offset(0, 4)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: RTCVideoView(
          renderer,
          mirror: mirror,
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        ),
      ),
    );
  }

  Widget _buildVideoPlayer(BuildContext context, WidgetRef ref, VideoPlayerController controller) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Video
        AspectRatio(
          aspectRatio: controller.value.aspectRatio,
          child: VideoPlayer(controller),
        ),
        
        // Custom Controls overlay
        Positioned(
          bottom: 0, left: 0, right: 0,
          child: Container(
            padding: const EdgeInsets.only(top: 32, bottom: 16, left: 16, right: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.black.withValues(alpha: 0.8), Colors.transparent],
              ),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(controller.value.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 32),
                  onPressed: () {
                    if (controller.value.isPlaying) {
                      ref.read(videoSyncProvider.notifier).pause();
                    } else {
                      ref.read(videoSyncProvider.notifier).play();
                    }
                  },
                ),
                Expanded(
                  child: Slider(
                    value: controller.value.position.inMilliseconds.toDouble().clamp(0, controller.value.duration.inMilliseconds.toDouble()),
                    min: 0,
                    max: controller.value.duration.inMilliseconds.toDouble(),
                    activeColor: Theme.of(context).primaryColor,
                    inactiveColor: Colors.white24,
                    onChangeEnd: (val) {
                      ref.read(videoSyncProvider.notifier).seekTo(Duration(milliseconds: val.toInt()));
                    },
                    onChanged: (val) {
                      // Optionally update local visual state during drag, but avoid sending network commands here
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
