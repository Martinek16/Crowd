-- dsp_version_config entry for v1.0.8
-- Beat detection & effect trigger overhaul (2026-05-19)
--
-- Key changes vs v1.0.7:
--   - isBeat confidence gate: 0.42 → 0.60
--   - isRhythmLocked: requires confidence ≥ 0.62 + 8 consecutive beats + ≤2 unconfirmed
--   - isBeatImminent: new signal, fires 40ms before predicted beat (phase anticipation)
--   - SwapEffect: countdown toggle (N-beat hold), no fallback when unlocked
--   - SwapIntervalBeats: adaptive (2/4/8/16 per BPM range)

INSERT INTO dsp_version_config (
  app_version,
  notes,

  -- BPM detection (unchanged from v1.0.7)
  bpm_range_min,
  bpm_range_max,
  bpm_smoothing,
  bpm_decay_default,
  bpm_max_missed,
  phase_snap_win,
  phase_correction,

  -- BeatClock / lock thresholds (NEW in v1.0.8)
  bc_miss_locked,          -- consecutive predicted beats required for lock (was implicit)
  bc_confirm_drifting,     -- not applicable (using _consecutiveLockedBeats >= 8)
  bc_onset_thresh_locked,  -- confidence gate for isBeat (raised 0.42 → 0.60)

  -- SwapEffect (NEW in v1.0.8)
  se_freeze_escape_ms      -- not changed; N-beat countdown replaces cooldown
)
VALUES (
  '1.0.8',
  'Beat lock overhaul: isRhythmLocked (conf≥0.62 + 8 beats + ≤2 unconfirmed), isBeatImminent 40ms anticipation, SwapEffect countdown toggle (2/4/8/16 beats by BPM), no fallback when unlocked',

  -- BPM (same as v1.0.7)
  60,    -- bpm_range_min
  200,   -- bpm_range_max
  0.80,  -- bpm_smoothing (high confidence path)
  0.94,  -- bpm_decay_default (raised 0.88→0.92→0.94 based on telemetry; do not revert)
  6,     -- bpm_max_missed
  0.15,  -- phase_snap_win
  0.50,  -- phase_correction

  -- Lock thresholds
  8,     -- bc_miss_locked (consecutive beats for isRhythmLocked)
  4,     -- bc_confirm_drifting (reused field: _predictedBeatsWithoutOnset ≤ 2)
  0.60,  -- bc_onset_thresh_locked (isBeat gate, raised from 0.42)

  -- SwapEffect
  1200   -- se_freeze_escape_ms (unchanged)
)
ON CONFLICT (app_version) DO UPDATE SET
  notes = EXCLUDED.notes,
  bc_miss_locked = EXCLUDED.bc_miss_locked,
  bc_onset_thresh_locked = EXCLUDED.bc_onset_thresh_locked;
