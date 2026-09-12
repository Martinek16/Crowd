-- ColorMetronome: quiet-room stride floor (cm_quiet_gain_knee)
--
-- WHY
-- Loudness is invisible to every rate control in the pipeline. AutoGain
-- normalises the signal before AcousticEvidence sees it, so `presence` reads
-- full in a quiet room and `se_presence_damp_*` never engages. Session
-- a8440b2b (2026-09-06, 1.4.9, 59 min, score 74, locked_pct 0.979) held
-- avg_rms at 0.240-0.297 across four fifths of its 354 windows while the
-- auto-gain factor ranged 1.94-8.00.
--
-- Bucketing that session by gain instead of rms shows the cadence running
-- fastest exactly where the evidence is weakest:
--
--     gain band   n    gain   rms     thresh   swaps/beat
--     Q1          70   2.20   0.245   0.365    0.88
--     Q2          70   2.35   0.245   0.362    0.95
--     Q3          70   2.55   0.244   0.386    0.94
--     Q4          70   2.85   0.244   0.444    0.99
--     Q5          74   4.15   0.229   0.400    1.26
--
-- 83 % of the session's 5665 swaps sat exactly one beat apart (gaps{1}=4693).
--
-- WHY THE STRIDE AND NOT THE GAP
-- cm_min_gap_frac is clamped to [0.50, 0.95] of a beat by construction, so it
-- cannot express "every other beat" no matter what it is set to. The stride
-- already can, and it already owns the hysteresis (cm_stride_hold_ms, 5 s) and
-- the colour-watchdog clamp, so nothing new has to guard the never-freeze
-- mandate. A burst or a breakdown still overrides the quiet floor.
--
-- A/B EXPECTATION
-- On the arm, in windows with avg_gain >= 3.0: swaps/beat falls from ~1.26
-- toward ~0.6, swap_quality gaps{2} grows at the expense of gaps{1}, and
-- freeze_escapes stays 0. Loud windows (avg_gain < 3.0) must not move at all —
-- if they do, the knee is picking up something other than room level.
--
-- REVERT: update public.dsp_version_config
--            set cm_quiet_gain_knee = null where app_version = '1.4.9';

alter table public.dsp_version_config
  add column if not exists cm_quiet_gain_knee double precision;

comment on column public.dsp_version_config.cm_quiet_gain_knee is
  'ColorMetronome: auto-gain factor at or above which the colour cadence drops '
  'to every other beat. Clamped to [2.5, 6.0] in Dart; null/0 = off.';

update public.dsp_version_config
   set cm_quiet_gain_knee = 3.0
 where app_version = '1.4.9';
