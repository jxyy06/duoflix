import 'dart:convert';

enum SyncMessageType {
  play,
  pause,
  seek,
  fileSelected,
  unknown,
}

class SyncMessage {
  const SyncMessage({
    required this.type,
    this.position,
  });

  final SyncMessageType type;
  /// Optional duration in milliseconds, used for seek events.
  final int? position;

  factory SyncMessage.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String?;
    final type = switch (typeStr) {
      'play' => SyncMessageType.play,
      'pause' => SyncMessageType.pause,
      'seek' => SyncMessageType.seek,
      'fileSelected' => SyncMessageType.fileSelected,
      _ => SyncMessageType.unknown,
    };

    return SyncMessage(
      type: type,
      position: json['position'] as int?,
    );
  }

  factory SyncMessage.fromString(String data) {
    try {
      final json = jsonDecode(data) as Map<String, dynamic>;
      return SyncMessage.fromJson(json);
    } catch (e) {
      return const SyncMessage(type: SyncMessageType.unknown);
    }
  }

  Map<String, dynamic> toJson() {
    final typeStr = switch (type) {
      SyncMessageType.play => 'play',
      SyncMessageType.pause => 'pause',
      SyncMessageType.seek => 'seek',
      SyncMessageType.fileSelected => 'fileSelected',
      SyncMessageType.unknown => 'unknown',
    };

    final json = <String, dynamic>{'type': typeStr};
    if (position != null) {
      json['position'] = position;
    }
    return json;
  }

  String stringify() => jsonEncode(toJson());
}
