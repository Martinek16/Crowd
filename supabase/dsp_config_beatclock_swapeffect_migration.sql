-- Add BeatClock and SwapEffect columns to dsp_version_config.
-- Run once. Idempotent (IF NOT EXISTS / OR REPLACE).
--
-- New columns mirror DspParams in lib/core/dsp_params.dart:
--   bc_miss_locked      — misses before locked→drifting   (BeatClock._missLockedToDrifting)
--   bc_confirm_drifting — confirms before drifting→locked (BeatClock._confirmDriftingToLocked)
--   bc_onset_thresh_locked — OSF gate while locked        (BeatClock._onsetThreshLocked)
--   se_freeze_escape_ms — ms until frozen UI self-unlocks (SwapEffect._freezeEscapeMs)

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS bc_miss_locked          integer,        -- default 8  (v1.0.7)
  ADD COLUMN IF NOT EXISTS bc_confirm_drifting     integer,        -- default 4
  ADD COLUMN IF NOT EXISTS bc_onset_thresh_locked  numeric(5,3),   -- default 0.50
  ADD COLUMN IF NOT EXISTS se_freeze_escape_ms     integer;        -- default 1200 ms

-- Rebuild view to expose new columns.
-- Must DROP first — CREATE OR REPLACE cannot reorder existing columns.
DROP VIEW IF EXISTS version_config_quality;
CREATE VIEW version_config_quality AS
SELECT
  c.app_version,
  c.first_seen_at,
  c.notes,

  -- AdaptiveBeatThreshold
  c.thresh_base,
  c.thresh_nudge,
  c.thresh_min,
  c.thresh_max,
  c.thresh_bad_max_pct,
  c.thresh_bad_min_pct,
  c.thresh_window_n,

  -- BeatDetector
  c.bpm_range_min,
  c.bpm_range_max,
  c.bpm_smoothing,
  c.bpm_decay_default,
  c.bpm_max_missed,
  c.phase_snap_win,
  c.phase_correction,

  -- BeatClock
  c.bc_miss_locked,
  c.bc_confirm_drifting,
  c.bc_onset_thresh_locked,

  -- SwapEffect
  c.se_freeze_escape_ms,

  -- Session aggregate stats
  count(s.session_id)                                           AS session_count,
  round(avg(s.duration_s))                                      AS avg_duration_s,
  count(s.session_id) FILTER (WHERE s.duration_s > 300)         AS long_sessions,

  round(avg(
    (SELECT
       CASE
         WHEN ((e->>'good')::int + (e->>'bad')::int) > 0
         THEN (e->>'good')::float / ((e->>'good')::int + (e->>'bad')::int)
         ELSE NULL
       END
     FROM jsonb_array_elements(s.events) e
     WHERE e->>'e' = 'beat_sample'
     ORDER BY (e->>'t')::bigint DESC
     LIMIT 1)
  )::numeric, 3)                                                AS avg_good_beat_ratio,

  round(avg(
    (SELECT (e->>'avg_conf')::numeric
     FROM jsonb_array_elements(s.events) e
     WHERE e->>'e' = 'beat_sample'
     ORDER BY (e->>'t')::bigint DESC
     LIMIT 1)
  )::numeric, 3)                                                AS avg_bpm_conf,

  count(s.session_id) FILTER (WHERE s.venue_profile = 'quiet')    AS venues_quiet,
  count(s.session_id) FILTER (WHERE s.venue_profile = 'moderate') AS venues_moderate,
  count(s.session_id) FILTER (WHERE s.venue_profile = 'loud')     AS venues_loud

FROM dsp_version_config c
LEFT JOIN app_sessions s ON s.app_version = c.app_version
GROUP BY
  c.app_version, c.first_seen_at, c.notes,
  c.thresh_base, c.thresh_nudge, c.thresh_min, c.thresh_max,
  c.thresh_bad_max_pct, c.thresh_bad_min_pct, c.thresh_window_n,
  c.bpm_range_min, c.bpm_range_max, c.bpm_smoothing, c.bpm_decay_default,
  c.bpm_max_missed, c.phase_snap_win, c.phase_correction,
  c.bc_miss_locked, c.bc_confirm_drifting, c.bc_onset_thresh_locked,
  c.se_freeze_escape_ms
ORDER BY c.first_seen_at DESC;
