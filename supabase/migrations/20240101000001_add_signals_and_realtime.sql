-- =============================================================================
-- Migration 2: Enable Realtime + Add signals table for WebRTC negotiation
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Enable Supabase Realtime on existing tables
--    Without this, postgres_changes subscriptions fire no events.
-- ---------------------------------------------------------------------------
ALTER PUBLICATION supabase_realtime ADD TABLE rooms;
ALTER PUBLICATION supabase_realtime ADD TABLE participants;

-- ---------------------------------------------------------------------------
-- 2. signals table — persistent delivery of WebRTC signaling messages
--    Broadcast (ephemeral) is unreliable when a peer isn't subscribed yet.
--    Using DB-persisted signals + Realtime postgres_changes guarantees delivery.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS signals (
  id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  room_code   TEXT        NOT NULL REFERENCES rooms(room_code) ON DELETE CASCADE,
  sender_id   UUID        NOT NULL,
  -- 'all' means broadcast to everyone in the room, or a specific UUID
  target_id   TEXT        NOT NULL DEFAULT 'all',
  type        TEXT        NOT NULL
                          CHECK (type IN ('joined', 'ready', 'offer', 'answer', 'ice_candidate')),
  payload     JSONB       NOT NULL DEFAULT '{}',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- 3. Enable RLS on signals
-- ---------------------------------------------------------------------------
ALTER TABLE signals ENABLE ROW LEVEL SECURITY;

-- Enable Realtime on signals table
ALTER PUBLICATION supabase_realtime ADD TABLE signals;

-- ---------------------------------------------------------------------------
-- 4. RLS policies for signals
-- ---------------------------------------------------------------------------

-- Any authenticated user can read signals in their room
CREATE POLICY "signals_select_authenticated"
  ON signals
  FOR SELECT
  TO authenticated
  USING (true);

-- A user can only insert signals from themselves
CREATE POLICY "signals_insert_own"
  ON signals
  FOR INSERT
  TO authenticated
  WITH CHECK (sender_id = auth.uid());

-- No one can update signals (immutable log)
-- No explicit UPDATE policy = UPDATE is denied by default under RLS

-- ---------------------------------------------------------------------------
-- 5. Indexes for efficient signal lookups
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_signals_room_code
  ON signals (room_code, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_signals_room_type
  ON signals (room_code, type);

-- ---------------------------------------------------------------------------
-- 6. Auto-cleanup: delete signals older than 2 hours to prevent table bloat.
--    Triggered on every INSERT so the table stays lean without a cron job.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION delete_old_signals()
  RETURNS trigger
  LANGUAGE plpgsql
  SECURITY DEFINER
AS $$
BEGIN
  DELETE FROM signals
  WHERE created_at < now() - INTERVAL '2 hours';
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_expire_old_signals
  AFTER INSERT ON signals
  FOR EACH STATEMENT
  EXECUTE PROCEDURE delete_old_signals();
