-- Migration: dsp_config — remote config v2 (JSONB key-value overrides).
--
-- Motivation: dsp_version_config needs a SQL migration for every new
-- parameter (column-per-key); the 2026-06-22→07-10 incident (migration never
-- applied ⇒ 18 days of silent Dart defaults) showed how fragile that is.
-- v2 stores overrides as one JSONB blob: adding a key = editing a row.
--
-- Client behavior (v1.3.0+): fetches newest active row passing all gates,
-- clamps every value client-side, caches last-known-good in SharedPreferences.
-- Rollback = UPDATE dsp_config SET active=false WHERE id=...; (no build).
--
-- The legacy dsp_version_config path keeps working in parallel; v2 keys win
-- on conflict. Drop the legacy path only after v2 is validated in the field.

CREATE TABLE IF NOT EXISTS dsp_config (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  min_app_version TEXT,                       -- semver gate; NULL = all versions
  schema_version INT NOT NULL DEFAULT 1,      -- app ignores rows newer than it understands
  rollout_pct INT NOT NULL DEFAULT 100
    CHECK (rollout_pct BETWEEN 0 AND 100),    -- staged rollout (deterministic device hash)
  active BOOLEAN NOT NULL DEFAULT FALSE,      -- publish switch; old rows = audit log
  params JSONB NOT NULL,                      -- overrides only, e.g. {"hb_fold_min_frac": 0.4}
  note TEXT,                                  -- why this row exists (human audit trail)
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE dsp_config ENABLE ROW LEVEL SECURITY;

-- App reads with the anon key; only active rows are visible. Writes happen
-- exclusively through Supabase Studio / service role (no policy = denied).
DROP POLICY IF EXISTS "anon read active dsp_config" ON dsp_config;
CREATE POLICY "anon read active dsp_config"
  ON dsp_config FOR SELECT
  USING (active = TRUE);

-- Example usage (do not run now — reference only):
-- INSERT INTO dsp_config (min_app_version, rollout_pct, active, params, note)
-- VALUES ('1.3.0', 100, TRUE, '{"bd_snap_confirm_windows": 4}',
--         'test push: slower BPM snap debounce');
