-- Restore the per-beat brightness pulse (se_pulse_gain) — 2026-08-13
--
-- WHY. Field report: "the visual changes very little". Session bfde5630
-- (1.4.5, 39 min) explains it exactly:
--
--   beats            3711
--   colour swaps     1578  (40.5 / min — one every ~1.5 s)
--   brightness pulses 1647  ← rendered NOTHING
--
-- Every chain FIRE that does not clear the colour stride falls through to
-- _commitUnifiedPulse, whose only visual is the VSM brightness flash in
-- SwapEffect.paint. That flash is scaled by se_pulse_gain, and the fleet row
-- has carried se_pulse_gain = 0 since 1.4.4 (2026-08-01) — no migration ever
-- documented why. Result: on the ~44 % of beats between colour swaps the
-- screen is completely static, so the show reads as a slow two-colour
-- alternation instead of something that moves on every beat.
--
-- se_ucm_pulse_only is NOT the cause here: blocks{up} totalled 10 in the whole
-- session. The gain being zero is.
--
-- WHAT. Back to the Dart default 0.30 — the value the effect was tuned for
-- (lerp toward white at VSM peak, hold 150 ms, k=5.5 → ~0.17 by the next beat
-- at 126 BPM). se_pulse_saturate stays 0: restoring the known pre-1.4.4
-- rendering first keeps the change attributable.
--
-- A/B EXPECTATION. Purely a paint change — every swap/goff/sphase counter must
-- be bit-identical, only the perceived activity per minute roughly doubles
-- (colour swaps 40/min + brightness pulses 42/min, landing on the beats in
-- between). If the palette reads washed-out at the pulse, the follow-up lever
-- is se_pulse_saturate = 1 (chroma-preserving delivery, same gain).
--
-- Revert: update public.dsp_version_config set se_pulse_gain = 0
--           where app_version in ('1.4.4', '1.4.5');

update public.dsp_version_config
  set se_pulse_gain = 0.30
  where app_version in ('1.4.4', '1.4.5');
