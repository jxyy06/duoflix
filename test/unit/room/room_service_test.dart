import 'package:flutter_test/flutter_test.dart';

import 'package:duoflix/models/room.dart';
import 'package:duoflix/room/room_exception.dart';
import 'package:duoflix/room/room_service.dart';
import 'package:duoflix/room/room_code_generator.dart';
import 'package:duoflix/room/room_code_validator.dart';

import 'fake_supabase.dart';

void main() {
  group('SupabaseRoomService Unit Tests', () {
    late FakeSupabase fakeSupabase;
    late SupabaseRoomService service;

    setUp(() {
      fakeSupabase = FakeSupabase();
      service = SupabaseRoomService(
        supabaseClient: fakeSupabase,
        codeGenerator: RoomCodeGenerator(),
        codeValidator: RoomCodeValidator(),
      );
    });

    test('createRoom returns room with status == waiting', () async {
      final room = await service.createRoom(hostId: 'host_123');
      expect(room.status, RoomStatus.waiting);
      expect(room.hostId, 'host_123');
      expect(fakeSupabase.rooms.length, 1);
    });

    test('joinRoom rejects full rooms', () async {
      final room = await service.createRoom(hostId: 'host_123');
      fakeSupabase.participants.addAll([
        {'room_code': room.roomCode, 'participant_id': 'p1', 'is_kicked': false},
        {'room_code': room.roomCode, 'participant_id': 'p2', 'is_kicked': false},
      ]);
      
      try {
        await service.joinRoom(roomCode: room.roomCode, participantId: 'p3');
        fail('Should have thrown');
      } catch (e) {
        expect(e, isA<RoomFullException>());
      }
    });

    test('joinRoom rejects ended/expired rooms', () async {
      final room = await service.createRoom(hostId: 'host_123');
      await service.updateRoomStatus(roomCode: room.roomCode, status: RoomStatus.ended);

      try {
        await service.joinRoom(roomCode: room.roomCode, participantId: 'p1');
        fail('Should have thrown');
      } catch (e) {
        expect(e, isA<RoomExpiredException>());
      }
    });

    test('joinRoom rejects kicked users', () async {
      final room = await service.createRoom(hostId: 'host_123');
      await service.joinRoom(roomCode: room.roomCode, participantId: 'p1');
      await service.kickParticipant(roomCode: room.roomCode, participantId: 'p1');

      try {
        await service.joinRoom(roomCode: room.roomCode, participantId: 'p1');
        fail('Should have thrown');
      } catch (e) {
        expect(e, isA<KickedFromRoomException>());
      }
    });
  });
}
