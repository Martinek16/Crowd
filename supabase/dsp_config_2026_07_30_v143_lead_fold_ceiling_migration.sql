-- 1.4.3 row + lead / fold / BPM ceiling — 2026-07-30 (applied via REST, recorded here)
--
-- Measured from session 51db82d0 (1.4.2, aa_railed_ioi_guard=0), first swap_quality blob:
--   late 71 % | ontime 6 % | off_mean +31.8 ms   -> swaps sit behind the beat
--   cov_mode 3 (73 %)                            -> colour every ~1.05 s at 188 BPM
--
-- 1. se_lead_target_early_ms 75 -> 110
--    goff is -52.6 ms (grid ahead of music) while the swap lags the grid by 32 ms, so the
--    colour lands ~20 ms before the sound against a 75 ms target. AdaptiveFireLead closes its
--    loop on goff — it measures where the GRID is, not where the SWAP is, so the 32 ms is
--    invisible to it. Raising the target is the available lever; the structural fix is to feed
--    the loop the swap offset, which swq now provides.
--    Revert: 75.
--
-- 2. se_color_fold_min_ms 400 -> 0
--    The fold was added when the grid was oscillating 70<->190 and colour flickered. With the
--    octave fixed (grid 190 in 96 % of windows) the flicker cause is gone, and the fold is now
--    only costing cadence: the chain fires on ~64 % of beats and the fold counts FIREs, not
--    beats, so two fires span three beats. Off ⇒ colour on every fire ≈ 500 ms at 188 BPM,
--    which is ~2/s and stays under the 3-swaps-per-second burst threshold. The 250 ms absolute
--    floor in colorSwapAllowed remains as the strobe guard.
--    Revert: 400. Watch swap_burst — if it climbs back, the grid is unstable again, not the fold.
--
-- 3. bpm_range_max = 210 on the 1.4.3 row only
--    BeatDetector's rails became remote-tunable in this build. 192 was the ceiling that ~190 BPM
--    material was permanently pinned against, which is what made isRailed fire and handed the
--    grid to a native estimator stuck at 70. 210 puts real material clear of the rail.
--    No effect until a 1.4.3 build runs. Revert: 192.
--
-- Row created by copying 1.4.2 wholesale (same reason as the 1.4.2 migration: never re-list keys).

insert into public.dsp_version_config
  select (r).* from (
    select r from public.dsp_version_config r where app_version = '1.4.2'
  ) s
  where not exists (
    select 1 from public.dsp_version_config where app_version = '1.4.3'
  );

update public.dsp_version_config
  set app_version = '1.4.3' where app_version = '1.4.2' and false; -- guard: no-op marker

update public.dsp_version_config
  set bpm_range_max = 210,
      se_color_fold_min_ms = 0,
      se_lead_target_early_ms = 110
  where app_version = '1.4.3';

update public.dsp_version_config
  set se_color_fold_min_ms = 0,
      se_lead_target_early_ms = 110
  where app_version = '1.4.2';
