# Design Document — Watch Together

## Overview

Watch Together is a Flutter mobile app that lets a host stream a locally selected MP4 video file to up to two participants over WebRTC peer-to-peer connections. No video data is ever uploaded to a server. Supabase provides anonymous authentication and real-time signaling (SDP/ICE exchange). Hive persists the session token on-device. Synchronized playback commands and text chat travel over WebRTC DataChannels.

The topology is a **partial mesh rooted at the host**: the host maintains one `RTCPeerConnection` per participant (up to 2), each carrying the media stream, a `Sync_Channel` DataChannel, and a `Chat_Channel` DataChannel. Participants only connect to the host; they do not connect directly to each other.

### Key Design Decisions

| Decision | Choice | Rationale |
|---|---|---|
| Signaling transport | Supabase Realtime **Broadcast** | Low-latency, fire-and-forget; no DB persistence needed for ephemeral SDP/ICE messages |
| Room/participant metadata | Supabase **Postgres** (rooms + participants tables) | Persistent, queryable, supports RLS validation |
| Local file → WebRTC | `video_player` for host playback + `MediaStream` via flutter_webrtc | Host renders locally; stream is fed via a platform video track |
| State management | **Riverpod** providers per subsystem | Reactive, testable, no global singletons |
| Local storage | **Hive** | Lightweight, offline-first, no SQL boilerplate |

---

## Architecture

The app is structured in four layers:

```
┌──────────────────────────────────────────────────────┐
│                   Presentation Layer                  │
│  (Flutter Widgets + Riverpod ConsumerWidgets)         │
├──────────────────────────────────────────────────────┤
│                   Application Layer                   │
│  (Riverpod Providers: AuthNotifier, RoomNotifier,     │
│   SignalingNotifier, WebRtcNotifier, PlaybackNotifier,│
│   ChatNotifier)                                       │
├──────────────────────────────────────────────────────┤
│                   Domain / Service Layer              │
│  (AuthService, RoomService, SignalingService,         │
│   WebRtcEngine, PlaybackController, ChatService,      │
│   MediaPickerService)                                 │
├──────────────────────────────────────────────────────┤
│                   Infrastructure Layer                │
│  (Supabase client, Hive boxes, flutter_webrtc,        │
│   video_player, file_picker)                          │
└──────────────────────────────────────────────────────┘
```

### High-Level Flow

```mermaid
sequenceDiagram
    participant H as Host App
    participant S as Supabase (Realtime + DB)
    participant P as Participant App

    H->>S: Anonymous auth (get user_id)
    P->>S: Anonymous auth (get user_id)

    H->>S: Create room (rooms table, status=waiting)
    P->>S: Join room (validate + insert participants table)
    S-->>H: Broadcast: participant_joined

    H->>H: Create RTCPeerConnection + SDP offer
    H->>S: Broadcast signal {type:offer, sdp, to:participant_id}
    S-->>P: Receive offer
    P->>P: Set remote desc + create SDP answer
    P->>S: Broadcast signal {type:answer, sdp, to:host_id}
    S-->>H: Receive answer + set remote desc

    H->>S: Broadcast ICE candidates
    S-->>P: Receive ICE candidates
    P->>S: Broadcast ICE candidates
    S-->>H: Receive ICE candidates

    Note over H,P: RTCPeerConnection = "connected"

    H->>H: Open Sync_Channel + Chat_Channel
    H->>P: MediaStream (video) over SRTP
    H->>P: Sync events over Sync_Channel DataChannel
    H->>P: Chat messages over Chat_Channel DataChannel
```

---

## Components and Interfaces

### AuthService

Responsible for anonymous Supabase authentication and session persistence.

```dart
abstract class AuthService {
  /// Authenticate anonymously; retries up to [maxRetries] times with
  /// [retryInterval] between attempts.
  Future<AuthResult> signInAnonymously({
    int maxRetries = 3,
    Duration retryInterval = const Duration(seconds: 5),
  });

  /// Load a cached session from Hive; returns null if absent or expired.
  Future<CachedSession?> loadCachedSession();

  /// Persist session to Hive.
  Future<void> persistSession(CachedSession session);
}

class AuthResult {
  final String userId;
  final String sessionToken;
  final DateTime expiresAt;
}

class CachedSession {
  final String userId;
  final String sessionToken;
  final DateTime expiresAt;

  bool get isValid => DateTime.now().isBefore(expiresAt);
}
```

**Riverpod provider**: `authNotifierProvider` — exposes `AsyncValue<AuthResult>`.

---

### RoomService

Creates and validates rooms; enforces capacity and lifecycle.

```dart
abstract class RoomService {
  /// Generate a unique 6-character alphanumeric Room_Code,
  /// retrying up to [maxRetries] on collision.
  Future<String> generateRoomCode({int maxRetries = 5});

  /// Create a room record in Supabase; returns the Room_Code.
  Future<Room> createRoom(String hostId);

  /// Validate and join a room; returns joined Room on success.
  Future<Room> joinRoom(String roomCode, String participantId);

  /// Update room status.
  Future<void> updateRoomStatus(String roomCode, RoomStatus status);

  /// Remove a participant record.
  Future<void> removeParticipant(String roomCode, String participantId);

  /// Mark a participant as kicked; persists kick state.
  Future<void> kickParticipant(String roomCode, String participantId);

  /// Check if user is kicked from a room.
  Future<bool> isKicked(String roomCode, String userId);
}

enum RoomStatus { waiting, active, ended, expired }

class Room {
  final String roomCode;
  final String hostId;
  final RoomStatus status;
  final DateTime createdAt;
  final List<String> participantIds;
}
```

**Capacity enforcement**: `joinRoom` queries the `participants` table. If `participantIds.length >= 2`, it throws `RoomFullException` before inserting.

**Expiry**: `joinRoom` rejects rooms where `status == ended/expired` or `createdAt` is older than 24 hours.

---

### SignalingService

Wraps Supabase Realtime Broadcast for SDP/ICE exchange.

```dart
abstract class SignalingService {
  /// Subscribe to signals for this room.
  Stream<SignalMessage> subscribeToSignals(String roomCode, String selfId);

  /// Subscribe to participant join/leave events for this room.
  Stream<ParticipantEvent> subscribeToParticipantEvents(String roomCode);

  /// Send a signal to a specific peer.
  Future<void> sendSignal(String roomCode, SignalMessage signal);

  /// Dispose subscriptions.
  Future<void> dispose();
}

class SignalMessage {
  final String type;          // "offer" | "answer" | "ice_candidate"
  final String fromId;
  final String toId;
  final Map<String, dynamic> payload; // sdp string or candidate map
}

enum ParticipantEventType { joined, left }

class ParticipantEvent {
  final ParticipantEventType type;
  final String participantId;
}
```

**Channel naming**: Each room uses a single Supabase Realtime channel named `room:{roomCode}`. Signal messages are broadcast with the event `signal`; participant events use the event `participant`.

**Validation**: Before relaying, a Supabase Postgres RLS policy on the `signals` table ensures the `from_id` is a valid participant of the room. For Broadcast messages, the app-side validates `fromId` is in the known participant list before processing.

---

### WebRtcEngine

Manages `RTCPeerConnection` instances, MediaStream, and DataChannels.

```dart
abstract class WebRtcEngine {
  /// Host-side: create a peer connection to a participant.
  Future<PeerSession> createOffer(String participantId, MediaStream stream);

  /// Participant-side: handle incoming offer, create answer.
  Future<PeerSession> handleOffer(String hostId, RTCSessionDescription offer);

  /// Apply a received answer (host-side).
  Future<void> applyAnswer(String participantId, RTCSessionDescription answer);

  /// Add an ICE candidate to the relevant peer connection.
  Future<void> addIceCandidate(String peerId, RTCIceCandidate candidate);

  /// Attempt ICE restart for a failed peer connection.
  Future<void> restartIce(String participantId);

  /// Close and dispose a specific peer connection.
  Future<void> closePeerConnection(String participantId);

  /// Close all peer connections.
  Future<void> closeAll();

  /// Stream of ICE candidates to send via signaling.
  Stream<IceCandidateEvent> get onIceCandidate;

  /// Stream of connection state changes.
  Stream<PeerConnectionStateEvent> get onConnectionStateChange;

  /// Stream of remote MediaStream arrivals (participant-side).
  Stream<RemoteStreamEvent> get onRemoteStream;
}

class PeerSession {
  final String peerId;
  final RTCPeerConnection connection;
  final RTCDataChannel syncChannel;
  final RTCDataChannel chatChannel;
}
```

**ICE configuration**: Uses public STUN servers (`stun:stun.l.google.com:19302`) plus the Supabase-hosted TURN if available. DTLS is enabled by default in flutter_webrtc (on by default; no explicit configuration needed).

**DataChannel creation**: The host creates both `sync` and `chat` DataChannels on each `RTCPeerConnection` before generating the offer. The participant receives them via `onDataChannel` callback.

---

### MediaPickerService

```dart
abstract class MediaPickerService {
  /// Open the file picker and return a validated FilePickResult.
  /// Returns null if user dismisses without selecting.
  Future<FilePickResult?> pickVideo();
}

class FilePickResult {
  final String filePath;
  final String fileName;
  final int fileSizeBytes;
}

class FileValidationError implements Exception {
  final String message;
}
```

Validation rules (applied before returning):
- Extension must be `.mp4` (case-insensitive).
- File size must be in `[1 MB, 10 GB]` (1,048,576 to 10,737,418,240 bytes).

---

### PlaybackController

Controls `video_player` on the host; applies sync commands on participants.

```dart
abstract class PlaybackController {
  /// Load and prepare a local file for playback (host only).
  Future<void> loadFile(String filePath);

  /// Play from [position] seconds.
  Future<void> play(double position);

  /// Pause at [position] seconds.
  Future<void> pause(double position);

  /// Seek to [position] seconds.
  Future<void> seek(double position);

  /// Apply a received sync message.
  Future<void> applySync(SyncMessage message);

  /// Whether the participant's manual controls are enabled.
  ValueNotifier<bool> get controlsEnabled;

  /// Current playback state.
  Stream<PlaybackState> get stateStream;
}

class SyncMessage {
  final String type;      // "play" | "pause" | "seek"
  final double position;  // seconds

  Map<String, dynamic> toJson() =>
      {'type': type, 'position': position};

  factory SyncMessage.fromJson(Map<String, dynamic> json) =>
      SyncMessage(type: json['type'] as String,
                  position: (json['position'] as num).toDouble());
}
```

**Buffering deduplication**: The `PlaybackController` maintains a `SyncMessage? _pendingSync` field. When a sync message arrives during buffering, it overwrites `_pendingSync` rather than queuing. When buffering ends, only `_pendingSync` is applied.

---

### ChatService

```dart
abstract class ChatService {
  /// Send a message; returns false if channel not open or message too long.
  Future<bool> sendMessage(String text);

  /// Stream of incoming chat messages.
  Stream<ChatMessage> get messageStream;

  /// Whether the chat channel is currently open.
  ValueNotifier<ChannelStatus> get channelStatus;
}

enum ChannelStatus { connecting, open, disconnected }

class ChatMessage {
  final String senderId;
  final String text;
  final DateTime timestamp;
}
```

Max message length: **500 characters**. Validation occurs before `RTCDataChannel.send`.

---

## Data Models

### Supabase Schema

```sql
-- rooms table
CREATE TABLE rooms (
  room_code   TEXT PRIMARY KEY,        -- 6-char alphanumeric
  host_id     UUID NOT NULL,
  status      TEXT NOT NULL DEFAULT 'waiting',  -- waiting | active | ended | expired
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- participants table
CREATE TABLE participants (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  room_code     TEXT NOT NULL REFERENCES rooms(room_code),
  participant_id UUID NOT NULL,
  joined_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  is_kicked     BOOLEAN NOT NULL DEFAULT false,
  UNIQUE (room_code, participant_id)
);
```

Row-Level Security policies:
- `rooms`: authenticated users can `SELECT`; only the host `user_id` can `UPDATE`.
- `participants`: authenticated users can `INSERT` their own row; only the host can `DELETE` or set `is_kicked = true`.

### Hive Models

```dart
@HiveType(typeId: 0)
class CachedSessionBox extends HiveObject {
  @HiveField(0) String userId;
  @HiveField(1) String sessionToken;
  @HiveField(2) DateTime expiresAt;
}
```

### In-Memory Riverpod State

```dart
// Auth state
sealed class AuthState {}
class AuthLoading extends AuthState {}
class AuthAuthenticated extends AuthState {
  final String userId;
  final String sessionToken;
}
class AuthFailed extends AuthState {
  final String message;
}

// Room state
sealed class RoomState {}
class RoomIdle extends RoomState {}
class RoomCreating extends RoomState {}
class RoomWaiting extends RoomState { final Room room; }
class RoomActive extends RoomState { final Room room; }
class RoomEnded extends RoomState {}
class RoomError extends RoomState { final String message; }

// Peer connection state per participant
sealed class PeerState {}
class PeerConnecting extends PeerState {}
class PeerConnected extends PeerState {}
class PeerReconnecting extends PeerState {}
class PeerFailed extends PeerState {}
class PeerClosed extends PeerState {}
```

---

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system — essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

### Redundancy Assessment

Before listing properties, redundancy was assessed:

- Properties 3 (retry logic) and 4 (session round trip) are independent — retry covers control flow; round trip covers persistence.
- Properties 5 (room code format) and 6 (room code uniqueness) are complementary, not redundant — format tests structure, uniqueness tests the set.
- Properties 7 (extension validation) and 8 (size validation) are independent dimensions of the same validation pipeline; they remain separate.
- Properties 9 (sync message serialization) and 10 (buffering deduplication) are independent concerns.
- Properties 11 (chat ordering) and 12 (chat length validation) are independent.

No redundant properties identified.

---

### Property 1: Session persistence round trip

*For any* valid user ID and session token, storing them in the Session_Store and then reading them back SHALL produce the same user ID and session token.

**Validates: Requirements 1.3**

---

### Property 2: Auth retry count does not exceed 3

*For any* sequence of authentication failure/success outcomes, the AuthService SHALL attempt re-authentication at most 3 times before entering the permanent failure state, never exceeding that bound regardless of outcome ordering.

**Validates: Requirements 1.2**

---

### Property 3: Room code format invariant

*For any* room code generated by Room_Manager, the code SHALL be exactly 6 characters long and contain only characters from `[A-Z0-9]`.

**Validates: Requirements 2.1**

---

### Property 4: Room code collision retry produces a unique code

*For any* set of pre-existing room codes of size up to 5, the Room_Manager SHALL generate a code not in that set within the retry limit, or correctly report exhaustion after 5 failed attempts.

**Validates: Requirements 2.4**

---

### Property 5: Room code validation — format

*For any* input string, the Room_Manager validation function SHALL accept the string if and only if it is exactly 6 characters long and alphanumeric, and SHALL reject all other inputs without querying the database.

**Validates: Requirements 3.1**

---

### Property 6: Room capacity invariant

*For any* sequence of join attempts on a room that already has 2 participants, every subsequent join attempt SHALL be rejected with a "Room is full" error, keeping the participant count at exactly 3 (host + 2).

**Validates: Requirements 3.7**

---

### Property 7: File extension validation

*For any* filename string, the Media_Picker validation SHALL accept the filename if and only if its extension (case-insensitive) is `.mp4`, and SHALL reject all other extensions.

**Validates: Requirements 4.2**

---

### Property 8: File size validation

*For any* file size in bytes, the Media_Picker validation SHALL accept sizes in the range `[1_048_576, 10_737_418_240]` and SHALL reject all sizes outside that range.

**Validates: Requirements 4.3**

---

### Property 9: Sync message serialization round trip

*For any* `SyncMessage` with a valid type (`play`, `pause`, or `seek`) and any non-negative position value, serializing to JSON and deserializing back SHALL produce a `SyncMessage` equal to the original.

**Validates: Requirements 7.2, 7.3, 7.4**

---

### Property 10: Buffering deduplication — only last message of same type applied

*For any* sequence of sync messages of the same type received during a buffering state, after buffering completes, exactly one message SHALL be applied and it SHALL be the last-received message in the sequence.

**Validates: Requirements 7.7**

---

### Property 11: Chat messages displayed in chronological order

*For any* sequence of chat messages with distinct timestamps, the displayed order in the chat panel SHALL match ascending timestamp order.

**Validates: Requirements 8.3**

---

### Property 12: Chat message length validation

*For any* string, the ChatService SHALL accept the string as a message if and only if its length is ≤ 500 characters, and SHALL reject all strings with length > 500 characters.

**Validates: Requirements 8.4**

---

### Property 13: Newly created room has status "waiting"

*For any* successful room creation, the returned `Room` object SHALL have `status == RoomStatus.waiting`.

**Validates: Requirements 2.6**

---

## Error Handling

### Error Categories and Responses

| Error | User-Facing Message | Recovery |
|---|---|---|
| Auth failure (all retries exhausted) | "Unable to connect. Please check your connection and restart the app." | Permanent failure screen; manual restart |
| Room creation collision (all retries) | "Room creation failed. Please try again." | Retry button |
| Room not found | "Room not found" | Return to join screen |
| Room ended/expired | "This room is no longer active" | Return to home screen |
| Room full | "Room is full" | Return to join screen |
| Invalid room code format | "Invalid room code format" | Inline field error; no network call |
| Kicked user rejoin attempt | "You have been removed from this room" | Return to home screen |
| ICE failure (all restarts) | "Connection failed. Please check your network." | Return to home screen |
| Peer disconnected (< 30 s) | Reconnection spinner | Auto-resume when reconnected |
| Peer disconnected (> 30 s) | System message in chat: "[User] has left" | Session continues without that participant |
| File extension invalid | "Unsupported file format. Please select an MP4 file." | File picker remains open / stays on selection screen |
| File size out of range | "File size out of supported range (1 MB – 10 GB)." | File picker remains open |
| Chat channel not open | "Connecting…" badge; send button disabled | Auto-enabled when channel opens |
| Chat channel closed | "Chat disconnected" badge; send button disabled | Auto-enabled if channel re-opens |

### Signaling Error Strategy

SDP offer/answer publishing failures cause the connection attempt to fail immediately for that participant — the host continues with any already-connected participants. ICE candidate publishing failures are non-fatal; WebRTC will use whatever candidates were successfully exchanged.

### Timeout Strategy

- **Auth retry**: 3 attempts, 5 s apart (15 s total before permanent failure).
- **SDP negotiation**: 5 s timeout from participant join to `RTCIceConnectionState.connected/completed`; on timeout the connection attempt is abandoned.
- **ICE restart**: Up to 3 attempts, ≤ 5 s each (15 s total).
- **Departure grace period**: 30 s from unexpected disconnection before treating as departure.

---

## Testing Strategy

### Overview

The testing strategy uses a dual approach:

- **Unit tests** for pure logic (validation functions, serialization, retry controllers, state machines).
- **Property-based tests** for universal invariants (room code format/uniqueness, validation ranges, serialization round trips, sync deduplication, chat ordering).
- **Integration tests** for Supabase interactions, WebRTC signaling, and end-to-end session flows (typically 1–3 examples each).

The property-based testing library is **[dart_test](https://pub.dev/packages/test) + [glados](https://pub.dev/packages/glados)** (a property-based testing library for Dart). Each property test runs a minimum of **100 iterations**.

### Unit Tests

Key units to test:

- `RoomCodeGenerator.generate()` — format and uniqueness.
- `RoomCodeValidator.validate()` — accepts/rejects correct inputs.
- `FileValidator.validateExtension()` / `FileValidator.validateSize()`.
- `SyncMessage.toJson()` / `SyncMessage.fromJson()`.
- `PlaybackController.applySync()` — buffering deduplication logic.
- `ChatService.validateMessage()` — length constraint.
- `AuthService` retry logic with mock Supabase client.

### Property-Based Tests

Each test is tagged with:
`// Feature: watch-together, Property {N}: {property_text}`

| Property | Test Description | Generator |
|---|---|---|
| Property 1 | Session round trip | Random `userId` (UUID), random token strings |
| Property 2 | Auth retry count ≤ 3 | Random failure/success boolean sequences (max length 6) |
| Property 3 | Room code format | N generated codes — check length == 6 and chars in `[A-Z0-9]` |
| Property 4 | Collision retry uniqueness | Random sets of up to 5 codes as pre-existing |
| Property 5 | Room code input validation | Random strings of length 1–20, random char sets |
| Property 6 | Room capacity invariant | Random join sequences exceeding capacity |
| Property 7 | File extension validation | Random filenames with various extensions |
| Property 8 | File size validation | Random integers across full 64-bit range |
| Property 9 | Sync message round trip | Random type from {play, pause, seek}, random position ≥ 0 |
| Property 10 | Buffering deduplication | Random sequences of 2–10 same-type sync messages |
| Property 11 | Chat chronological order | Random lists of `ChatMessage` with random timestamps |
| Property 12 | Chat length validation | Random strings of length 0–1000 |
| Property 13 | New room status | Random host IDs; verify created room has status "waiting" |

### Integration Tests

Using a Supabase test project or local Supabase instance (Docker):

- Full anonymous auth flow.
- Room create → join → capacity check.
- WebRTC loopback signaling (host + participant on same device with two `RTCPeerConnection` instances).
- SDP/ICE exchange completing within 5 s on loopback.
- DataChannel `sync` and `chat` labeled correctly and receiving messages.
- Participant departure → record removed, peer connection closed, system chat message.
- Host departure → room status "ended", all connections closed.
- Kick flow → kicked user rejoin rejected.

### Test File Structure

```
test/
  unit/
    auth/
      auth_service_test.dart
    room/
      room_code_generator_test.dart
      room_code_validator_test.dart
      room_service_test.dart
    media/
      file_validator_test.dart
    playback/
      sync_message_test.dart
      playback_controller_test.dart
    chat/
      chat_service_test.dart
  property/
    auth_property_test.dart          # Properties 1, 2
    room_property_test.dart          # Properties 3, 4, 5, 6, 13
    media_property_test.dart         # Properties 7, 8
    playback_property_test.dart      # Properties 9, 10
    chat_property_test.dart          # Properties 11, 12
  integration/
    auth_integration_test.dart
    room_integration_test.dart
    signaling_integration_test.dart
    session_integration_test.dart
```
