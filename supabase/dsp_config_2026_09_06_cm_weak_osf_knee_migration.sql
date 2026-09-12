-- ColorMetronome: weak-evidence stride floor (cm_weak_osf_knee)
--
-- WHY
-- Owner report after bd_adaptive_ceiling went live: on calm material where the
-- beat is not clearly audible the colour "flashes another colour" instead of
-- following the music; it should hold and only move on a burst.
--
-- The stride is chosen from tempo alone, and cm_min_conf gates on tempo
-- confidence, which a flywheel holds high through a calm passage. So nothing in
-- the cadence knows whether the beat is actually audible. Session aa03a84c
-- (2026-09-06, 1.4.9, 28 min, 165 locked windows, EXCELLENT, locked_pct 0.982)
-- bucketed by the share of grid beats whose onset cleared the gate:
--
--     good ratio   n    thresh  pulses  uc/b   cm/b   tot/b   mid-beat%
--     0.34        35    0.373     6.9   0.36   0.67    1.03      3.1
--     0.55        35    0.413     6.8   0.30   0.51    0.82      4.7
--     0.66        35    0.432     7.3   0.31   0.42    0.73      8.4
--     0.74        35    0.441     7.3   0.28   0.37    0.66      6.5
--     0.85        36    0.441     6.1   0.24   0.40    0.64      5.1
--
-- The colour moved FASTEST where the beat was least audible, and the excess is
-- on the cm path (0.67 vs 0.40) — the metronome, not the evidence chain. The
-- swaps are not off-grid (mid-beat share 3-8 %), so this is a rate problem, not
-- a phase problem: too many changes, each one landing on a beat nobody hears.
--
-- The watchdog is not the cause and was ruled out: the whole session fired one
-- `wd` and one `tx` swap, both in the first 10 s while searching.
--
-- WHAT IT DOES
-- ColorMetronome keeps an EMA (alpha 0.12, ~8 beats) of the share of ticks
-- where `gatedOnset >= onsetThreshold` — the same test the `good`/`bad` beat
-- counters use. Below the knee the stride floor rises to 2. It needs 8 ticks of
-- evidence first, so a session never opens damped, and a burst or a breakdown
-- still overrides it.
--
-- ONE LEVER AT A TIME
-- cm_quiet_gain_knee is set back to null in the same statement. It is a
-- room-level proxy for this same failure and was never field-tested; running
-- both would make the next session unreadable. Re-enable it only if the direct
-- measurement leaves quiet-room over-firing behind.
--
-- A/B EXPECTATION
-- In windows with good/(good+bad) < 0.5: cm/beat falls from ~0.67 toward ~0.4
-- and total from ~1.03 toward ~0.75. Windows above the knee must not move at
-- all. The mid-beat sphase share (b2-b5, currently 5.7 % session-wide) must not
-- grow — the floor changes the rate, never the phase. freeze_escapes stays 0.
--
-- Needs the next APK: cm_weak_osf_knee is new Dart code, not just a column.
--
-- REVERT: update public.dsp_version_config
--            set cm_weak_osf_knee = null where app_version = '1.4.9';

alter table public.dsp_version_config
  add column if not exists cm_weak_osf_knee double precision;

comment on column public.dsp_version_config.cm_weak_osf_knee is
  'ColorMetronome: share of recent grid beats that must carry a corroborating '
  'onset before the cadence may run at full rate. Below it the stride floor is '
  '2. Clamped to [0.10, 0.90] in Dart; null/0 = off.';

update public.dsp_version_config
   set cm_weak_osf_knee = 0.5,
       cm_quiet_gain_knee = null
 where app_version = '1.4.9';
