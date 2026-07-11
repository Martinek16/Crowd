-- Add raw telemetry channels per beat to beta_beat_events (v1.2.5).
-- conf_raw — native PLL tempo confidence BEFORE BeatClock fusion
--            (bpm_conf has a 0.85 floor when locked → constant 0.850).
-- bass_raw — unclamped bass band (60–250 Hz); bass clamps at 1.0 and
--            saturates at loud venues → constant 1.000. Can exceed 1.0.
-- Run in Supabase SQL Editor after deploying the 1.2.5 build.

ALTER TABLE beta_beat_events
  ADD COLUMN IF NOT EXISTS conf_raw real[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS bass_raw real[] NOT NULL DEFAULT '{}';
