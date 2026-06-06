# Implementation Plan: Watch Together

## Overview

Implement the Watch Together Flutter app incrementally, from project scaffolding through infrastructure, domain services, state management, UI screens, and automated tests. Each task builds directly on the previous, ending with all components wired together and verified by unit, property-based, and integration tests.

## Tasks

- [x] 1. Project setup and dependency configuration
  - [x] 1.1 Initialize Flutter project structure and add all required dependencies
    - Create `lib/` directory tree: `auth/`, `room/`, `signaling/`, `webrtc/`, `media/`, `playback/`, `chat/`, `state/`, `ui/`, `models/`
    - Add to `pubspec.yaml`: `supabase_flutter`, `flutter_webrtc`, `video_player`, `file_picker`, `hive`, `hive_flutter`, `riverpod`, `flutter_riverpod`, `glados`, `test`
    - Pin all dependency versions exactly
    - _Requirements: 1.1, 2.1, 5.1_

  - [x] 1.2 Configure Supabase client and Hive initialization in `main.dart`
    - Call `Supabase.initialize(url, anonKey)` before `runApp`
    - Call `Hive.initFlutter()` and register all Hive adapters
    - Wrap app in `ProviderScope`
    - _Requirements: 1.1, 1.3_

- [x] 2. Supabase schema and Row-Level Security
  - [x] 2.1 Create `rooms` and `participants` tables with RLS policies
    - Write migration SQL: `rooms` table (`room_code TEXT PRIMARY KEY`, `host_id UUID`, `status TEXT DEFAULT 'waiting'`, `created_at TIMESTAMPTZ DEFAULT now()`)
    - Write migration SQL: `participants` table (`id UUID DEFAULT gen_random_uuid()`, `room_code TEXT REFERENCES rooms`, `participant_id UUID`, `joined_at TIMESTAMPTZ DEFAULT now()`, `is_kicked BOOLEAN DEFAULT false`, `UNIQUE(room_code, participant_id)`)
    - Add RLS policy: all authenticated users can `SELECT` rooms; only `host_id` can `UPDATE` rooms
    - Add RLS policy: authenticated users can `INSERT` their own participant row; only host can `DELETE` or set `is_kicked = true`
    - _Requirements: 2.2, 3.6, 10.1, 10.3, 10.7_

- [x] 3. Hive data model and session persistence
  - [x] 3.1 Implement `CachedSessionBox` Hive model and adapter
    - Create `lib/models/cached_session_box.dart` with `@HiveType(typeId: 0)`, fields `userId`, `sessionToken`, `expiresAt`
    - Run `build_runner` to generate `cached_session_box.g.dart` adapter
    - Write `CachedSession` domain model with `isValid` getter
    - _Requirements: 1.3, 1.4, 1.5_

  - [x] 3.2 Write property test for session persistence round trip
    - **Property 1: Session persistence round trip**
    - **Validates: Requirements 1.3**
    - File: `test/property/auth_property_test.dart`

- [ ] 4. AuthService implementation
  - [x] 4.1 Implement `AuthService` with anonymous sign-in, retry logic, and session caching
    - Create `lib/auth/auth_service.dart` implementing `AuthService` abstract class
    - Implement `signInAnonymously` with retry loop: up to 3 attempts, 5-second intervals; throw `AuthException` with permanent failure message after exhaustion
    - Implement `loadCachedSession` reading from Hive box; return `null` if absent or `!isValid`
    - Implement `persistSession` writing to Hive box, overwriting any existing entry
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.5_

  - [-] 4.2 Write property test for auth retry count invariant
    - **Property 2: Auth retry count does not exceed 3**
    - **Validates: Requirements 1.2**
    - File: `test/property/auth_property_test.dart`

  - [-] 4.3 Write unit tests for AuthService
    - Test cached session returned when valid; fresh auth triggered when expired
    - Test retry exhaustion produces `AuthException` with correct message
    - File: `test/unit/auth/auth_service_test.dart`
    - _Requirements: 1.2, 1.4, 1.5_

- [ ] 5. Room code generation and validation
  - [x] 5.1 Implement `RoomCodeGenerator` and `RoomCodeValidator`
    - Create `lib/room/room_code_generator.dart`: generate random 6-character `[A-Z0-9]` string; accept a `Set<String> existing` parameter; retry up to `maxRetries` (default 5); throw `RoomCodeExhaustedException` if all collide
    - Create `lib/room/room_code_validator.dart`: accept string iff length == 6 and all characters match `[A-Z0-9]`; return validation result without querying the database
    - _Requirements: 2.1, 2.4, 3.1_

  - [x] 5.2 Write property test for room code format invariant
    - **Property 3: Room code format invariant**
    - **Validates: Requirements 2.1**
    - File: `test/property/room_property_test.dart`

  - [x] 5.3 Write property test for room code collision retry
    - **Property 4: Room code collision retry produces a unique code**
    - **Validates: Requirements 2.4**
    - File: `test/property/room_property_test.dart`

  - [x] 5.4 Write property test for room code format validation
    - **Property 5: Room code validation — format**
    - **Validates: Requirements 3.1**
    - File: `test/property/room_property_test.dart`

  - [ ] 5.5 Write unit tests for room code generator and validator
    - Test `generate()` output length, charset, and collision retry
    - Test `validate()` rejects empty, wrong length, and non-alphanumeric inputs
    - Files: `test/unit/room/room_code_generator_test.dart`, `test/unit/room/room_code_validator_test.dart`
    - _Requirements: 2.1, 2.4, 3.1_

- [ ] 6. RoomService implementation
  - [ ] 6.1 Implement `RoomService`: `createRoom`, `joinRoom`, capacity enforcement, expiry, and kick
    - Create `lib/room/room_service.dart` implementing `RoomService` abstract class
    - `createRoom`: call `generateRoomCode`, insert into `rooms` table with `status='waiting'`, return `Room`; retry up to 5 times on collision
    - `joinRoom`: validate format via `RoomCodeValidator`; query `rooms` table; reject if `status in (ended, expired)` or `createdAt` older than 24 h; count `participants` rows; throw `RoomFullException` if count >= 2; insert participant row
    - `updateRoomStatus`: update `rooms.status` field for given room code
    - `removeParticipant`: delete participant row; surface failure per Req 9.1 atomicity rule
    - `kickParticipant`: set `is_kicked = true` on participant row; `isKicked` reads the flag
    - _Requirements: 2.1–2.7, 3.1–3.7, 9.1, 9.3, 9.5, 10.2–10.4_

  - [~] 6.2 Write property test for room capacity invariant
    - **Property 6: Room capacity invariant**
    - **Validates: Requirements 3.7**
    - File: `test/property/room_property_test.dart`

  - [~] 6.3 Write property test for newly created room status
    - **Property 13: Newly created room has status "waiting"**
    - **Validates: Requirements 2.6**
    - File: `test/property/room_property_test.dart`

  - [~] 6.4 Write unit tests for RoomService
    - Test `createRoom` returns room with `status == waiting`
    - Test `joinRoom` rejects full rooms, ended/expired rooms, and kicked users
    - File: `test/unit/room/room_service_test.dart`
    - _Requirements: 2.6, 3.4, 3.5, 3.7, 10.2, 10.4_

- [~] 7. Checkpoint — core infrastructure
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 8. SignalingService implementation
  - [~] 8.1 Implement `SignalingService` using Supabase Realtime Broadcast
    - Create `lib/signaling/signaling_service.dart` implementing `SignalingService`
    - `subscribeToSignals`: open Realtime channel `room:{roomCode}`, listen for `signal` events addressed to `selfId`; validate `fromId` is in the known participant list before emitting
    - `subscribeToParticipantEvents`: listen for `participant` events (`joined`, `left`) on the same channel
    - `sendSignal`: broadcast `SignalMessage` as `signal` event on the channel; if broadcast throws, surface the error per the signaling error strategy (fail the connection attempt for that participant)
    - `dispose`: unsubscribe and remove the Realtime channel
    - _Requirements: 5.1, 5.3, 5.5, 5.7, 10.7_

- [ ] 9. WebRTC engine implementation
  - [~] 9.1 Implement `WebRtcEngine`: peer connection lifecycle, DataChannel creation, and ICE handling
    - Create `lib/webrtc/webrtc_engine.dart` implementing `WebRtcEngine`
    - ICE config: `{'iceServers': [{'urls': 'stun:stun.l.google.com:19302'}]}`; DTLS on by default
    - `createOffer`: `RTCPeerConnection.createOffer`, `setLocalDescription`, add `MediaStream` track; create `sync` and `chat` DataChannels before generating offer; return `PeerSession`
    - `handleOffer`: `setRemoteDescription`, `createAnswer`, `setLocalDescription`; receive DataChannels via `onDataChannel`; return `PeerSession`
    - `applyAnswer`: `setRemoteDescription` on the matching peer connection
    - `addIceCandidate`: `addCandidate` on the matching peer connection
    - Wire `onIceCandidate` → `onIceCandidate` stream; `onIceConnectionState` → `onConnectionStateChange` stream; `onAddStream` → `onRemoteStream` stream
    - _Requirements: 5.2, 5.4, 5.6, 5.8, 6.1, 6.2, 7.1_

  - [~] 9.2 Implement ICE restart logic with retry
    - `restartIce`: call `RTCPeerConnection.restartIce()`; retry up to 3 times with ≤ 5-second intervals; emit `PeerFailed` state after exhaustion
    - `closePeerConnection` / `closeAll`: close connection and dispose DataChannels
    - _Requirements: 6.4, 6.5, 6.6_

  - [~] 9.3 Write unit tests for WebRtcEngine ICE restart retry
    - Test that retry fires at most 3 times then emits `PeerFailed`
    - File: `test/unit/webrtc/webrtc_engine_test.dart`
    - _Requirements: 6.5, 6.6_

- [ ] 10. MediaPickerService implementation
  - [~] 10.1 Implement `MediaPickerService` with extension and size validation
    - Create `lib/media/media_picker_service.dart` implementing `MediaPickerService`
    - Call `FilePicker.platform.pickFiles(type: FileType.video)` restricted to MP4
    - `validateExtension`: accept filename iff `.mp4` (case-insensitive); return `FileValidationError` otherwise
    - `validateSize`: accept `fileSizeBytes` in `[1_048_576, 10_737_418_240]`; return `FileValidationError` otherwise
    - Return `null` if user dismisses; return `FilePickResult` only after both validations pass
    - _Requirements: 4.1–4.6_

  - [~] 10.2 Write property test for file extension validation
    - **Property 7: File extension validation**
    - **Validates: Requirements 4.2**
    - File: `test/property/media_property_test.dart`

  - [~] 10.3 Write property test for file size validation
    - **Property 8: File size validation**
    - **Validates: Requirements 4.3**
    - File: `test/property/media_property_test.dart`

  - [~] 10.4 Write unit tests for file validator
    - Test extension acceptance: `.mp4`, `.MP4`, `.Mp4`; rejection: `.avi`, `.mov`, `.mkv`, no extension
    - Test size boundaries: exactly 1 MB, 10 GB, 1 byte below, 1 byte above
    - File: `test/unit/media/file_validator_test.dart`
    - _Requirements: 4.2, 4.3_

- [ ] 11. SyncMessage model and PlaybackController
  - [~] 11.1 Implement `SyncMessage` serialization and `PlaybackController`
    - Create `lib/models/sync_message.dart`: `SyncMessage` with `type` (`play|pause|seek`), `position` (double); implement `toJson` and `SyncMessage.fromJson`
    - Create `lib/playback/playback_controller.dart` implementing `PlaybackController`
    - `loadFile`: initialize `VideoPlayerController.file(filePath)`, await `initialize()`
    - `play` / `pause` / `seek`: delegate to `VideoPlayerController`; on host, also send `SyncMessage` via Sync_Channel to all connected participants
    - `applySync`: parse `SyncMessage`; if buffering, store in `_pendingSync` overwriting any prior; if not buffering, apply immediately; on buffering end, apply `_pendingSync` if set
    - `controlsEnabled`: `ValueNotifier<bool>` set `false` when Sync_Channel is open (participant), `true` when closed
    - _Requirements: 7.1–7.8_

  - [~] 11.2 Write property test for sync message serialization round trip
    - **Property 9: Sync message serialization round trip**
    - **Validates: Requirements 7.2, 7.3, 7.4**
    - File: `test/property/playback_property_test.dart`

  - [~] 11.3 Write property test for buffering deduplication
    - **Property 10: Buffering deduplication — only last message of same type applied**
    - **Validates: Requirements 7.7**
    - File: `test/property/playback_property_test.dart`

  - [~] 11.4 Write unit tests for PlaybackController
    - Test `applySync` during buffering stores and applies only the last message
    - Test `applySync` outside buffering applies immediately
    - Test `controlsEnabled` transitions with Sync_Channel open/close
    - File: `test/unit/playback/playback_controller_test.dart`
    - _Requirements: 7.5, 7.6, 7.7, 7.8_

  - [~] 11.5 Write unit tests for SyncMessage serialization
    - Test round-trip for each type with boundary position values (0, large float, negative)
    - File: `test/unit/playback/sync_message_test.dart`
    - _Requirements: 7.2, 7.3, 7.4_

- [ ] 12. ChatService implementation
  - [~] 12.1 Implement `ChatService` with 500-char limit and channel status
    - Create `lib/chat/chat_service.dart` implementing `ChatService`
    - `sendMessage`: validate `text.length <= 500` before calling `RTCDataChannel.send`; return `false` if validation fails or channel not open
    - `messageStream`: expose incoming DataChannel messages parsed into `ChatMessage` objects
    - `channelStatus`: `ValueNotifier<ChannelStatus>` reflecting DataChannel `onDataChannelState` callbacks (`connecting`, `open`, `closed` → `disconnected`)
    - _Requirements: 8.1–8.6_

  - [~] 12.2 Write property test for chat message length validation
    - **Property 12: Chat message length validation**
    - **Validates: Requirements 8.4**
    - File: `test/property/chat_property_test.dart`

  - [~] 12.3 Write property test for chat chronological ordering
    - **Property 11: Chat messages displayed in chronological order**
    - **Validates: Requirements 8.3**
    - File: `test/property/chat_property_test.dart`

  - [~] 12.4 Write unit tests for ChatService
    - Test `sendMessage` returns `false` for 501-char string and `true` for 500-char string
    - Test `channelStatus` transitions when DataChannel opens and closes
    - File: `test/unit/chat/chat_service_test.dart`
    - _Requirements: 8.4, 8.5, 8.6_

- [~] 13. Checkpoint — service layer
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 14. Riverpod state management — auth and room notifiers
  - [~] 14.1 Implement `AuthNotifier` and `authNotifierProvider`
    - Create `lib/state/auth_notifier.dart` as `AsyncNotifier<AuthResult>`
    - On `build`: call `AuthService.loadCachedSession()`; if valid return from cache; else call `signInAnonymously`; on failure emit `AsyncError` with permanent failure message
    - Expose method `refresh()` to force re-authentication
    - _Requirements: 1.1–1.5_

  - [~] 14.2 Implement `RoomNotifier` and `roomNotifierProvider`
    - Create `lib/state/room_notifier.dart` as `Notifier<RoomState>`
    - Expose `createRoom()`: transition `RoomIdle → RoomCreating → RoomWaiting`; on error → `RoomError`
    - Expose `joinRoom(roomCode)`: validate then join; transition to `RoomWaiting` on success; set `RoomError` on failure
    - Expose `startSession()`: update room status to `active`; transition to `RoomActive`
    - Expose `endSession()`: update status to `ended`; transition to `RoomEnded`
    - _Requirements: 2.1–2.7, 3.1–3.7, 9.3_

- [ ] 15. Riverpod state management — signaling, WebRTC, playback, and chat notifiers
  - [~] 15.1 Implement `SignalingNotifier` and `signalingNotifierProvider`
    - Create `lib/state/signaling_notifier.dart`
    - On participant join event: trigger `WebRtcNotifier.createOfferForParticipant`
    - Route incoming `signal` events (offer/answer/ice) to `WebRtcNotifier`
    - Dispose signaling subscription on room end
    - _Requirements: 5.1–5.9_

  - [~] 15.2 Implement `WebRtcNotifier` and `webRtcNotifierProvider`
    - Create `lib/state/webrtc_notifier.dart` as `Notifier<Map<String, PeerState>>`
    - `createOfferForParticipant`: call `WebRtcEngine.createOffer`, publish offer via `SignalingService`
    - `handleOffer`: call `WebRtcEngine.handleOffer`, publish answer
    - React to `onConnectionStateChange`: transition peer state; trigger ICE restart on `failed`; start 30-second departure timer on `disconnected`
    - React to `onRemoteStream`: surface stream to participant UI
    - _Requirements: 5.2, 5.4, 5.6, 6.4–6.6, 9.4_

  - [~] 15.3 Implement `PlaybackNotifier` and `playbackNotifierProvider`
    - Create `lib/state/playback_notifier.dart`
    - Host: forward play/pause/seek actions to `PlaybackController` which sends sync messages
    - Participant: receive sync messages from Sync_Channel, call `PlaybackController.applySync`
    - Expose `PlaybackState` stream and `controlsEnabled` to UI
    - _Requirements: 7.1–7.8_

  - [~] 15.4 Implement `ChatNotifier` and `chatNotifierProvider`
    - Create `lib/state/chat_notifier.dart` as `Notifier<List<ChatMessage>>`
    - `sendMessage(text)`: delegate to `ChatService.sendMessage`; on return `false`, surface appropriate UI error
    - Subscribe to `ChatService.messageStream`; append to state list in chronological order
    - Subscribe to `ChatService.channelStatus`; expose to UI for send-button state
    - _Requirements: 8.1–8.6, 9.2_

- [ ] 16. Departure and cleanup logic
  - [~] 16.1 Implement departure handling in `RoomNotifier` and `WebRtcNotifier`
    - Participant voluntary leave: call `RoomService.removeParticipant`; call `WebRtcEngine.closePeerConnection`; broadcast `participant` left event via `SignalingService`; add system chat message via `ChatNotifier`
    - Host leave: call `RoomService.updateRoomStatus(ended)`; call `WebRtcEngine.closeAll`; broadcast host departure event; `SignalingService.dispose`
    - Unexpected disconnect: start 30-second timer; if connection not restored, trigger voluntary-leave flow; if restored, cancel timer and resume
    - Room expiry check: on `joinRoom` and on startup, reject rooms older than 24 hours with `RoomStatus.expired`
    - _Requirements: 9.1–9.6, 10.2_

  - [~] 16.2 Write unit tests for departure and cleanup
    - Test participant departure removes record and closes connection; test failure leaves both unchanged
    - Test 30-second timer fires departure flow; test reconnection cancels timer
    - File: `test/unit/room/room_service_test.dart`
    - _Requirements: 9.1, 9.4, 9.6_

- [~] 17. Checkpoint — state management and departure logic
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 18. UI screens — home, create room, and join room
  - [~] 18.1 Implement `HomeScreen`
    - Create `lib/ui/home_screen.dart` as `ConsumerWidget`
    - Watch `authNotifierProvider`; show loading spinner during `AuthLoading`, error screen with permanent failure message during `AuthFailed`, home content during `AuthAuthenticated`
    - Home content: "Create Room" button → navigate to `CreateRoomScreen`; "Join Room" button → navigate to `JoinRoomScreen`
    - _Requirements: 1.1, 1.2_

  - [~] 18.2 Implement `CreateRoomScreen`
    - Create `lib/ui/create_room_screen.dart` as `ConsumerWidget`
    - Call `RoomNotifier.createRoom()` on entry; display generated Room_Code prominently
    - Show loading indicator during `RoomCreating`; show error snackbar during `RoomError`
    - "Pick Video" button triggers `MediaPickerService.pickVideo()`; display selected file name or inline validation error
    - Navigate to `WaitingRoomScreen` once in `RoomWaiting` state
    - _Requirements: 2.1–2.5, 4.1–4.6_

  - [~] 18.3 Implement `JoinRoomScreen`
    - Create `lib/ui/join_room_screen.dart` as `ConsumerWidget`
    - Text field with inline format error (no network call) when code fails `RoomCodeValidator`
    - "Join" button calls `RoomNotifier.joinRoom(code)`; show specific errors: "Room not found", "Room is no longer active", "Room is full", "You have been removed from this room"
    - Navigate to `WaitingRoomScreen` on `RoomWaiting` state
    - _Requirements: 3.1–3.7, 10.4_

- [ ] 19. UI screens — waiting room, host session, and participant session
  - [~] 19.1 Implement `WaitingRoomScreen`
    - Create `lib/ui/waiting_room_screen.dart` as `ConsumerWidget`
    - Display room code and list of connected participants (from `SignalingNotifier` participant events)
    - Host: "Start Watching" button enabled once at least 1 participant is connected; calls `RoomNotifier.startSession()` and navigates to `HostSessionScreen`
    - Participant: show "Waiting for host to start…" message; navigate to `ParticipantSessionScreen` when room transitions to `RoomActive`
    - _Requirements: 2.3, 2.7, 5.1_

  - [~] 19.2 Implement `HostSessionScreen`
    - Create `lib/ui/host_session_screen.dart` as `ConsumerWidget`
    - Display `VideoPlayer` widget bound to the file loaded in `PlaybackController`
    - Play/pause/seek controls wired to `PlaybackNotifier`; controls always enabled for host
    - Show participant connection status indicators (connected / reconnecting / failed per `PeerState`)
    - "Kick" button per participant: calls `RoomService.kickParticipant` then `WebRtcEngine.closePeerConnection`
    - "Leave" button: calls `RoomNotifier.endSession()`, navigates to `HomeScreen`
    - _Requirements: 2.7, 7.1–7.4, 7.8, 9.3, 9.6, 10.3_

  - [~] 19.3 Implement `ParticipantSessionScreen`
    - Create `lib/ui/participant_session_screen.dart` as `ConsumerWidget`
    - Display remote `RTCVideoRenderer` bound to the stream from `WebRtcNotifier.onRemoteStream`
    - Show reconnection spinner when `PeerState` is `PeerReconnecting`; show permanent failure message when `PeerFailed` after all retries
    - Controls disabled (grayed out) while Sync_Channel open; enabled when closed
    - "Leave" button: calls `RoomNotifier.leaveRoom()`, navigates to `HomeScreen`
    - _Requirements: 6.2–6.6, 7.5, 7.6, 9.1_

- [ ] 20. UI screens — chat panel
  - [~] 20.1 Implement `ChatPanel` widget
    - Create `lib/ui/chat_panel.dart` as `ConsumerWidget` (overlay or slide-up panel usable from both session screens)
    - `ListView` of `ChatMessage` items sorted ascending by `timestamp`; system messages (join/leave) displayed in a distinct style
    - Text input field: disabled and shows "Connecting…" when `ChannelStatus.connecting`; disabled and shows "Chat disconnected" when `ChannelStatus.disconnected`; active when `ChannelStatus.open`
    - Send button calls `ChatNotifier.sendMessage(text)`; inline error if message exceeds 500 characters
    - _Requirements: 8.1–8.6, 9.2_

- [ ] 21. Integration wiring — connect all layers end-to-end
  - [~] 21.1 Wire auth flow into app startup
    - In `main.dart`, ensure `authNotifierProvider` is read at startup; redirect to `HomeScreen` or failure screen based on `AuthState`
    - Verify `HomeScreen` reflects cached session correctly (no redundant re-auth)
    - _Requirements: 1.1, 1.4_

  - [~] 21.2 Wire room creation and join into navigation
    - Connect `CreateRoomScreen` → `WaitingRoomScreen` → `HostSessionScreen` route transitions
    - Connect `JoinRoomScreen` → `WaitingRoomScreen` → `ParticipantSessionScreen` route transitions
    - Ensure `SignalingNotifier` subscribes to participant events in `WaitingRoomScreen` and unsubscribes on dispose
    - _Requirements: 2.1–2.7, 3.1–3.7, 5.1_

  - [~] 21.3 Wire WebRTC signaling loop in `SignalingNotifier` + `WebRtcNotifier`
    - On `participant_joined` event: `WebRtcNotifier.createOfferForParticipant` → publish offer → listen for answer → `applyAnswer`; simultaneously stream ICE candidates bidirectionally
    - On `signal(offer)` received (participant): `WebRtcNotifier.handleOffer` → publish answer
    - On `signal(ice_candidate)`: `WebRtcEngine.addIceCandidate`
    - Ensure SDP negotiation completes or times out within 5 seconds; log timeout and fail gracefully
    - _Requirements: 5.1–5.9_

  - [~] 21.4 Wire `PlaybackController` sync channel into `WebRtcEngine` DataChannels
    - Host: after `PeerSession` returned from `createOffer`, register `PeerSession.syncChannel` with `PlaybackController`
    - Participant: after `PeerSession` returned from `handleOffer`, register `PeerSession.syncChannel` with `PlaybackController`; set `controlsEnabled = false`
    - _Requirements: 7.1, 7.6_

  - [~] 21.5 Wire `ChatService` chat channels into `WebRtcEngine` DataChannels
    - Host: register each `PeerSession.chatChannel` with `ChatService` for broadcast send and message receive
    - Participant: register `PeerSession.chatChannel` with `ChatService`
    - _Requirements: 8.1_

- [~] 22. Checkpoint — full end-to-end wiring
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 23. Integration tests
  - [~] 23.1 Write integration test for anonymous auth flow
    - Test full sign-in → persist → reload from cache → skip re-auth flow
    - File: `test/integration/auth_integration_test.dart`
    - _Requirements: 1.1, 1.4_

  - [~] 23.2 Write integration test for room create → join → capacity check
    - Create room, join as participant 1, join as participant 2, verify third join is rejected with "Room is full"
    - File: `test/integration/room_integration_test.dart`
    - _Requirements: 3.5, 3.7_

  - [~] 23.3 Write integration test for WebRTC loopback signaling
    - Instantiate two `RTCPeerConnection` objects on the same device; run full offer/answer/ICE exchange; verify connection state reaches `connected` within 5 seconds
    - Verify `sync` and `chat` DataChannels labeled correctly and receive messages
    - File: `test/integration/signaling_integration_test.dart`
    - _Requirements: 5.9, 7.1, 8.1_

  - [~] 23.4 Write integration test for participant departure and host departure
    - Participant leaves: verify participant record removed and system chat message posted
    - Host leaves: verify room status set to `ended`, all peer connections closed, participant notified
    - File: `test/integration/session_integration_test.dart`
    - _Requirements: 9.1–9.3, 9.6_

  - [~] 23.5 Write integration test for kick flow
    - Kick participant, verify `is_kicked = true` in DB, verify subsequent rejoin is rejected with "You have been removed from this room"
    - File: `test/integration/session_integration_test.dart`
    - _Requirements: 10.3, 10.4_

- [~] 24. Final checkpoint — full test suite
  - Ensure all tests pass, ask the user if questions arise.


## Notes

- Tasks marked with `*` are optional and can be skipped for a faster MVP
- Each task references specific requirements for traceability
- Checkpoints at tasks 7, 13, 17, 22, and 24 ensure incremental validation
- Property tests use the **glados** library (Dart) and must run a minimum of 100 iterations each
- Unit tests and property tests are complementary — unit tests cover examples and edge cases; property tests cover universal invariants
- The Supabase migration SQL in task 2.1 should be applied to your Supabase project before running integration tests
- Integration tests require a running Supabase instance (local Docker or test project); use environment variables for `SUPABASE_URL` and `SUPABASE_ANON_KEY`
- All video transmission is exclusively via WebRTC; no video data is ever uploaded to Supabase or any server

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "1.2"] },
    { "id": 1, "tasks": ["2.1", "3.1"] },
    { "id": 2, "tasks": ["3.2", "5.1"] },
    { "id": 3, "tasks": ["4.1", "5.2", "5.3", "5.4"] },
    { "id": 4, "tasks": ["4.2", "4.3", "5.5", "6.1"] },
    { "id": 5, "tasks": ["6.2", "6.3", "6.4", "8.1"] },
    { "id": 6, "tasks": ["9.1", "10.1"] },
    { "id": 7, "tasks": ["9.2", "10.2", "10.3", "10.4", "11.1"] },
    { "id": 8, "tasks": ["9.3", "11.2", "11.3", "12.1"] },
    { "id": 9, "tasks": ["11.4", "11.5", "12.2", "12.3", "12.4"] },
    { "id": 10, "tasks": ["14.1", "14.2"] },
    { "id": 11, "tasks": ["15.1", "15.2", "15.3", "15.4"] },
    { "id": 12, "tasks": ["16.1"] },
    { "id": 13, "tasks": ["16.2", "18.1"] },
    { "id": 14, "tasks": ["18.2", "18.3"] },
    { "id": 15, "tasks": ["19.1"] },
    { "id": 16, "tasks": ["19.2", "19.3"] },
    { "id": 17, "tasks": ["20.1"] },
    { "id": 18, "tasks": ["21.1", "21.2"] },
    { "id": 19, "tasks": ["21.3", "21.4", "21.5"] },
    { "id": 20, "tasks": ["23.1", "23.2", "23.3"] },
    { "id": 21, "tasks": ["23.4", "23.5"] }
  ]
}
```
