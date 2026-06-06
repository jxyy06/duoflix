enum RoomStatus { waiting, active, ended, expired }

class Room {
  const Room({
    required this.roomCode,
    required this.hostId,
    required this.status,
    required this.createdAt,
  });

  final String roomCode;
  final String hostId;
  final RoomStatus status;
  final DateTime createdAt;

  factory Room.fromJson(Map<String, dynamic> json) {
    return Room(
      roomCode: json['room_code'] as String,
      hostId: json['host_id'] as String,
      status: RoomStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => RoomStatus.waiting,
      ),
      createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'room_code': roomCode,
      'host_id': hostId,
      'status': status.name,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
