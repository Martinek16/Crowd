-- ═══════════════════════════════════════════════════════════════════════════
-- Crowd — Session music fingerprint + rendering performance
-- Run once in Supabase → SQL Editor → Run
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. New columns on app_sessions ────────────────────────────────────────
ALTER TABLE app_sessions
  ADD COLUMN IF NOT EXISTS bass_ratio      float,   -- avg(band0+band1) / avg(sum_bands)
  ADD COLUMN IF NOT EXISTS tempo_stability float,   -- stddev(bpm) over session (higher = unstable)
  ADD COLUMN IF NOT EXISTS osf_variance    float,   -- stddev(osf_avg) over session (higher = percussive)
  ADD COLUMN IF NOT EXISTS centroid_avg    float,   -- avg spectral centroid (higher = brighter)
  ADD COLUMN IF NOT EXISTS dynamic_range   float,   -- max(rms) - min(rms) (EDM vs live band)
  ADD COLUMN IF NOT EXISTS frame_p95_ms    float,   -- 95th pct render frame time in ms
  ADD COLUMN IF NOT EXISTS frame_drop_pct  float;   -- % of frames > 33ms (drops at 30fps)

-- ── 2. Fingerprint computation function ───────────────────────────────────
-- Reads the column-oriented beta_dsp_log row for a session and computes
-- session-level music characteristics, then writes them back to app_sessions.
CREATE OR REPLACE FUNCTION compute_session_fingerprint(p_session_id text)
RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  v_tempo_stability  float;
  v_osf_variance     float;
  v_centroid_avg     float;
  v_dynamic_range    float;
  v_bass_ratio       float;
BEGIN
  SELECT
    STDDEV_POP(bpm_val)    FILTER (WHERE bpm_val > 0),
    STDDEV_POP(osf_val),
    AVG(centroid_val),
    MAX(rms_val) - MIN(rms_val),
    -- bass_ratio: fraction of total spectral energy in low bands (band0 + band1)
    AVG(b0 + b1) / NULLIF(AVG(b0 + b1 + b2 + b3 + b4 + b5), 0)
  INTO
    v_tempo_stability, v_osf_variance, v_centroid_avg, v_dynamic_range, v_bass_ratio
  FROM (
    SELECT
      -- Arrays are 1-indexed in PostgreSQL; jsonb is 0-indexed → use (i-1) for bands
      bpm[i]                           AS bpm_val,
      osf[i]                           AS osf_val,
      COALESCE(centroid[i], 0)         AS centroid_val,
      rms[i]                           AS rms_val,
      ((bands->((i-1)))->0)::float     AS b0,
      ((bands->((i-1)))->1)::float     AS b1,
      ((bands->((i-1)))->2)::float     AS b2,
      ((bands->((i-1)))->3)::float     AS b3,
      ((bands->((i-1)))->4)::float     AS b4,
      ((bands->((i-1)))->5)::float     AS b5
    FROM beta_dsp_log,
         generate_series(1, array_length(bpm, 1)) AS i
    WHERE session_id = p_session_id
      AND bpm IS NOT NULL
      AND array_length(bpm, 1) > 0
      AND jsonb_array_length(bands) > 0
  ) sub;

  UPDATE app_sessions
  SET
    bass_ratio      = ROUND(v_bass_ratio::numeric,      4),
    tempo_stability = ROUND(v_tempo_stability::numeric,  3),
    osf_variance    = ROUND(v_osf_variance::numeric,     4),
    centroid_avg    = ROUND(v_centroid_avg::numeric,     4),
    dynamic_range   = ROUND(v_dynamic_range::numeric,    4)
  WHERE session_id = p_session_id;
END;
$$;

-- ── 3. Trigger: auto-compute fingerprint after DSP batch is upserted ──────
CREATE OR REPLACE FUNCTION trg_compute_fingerprint()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  PERFORM compute_session_fingerprint(NEW.session_id);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS after_dsp_upsert ON beta_dsp_log;
CREATE TRIGGER after_dsp_upsert
  AFTER INSERT OR UPDATE ON beta_dsp_log
  FOR EACH ROW EXECUTE FUNCTION trg_compute_fingerprint();

-- ── 4. Back-fill existing sessions (safe to run repeatedly) ───────────────
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT DISTINCT d.session_id
    FROM beta_dsp_log d
    JOIN app_sessions s ON s.session_id = d.session_id
    WHERE s.bass_ratio IS NULL
      AND array_length(d.bpm, 1) > 0
  LOOP
    PERFORM compute_session_fingerprint(r.session_id);
  END LOOP;
END;
$$;

-- ── 5. Verify ──────────────────────────────────────────────────────────────
SELECT
  session_id,
  ROUND(bass_ratio::numeric, 3)      AS bass_ratio,
  ROUND(tempo_stability::numeric, 2) AS bpm_stddev,
  ROUND(osf_variance::numeric, 3)    AS osf_stddev,
  ROUND(centroid_avg::numeric, 3)    AS centroid,
  ROUND(dynamic_range::numeric, 3)   AS dyn_range,
  frame_p95_ms,
  frame_drop_pct
FROM app_sessions
WHERE bass_ratio IS NOT NULL
ORDER BY started_at DESC
LIMIT 20;
