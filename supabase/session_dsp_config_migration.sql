-- dsp_version_config: DSP / audio-analysis parameter snapshot per app version.
--
-- Purpose: track exactly which parameter values were active in each app build.
-- One row per app_version — UPSERTed at session start (idempotent, no duplicates).
-- Sessions are linked via app_sessions.app_version → dsp_version_config.app_version,
-- so you can compare beat quality across versions from the webapp.
--
-- Venue calibration is per-session and already stored in:
--   • app_sessions.venue_profile
--   • app_sessions.events JSONB (venue_cal event: profile, noiseFloor, sensitivity)

create table if not exists dsp_version_config (
  -- ── Identity ───────────────────────────────────────────────────────────────
  app_version         text        primary key,  -- e.g. '1.4.2'
  first_seen_at       timestamptz default now(),
  notes               text,                     -- optional: what changed in this version

  -- ── AdaptiveBeatThreshold constants ────────────────────────────────────────
  thresh_base         numeric(5,3),   -- baseThreshold   (e.g. 0.45)
  thresh_nudge        numeric(5,3),   -- _nudgeStep      (0.03)
  thresh_min          numeric(5,3),   -- _minThreshold   (0.30)
  thresh_max          numeric(5,3),   -- _maxThreshold   (0.75)
  thresh_bad_max_pct  numeric(5,3),   -- _maxBadRatio    (0.35)
  thresh_bad_min_pct  numeric(5,3),   -- _minBadRatio    (0.08)
  thresh_window_n     integer,        -- _windowBeats    (20)

  -- ── BeatDetector constants ──────────────────────────────────────────────────
  bpm_range_min       numeric(6,1),   -- _minBpm          (84.0)
  bpm_range_max       numeric(6,1),   -- _maxBpm          (192.0)
  bpm_smoothing       numeric(5,3),   -- _bpmSmoothing    (0.80)
  bpm_decay_default   numeric(5,3),   -- _bpmDecayBase    (0.88) pre-calibration
  bpm_max_missed      integer,        -- _maxMissedBeats  (6)
  phase_snap_win      numeric(5,3),   -- _phaseSnapWindow (0.15)
  phase_correction    numeric(5,3)    -- _phaseCorrectionStrength (0.5)
);

-- RLS: read-only for webapp, write for app (anon key used by both)
alter table dsp_version_config enable row level security;

create policy "anon read dsp_version_config"
  on dsp_version_config for select
  using (true);

create policy "anon insert dsp_version_config"
  on dsp_version_config for insert
  with check (true);

create policy "anon update dsp_version_config"
  on dsp_version_config for update
  using (true);

-- ── Convenience view: version config joined with session quality summary ──────
-- Used by the webapp /config comparison page.
-- Shows per-version aggregate beat quality so you can compare e.g. v1.4.1 vs v1.4.2.
create or replace view version_config_quality as
select
  c.app_version,
  c.first_seen_at,
  c.notes,

  -- DSP constants
  c.thresh_base,
  c.thresh_nudge,
  c.thresh_min,
  c.thresh_max,
  c.thresh_bad_max_pct,
  c.thresh_bad_min_pct,
  c.thresh_window_n,
  c.bpm_range_min,
  c.bpm_range_max,
  c.bpm_smoothing,
  c.bpm_decay_default,
  c.bpm_max_missed,
  c.phase_snap_win,
  c.phase_correction,

  -- Session aggregate stats for this version
  count(s.session_id)                                       as session_count,
  round(avg(s.duration_s))                                  as avg_duration_s,
  count(s.session_id) filter (where s.duration_s > 300)     as long_sessions,

  -- Beat quality: average good-beat ratio across all sessions for this version
  -- Derived from beat_sample events in app_sessions.events JSONB
  round(avg(
    (select
       case
         when ((e->>'good')::int + (e->>'bad')::int) > 0
         then (e->>'good')::float / ((e->>'good')::int + (e->>'bad')::int)
         else null
       end
     from jsonb_array_elements(s.events) e
     where e->>'e' = 'beat_sample'
     order by (e->>'t')::bigint desc
     limit 1)
  )::numeric, 3)                                            as avg_good_beat_ratio,

  -- Average BPM confidence (last window per session, then averaged across sessions)
  round(avg(
    (select (e->>'avg_conf')::numeric
     from jsonb_array_elements(s.events) e
     where e->>'e' = 'beat_sample'
     order by (e->>'t')::bigint desc
     limit 1)
  )::numeric, 3)                                            as avg_bpm_conf,

  -- Venue breakdown
  count(s.session_id) filter (where s.venue_profile = 'quiet')    as venues_quiet,
  count(s.session_id) filter (where s.venue_profile = 'moderate') as venues_moderate,
  count(s.session_id) filter (where s.venue_profile = 'loud')     as venues_loud

from dsp_version_config c
left join app_sessions s on s.app_version = c.app_version
group by
  c.app_version, c.first_seen_at, c.notes,
  c.thresh_base, c.thresh_nudge, c.thresh_min, c.thresh_max,
  c.thresh_bad_max_pct, c.thresh_bad_min_pct, c.thresh_window_n,
  c.bpm_range_min, c.bpm_range_max, c.bpm_smoothing, c.bpm_decay_default,
  c.bpm_max_missed, c.phase_snap_win, c.phase_correction
order by c.first_seen_at desc;
