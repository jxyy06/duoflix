import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:duoflix/models/room.dart';
import 'package:duoflix/models/participant.dart';
import 'package:duoflix/room/room_service.dart';
import 'package:duoflix/state/auth_provider.dart';

// ---------------------------------------------------------------------------
// Service Provider
// ---------------------------------------------------------------------------

final roomServiceProvider = Provider<RoomService>((ref) {
  return SupabaseRoomService();
});

// ---------------------------------------------------------------------------
// Current Room Provider
// ---------------------------------------------------------------------------

/// Holds the Room the local user is currently in.
/// `null` means the user is not in any room.
final currentRoomProvider = NotifierProvider<CurrentRoomNotifier, Room?>(() {
  return CurrentRoomNotifier();
});

class CurrentRoomNotifier extends Notifier<Room?> {
  @override
  Room? build() => null;
}

// ---------------------------------------------------------------------------
// Participant Detection Provider (HOST only)
// ---------------------------------------------------------------------------

/// Watches the `participants` table via Supabase Realtime for the current room.
/// When a participant joins (INSERT event), it emits the new Participant object.
/// The host's UI and WebRTC layer listen to this to transition from "Waiting" to "Active".
final participantDetectionProvider =
    StreamProvider.autoDispose<Participant?>((ref) {
  final room = ref.watch(currentRoomProvider);
  final authState = ref.watch(authStateProvider).value;

  if (room == null || authState == null) {
    debugPrint('[ParticipantDetection] No active room or auth. Stream is empty.');
    return const Stream.empty();
  }

  final isHost = room.hostId == authState.userId;
  if (!isHost) {
    debugPrint('[ParticipantDetection] Not the host. Stream is empty.');
    return const Stream.empty();
  }

  debugPrint('[ParticipantDetection] HOST: Setting up Realtime subscription on '
      'participants table for room ${room.roomCode}...');

  final controller = StreamController<Participant?>();
  final supabase = Supabase.instance.client;

  final channel = supabase
      .channel('db-participants-${room.roomCode}')
      .onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'participants',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'room_code',
          value: room.roomCode,
        ),
        callback: (payload) {
          debugPrint('[ParticipantDetection] HOST: Realtime INSERT event received!');
          debugPrint('[ParticipantDetection] Payload: ${payload.newRecord}');
          try {
            final participant = Participant.fromJson(payload.newRecord);
            debugPrint('[ParticipantDetection] HOST: Participant detected: '
                '${participant.participantId}');
            if (!controller.isClosed) {
              controller.add(participant);
            }
          } catch (e) {
            debugPrint('[ParticipantDetection] ERROR parsing participant payload: $e');
          }
        },
      )
      .subscribe((status, [error]) {
        debugPrint('[ParticipantDetection] Realtime channel status: $status'
            '${error != null ? ", error: $error" : ""}');
      });

  ref.onDispose(() {
    debugPrint('[ParticipantDetection] Disposing Realtime channel for room ${room.roomCode}');
    supabase.removeChannel(channel);
    controller.close();
  });

  return controller.stream;
});

// ---------------------------------------------------------------------------
// Room Action Provider (create / join)
// ---------------------------------------------------------------------------

final roomActionProvider = AsyncNotifierProvider<RoomActionNotifier, void>(() {
  return RoomActionNotifier();
});

class RoomActionNotifier extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  Future<void> createRoom() async {
    debugPrint('[RoomAction] createRoom() invoked.');
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final authResult = ref.read(authStateProvider).value;
      if (authResult == null) {
        throw Exception('Must be logged in to create a room.');
      }
      debugPrint('[RoomAction] Creating room for host: ${authResult.userId}');

      final roomService = ref.read(roomServiceProvider);
      final room = await roomService.createRoom(hostId: authResult.userId);

      debugPrint('[RoomAction] Room created: ${room.roomCode}. Setting currentRoomProvider.');
      ref.read(currentRoomProvider.notifier).state = room;
    });
  }

  Future<void> joinRoom(String roomCode) async {
    debugPrint('[RoomAction] joinRoom() invoked with code: $roomCode');
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final authResult = ref.read(authStateProvider).value;
      if (authResult == null) {
        throw Exception('Must be logged in to join a room.');
      }

      final code = roomCode.trim().toUpperCase();
      debugPrint('[RoomAction] Joining room $code as participant: ${authResult.userId}');

      final roomService = ref.read(roomServiceProvider);
      // joinRoom now returns the full Room from DB — no more `hostId: 'unknown'`.
      final room = await roomService.joinRoom(
        roomCode: code,
        participantId: authResult.userId,
      );

      debugPrint('[RoomAction] Joined room successfully: ${room.roomCode}, '
          'hostId: ${room.hostId}. Setting currentRoomProvider.');
      ref.read(currentRoomProvider.notifier).state = room;
    });
  }

  void leaveRoom() {
    debugPrint('[RoomAction] leaveRoom() invoked. Clearing currentRoomProvider.');
    ref.read(currentRoomProvider.notifier).state = null;
  }
}
