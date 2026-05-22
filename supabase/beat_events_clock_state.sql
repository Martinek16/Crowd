-- Add BeatClock state per beat to beta_beat_events (v1.0.5).
-- 'L' = locked, 'D' = drifting, 'S' = searching
-- Run in Supabase SQL Editor after deploying the 1.0.5 build.

ALTER TABLE beta_beat_events
  ADD COLUMN IF NOT EXISTS clk text[] NOT NULL DEFAULT '{}';
