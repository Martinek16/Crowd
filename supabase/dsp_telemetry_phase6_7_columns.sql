-- Phase 6/7 telemetry columns for beta_dsp_log.
-- Run in Supabase SQL Editor after deploying the app build that sends these fields.
--
-- Phase 6: pipeline watchdog
--   pipeline_susp_pct  : fraction of 2s windows where the audio pipeline looked stuck (0..1)
--   soft_resets        : count of watchdog-triggered soft resets per 2s window (integer)
--   plugin_frozen_pct  : fraction of 2s windows where the native DSP plugin was unresponsive (0..1)
--
-- Phase 7: visual-boredom rotation hints
--   boredom_force_events : count of forced effect rotations (hard) per 2s window
--   boredom_soft_events  : count of soft rotation hints per 2s window

ALTER TABLE beta_dsp_log
  ADD COLUMN IF NOT EXISTS pipeline_susp_pct    real[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS soft_resets          integer[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS plugin_frozen_pct    real[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS boredom_force_events integer[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS boredom_soft_events  integer[] NOT NULL DEFAULT '{}';

-- latency_ms: per-window network round-trip estimate (client role only; 0 for solo/host).
-- Safe to run even if it already exists — IF NOT EXISTS guards against duplicates.
ALTER TABLE beta_dsp_log
  ADD COLUMN IF NOT EXISTS latency_ms integer[] NOT NULL DEFAULT '{}';
