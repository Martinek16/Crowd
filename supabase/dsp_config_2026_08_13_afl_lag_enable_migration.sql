-- Enable the AdaptiveFireLead commit-lag leg on 1.4.5 — 2026-08-13
--
-- WHY. The 1.4.5 field data shows the loop is honest about the GRID but the
-- SWAP still lands later than designed. Session bfde5630 (39 min, loud):
--
--   goff (grid vs music)      -51.9 ms   => AdaptiveFireLead asks for ~33 ms lead
--   swap_quality off_mean      -8.4 ms   => the swap lands ~33 ms LATER than
--                                           the -33 ms the lead was aiming for
--
-- The expected swap offset is (-lead + commitLag). off_mean sitting near zero
-- is not "perfect timing" — it is the whole requested lead being eaten between
-- the chain's decision and the commit (frame quantisation plus the work in
-- between). Visually that is exactly the "colour arrives a touch after the
-- beat" complaint.
--
-- The code that measures and adds this delay back shipped dark in the 11:50
-- build (afl_lag_*, see dsp_config_2026_08_13_afl_commit_lag_migration.sql).
-- This turns it on. No rebuild needed — it takes effect on the next config
-- fetch.
--
-- WHAT. afl_lag_enabled 0 -> 1 for 1.4.5 only. 1.4.4 does not contain the code
-- and ignores the key. afl_lag_max_ms stays at 60.
--
-- A/B EXPECTATION. swap_quality off_mean should move from ~-8 ms toward
-- -30..-40 ms (the lead the loop actually asked for), and `ontime` (|off| <=
-- 25 ms) may DROP as a result — that is expected and not a regression: ontime
-- is measured against the grid, while the target is deliberately early to
-- cover mic->pixel latency. The metric that must improve is the late tail:
-- hist[5] + hist[6] (swaps landing >+30 ms after the grid) must shrink.
-- Watch: hist[0] (< -60 ms) growing past ~65 % would mean the lead overshot,
-- and swap_burst / swap_drought must not rise.
--
-- Revert: update public.dsp_version_config set afl_lag_enabled = 0
--           where app_version = '1.4.5';

update public.dsp_version_config
  set afl_lag_enabled = 1
  where app_version = '1.4.5';
