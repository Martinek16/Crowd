-- 2026-08-14 — learn_score_v3: the learner finally scores WHERE inside the beat
-- the colour commits. Dark launch (0 = inert; v2 weights apply unchanged).
--
-- Why: the owner asked for a system that "improves itself so it gets better
-- over time, not worse". The regret brake already does that — it reverts a
-- nudge whose session score dropped twice — but it can only protect what the
-- score measures. learn_score_v2 measures whether the tempo held (stability)
-- and whether one beat event landed per real beat (yield). Neither notices
-- swap-phase wander.
--
-- Measured in sessions 49316a46 / 653d8e0c: per-window goff spread 108-122 ms
-- (peaks 190-210 at bpm ~= 90) against a between-window spread of the mean of
-- only 27-32 ms, and the dominant swap-phase bin moved from "before the beat"
-- to mid-beat and back inside one session. Under v2 that session scores the
-- same as one that held its phase, so a nudge that made the phase worse would
-- never be reverted.
--
-- The term: sample-weighted mean per-window goff standard deviation, divided
-- by the beat length. Normalising to the beat makes it octave- and tempo-
-- independent — a half-tempo grid cannot look better by having longer beats.
-- The MEAN goff is deliberately not used: it tracks avg_thresh (r = -0.707),
-- so it moves when the detector opens up rather than when the grid moves.
-- Spread >= 0.25 of a beat scores zero on the term; that is the point where a
-- sample is closer to the mid-point than to the beat.
--
-- Weights: v2 was 0.40 base / 0.35 stability / 0.25 yield. v3 is
-- 0.30 / 0.28 / 0.20 / 0.22 phase. A session with no usable goff window is
-- recorded as v2 so the brake never compares two scales.
--
-- Deliberately NOT included: a new nudge rule. The learner's class-1 allow-list
-- is perception parameters only, and two existing rules already move
-- native_osf_beat_thresh in opposite directions; a third mover would fight
-- them. v3 changes what the brake can SEE, not what it can touch.
--
-- Requires the build that carries the goff_sd_ms / goff_n telemetry keys.
--
-- A/B expectation: this is a learner-internal change — no live DSP behaviour
-- moves in the session it is enabled. Watch DeviceParamStore stats across
-- sessions: learn_score_ver flips to 3, phase_spread_frac appears, and a nudge
-- that widens the swap-phase spread now gets reverted after two sessions
-- instead of surviving.
--
-- REVERT: update public.dsp_version_config
--            set learn_score_v3 = 0 where app_version = '1.4.7';

alter table public.dsp_version_config
  add column if not exists learn_score_v3 double precision default 0;

update public.dsp_version_config
  set learn_score_v3 = 1
  where app_version = '1.4.7';
