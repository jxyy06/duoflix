import 'package:flutter_test/flutter_test.dart';
import 'package:duoflix/sync/sync_message.dart';

void main() {
  group('SyncMessage Unit Tests', () {
    test('toJson() serializes play with position correctly', () {
      const msg = SyncMessage(type: SyncMessageType.play, position: 10500);
      final json = msg.toJson();

      expect(json['type'], 'play');
      expect(json['position'], 10500);
    });

    test('fromJson() deserializes pause correctly', () {
      final json = {'type': 'pause', 'position': 5000};
      final msg = SyncMessage.fromJson(json);

      expect(msg.type, SyncMessageType.pause);
      expect(msg.position, 5000);
    });

    test('fromString() handles malformed JSON gracefully', () {
      final msg = SyncMessage.fromString('invalid_json');
      expect(msg.type, SyncMessageType.unknown);
      expect(msg.position, isNull);
    });

    test('stringify() creates valid JSON string', () {
      const msg = SyncMessage(type: SyncMessageType.fileSelected);
      final str = msg.stringify();
      expect(str, '{"type":"fileSelected"}');
    });
  });
}
