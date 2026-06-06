import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:duoflix/models/room.dart';
import 'package:duoflix/models/participant.dart';
import 'package:duoflix/room/room_exception.dart';
import 'package:duoflix/room/room_code_generator.dart';
import 'package:duoflix/room/room_code_validator.dart';

abstract class RoomService {
  Future<Room> createRoom({required String hostId});

  /// Joins a room and returns the full Room object from the database.
  Future<Room> joinRoom({required String roomCode, required String participantId});

  Future<void> updateRoomStatus({required String roomCode, required RoomStatus status});
  Future<void> removeParticipant({required String roomCode, required String participantId});
  Future<void> kickParticipant({required String roomCode, required String participantId});
  Future<List<Participant>> getParticipants({required String roomCode});
}

class SupabaseRoomService implements RoomService {
  SupabaseRoomService({
    SupabaseClient? supabaseClient,
    RoomCodeGenerator? codeGenerator,
    RoomCodeValidator? codeValidator,
  })  : _supabase = supabaseClient ?? Supabase.instance.client,
        _codeGenerator = codeGenerator ?? RoomCodeGenerator(),
        _codeValidator = codeValidator ?? RoomCodeValidator();

  final SupabaseClient _supabase;
  final RoomCodeGenerator _codeGenerator;
  final RoomCodeValidator _codeValidator;

  @override
  Future<Room> createRoom({required String hostId}) async {
    debugPrint('[RoomService] createRoom() called for hostId: $hostId');
    for (int i = 0; i < 5; i++) {
      final code = _codeGenerator.generate(maxRetries: 1);
      debugPrint('[RoomService] Attempting to create room with code: $code (attempt ${i + 1})');
      try {
        final response = await _supabase.from('rooms').insert({
          'room_code': code,
          'host_id':   hostId,
          'status':    RoomStatus.waiting.name,
        }).select().single();

        final room = Room.fromJson(response);
        debugPrint('[RoomService] Room created successfully: ${room.roomCode}');
        return room;
      } catch (e) {
        if (e is PostgrestException && e.code == '23505') {
          debugPrint('[RoomService] Room code $code already exists, retrying...');
          continue;
        }
        debugPrint('[RoomService] ERROR creating room: $e');
        rethrow;
      }
    }
    throw const RoomCodeExhaustedException(maxRetries: 5);
  }

  @override
  Future<Room> joinRoom({
    required String roomCode,
    required String participantId,
  }) async {
    debugPrint('[RoomService] joinRoom() called — roomCode: $roomCode, participantId: $participantId');

    // Validate the room code format.
    final validation = _codeValidator.validate(roomCode);
    if (!validation.isValid) {
      debugPrint('[RoomService] Room code failed format validation: $roomCode');
      throw const RoomNotFoundException();
    }

    // Fetch the room from DB.
    debugPrint('[RoomService] Fetching room from database...');
    final roomResponse = await _supabase
        .from('rooms')
        .select()
        .eq('room_code', roomCode)
        .maybeSingle();

    if (roomResponse == null) {
      debugPrint('[RoomService] Room not found: $roomCode');
      throw const RoomNotFoundException();
    }

    final room = Room.fromJson(roomResponse);
    debugPrint('[RoomService] Room found: code=${room.roomCode}, status=${room.status}, hostId=${room.hostId}');

    // Check room is not ended/expired by status.
    if (room.status == RoomStatus.ended || room.status == RoomStatus.expired) {
      debugPrint('[RoomService] Room is ${room.status}. Cannot join.');
      throw const RoomExpiredException();
    }

    // Check room age.
    final age = DateTime.now().toUtc().difference(room.createdAt);
    if (age.inHours >= 24) {
      debugPrint('[RoomService] Room is older than 24 hours. Treating as expired.');
      throw const RoomExpiredException();
    }

    // Check if this participant was previously kicked.
    debugPrint('[RoomService] Checking if participant was kicked...');
    final kickedResponse = await _supabase
        .from('participants')
        .select('is_kicked')
        .eq('room_code', roomCode)
        .eq('participant_id', participantId)
        .maybeSingle();

    if (kickedResponse != null && kickedResponse['is_kicked'] == true) {
      debugPrint('[RoomService] Participant $participantId was kicked from room $roomCode.');
      throw const KickedFromRoomException();
    }

    // Check capacity.
    debugPrint('[RoomService] Checking room capacity...');
    final participantsResponse = await _supabase
        .from('participants')
        .select('id')
        .eq('room_code', roomCode)
        .eq('is_kicked', false);

    final List participants = participantsResponse;
    debugPrint('[RoomService] Current participant count: ${participants.length}');
    if (participants.length >= 2) {
      debugPrint('[RoomService] Room is full (2/2). Cannot join.');
      throw const RoomFullException();
    }

    // Insert participant row.
    // Use INSERT (not upsert) so Supabase Realtime fires an INSERT event.
    // The capacity check above already guards against duplicates for valid users.
    debugPrint('[RoomService] Inserting participant row...');
    try {
      await _supabase.from('participants').insert({
        'room_code':      roomCode,
        'participant_id': participantId,
        'joined_at':      DateTime.now().toUtc().toIso8601String(),
        'is_kicked':      false,
      });
      debugPrint('[RoomService] Participant row inserted successfully.');
    } catch (e) {
      // If a row already exists (re-join scenario), update joined_at instead.
      if (e is PostgrestException && e.code == '23505') {
        debugPrint('[RoomService] Participant already exists — updating joined_at timestamp.');
        await _supabase
            .from('participants')
            .update({'joined_at': DateTime.now().toUtc().toIso8601String()})
            .eq('room_code', roomCode)
            .eq('participant_id', participantId);
      } else {
        debugPrint('[RoomService] ERROR inserting participant: $e');
        rethrow;
      }
    }

    debugPrint('[RoomService] joinRoom() complete for $participantId in room $roomCode.');
    // Return the full room so the caller (provider) can set a correct Room object.
    return room;
  }

  @override
  Future<void> updateRoomStatus({
    required String roomCode,
    required RoomStatus status,
  }) async {
    debugPrint('[RoomService] updateRoomStatus($roomCode → ${status.name})');
    await _supabase
        .from('rooms')
        .update({'status': status.name})
        .eq('room_code', roomCode);
    debugPrint('[RoomService] Room status updated.');
  }

  @override
  Future<void> removeParticipant({
    required String roomCode,
    required String participantId,
  }) async {
    debugPrint('[RoomService] removeParticipant($participantId) from room $roomCode');
    await _supabase
        .from('participants')
        .delete()
        .eq('room_code', roomCode)
        .eq('participant_id', participantId);
  }

  @override
  Future<void> kickParticipant({
    required String roomCode,
    required String participantId,
  }) async {
    debugPrint('[RoomService] kickParticipant($participantId) in room $roomCode');
    await _supabase
        .from('participants')
        .update({'is_kicked': true})
        .eq('room_code', roomCode)
        .eq('participant_id', participantId);
  }

  @override
  Future<List<Participant>> getParticipants({required String roomCode}) async {
    debugPrint('[RoomService] getParticipants() for room $roomCode');
    final response = await _supabase
        .from('participants')
        .select()
        .eq('room_code', roomCode)
        .eq('is_kicked', false);
    final list = (response as List).map((e) => Participant.fromJson(e)).toList();
    debugPrint('[RoomService] Found ${list.length} participant(s) in room $roomCode');
    return list;
  }
}
