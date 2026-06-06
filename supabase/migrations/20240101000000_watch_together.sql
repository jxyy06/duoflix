-- =============================================================================
-- Watch Together: rooms and participants tables with Row-Level Security
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. rooms table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS rooms (
  room_code   TEXT        PRIMARY KEY,                      -- 6-char alphanumeric
  host_id     UUID        NOT NULL,
  status      TEXT        NOT NULL DEFAULT 'waiting'
                          CHECK (status IN ('waiting', 'active', 'ended', 'expired')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- 2. participants table
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS participants (
  id             UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  room_code      TEXT        NOT NULL REFERENCES rooms(room_code) ON DELETE CASCADE,
  participant_id UUID        NOT NULL,
  joined_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  is_kicked      BOOLEAN     NOT NULL DEFAULT false,
  UNIQUE (room_code, participant_id)
);

-- ---------------------------------------------------------------------------
-- 3. Enable Row-Level Security
-- ---------------------------------------------------------------------------
ALTER TABLE rooms        ENABLE ROW LEVEL SECURITY;
ALTER TABLE participants ENABLE ROW LEVEL SECURITY;

-- ---------------------------------------------------------------------------
-- 4. RLS policies — rooms
-- ---------------------------------------------------------------------------

-- Any authenticated user can read all rooms (needed to validate a room code
-- before joining).
CREATE POLICY "rooms_select_authenticated"
  ON rooms
  FOR SELECT
  TO authenticated
  USING (true);

-- Only the host of a room can update it (e.g. changing status).
CREATE POLICY "rooms_update_host_only"
  ON rooms
  FOR UPDATE
  TO authenticated
  USING     (host_id = auth.uid())
  WITH CHECK (host_id = auth.uid());

-- Only the host can delete a room row (optional safety net).
CREATE POLICY "rooms_delete_host_only"
  ON rooms
  FOR DELETE
  TO authenticated
  USING (host_id = auth.uid());

-- A host can insert their own room record.
CREATE POLICY "rooms_insert_host"
  ON rooms
  FOR INSERT
  TO authenticated
  WITH CHECK (host_id = auth.uid());

-- ---------------------------------------------------------------------------
-- 5. RLS policies — participants
-- ---------------------------------------------------------------------------

-- Any authenticated user can read participant rows (needed so the host can
-- count current participants before accepting a new join).
CREATE POLICY "participants_select_authenticated"
  ON participants
  FOR SELECT
  TO authenticated
  USING (true);

-- A user can only insert a participant row for themselves.
CREATE POLICY "participants_insert_own"
  ON participants
  FOR INSERT
  TO authenticated
  WITH CHECK (participant_id = auth.uid());

-- Only the host of the room can delete participant rows (kick or cleanup).
-- The host's ID is resolved by joining back to the rooms table.
CREATE POLICY "participants_delete_host_only"
  ON participants
  FOR DELETE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM   rooms r
      WHERE  r.room_code = participants.room_code
        AND  r.host_id   = auth.uid()
    )
  );

-- Only the host of the room can update participant rows (i.e. set is_kicked).
CREATE POLICY "participants_update_host_only"
  ON participants
  FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM   rooms r
      WHERE  r.room_code = participants.room_code
        AND  r.host_id   = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM   rooms r
      WHERE  r.room_code = participants.room_code
        AND  r.host_id   = auth.uid()
    )
  );

-- ---------------------------------------------------------------------------
-- 6. Indexes for common query patterns
-- ---------------------------------------------------------------------------

-- Look up all participants in a room quickly (capacity check, participant list).
CREATE INDEX IF NOT EXISTS idx_participants_room_code
  ON participants (room_code);

-- Look up a specific participant in a room quickly (kick check, rejoin guard).
CREATE INDEX IF NOT EXISTS idx_participants_room_participant
  ON participants (room_code, participant_id);

-- Look up rooms by host (host management queries).
CREATE INDEX IF NOT EXISTS idx_rooms_host_id
  ON rooms (host_id);
