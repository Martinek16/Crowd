-- Kill se_beat_refractory on 1.4.9 — 2026-09-12
--
-- se_beat_refractory shipped at 0.9 on 2026-09-07 to cap the screen at one
-- visual event per beat (measured 2.37 events/s = 1.15 per beat). Its own
-- documented kill condition (docs/ab_flags.md) was: "Kill it if blocks.rf
-- dwarfs blocks.rfp — that would mean colour, not flash, is being eaten."
--
-- Session da0dee20 (1.4.9, SM-G780G, 840 s, 1311 beats) met that condition:
--   blocks.pg  889   (68 % of beats parked by the mid-beat phase guard)
--   blocks.rf  862   (parked swaps killed at the grid edge)
--   blocks.rfp  82   (pulses killed)            -> rf / rfp = 10.5
--   swaps      437   (uc 142 + cm 222 + wd 73)  -> 0.33 / beat
--   pulses     920   invisible, se_pulse_gain = 0 since 2026-09-08
--
-- Mechanism: the phase guard parks a mid-beat FIRE and fires the substitute
-- brightness pulse, which stamps _lastVisualEventMs. The parked colour then
-- commits at the next grid edge ~0.5 beat later — inside the 0.9-beat window —
-- and _commitUnifiedSwap returns early after _pgPending was already cleared, so
-- the intent is destroyed, not deferred. 97 % of parked colour never landed.
-- With the pulse painted at zero depth the screen changed roughly once every
-- three beats. Owner: "dolgo casa ni bilo ok, je kar stal pri miru."
--
-- The code-side root fix (parked commits bypass the refractory) ships in the
-- next APK; this row change restores the colour rate on the installed build.
--
-- A/B expectation: swaps/beat 0.33 -> ~1.0, blocks.rf -> 0, blocks.pg
-- unchanged, ev_s ~1.5 at 90-120 BPM. pulses and sphase must not move.
--
-- Revert: update public.dsp_version_config set se_beat_refractory = 0.9
--         where app_version = '1.4.9';
update public.dsp_version_config
  set se_beat_refractory = 0
  where app_version = '1.4.9';

-- 2026-09-12, second round — owner: "deluje veliko bolje, samo sedaj malo
-- prevec menja ... na beat spremeni barvo in ta barva mora biti na naslednji
-- tempo beat, vmes nic, in med temi menjavami mora biti vedno enako."
--
-- Session b37f57c5 (live, 120-153 BPM) confirms the refractory fix:
--   blocks.rf  0-3   (was 862 of 1311 beats)
-- but the cadence is still one colour per beat:
--   swaps      17-20 / 10 s against 19-26 beats  -> ~0.9 / beat
--   gap_p50    341-460 ms
--
-- The rate authority is ColorMetronome, not the evidence path: blocks.pg is
-- 17-20 per window, i.e. nearly every cm swap is parked by the phase guard and
-- then commits with `path: null`, which _logPath records as 'uc'. So cm 0-2 in
-- telemetry hides that cm owns the cadence — do not read the path split as
-- "the metronome is idle".
--
-- targetStride = round(cm_target_ms / beatMs).clamp(1, 4), so 540 rounds to 1
-- across the whole 85-155 BPM band this owner plays. 950 gives stride 2 from
-- 95 to 157 BPM and stride 1 below 95, where one beat is already ~700 ms:
-- a colour every 0.7-0.95 s at any tempo, which is the module's own
-- "constant perceived rate" law, just retuned.
--
-- A/B expectation: swaps/beat 0.9 -> ~0.5, gap_p50 -> ~900 ms, blocks.pg
-- unchanged, sphase still massed in bins 6-7, cm_str = 2.
-- Not addressed: gap_p05 is 19-100 ms, so ~5 % of swaps still double-fire
-- (ucm / watchdog, not cm — cm_min_gap_frac 0.75 already drops re-phase ticks).
--
-- Revert: update public.dsp_version_config set cm_target_ms = 540
--         where app_version = '1.4.9';
update public.dsp_version_config
  set cm_target_ms = 950
  where app_version = '1.4.9';
