-- Add musical-section time-series to beta_dsp_log + per-beat section tags.
-- Run in Supabase SQL Editor after deploying the app build that sends these fields.

ALTER TABLE beta_dsp_log
  ADD COLUMN IF NOT EXISTS steady_pct   real[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS buildup_pct  real[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS drop_pct     real[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS break_pct    real[] NOT NULL DEFAULT '{}';

ALTER TABLE beta_beat_events
  ADD COLUMN IF NOT EXISTS section text[] NOT NULL DEFAULT '{}';
