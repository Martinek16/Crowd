-- ═══════════════════════════════════════════════════════════════════════════
-- Crowd — Full cleanup + migration
-- Paste this ONCE in Supabase → SQL Editor → Run
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. Allow DELETE on app_sessions ───────────────────────────────────────
DROP POLICY IF EXISTS "app delete sessions" ON app_sessions;
CREATE POLICY "app delete sessions"
  ON app_sessions FOR DELETE TO anon USING (true);

-- ── 2. Delete orphaned sessions (no ended_at, no useful data) ─────────────
-- Keep: sessions with ended_at OR sessions that have a rating
DELETE FROM app_sessions
WHERE ended_at IS NULL
  AND session_id NOT IN (
    SELECT session_id FROM beta_session_ratings WHERE session_id IS NOT NULL
  );

-- ── 3. Add events timeline column to app_sessions ─────────────────────────
ALTER TABLE app_sessions
  ADD COLUMN IF NOT EXISTS events jsonb DEFAULT '[]'::jsonb;

CREATE INDEX IF NOT EXISTS idx_app_sessions_events
  ON app_sessions USING GIN (events);

-- ── 4. Recreate beta_beat_events (column-oriented, 1 row per session) ─────
DROP TABLE IF EXISTS beta_beat_events CASCADE;

CREATE TABLE beta_beat_events (
  session_id  text        PRIMARY KEY,
  created_at  timestamptz NOT NULL DEFAULT now(),
  t_s         float[]     NOT NULL DEFAULT '{}',
  osf         float[]     NOT NULL DEFAULT '{}',
  bpm_conf    float[]     NOT NULL DEFAULT '{}',
  bpm         float[]     NOT NULL DEFAULT '{}',
  bass        float[]     NOT NULL DEFAULT '{}',
  treble      float[]     NOT NULL DEFAULT '{}',
  bands       jsonb       NOT NULL DEFAULT '[]'
);

ALTER TABLE beta_beat_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "app insert beat_events" ON beta_beat_events;
CREATE POLICY "app insert beat_events"
  ON beta_beat_events FOR INSERT TO anon WITH CHECK (true);

DROP POLICY IF EXISTS "app update beat_events" ON beta_beat_events;
CREATE POLICY "app update beat_events"
  ON beta_beat_events FOR UPDATE TO anon USING (true);

DROP POLICY IF EXISTS "app select beat_events" ON beta_beat_events;
CREATE POLICY "app select beat_events"
  ON beta_beat_events FOR SELECT TO anon USING (true);

-- ── 5. View: unnest beat events za analizo ─────────────────────────────────
CREATE OR REPLACE VIEW beta_beat_events_expanded AS
SELECT
  b.session_id,
  u.idx - 1                AS beat_idx,
  u.t_s_val,
  u.osf_val,
  u.bpm_conf_val,
  u.bpm_val,
  u.bass_val,
  u.treble_val,
  b.bands -> (u.idx - 1)::int AS bands_val
FROM beta_beat_events b,
     LATERAL unnest(b.t_s, b.osf, b.bpm_conf, b.bpm, b.bass, b.treble)
       WITH ORDINALITY AS u(t_s_val, osf_val, bpm_conf_val, bpm_val, bass_val, treble_val, idx);

-- ── 6. View: session event timeline za grafe ──────────────────────────────
CREATE OR REPLACE VIEW session_event_timeline AS
SELECT
  s.session_id,
  s.role,
  s.effect_style,
  s.palette,
  s.started_at,
  s.ended_at,
  s.duration_s,
  s.peak_members,
  (s.started_at + ((e->>'t')::bigint * INTERVAL '1 millisecond')) AS event_at,
  (e->>'t')::bigint  AS t_ms,
  e->>'e'            AS event_type,
  e->>'from'         AS from_value,
  e->>'to'           AS to_value,
  e->>'avg_bpm'      AS avg_bpm,
  (e->>'beats')::int AS beats,
  e->>'tag'          AS error_tag,
  e->>'msg'          AS error_msg,
  e                  AS raw_event
FROM app_sessions s,
     jsonb_array_elements(s.events) AS e
WHERE s.events IS NOT NULL
  AND jsonb_array_length(s.events) > 0;

-- ── 7. Preveri rezultat ────────────────────────────────────────────────────
SELECT 'app_sessions' AS tbl, count(*) FROM app_sessions
UNION ALL
SELECT 'beta_dsp_log', count(*) FROM beta_dsp_log
UNION ALL
SELECT 'beta_beat_events', count(*) FROM beta_beat_events
UNION ALL
SELECT 'beta_session_ratings', count(*) FROM beta_session_ratings
UNION ALL
SELECT 'feedback', count(*) FROM feedback
UNION ALL
SELECT 'beta_testers', count(*) FROM beta_testers;
