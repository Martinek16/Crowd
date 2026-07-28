-- 2026-07-18 beat-fidelity batch: mid-beat phase guard (se_phase_guard_*),
-- flash trusted-beat gate (fe_trust_*), ucm grid re-anchor
-- (se_ucm_grid_anchor) and the half-tempo guard (htg_*).
--
-- All features ship compiled-in ON for the on-device A/B build; each key
-- below is a kill switch / tuning lever. Run in the Supabase SQL editor.

alter table public.dsp_version_config
  -- SwapEffect mid-beat phase guard (defer mid-beat unified-chain colour
  -- swaps to the next grid edge; 'pg' in the blocks map counts deferrals).
  add column if not exists se_phase_guard_enabled double precision,
  add column if not exists se_phase_guard_prox double precision,      -- clamp 0.05–0.45, default 0.25
  add column if not exists se_phase_guard_expiry double precision,    -- beats, clamp 1–4, default 1.5

  -- UnifiedBeatChain: anchor the 'ucm' liveness rescue to the grid
  -- (nowMs + msToNextBeat) instead of the wall clock.
  add column if not exists se_ucm_grid_anchor double precision,

  -- FlashEffect trusted-beat gate (only grid-trusted beats drive the on/off
  -- cadence; untrusted triggers take a slow keep-alive path).
  add column if not exists fe_trust_gate double precision,
  add column if not exists fe_trust_conf_min double precision,        -- clamp 0–0.9, default 0.28
  add column if not exists fe_untrusted_gap_ms double precision,      -- clamp 700–10000, default 1500

  -- Half-tempo guard (folds a doubled native/IOI grid from onset parity).
  add column if not exists htg_enabled double precision,
  add column if not exists htg_min_bpm double precision,              -- clamp 120–220, default 160
  add column if not exists htg_strong double precision,               -- clamp 0.5–0.95, default 0.65
  add column if not exists htg_weak double precision,                 -- clamp 0.05–0.5, default 0.35
  add column if not exists htg_hold_ms double precision,              -- clamp 1000–20000, default 4000
  add column if not exists htg_window_beats integer,                  -- clamp 8–32, default 16
  add column if not exists htg_refractory_ms double precision,        -- clamp 5000–120000, default 30000
  add column if not exists htg_win_frac double precision,             -- clamp 0.2–0.45, default 0.40
  add column if not exists htg_onset_min double precision;            -- clamp 0.2–0.8, default 0.5
