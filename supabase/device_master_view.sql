-- ═══════════════════════════════════════════════════════════════════════════
-- Crowd — Device master view
-- Vse podatke za posamezno napravo na enem mestu.
-- Run in: Supabase Dashboard → SQL Editor
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. Master view: ena vrstica na sejo, vse info vključno z napravo ───────
CREATE OR REPLACE VIEW device_session_overview AS
SELECT
  -- Naprava
  bt.device_id,
  bt.platform,
  bt.device_model,
  bt.manufacturer,
  bt.os_version,
  bt.device_grade                           AS tester_grade,
  bt.cpu_score                              AS tester_cpu_score,
  bt.app_version                            AS tester_app_version,
  bt.opted_in_at,

  -- Seja
  s.session_id,
  s.role,
  s.effect_style,
  s.palette,
  s.started_at,
  s.ended_at,
  s.duration_s,
  s.peak_members,
  s.venue_profile,
  s.has_native_dsp,
  s.event_code,

  -- DSP telemetrija (obstaja?)
  CASE WHEN d.session_id IS NOT NULL THEN true ELSE false END AS has_dsp_log,
  array_length(d.t_s, 1)                    AS dsp_snapshots,

  -- Beat events (obstajajo?)
  CASE WHEN b.session_id IS NOT NULL THEN true ELSE false END AS has_beat_events,
  array_length(b.t_s, 1)                    AS beat_count,

  -- Rating
  r.rating,
  r.comment                                 AS rating_comment,

  -- Event timeline (obstaja?)
  jsonb_array_length(COALESCE(s.events, '[]'::jsonb)) AS event_count,
  s.events

FROM app_sessions s
LEFT JOIN beta_testers       bt ON bt.device_id = s.device_id
LEFT JOIN beta_dsp_log       d  ON d.session_id = s.session_id
LEFT JOIN beta_beat_events   b  ON b.session_id = s.session_id
LEFT JOIN beta_session_ratings r ON r.session_id = s.session_id
ORDER BY s.started_at DESC;

-- ── 2. Device summary: ena vrstica na napravo, agregirani stats ───────────
CREATE OR REPLACE VIEW device_summary AS
SELECT
  bt.device_id,
  bt.device_model,
  bt.manufacturer,
  bt.platform,
  bt.os_version,
  bt.device_grade,
  bt.cpu_score,
  bt.app_version,
  bt.opted_in_at,
  count(s.session_id)                       AS total_sessions,
  count(s.session_id) FILTER (WHERE s.ended_at IS NOT NULL) AS completed_sessions,
  sum(s.duration_s)                         AS total_usage_s,
  avg(s.duration_s)                         AS avg_session_s,
  max(s.started_at)                         AS last_seen,
  array_agg(DISTINCT s.role)                AS roles_used,
  array_agg(DISTINCT s.effect_style)        AS effects_used,
  array_agg(DISTINCT s.venue_profile)
    FILTER (WHERE s.venue_profile IS NOT NULL) AS venues,
  avg(r.rating)                             AS avg_rating,
  count(r.rating)                           AS rating_count
FROM beta_testers bt
LEFT JOIN app_sessions s        ON s.device_id = bt.device_id
LEFT JOIN beta_session_ratings r ON r.session_id = s.session_id
GROUP BY bt.device_id, bt.device_model, bt.manufacturer, bt.platform,
         bt.os_version, bt.device_grade, bt.cpu_score, bt.app_version, bt.opted_in_at;

-- ── 3. Feedback z device info ──────────────────────────────────────────────
CREATE OR REPLACE VIEW feedback_with_device AS
SELECT
  f.id,
  f.created_at,
  f.message,
  f.category,
  f.app_version,
  f.platform,
  bt.device_model,
  bt.manufacturer,
  bt.os_version,
  bt.device_grade,
  s.role,
  s.effect_style,
  s.duration_s
FROM feedback f
LEFT JOIN beta_testers bt ON bt.device_id = f.device_id
LEFT JOIN app_sessions s  ON s.session_id = f.session_id
ORDER BY f.created_at DESC;

-- ── 4. Preveri rezultat ────────────────────────────────────────────────────
SELECT device_id, device_model, total_sessions, completed_sessions,
       total_usage_s, avg_rating, last_seen
FROM device_summary;
