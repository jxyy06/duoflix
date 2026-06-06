# Requirements Document

## Introduction

Watch Together is a Flutter mobile application that enables users to watch locally stored video files with friends in real time. The app uses WebRTC peer-to-peer streaming to send video directly from the host device to participants without uploading content to cloud storage. A Supabase backend handles signaling (SDP offer/answer and ICE candidate exchange) and anonymous authentication. Rooms support up to 3 users (1 host + 2 participants). Synchronized playback controls and a real-time chat channel are delivered over WebRTC DataChannels.

## Glossary

- **App**: The Watch Together Flutter mobile application.
- **Host**: The user who creates a room and streams their locally selected video file to participants.
- **Participant**: A user who joins an existing room and receives the video stream from the Host.
- **Room**: A private, ephemeral watch session identified by a unique 6-character alphanumeric code.
- **Room_Code**: A unique 6-character alphanumeric string used to identify and join a Room.
- **Room_Manager**: The App subsystem responsible for creating, validating, and managing Room lifecycle.
- **Signaling_Service**: The Supabase-backed subsystem responsible for exchanging WebRTC SDP offers, answers, and ICE candidates between peers.
- **WebRTC_Engine**: The flutter_webrtc subsystem that manages RTCPeerConnection, MediaStream, and DataChannel objects.
- **Media_Picker**: The file_picker-backed subsystem that allows the Host to select a local video file.
- **Playback_Controller**: The video_player-backed subsystem that controls play, pause, and seek operations on the Host device.
- **Sync_Channel**: The RTCDataChannel used to transmit playback synchronization events (play, pause, seek) between peers.
- **Chat_Channel**: The RTCDataChannel used to transmit chat messages between peers.
- **Peer_Connection**: An RTCPeerConnection instance representing a direct WebRTC connection between the Host and one Participant.
- **SDP**: Session Description Protocol payload exchanged during WebRTC negotiation.
- **ICE_Candidate**: A network candidate record exchanged during WebRTC connection establishment.
- **Session_Store**: The Hive-backed local storage subsystem used to persist room and session metadata on-device.

---

## Requirements

### Requirement 1: Anonymous User Authentication

**User Story:** As a user, I want to be automatically authenticated without creating an account, so that I can start using the app immediately without friction.

#### Acceptance Criteria

1. WHEN the App is launched, THE Signaling_Service SHALL authenticate the user anonymously via Supabase anonymous auth and obtain a user ID.
2. IF the anonymous authentication request fails, THEN THE App SHALL display an error message and retry authentication up to 3 times at 5-second intervals before showing a permanent failure screen that displays "Unable to connect. Please check your connection and restart the app."
3. WHEN the anonymous user ID is successfully obtained, THE Session_Store SHALL persist the user ID and the associated Supabase session token locally on the device.
4. WHEN the App is launched and the Session_Store contains a persisted user ID with a non-expired Supabase session token, THE App SHALL skip re-authentication and proceed directly to the home screen.
5. IF the persisted Supabase session token is expired or invalid at launch, THEN THE Signaling_Service SHALL perform a fresh anonymous authentication request and THE Session_Store SHALL overwrite the stored session with the new token.

---

### Requirement 2: Room Creation

**User Story:** As a Host, I want to create a private room with a unique code, so that I can invite specific friends to watch with me.

#### Acceptance Criteria

1. WHEN the Host selects "Create Room", THE Room_Manager SHALL generate a unique 6-character alphanumeric Room_Code.
2. WHEN the room record is successfully created, THE Room_Manager SHALL store room metadata (room_code, host_id, status, created_at) in the Supabase `rooms` table.
3. WHEN the room record is successfully created, THE App SHALL display the Room_Code to the Host so they can share it with friends.
4. IF the Room_Code already exists in the `rooms` table, THEN THE Room_Manager SHALL generate a new Room_Code and retry insertion up to 5 times before returning an error.
5. IF room creation fails after all retry attempts, THEN THE App SHALL display an error message to the Host indicating that room creation failed and they should try again.
6. WHEN a room is created, THE Room_Manager SHALL set the room status to "waiting" in the `rooms` table.
7. WHEN the Host starts playback, THE Room_Manager SHALL update the room status to "active" in the `rooms` table.

---

### Requirement 3: Room Joining

**User Story:** As a Participant, I want to join a room by entering a code, so that I can watch a video stream with the Host.

#### Acceptance Criteria

1. WHEN a Participant submits a Room_Code, THE Room_Manager SHALL first validate that the Room_Code consists of 6 alphanumeric characters; IF the format is invalid, THE App SHALL display a "Invalid room code format" error without querying the database.
2. WHEN a Participant submits a validly formatted Room_Code, THE Room_Manager SHALL validate that a room with that Room_Code exists in the `rooms` table.
3. IF the Room_Code does not match any existing room, THEN THE App SHALL display a "Room not found" error message.
4. IF the room has status "ended" or "expired", THEN THE App SHALL display a "This room is no longer active" error message distinct from the "Room not found" message.
5. IF the room already has 2 Participants in addition to the Host (3 users total), THEN THE App SHALL display a "Room is full" error message.
6. WHEN all validations succeed, THE Room_Manager SHALL insert a participant record into the `participants` table and THE App SHALL display a success indication to the Participant.
7. THE Room_Manager SHALL enforce the maximum room capacity of 3 users (1 Host + 2 Participants) at all times.

---

### Requirement 4: Local Video File Selection

**User Story:** As a Host, I want to select a local video file from my device, so that I can stream it to participants without uploading it to any server.

#### Acceptance Criteria

1. WHEN the Host selects "Pick Video", THE Media_Picker SHALL open the device file picker restricted to displaying only MP4 video files.
2. WHEN the Host selects a file, THE Media_Picker SHALL validate that the file has an `.mp4` extension; IF the file extension is not `.mp4`, THE App SHALL display an "Unsupported file format. Please select an MP4 file." error message.
3. WHEN the Host selects a file with a valid `.mp4` extension, THE Media_Picker SHALL validate that the file size is between 1 MB and 10 GB; IF the file is smaller than 1 MB or larger than 10 GB, THE App SHALL display a "File size out of supported range (1 MB – 10 GB)." error message.
4. WHEN the Host selects a file that passes both the extension and size validations, THE Media_Picker SHALL return the local file path to the App for stream preparation.
5. IF the Host dismisses the file picker without selecting a file, THEN THE App SHALL remain on the video selection screen without displaying an error.
6. IF a valid video file has not been selected, THEN THE App SHALL not begin streaming preparation.

---

### Requirement 5: WebRTC Signaling

**User Story:** As a user, I want the app to establish a peer-to-peer connection automatically, so that streaming can begin without manual network configuration.

#### Acceptance Criteria

1. WHEN a Participant joins a room, THE Signaling_Service SHALL notify the Host via a Supabase realtime subscription.
2. WHEN the Host receives a join notification, THE WebRTC_Engine SHALL create an RTCPeerConnection and generate an SDP offer for that Participant.
3. WHEN an SDP offer is generated, THE Signaling_Service SHALL publish the offer to the `signals` table with signal_type "offer"; IF publishing fails, THE WebRTC_Engine SHALL allow the connection attempt to fail and THE App SHALL display a connection error to the Host.
4. WHEN the Participant receives an SDP offer, THE WebRTC_Engine SHALL generate an SDP answer.
5. WHEN an SDP answer is generated, THE Signaling_Service SHALL publish it to the `signals` table with signal_type "answer"; IF answer generation or publishing fails, THE WebRTC_Engine SHALL allow the connection attempt to fail after the 5-second negotiation timeout.
6. WHEN the Host receives an SDP answer, THE WebRTC_Engine SHALL set the remote description on the corresponding Peer_Connection.
7. WHEN either peer generates an ICE_Candidate, THE Signaling_Service SHALL publish it to the `signals` table with signal_type "ice_candidate".
8. WHEN either peer receives an ICE_Candidate, THE WebRTC_Engine SHALL add it to the corresponding Peer_Connection.
9. THE WebRTC_Engine SHALL complete the full SDP exchange and ICE negotiation, measured from the moment the Participant joins until the Peer_Connection ICE connection state reaches "connected" or "completed", within 5 seconds on a loopback or same-host network.

---

### Requirement 6: Video Streaming via WebRTC

**User Story:** As a Participant, I want to receive the Host's video stream in real time, so that I can watch the same content as the Host.

#### Acceptance Criteria

1. WHEN the Host initiates streaming, THE WebRTC_Engine SHALL capture the selected local video file as a MediaStream and add it to all active Peer_Connections.
2. WHEN a Participant's Peer_Connection reaches the "connected" state, THE WebRTC_Engine SHALL deliver the Host's MediaStream to the Participant's video renderer.
3. WHILE a Participant is receiving the stream, THE WebRTC_Engine SHALL maintain video playback such that any single continuous interruption does not exceed 500 milliseconds without requiring the video file to be uploaded to any server.
4. WHEN the Peer_Connection state changes to "disconnected" or "failed", THE App SHALL display a reconnection indicator to the affected Participant; WHEN the Peer_Connection returns to the "connected" state, THE App SHALL dismiss the reconnection indicator.
5. IF the Peer_Connection reaches the "failed" state, THEN THE WebRTC_Engine SHALL attempt ICE restart, retrying up to 3 times at intervals of no more than 5 seconds each.
6. IF all ICE restart attempts are exhausted without restoring the "connected" state, THEN THE App SHALL display a permanent connection failure message to the Participant and halt further reconnection attempts.

---

### Requirement 7: Playback Synchronization

**User Story:** As a Host, I want my play, pause, and seek actions to be reflected on all participants' screens, so that everyone watches in sync.

#### Acceptance Criteria

1. WHEN a Peer_Connection is established between the Host and a Participant, THE WebRTC_Engine SHALL open a Sync_Channel (RTCDataChannel labeled "sync") on that connection.
2. WHEN the Host plays the video, THE Playback_Controller SHALL send a `{"type":"play","position":<seconds>}` message via the Sync_Channel to all Participants.
3. WHEN the Host pauses the video, THE Playback_Controller SHALL send a `{"type":"pause","position":<seconds>}` message via the Sync_Channel to all Participants.
4. WHEN the Host seeks to a new position, THE Playback_Controller SHALL send a `{"type":"seek","position":<seconds>}` message via the Sync_Channel to all Participants.
5. WHEN a Participant receives a sync message, THE Playback_Controller SHALL apply the corresponding play, pause, or seek action within 1 second of receiving the message.
6. WHILE the Sync_Channel is open, THE Playback_Controller SHALL disable manual play, pause, and seek controls on Participant devices; WHEN the Sync_Channel closes, THE Playback_Controller SHALL re-enable those controls.
7. WHEN a Participant receives a sync message while the video is in a buffering state, THE Playback_Controller SHALL apply the last-received sync message once buffering completes, discarding any earlier queued messages of the same type.
8. IF the Sync_Channel send operation fails for any Participant, THEN THE App SHALL log the failure and continue sending sync messages to the remaining connected Participants.

---

### Requirement 8: Real-Time Chat

**User Story:** As a user, I want to send and receive text messages during a watch session, so that I can react and communicate with others without leaving the app.

#### Acceptance Criteria

1. THE WebRTC_Engine SHALL establish a Chat_Channel (RTCDataChannel) between the Host and each Participant upon successful Peer_Connection.
2. WHEN a user sends a chat message, THE Chat_Channel SHALL transmit the message to all connected peers within 500 milliseconds.
3. WHEN a user receives a chat message, THE App SHALL display the sender's identifier and message text in the chat panel in chronological order.
4. THE App SHALL support chat messages up to 500 characters in length; IF a user attempts to send a message exceeding 500 characters, THE App SHALL reject the send action and display an error indicating the message is too long.
5. IF the Chat_Channel is not yet open at the time a user attempts to send a message, THEN THE App SHALL disable the chat send button and display a "Connecting…" status indicator.
6. IF the Chat_Channel closes after it was previously open, THEN THE App SHALL disable the chat send button and display a "Chat disconnected" status indicator until the channel is re-established.

---

### Requirement 9: User Departure and Room Cleanup

**User Story:** As a user, I want the session to handle disconnections gracefully, so that remaining users are informed and the room state stays consistent.

#### Acceptance Criteria

1. WHEN a Participant leaves the room, THE Room_Manager SHALL remove the Participant's record from the `participants` table and close the corresponding Peer_Connection; IF either operation fails, THE Room_Manager SHALL leave both the record and the connection in their current state unchanged.
2. WHEN a Participant leaves, THE App SHALL notify remaining users in the chat panel with a system message indicating the Participant has left.
3. WHEN the Host leaves the room, THE Room_Manager SHALL update the room status to "ended" in the `rooms` table.
4. WHEN a Participant's Peer_Connection drops unexpectedly, IF the connection is not restored within 30 seconds, THEN THE App SHALL treat the disconnection as a departure and notify remaining users; IF the connection is restored within 30 seconds, THE App SHALL resume the session without treating it as a departure.
5. WHEN a room's status is set to "ended" or the room's created_at timestamp is older than 24 hours, THE Room_Manager SHALL mark the room as expired, making it ineligible for new joins.
6. WHEN the Host leaves the room, THE App SHALL close all Peer_Connections and notify all Participants that the session has ended.

---

### Requirement 10: Security and Privacy

**User Story:** As a user, I want my video content and communications to remain private, so that only invited participants can access my stream.

#### Acceptance Criteria

1. THE WebRTC_Engine SHALL use DTLS and SRTP to encrypt all media and data transmitted over Peer_Connections.
2. IF a user attempts to join a room that has status "ended", "expired", or a created_at timestamp older than 24 hours, THEN THE Room_Manager SHALL reject the join attempt with an appropriate error response.
3. WHERE the Host exercises the kick option, THE Room_Manager SHALL close the corresponding Peer_Connection and remove the Participant record from the `participants` table.
4. IF a kicked user attempts to rejoin the same room using the same Room_Code, THEN THE Room_Manager SHALL reject the join attempt and THE App SHALL display a "You have been removed from this room" error message.
5. IF a Peer_Connection cannot be established due to negotiation failure, THEN THE App SHALL perform no video transmission and SHALL NOT upload any video file data to any server.
6. WHEN WebRTC is available and operational, THE App SHALL transmit video content exclusively via WebRTC Peer_Connections and SHALL NOT upload video file data to any server.
7. THE Signaling_Service SHALL validate that signal payloads in the `signals` table originate from a user who is a recorded participant of the corresponding room before relaying them; IF the validation fails, THE Signaling_Service SHALL drop the signal and not relay it.
