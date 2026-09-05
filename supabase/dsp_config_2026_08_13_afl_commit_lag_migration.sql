-- Commit-lag leg for AdaptiveFireLead (afl_lag_*) — 2026-08-13, dark launch
--
-- WHY. AdaptiveFireLead closes its loop on `goff`, which measures where the
-- GRID sits versus the music. It cannot see where the SWAP lands. The gap
-- between the two is now measurable, because swq_enabled has been shipping
-- swap_quality blobs since 1.4.3:
--
--   c3a1eaf6 (1.4.4, 145.8 min, unprocessed): goff med -29 ms, so the loop
--     asks for a ~56 ms lead — yet swap_quality off_mean is -32.4 ms.
--     ontime 390 / 7126 = 5.5 %; hist buckets +30..60 and >+60 hold
--     660 + 1233 = 27 % of all swaps, i.e. a quarter of the colour flips land
--     behind the beat.
--   c4475cd5 (1.4.5, unprocessed): off_mean -38.4 ms, ontime 6 / 90 = 6.7 %.
--
-- About half of the requested lead is eaten between the chain's decision and
-- the commit (frame quantisation plus the work in between). The v1.4.3
-- migration already named this: "AdaptiveFireLead closes its loop on goff — it
-- measures where the GRID is, not where the SWAP is, so the 32 ms is invisible
-- to it. Raising the target is the available lever; the structural fix is to
-- feed the loop the swap offset, which swq now provides." This is that fix.
--
-- WHAT. _commitUnifiedSwap now feeds `swapOffsetMs + leadUsedMs` (positive =
-- committed later than scheduled) into a second EMA. effectiveLead adds it
-- back, clamped to [0, afl_lag_max_ms]. Only the unified chain is sampled —
-- watchdog / textural / silence-wake commits are not lead-scheduled.
--
-- The correction is feed-forward, not a second feedback loop: raising the lead
-- moves the commit earlier by the same amount, so the measured lag is
-- invariant to the lead. Covered by a 500-iteration convergence test in
-- test/audio/adaptive_fire_lead_test.dart.
--
-- A/B EXPECTATION. B arm (afl_lag_enabled = 1) should move swap_quality:
--   off_mean         -32 ms   ->  -55..-70 ms (closer to the 90 ms target)
--   ontime           5-7 %    ->  up
--   hist[5] + hist[6] 27 %    ->  down (late flips are the visible defect)
-- Watch: swap_burst and swap_drought must NOT rise, and hist[0] (<-60 ms)
-- growing past ~65 % would mean the lead has overshot the mic->pixel latency.
--
-- Revert: afl_lag_enabled = 0.
-- Takes effect on the next config fetch (no rebuild needed once 1.4.6 ships;
-- 1.4.5 and older builds ignore the unknown keys).

alter table public.dsp_version_config
  add column if not exists afl_lag_enabled double precision,
  add column if not exists afl_lag_max_ms  double precision;

comment on column public.dsp_version_config.afl_lag_enabled is
  'AdaptiveFireLead commit-lag leg: add the measured decision->commit delay '
  'back into the fire lead. 1 = on, 0/null = off (Dart default off).';
comment on column public.dsp_version_config.afl_lag_max_ms is
  'Ceiling (ms) on the commit-lag correction. Dart default 60, clamp 0..120.';

update public.dsp_version_config
  set afl_lag_enabled = 0,
      afl_lag_max_ms  = 60
  where app_version in ('1.4.5', '1.4.6');
