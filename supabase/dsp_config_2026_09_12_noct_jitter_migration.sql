-- NativeOctaveGuard: direction-agnostic native-instability test — 2026-09-12
--
-- Every existing test in this guard asks "is native wrong in THIS direction",
-- and _halvedFrames resets the moment a frame is not. That cannot latch on a
-- native estimate that wanders through the correct value.
--
-- Session 7c4e729b (1.5.1, Chainsmokers "Paris", true tempo ~100 BPM), per 10 s
-- window:
--     t/s    dbpm    nbpm    grid    nbpm/dbpm
--      40   101.7    85.9    70.0      0.84
--      50    99.3    95.6    93.0      0.96
--      70    98.8    97.8    98.4      0.99
--      80    99.5   117.3   111.2      1.18
--      90    99.6   129.8   115.8      1.30
--     100    99.6    88.6    89.6      0.89
--     110   104.4    95.5   107.6      0.91
--
-- The Dart histogram held 98.8-104.4 for eighty seconds: it had the tempo. The
-- native PLL swung 85.9-129.8 and the grid followed it. The 0.96/0.99 windows
-- are why nothing fired — each pass through agreement reset the counters, and
-- 1.30 sits under the live noct_high_ratio of 0.35. Native was confident and
-- live the whole time, so the arbiter's weak/limbo/stale exits were out too.
-- Field symptom: "zamuja, in ze po nekaj sekundah bi moral imeti dobro
-- predstavo" — the grid tempo is simply wrong and keeps moving.
--
-- noct_jitter tests the native estimate against ITSELF: the relative spread of
-- nativeBpm over noct_jitter_ms (default 8000). Over that window native spreads
-- 0.51 while Dart spreads 0.057, so the threshold is not delicate. Being
-- direction-free it latches exactly where the ratio tests cannot, and it feeds
-- the same suspect latch the arbiter already honours — no new wiring.
--
-- Keys: noct_jitter (0 = off, else clamped 0.05-1.0), noct_jitter_ms (2000-20000).
-- Dark by default in Dart (0.0), so flag-off behaviour is bit-exact.
--
-- A/B expectation: in windows where nbpm/dbpm wanders, src_nat falls and
-- avg_bpm converges onto dbpm. Watch nbpm vs dbpm, NOT avg_bpm vs dbpm — once
-- the arbiter is off native their ratio is 1.0 by construction. swaps/beat,
-- sphase and blocks.rf must not move; this touches the tempo source only.
-- Kill it if src_nat collapses toward 0 the way noct_high_ratio = 0.20 did
-- (0.594 -> 0.035): that would mean the knob is judging normal tempo drift.
--
-- Revert: update public.dsp_version_config set noct_jitter = null
--         where app_version = '1.5.2';
alter table public.dsp_version_config
  add column if not exists noct_jitter double precision,
  add column if not exists noct_jitter_ms double precision;

update public.dsp_version_config
  set noct_jitter = 0.25, noct_jitter_ms = 8000
  where app_version = '1.5.2';
