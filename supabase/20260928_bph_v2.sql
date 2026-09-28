-- 2026-09-28 — bph_v2: the hold must earn the tempo it protects, and cannot keep it
-- forever (dark; NULL = off, v1 behaviour byte-identical).
--
-- Why: a9d89c8a and c0136f4a (1.6.7+87) held 160, 174, 103, 171 and 188 BPM for ~15 % of
-- the session. c0136f4a holds 188 from t=1767 s to the end against music at ~125 — 3:2,
-- remembered on a single bar and then protected by a rule whose only way out is the beat
-- presence returning. It does not return through material with strong but irregular
-- onsets, so the hold outlives the breakdown it was written for.
--
-- v2 adds three conditions:
--   1. Entry needs corroboration — the published tempo stable +/-2 % for bph_stable_bars
--      (4) closed bars AND >= 2 of {native bank, Dart IOI, BEX} on a ratio of 1, 2 or 1/2.
--      3:2 and 2:3 are excluded on purpose: they are the error being caught.
--   2. Ceiling — bph_max_bars (32; ~1 min at 128 BPM) closed bars and it releases.
--   3. Disagreement — bph_miss_bars (4) bars in a row where BeatPresence's grid-free,
--      tempo-free onset period is not a 1 / 2 / 1/2 harmonic of the held tempo. Counted
--      only on bars with >= 2 regular onsets: no evidence means hold, not release.
--
-- bankConf is a condition nowhere: it runs 0.10-0.15 in the field.
--
-- A v2 release also forgets the held value, so the analyzer's post-hold harmonic keeper
-- falls through to the measured tempo. The ordinary presence-returns release keeps it, so
-- the golden breakdown behaviour is untouched.
--
-- Requires bp_tempo_hold = 1. Events bph_release {cap, miss}; remote_cfg.bph2.
-- bph_max_bars / bph_miss_bars are in the central DspParams registry, so remote_cfg.n
-- moves when they arrive; bph_v2 and bph_stable_bars are parsed inside the module.
alter table dsp_version_config
  add column if not exists bph_v2 double precision,
  add column if not exists bph_max_bars double precision,
  add column if not exists bph_miss_bars double precision,
  add column if not exists bph_stable_bars double precision;

comment on column dsp_version_config.bph_v2 is
  'bp_tempo_hold v2: entry corroboration + bar ceiling + release on period disagreement. '
  '0/NULL = v1. Logged remote_cfg.bph2.';
comment on column dsp_version_config.bph_max_bars is
  'Closed bars a hold may last before releasing regardless of presence (default 32, 4-128).';
comment on column dsp_version_config.bph_miss_bars is
  'Consecutive bars whose measured onset period disagrees with the held tempo before the '
  'hold is dropped (default 4, 1-16). Bars with < 2 regular onsets do not count.';
comment on column dsp_version_config.bph_stable_bars is
  'Closed bars the published tempo must stay within +/-2 % of itself before it may be '
  'remembered (default 4, 1-16).';

-- Dark launch: the 1.6.7 row keeps the flag off until the replay comparison says otherwise.
update dsp_version_config
   set bph_v2 = 0,
       bph_max_bars = 32,
       bph_miss_bars = 4,
       bph_stable_bars = 4
 where app_version = '1.6.7';

-- Revert: update dsp_version_config set bph_v2 = 0 where app_version = '1.6.7';
