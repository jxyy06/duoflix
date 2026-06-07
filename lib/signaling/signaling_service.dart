import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'signaling_message.dart';

abstract class SignalingService {
  /// Join a signaling room channel and start listening for messages.
  Future<void> joinRoom(String roomCode);

  /// Leave the signaling room channel.
  Future<void> leaveRoom();

  /// Send a signaling message to a target peer.
  Future<void> sendMessage(SignalingMessage message);

  /// Stream of incoming signaling messages.
  Stream<SignalingMessage> get onMessage;
}

class SupabaseSignalingService implements SignalingService {
  SupabaseSignalingService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;
  RealtimeChannel? _channel;
  String? _currentRoomCode;
  final _messageController = StreamController<SignalingMessage>.broadcast();

  @override
  Stream<SignalingMessage> get onMessage => _messageController.stream;

  @override
  Future<void> joinRoom(String roomCode) async {
    debugPrint('[Signaling] Joining room via Broadcast: $roomCode');
    if (_channel != null) {
      await leaveRoom();
    }

    _currentRoomCode = roomCode;

    // Use a Completer to wait until the subscription is confirmed before
    // returning — this prevents the race where the participant sends [joined]
    // before the host's channel is fully subscribed.
    final completer = Completer<void>();

    _channel = _client
        .channel(
          'signal-$roomCode',
          opts: const RealtimeChannelConfig(
            ack: false,
            self: false, // don't echo our own broadcasts back to us
          ),
        )
        .onBroadcast(
          event: 'signal',
          callback: (payload) {
            debugPrint('[Signaling] Broadcast received: $payload');
            try {
              // NOTE: Supabase injects its own `type: "broadcast"` into every
              // payload, so we use `msg_type` for our signal type to avoid
              // the collision.
              final message = SignalingMessage(
                senderId: payload['sender_id'] as String,
                targetId: payload['target_id'] as String,
                type: SignalingMessage.fromJson({
                  'senderId': payload['sender_id'],
                  'targetId': payload['target_id'],
                  'type':     payload['msg_type'],
                  'data':     payload['data'],
                }).type,
                data: Map<String, dynamic>.from(
                    payload['data'] as Map? ?? {}),
              );
              debugPrint('[Signaling] Decoded: type=${message.type}, '
                  'from=${message.senderId}');
              if (!_messageController.isClosed) {
                _messageController.add(message);
              }
            } catch (e) {
              debugPrint('[Signaling] Error decoding message: $e');
            }
          },
        );

    _channel!.subscribe((status, [error]) {
      debugPrint('[Signaling] Subscription status: $status'
          '${error != null ? ", error: $error" : ""}');
      if (status == RealtimeSubscribeStatus.subscribed &&
          !completer.isCompleted) {
        completer.complete();
      } else if (error != null && !completer.isCompleted) {
        // Complete anyway so initialize() doesn't hang — signaling may
        // still work even if the status callback fires an error.
        completer.complete();
      }
    });

    // Wait up to 8 seconds for the subscription to be confirmed.
    await completer.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        debugPrint('[Signaling] Subscription confirmation timed out — proceeding anyway.');
      },
    );

    debugPrint('[Signaling] Broadcast channel ready for room: $roomCode');
  }

  @override
  Future<void> sendMessage(SignalingMessage message) async {
    if (_channel == null || _currentRoomCode == null) {
      throw Exception('Must join a room before sending messages');
    }
    debugPrint('[Signaling] Broadcast send: type=${message.type}, '
        'target=${message.targetId}');

    final json = message.toJson();
    await _channel!.sendBroadcastMessage(
      event: 'signal',
      payload: {
        'sender_id': message.senderId,
        'target_id': message.targetId,
        'msg_type':  json['type'],   // avoids collision with Supabase's 'type: broadcast'
        'data':      json['data'] ?? <String, dynamic>{},
      },
    );
  }

  @override
  Future<void> leaveRoom() async {
    debugPrint('[Signaling] Leaving room.');
    if (_channel != null) {
      await _client.removeChannel(_channel!);
      _channel = null;
    }
    _currentRoomCode = null;
  }

  /// Clean up resources.
  void dispose() {
    leaveRoom();
    if (!_messageController.isClosed) {
      _messageController.close();
    }
  }
}
