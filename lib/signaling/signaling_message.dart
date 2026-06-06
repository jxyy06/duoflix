// ignore_for_file: avoid_dynamic_calls

/// Defines the types of signaling messages used in WebRTC negotiation.
/// 
/// Flow:
///   participant → sends [joined]   → host knows someone arrived
///   host        → sends [ready]    → participant knows to start negotiation
///   participant → sends [offer]    → host receives and answers
///   host        → sends [answer]   → participant finalises connection
///   both        → send  [iceCandidate] → connectivity established
enum SignalingMessageType {
  /// Participant sends this immediately after joining the signaling channel.
  /// This triggers the host to transition from waiting → active and send [ready].
  joined,

  /// Host sends this after receiving [joined]. Tells the participant to create
  /// and send an SDP offer. Solves the race condition where the offer was sent
  /// before the host was subscribed.
  ready,

  offer,
  answer,
  iceCandidate,
  unknown,
}

/// Represents a signaling message exchanged between peers via Supabase Realtime.
class SignalingMessage {
  const SignalingMessage({
    required this.senderId,
    required this.targetId,
    required this.type,
    this.data = const {},
  });

  final String senderId;
  final String targetId;
  final SignalingMessageType type;
  final Map<String, dynamic> data;

  factory SignalingMessage.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String?;
    final type = switch (typeStr) {
      'joined'       => SignalingMessageType.joined,
      'ready'        => SignalingMessageType.ready,
      'offer'        => SignalingMessageType.offer,
      'answer'        => SignalingMessageType.answer,
      'ice_candidate' => SignalingMessageType.iceCandidate,
      _              => SignalingMessageType.unknown,
    };

    return SignalingMessage(
      senderId: json['senderId'] as String,
      targetId: json['targetId'] as String,
      type: type,
      data: Map<String, dynamic>.from(json['data'] as Map? ?? {}),
    );
  }

  Map<String, dynamic> toJson() {
    final typeStr = switch (type) {
      SignalingMessageType.joined       => 'joined',
      SignalingMessageType.ready        => 'ready',
      SignalingMessageType.offer        => 'offer',
      SignalingMessageType.answer       => 'answer',
      SignalingMessageType.iceCandidate => 'ice_candidate',
      SignalingMessageType.unknown      => 'unknown',
    };

    return {
      'senderId': senderId,
      'targetId': targetId,
      'type':     typeStr,
      'data':     data,
    };
  }
}
