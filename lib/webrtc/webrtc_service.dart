import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:duoflix/signaling/signaling_message.dart';
import 'package:duoflix/signaling/signaling_service.dart';

class WebRtcService {
  WebRtcService({
    required this.localUserId,
    required this.roomCode,
    required this.signalingService,
    required this.isHost,
  });

  final String localUserId;
  final String roomCode;
  final SignalingService signalingService;
  final bool isHost;

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;

  RTCDataChannel? _dataChannel;
  final _dataChannelController = StreamController<String>.broadcast();

  StreamSubscription? _signalingSub;

  // ICE candidates that arrive before remote description is set must be
  // queued and applied only after setRemoteDescription() completes.
  final List<RTCIceCandidate> _pendingIceCandidates = [];
  bool _remoteDescriptionSet = false;

  Function(MediaStream stream)? onLocalStream;
  Function(MediaStream stream)? onRemoteStream;
  Function()? onPeerLeft;
  Stream<String> get onDataMessage => _dataChannelController.stream;

  bool isCameraOn = true;
  bool isMicOn = true;

  /// Configuration for ICE servers (STUN/TURN)
  final Map<String, dynamic> _configuration = {
    'iceServers': [
      {
        'urls': 'stun:stun.relay.metered.ca:80',
      },
      {
        'urls': 'turn:global.relay.metered.ca:80',
        'username': '3f369529e8b2ed3270cf6cb3',
        'credential': '7gNMmRBG6I9x15AX',
      },
      {
        'urls': 'turn:global.relay.metered.ca:80?transport=tcp',
        'username': '3f369529e8b2ed3270cf6cb3',
        'credential': '7gNMmRBG6I9x15AX',
      },
      {
        'urls': 'turn:global.relay.metered.ca:443',
        'username': '3f369529e8b2ed3270cf6cb3',
        'credential': '7gNMmRBG6I9x15AX',
      },
      {
        'urls': 'turns:global.relay.metered.ca:443?transport=tcp',
        'username': '3f369529e8b2ed3270cf6cb3',
        'credential': '7gNMmRBG6I9x15AX',
      },
    ],
    'sdpSemantics': 'unified-plan',
  };

  // ---------------------------------------------------------------------------
  // Initialization
  // ---------------------------------------------------------------------------

  /// Initializes the local stream, joins the signaling channel, and begins
  /// the negotiation flow appropriate for the role (host / participant).
  Future<void> initialize() async {
    debugPrint('[WebRTC] Initializing — isHost: $isHost, userId: $localUserId, room: $roomCode');

    // 1. Join signaling channel and start listening FIRST.
    //    This must happen before any messages are sent so we don't miss them.
    debugPrint('[WebRTC] Joining signaling channel...');
    await signalingService.joinRoom(roomCode);
    _signalingSub = signalingService.onMessage.listen(_handleSignalingMessage);
    debugPrint('[WebRTC] Signaling channel joined and listener attached.');

    // 2. Acquire local media.
    debugPrint('[WebRTC] Requesting local media (camera + mic)...');
    try {
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {'facingMode': 'user'},
      });
      debugPrint('[WebRTC] Local media obtained: stream id = ${_localStream?.id}');
    } catch (e) {
      debugPrint('[WebRTC] ERROR: Could not get local media: $e');
      rethrow;
    }

    if (onLocalStream != null && _localStream != null) {
      onLocalStream!(_localStream!);
    }

    // 3. Create the RTCPeerConnection.
    debugPrint('[WebRTC] Creating RTCPeerConnection...');
    _peerConnection = await createPeerConnection(_configuration);
    debugPrint('[WebRTC] RTCPeerConnection created.');

    // 4. Add local tracks.
    _localStream?.getTracks().forEach((track) {
      debugPrint('[WebRTC] Adding local track: kind=${track.kind}, enabled=${track.enabled}');
      _peerConnection?.addTrack(track, _localStream!);
    });

    // 5. Wire up peer connection callbacks.
    _wirePeerConnectionCallbacks();

    // 6. Role-specific setup.
    if (isHost) {
      debugPrint('[WebRTC] Role: HOST — waiting for participant\'s [joined] signal before sending [ready].');
      // Host sets up DataChannel receiver.
      _peerConnection?.onDataChannel = (channel) {
        debugPrint('[WebRTC] HOST: Received remote DataChannel: label=${channel.label}');
        _dataChannel = channel;
        _setupDataChannelListeners();
      };
      // Host does NOT send anything yet — waits for the [joined] signal.
    } else {
      debugPrint('[WebRTC] Role: PARTICIPANT — sending [joined] signal to notify host.');
      // Participant announces its arrival. The host will respond with [ready],
      // at which point the participant creates and sends the offer.
      await signalingService.sendMessage(
        SignalingMessage(
          senderId: localUserId,
          targetId: 'all',
          type: SignalingMessageType.joined,
        ),
      );
      debugPrint('[WebRTC] PARTICIPANT: [joined] signal sent.');

      // Participant creates DataChannel (offerer always creates it).
      debugPrint('[WebRTC] PARTICIPANT: Creating DataChannel "sync"...');
      _dataChannel = await _peerConnection?.createDataChannel(
        'sync',
        RTCDataChannelInit()..ordered = true,
      );
      _setupDataChannelListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Peer Connection Callbacks
  // ---------------------------------------------------------------------------

  void _wirePeerConnectionCallbacks() {
    _peerConnection?.onConnectionState = (state) {
      debugPrint('[WebRTC] PeerConnection state → $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        debugPrint('[WebRTC] Peer left. Triggering onPeerLeft callback.');
        onPeerLeft?.call();
      }
    };

    _peerConnection?.onSignalingState = (state) {
      debugPrint('[WebRTC] Signaling state → $state');
    };

    _peerConnection?.onIceConnectionState = (state) {
      debugPrint('[WebRTC] ICE connection state → $state');
    };

    _peerConnection?.onIceGatheringState = (state) {
      debugPrint('[WebRTC] ICE gathering state → $state');
    };

    // Send each locally generated ICE candidate to the peer via signaling.
    _peerConnection?.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
      debugPrint('[WebRTC] Local ICE candidate generated: ${candidate.candidate}');
      signalingService.sendMessage(
        SignalingMessage(
          senderId: localUserId,
          targetId: 'all',
          type: SignalingMessageType.iceCandidate,
          data: {
            'candidate':     candidate.candidate,
            'sdpMid':        candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        ),
      );
    };

    _peerConnection?.onTrack = (RTCTrackEvent event) {
      debugPrint('[WebRTC] Remote track received: streams=${event.streams.length}');
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams[0];
        debugPrint('[WebRTC] Remote stream obtained: id=${_remoteStream?.id}');
        onRemoteStream?.call(_remoteStream!);
      }
    };
  }

  // ---------------------------------------------------------------------------
  // Signaling Message Handler
  // ---------------------------------------------------------------------------

  void _handleSignalingMessage(SignalingMessage msg) async {
    // Always ignore our own messages.
    if (msg.senderId == localUserId) return;

    debugPrint('[WebRTC] Received signaling message: type=${msg.type}, from=${msg.senderId}');

    switch (msg.type) {
      // -----------------------------------------------------------------------
      // HOST receives [joined] → send [ready] to trigger offer from participant
      // -----------------------------------------------------------------------
      case SignalingMessageType.joined:
        if (!isHost) {
          debugPrint('[WebRTC] PARTICIPANT: Ignoring [joined] (not the host).');
          return;
        }
        debugPrint('[WebRTC] HOST: Participant joined! Sending [ready] signal...');
        await signalingService.sendMessage(
          SignalingMessage(
            senderId: localUserId,
            targetId: msg.senderId,
            type: SignalingMessageType.ready,
          ),
        );
        debugPrint('[WebRTC] HOST: [ready] signal sent to ${msg.senderId}.');
        break;

      // -----------------------------------------------------------------------
      // PARTICIPANT receives [ready] → create and send SDP offer
      // -----------------------------------------------------------------------
      case SignalingMessageType.ready:
        if (isHost) {
          debugPrint('[WebRTC] HOST: Ignoring [ready] (not the participant).');
          return;
        }
        debugPrint('[WebRTC] PARTICIPANT: Received [ready]. Creating SDP offer...');
        final offer = await _peerConnection?.createOffer();
        if (offer != null) {
          debugPrint('[WebRTC] PARTICIPANT: Setting local description (offer)...');
          await _peerConnection?.setLocalDescription(offer);
          debugPrint('[WebRTC] PARTICIPANT: Sending [offer] to host...');
          await signalingService.sendMessage(
            SignalingMessage(
              senderId: localUserId,
              targetId: msg.senderId,
              type: SignalingMessageType.offer,
              data: {'sdp': offer.sdp, 'type': offer.type},
            ),
          );
          debugPrint('[WebRTC] PARTICIPANT: [offer] sent.');
        }
        break;

      // -----------------------------------------------------------------------
      // HOST receives [offer] → set remote description, create and send answer
      // -----------------------------------------------------------------------
      case SignalingMessageType.offer:
        if (!isHost) {
          debugPrint('[WebRTC] PARTICIPANT: Ignoring [offer] (not the host).');
          return;
        }
        debugPrint('[WebRTC] HOST: Received [offer]. Setting remote description...');
        final offer = RTCSessionDescription(msg.data['sdp'], msg.data['type']);
        await _peerConnection?.setRemoteDescription(offer);
        _remoteDescriptionSet = true;
        await _applyPendingIceCandidates();

        debugPrint('[WebRTC] HOST: Creating [answer]...');
        final answer = await _peerConnection?.createAnswer();
        if (answer != null) {
          debugPrint('[WebRTC] HOST: Setting local description (answer)...');
          await _peerConnection?.setLocalDescription(answer);
          debugPrint('[WebRTC] HOST: Sending [answer] to participant...');
          await signalingService.sendMessage(
            SignalingMessage(
              senderId: localUserId,
              targetId: msg.senderId,
              type: SignalingMessageType.answer,
              data: {'sdp': answer.sdp, 'type': answer.type},
            ),
          );
          debugPrint('[WebRTC] HOST: [answer] sent.');
        }
        break;

      // -----------------------------------------------------------------------
      // PARTICIPANT receives [answer] → finalise remote description
      // -----------------------------------------------------------------------
      case SignalingMessageType.answer:
        if (isHost) {
          debugPrint('[WebRTC] HOST: Ignoring [answer] (not the participant).');
          return;
        }
        debugPrint('[WebRTC] PARTICIPANT: Received [answer]. Setting remote description...');
        final answer = RTCSessionDescription(msg.data['sdp'], msg.data['type']);
        await _peerConnection?.setRemoteDescription(answer);
        _remoteDescriptionSet = true;
        await _applyPendingIceCandidates();
        debugPrint('[WebRTC] PARTICIPANT: Remote description set. WebRTC negotiation complete.');
        break;

      // -----------------------------------------------------------------------
      // Both peers receive ICE candidates from each other
      // -----------------------------------------------------------------------
      case SignalingMessageType.iceCandidate:
        debugPrint('[WebRTC] Received remote ICE candidate.');
        final candidate = RTCIceCandidate(
          msg.data['candidate'],
          msg.data['sdpMid'],
          msg.data['sdpMLineIndex'],
        );
        if (_remoteDescriptionSet) {
          debugPrint('[WebRTC] Applying ICE candidate immediately.');
          await _peerConnection?.addCandidate(candidate);
        } else {
          // Queue it — remote description not set yet.
          debugPrint('[WebRTC] Remote description not set yet. Queuing ICE candidate.');
          _pendingIceCandidates.add(candidate);
        }
        break;

      case SignalingMessageType.unknown:
        debugPrint('[WebRTC] Unknown signaling message type. Ignoring.');
        break;
    }
  }

  // ---------------------------------------------------------------------------
  // ICE Candidate Queue — drain after setRemoteDescription
  // ---------------------------------------------------------------------------

  Future<void> _applyPendingIceCandidates() async {
    if (_pendingIceCandidates.isEmpty) return;
    debugPrint('[WebRTC] Applying ${_pendingIceCandidates.length} queued ICE candidates...');
    for (final candidate in _pendingIceCandidates) {
      await _peerConnection?.addCandidate(candidate);
    }
    _pendingIceCandidates.clear();
    debugPrint('[WebRTC] All queued ICE candidates applied.');
  }

  // ---------------------------------------------------------------------------
  // DataChannel
  // ---------------------------------------------------------------------------

  void _setupDataChannelListeners() {
    _dataChannel?.onDataChannelState = (state) {
      debugPrint('[WebRTC] DataChannel state → $state');
    };
    _dataChannel?.onMessage = (RTCDataChannelMessage msg) {
      debugPrint('[WebRTC] DataChannel received message: ${msg.text}');
      if (msg.type == MessageType.text) {
        _dataChannelController.add(msg.text);
      }
    };
  }

  void sendDataMessage(String text) {
    if (_dataChannel?.state == RTCDataChannelState.RTCDataChannelOpen) {
      debugPrint('[WebRTC] DataChannel sending message: $text');
      _dataChannel?.send(RTCDataChannelMessage(text));
    } else {
      debugPrint('[WebRTC] DataChannel not open (state: ${_dataChannel?.state}). Message not sent.');
    }
  }

  // ---------------------------------------------------------------------------
  // Media Controls
  // ---------------------------------------------------------------------------

  void toggleVideo() {
    isCameraOn = !isCameraOn;
    _localStream?.getVideoTracks().forEach((t) => t.enabled = isCameraOn);
    debugPrint('[WebRTC] Camera toggled: isCameraOn=$isCameraOn');
  }

  void toggleAudio() {
    isMicOn = !isMicOn;
    _localStream?.getAudioTracks().forEach((t) => t.enabled = isMicOn);
    debugPrint('[WebRTC] Mic toggled: isMicOn=$isMicOn');
  }

  // ---------------------------------------------------------------------------
  // Dispose
  // ---------------------------------------------------------------------------

  Future<void> dispose() async {
    debugPrint('[WebRTC] Disposing WebRtcService...');
    await _signalingSub?.cancel();
    await signalingService.leaveRoom();

    _localStream?.getTracks().forEach((track) => track.stop());
    await _localStream?.dispose();

    await _dataChannel?.close();
    if (!_dataChannelController.isClosed) {
      await _dataChannelController.close();
    }

    await _peerConnection?.close();
    await _peerConnection?.dispose();
    debugPrint('[WebRTC] Disposed.');
  }
}
