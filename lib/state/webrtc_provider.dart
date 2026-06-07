import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:duoflix/models/room.dart';
import 'package:duoflix/signaling/signaling_service.dart';
import 'package:duoflix/state/auth_provider.dart';
import 'package:duoflix/state/room_provider.dart';
import 'package:duoflix/webrtc/webrtc_service.dart';

// ---------------------------------------------------------------------------
// WebRTC State
// ---------------------------------------------------------------------------

class WebRtcState {
  WebRtcState({
    required this.localRenderer,
    required this.remoteRenderer,
    this.service,
    this.isCameraOn = true,
    this.isMicOn = true,
    this.peerLeft = false,
    this.participantCount = 0,
  });

  final RTCVideoRenderer localRenderer;
  final RTCVideoRenderer remoteRenderer;
  final WebRtcService? service;
  final bool isCameraOn;
  final bool isMicOn;
  final bool peerLeft;
  /// Number of participants currently detected in this room (host only).
  final int participantCount;

  WebRtcState copyWith({
    RTCVideoRenderer? localRenderer,
    RTCVideoRenderer? remoteRenderer,
    WebRtcService? service,
    bool? isCameraOn,
    bool? isMicOn,
    bool? peerLeft,
    int? participantCount,
  }) {
    return WebRtcState(
      localRenderer:    localRenderer    ?? this.localRenderer,
      remoteRenderer:   remoteRenderer   ?? this.remoteRenderer,
      service:          service          ?? this.service,
      isCameraOn:       isCameraOn       ?? this.isCameraOn,
      isMicOn:          isMicOn          ?? this.isMicOn,
      peerLeft:         peerLeft         ?? this.peerLeft,
      participantCount: participantCount ?? this.participantCount,
    );
  }
}

// ---------------------------------------------------------------------------
// Provider
// ---------------------------------------------------------------------------

final webrtcProvider =
    AsyncNotifierProvider<WebRtcNotifier, WebRtcState>(() {
  return WebRtcNotifier();
});

class WebRtcNotifier extends AsyncNotifier<WebRtcState> {
  RTCVideoRenderer? _localRenderer;
  RTCVideoRenderer? _remoteRenderer;
  WebRtcService? _service;

  @override
  Future<WebRtcState> build() async {
    final currentRoom = ref.watch(currentRoomProvider);
    final authState   = ref.watch(authStateProvider).value;

    if (currentRoom == null || authState == null) {
      debugPrint('[WebRtcNotifier] No active room/auth. Disposing current state.');
      _disposeCurrent();
      return WebRtcState(
        localRenderer:  RTCVideoRenderer(),
        remoteRenderer: RTCVideoRenderer(),
      );
    }

    debugPrint('[WebRtcNotifier] Active room: ${currentRoom.roomCode}. Building WebRTC state...');

    _localRenderer  = RTCVideoRenderer();
    _remoteRenderer = RTCVideoRenderer();

    try {
      await _localRenderer!.initialize();
    } catch (e) {
      debugPrint('[WebRTC] Local renderer init failed: $e — retrying...');
      await Future.delayed(const Duration(milliseconds: 800));
      await _localRenderer!.initialize();
    }

    try {
      await _remoteRenderer!.initialize();
    } catch (e) {
      debugPrint('[WebRTC] Remote renderer init failed: $e — retrying...');
      await Future.delayed(const Duration(milliseconds: 800));
      await _remoteRenderer!.initialize();
    }

    final isHost = currentRoom.hostId == authState.userId;
    debugPrint('[WebRtcNotifier] isHost: $isHost (hostId=${currentRoom.hostId}, '
        'userId=${authState.userId})');

    _service = WebRtcService(
      localUserId:      authState.userId,
      roomCode:         currentRoom.roomCode,
      signalingService: SupabaseSignalingService(),
      isHost:           isHost,
    );

    // -- Callbacks from WebRtcService --

    _service!.onLocalStream = (stream) {
      debugPrint('[WebRtcNotifier] Local stream received. Updating state.');
      _localRenderer!.srcObject = stream;
      _emitCurrentState();
    };

    _service!.onRemoteStream = (stream) {
      debugPrint('[WebRtcNotifier] Remote stream received! UI should now show video.');
      _remoteRenderer!.srcObject = stream;
      _emitCurrentState();
    };

    _service!.onPeerLeft = () {
      debugPrint('[WebRtcNotifier] Peer left callback triggered.');
      if (state.hasValue) {
        state = AsyncValue.data(state.value!.copyWith(peerLeft: true));
      }
    };

    await _service!.initialize();
    debugPrint('[WebRtcNotifier] WebRtcService initialized successfully.');

    // -- HOST: Watch for participant joins via Realtime --
    // When the participant detection provider emits, update room status to
    // 'active'. The signaling handshake (joined/ready) handles the WebRTC
    // flow separately — this just keeps the DB and UI in sync.
    if (isHost) {
      ref.listen<AsyncValue<dynamic>>(
        participantDetectionProvider,
        (previous, next) {
          next.whenData((participant) async {
            if (participant == null) return;
            debugPrint('[WebRtcNotifier] HOST: Participant detected via Realtime: '
                '${participant.participantId}. Updating room status → active.');
            final roomService = ref.read(roomServiceProvider);
            await roomService.updateRoomStatus(
              roomCode: currentRoom.roomCode,
              status: RoomStatus.active,
            );
            // Update participant count in state.
            if (state.hasValue) {
              state = AsyncValue.data(
                state.value!.copyWith(
                  participantCount: (state.value!.participantCount) + 1,
                ),
              );
            }
          });
        },
      );
    }

    ref.onDispose(() {
      debugPrint('[WebRtcNotifier] Disposing WebRtcNotifier...');
      _disposeCurrent();
    });

    return WebRtcState(
      localRenderer:  _localRenderer!,
      remoteRenderer: _remoteRenderer!,
      service:        _service,
      isCameraOn:     _service!.isCameraOn,
      isMicOn:        _service!.isMicOn,
    );
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  void _emitCurrentState() {
    if (!state.hasValue) return;
    state = AsyncValue.data(WebRtcState(
      localRenderer:    _localRenderer!,
      remoteRenderer:   _remoteRenderer!,
      service:          _service,
      isCameraOn:       _service?.isCameraOn ?? true,
      isMicOn:          _service?.isMicOn    ?? true,
      peerLeft:         state.value?.peerLeft ?? false,
      participantCount: state.value?.participantCount ?? 0,
    ));
  }

  void toggleCamera() {
    _service?.toggleVideo();
    _emitCurrentState();
  }

  void toggleMic() {
    _service?.toggleAudio();
    _emitCurrentState();
  }

  void _disposeCurrent() {
    _localRenderer?.srcObject  = null;
    _localRenderer?.dispose();
    _localRenderer  = null;

    _remoteRenderer?.srcObject = null;
    _remoteRenderer?.dispose();
    _remoteRenderer = null;

    _service?.dispose();
    _service = null;
  }
}
