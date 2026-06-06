class Participant {
  const Participant({
    required this.id,
    required this.roomCode,
    required this.participantId,
    required this.joinedAt,
    required this.isKicked,
  });

  final String id;
  final String roomCode;
  final String participantId;
  final DateTime joinedAt;
  final bool isKicked;

  factory Participant.fromJson(Map<String, dynamic> json) {
    return Participant(
      id: json['id'] as String,
      roomCode: json['room_code'] as String,
      participantId: json['participant_id'] as String,
      joinedAt: DateTime.parse(json['joined_at'] as String).toUtc(),
      isKicked: json['is_kicked'] as bool,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'room_code': roomCode,
      'participant_id': participantId,
      'joined_at': joinedAt.toIso8601String(),
      'is_kicked': isKicked,
    };
  }
}
