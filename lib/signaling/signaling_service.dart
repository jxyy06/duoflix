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
    debugPrint('[Signaling] Joining room via Postgres changes: $roomCode');
    if (_channel != null) {
      await leaveRoom();
    }
    
    _currentRoomCode = roomCode;

    _channel = _client
        .channel('db-signals-$roomCode')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'signals',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_code',
            value: roomCode,
          ),
          callback: (payload) {
            debugPrint('[Signaling] Postgres INSERT received: ${payload.newRecord}');
            try {
              final record = payload.newRecord;
              final message = SignalingMessage(
                senderId: record['sender_id'] as String,
                targetId: record['target_id'] as String,
                // The DB stores snake_case type ('ice_candidate'),
                // and our SignalingMessage.fromJson expects the JSON map output
                // so we can just reconstruct the JSON map:
                type: SignalingMessage.fromJson({
                  'senderId': record['sender_id'],
                  'targetId': record['target_id'],
                  'type': record['type'],
                  'data': record['payload'],
                }).type,
                data: Map<String, dynamic>.from(record['payload'] as Map? ?? {}),
              );
              debugPrint('[Signaling] Decoded: type=${message.type}, from=${message.senderId}');
              _messageController.add(message);
            } catch (e) {
              debugPrint('[Signaling] Error decoding message: $e');
            }
          },
        );

    _channel!.subscribe((status, [error]) {
      debugPrint('[Signaling] Subscription status: $status'
          '${error != null ? ", error: $error" : ""}');
    });

    debugPrint('[Signaling] Postgres changes channel created and subscribed for room: $roomCode');
  }

  @override
  Future<void> sendMessage(SignalingMessage message) async {
    if (_currentRoomCode == null) {
      throw Exception('Must join a room before sending messages');
    }
    debugPrint('[Signaling] DB Insert: type=${message.type}, target=${message.targetId}');
    
    final json = message.toJson();
    await _client.from('signals').insert({
      'room_code': _currentRoomCode,
      'sender_id': message.senderId,
      'target_id': message.targetId,
      'type': json['type'],
      'payload': json['data'],
    });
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
    _messageController.close();
  }
}
