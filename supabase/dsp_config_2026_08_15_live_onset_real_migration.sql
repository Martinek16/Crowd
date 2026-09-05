-- Held-note guard, third leak: the guard never sees a real onset — 2026-08-15
--
-- Owner report (again): a note held for a few seconds — one key on a piano, a
-- trumpet holding a tone — and the colour still changes a little. It should
-- stand still; there is no beat there.
--
-- The guard itself is correct and enabled fleet-side (se_sustained_grace = 3
-- since 1.4.3). What reaches it is not. SwapEffect passed the chain
--     liveOnset: a.isBeat
-- and a.isBeat is NOT an onset. On device it is the native PLL tick, admitted
-- whenever `nativeTempoConf >= floor OR clarity >= floor` — a coasting PLL and
-- a loud held note keep both high, so the tick keeps arriving ON the grid
-- every beat, keeps refreshing the guard's onset clock, and the guard can
-- never arm. Third time this same class of leak has been found in this clock:
-- gridTrust (2026-07-07), clarity (2026-07-29), and now the tick itself.
--
-- se_live_onset_real switches that input to the gated-onset rising edge —
-- the same measurement that already feeds goff and GridPhaseBias, i.e. a real
-- spectral onset. Held note: no edges, guard arms, colour holds. Real music:
-- an edge on (nearly) every beat, guard never arms, nothing changes.
--
-- Measured in test/features/visualizer/held_note_wiring_test.dart, 24 beats of
-- a loud held note at 120 BPM with an on-grid PLL tick and zero onsets:
--   legacy wiring  26 colour swaps  (the report)
--   real-onset      8 colour swaps  (the 6 beats before the guard arms, then
--                                    it holds)
--   real music      26 colour swaps  (unchanged)
--
-- Time to hold = se_sustained_grace + se_weak_grace_beats intervals. 1.4.7
-- runs 3 + 12 = 15 beats (~7.5 s at 120 BPM), which is longer than the notes
-- being reported, so weak grace drops to 6 (~4.5 s) at the same time. That
-- knob is the one to move if the hold arrives too late (lower) or if quiet
-- passages start dropping visuals (back to 12).
--
-- A/B expectation: telemetry wkd > 0 during sustained passages for the first
-- time (it has been 0 through every trumpet solo so far); swaps per beat
-- during normal music unchanged. Kill switch: se_live_onset_real = 0.

alter table public.dsp_version_config
  add column if not exists se_live_onset_real double precision;

comment on column public.dsp_version_config.se_live_onset_real is
  'Feed UnifiedBeatChain a real gated-onset rising edge as liveOnset instead of a.isBeat (native PLL / flywheel tick, which keeps ticking through a held note and blinds the held-note guard). Dart default 0 = legacy.';

update public.dsp_version_config set
    se_live_onset_real  = 1,
    se_weak_grace_beats = 6
  where app_version = '1.4.7';
