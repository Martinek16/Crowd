-- 2026-09-19 — `se_uc_locked_only`: the colour waits for the lock the
-- metronome already waits for.
--
-- Two gates in visualizer_effects.dart answer different questions with one
-- variable name. UnifiedBeatChain is handed `locked: state != searching`, which
-- inside the chain means "this frame is not the textural path's" — a routing
-- boundary, the same `!= searching` the beatless test uses. ColorMetronome is
-- handed `state == locked`, a question about trust. Drifting falls between
-- them: the chain fires on every due beat there while the metronome, the phase
-- guard, the colour fold and the downbeat anchor are all off.
--
-- Measured on 1.6.2+61, four sessions of 2026-09-18 (03f2af9a / 1b81af0b /
-- 2a06c6ef / b88ff1eb, 204 min locked):
--
--   * most of the pre-lock window is DRIFTING, not searching — median 3.9 s
--     against 1.3 s;
--   * in drifting `uc` is 79.3 % of commits at 51.6 commits/min, ABOVE the
--     locked 44.2/min;
--   * inter-swap cv 0.618 drifting against 0.210 locked;
--   * 24.9 % of drifting swaps land in the middle half of the beat (sphase
--     b3+b4) against 2.0 % locked, and searching's sphase is indistinguishable
--     from uniform.
--
-- So the start-up is not faster than the settled show. It is the same rate at a
-- random phase, which is what "it does whatever, then it switches" describes.
--
-- With this column at 1, a chain FIRE whose clock is not locked falls into the
-- withheld-colour branch that already exists: the brightness still pulses on
-- every beat, the palette holds. No new path, no new producer.
--
-- Not the same lever as `se_weak_stride` (2026-09-06), which raised the stride
-- in the same regime and did not move drifting (1.39 -> 1.43 swaps/beat). That
-- one thins a random distribution; this one removes the authority.
--
-- PRE-REGISTERED MEASUREMENT (unit = a session start, not a minute; judge by
-- RATE, not cv — cv is not reliably measurable on an 8 s window at these n):
--   primary    swaps.uc per minute in windows with clock != locked: 51.6 -> <10
--   secondary  swaps.wd rises toward the 13.3/min ceiling set by
--              se_watchdog_max_hold_ms = 4500; pulses rise; ev_s stays ~1.44
--              (the withheld fires become pulses — the same transfer
--              se_weak_stride measured, pulses/s 0.98 -> 1.14)
--   guard      LOCKED windows must not move at all: cm+cmp share of commits,
--              swap_interval_cv, sphase
-- Target ~8-10 session starts per arm, on ordinary use.
--
-- The flag parses its own `se_` prefix, so `remote_cfg.n` (the count DspParams
-- accepted) can never show that it arrived. It is logged explicitly as `ucl`.
--
-- Dark launch: NULL / 0 = off, which is the Dart default too. `!_ucLockedOnly`
-- short-circuits first, so a NULL column is bit-identical to today.
-- Revert: set to 0 or NULL.
alter table dsp_version_config
  add column if not exists se_uc_locked_only double precision;

comment on column dsp_version_config.se_uc_locked_only is
  'UnifiedBeatChain colour commit requires BeatConfidence.locked, the same test '
  'ColorMetronome already applies. 0/NULL = off (chain colour also commits '
  'while drifting). 1 = an unlocked FIRE pulses the brightness and holds the '
  'palette. Logged as remote_cfg.ucl.';
