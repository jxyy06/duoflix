import 'package:flutter_test/flutter_test.dart';
import 'package:duoflix/signaling/signaling_message.dart';

void main() {
  group('SignalingMessage Unit Tests', () {
    test('toJson() serializes offer correctly', () {
      const msg = SignalingMessage(
        senderId: 'host123',
        targetId: 'all',
        type: SignalingMessageType.offer,
        data: {'sdp': 'v=0...', 'type': 'offer'},
      );

      final json = msg.toJson();

      expect(json['senderId'], 'host123');
      expect(json['targetId'], 'all');
      expect(json['type'], 'offer');
      expect(json['data']['sdp'], 'v=0...');
    });

    test('fromJson() deserializes iceCandidate correctly', () {
      final json = {
        'senderId': 'peer456',
        'targetId': 'host123',
        'type': 'ice_candidate',
        'data': {
          'candidate': 'candidate:1 1 UDP...',
          'sdpMid': '0',
          'sdpMLineIndex': 0,
        },
      };

      final msg = SignalingMessage.fromJson(json);

      expect(msg.senderId, 'peer456');
      expect(msg.targetId, 'host123');
      expect(msg.type, SignalingMessageType.iceCandidate);
      expect(msg.data['candidate'], 'candidate:1 1 UDP...');
      expect(msg.data['sdpMLineIndex'], 0);
    });

    test('fromJson() handles unknown types gracefully', () {
      final json = {
        'senderId': 'peer456',
        'targetId': 'all',
        'type': 'someNewFeature',
        'data': {},
      };

      final msg = SignalingMessage.fromJson(json);

      expect(msg.type, SignalingMessageType.unknown);
    });
  });
}
