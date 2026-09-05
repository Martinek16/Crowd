-- General native-tempo disagreement guard (noct_ratio_any).
--
-- NativeOctaveGuard only ever tested two subdivisions: 2.0 +/- noct_ratio_tol
-- and (since noct_ratio_15) 1.5 +/- noct_ratio_tol. Session 157867e8 (1.4.8,
-- 2026-08-16, 39 min, SM-G780G) shows the hole between them:
--
--   minutes 1-20  src_nat 0.00, dbpm == avg_bpm exactly, goff ~ -50 ms
--   minute  21    src_nat 0.58
--   minutes 22-24 src_nat 0.86-1.00, native 151.6 vs Dart 113-136
--   minutes 26-39 native pinned at exactly 78.8 BPM, Dart 88-103
--                 (ratio 1.12-1.31), goff -75..-138 ms
--
-- Ratios 1.12-1.42 are not a subdivision of anything, so the guard never
-- latched. The arbiter's own three exits cannot help either: the native
-- estimate was confident (avg_conf 0.85) and live, so `weak` and `limbo` are
-- both out. The grid therefore stayed on a wrong tempo for the last 18 minutes
-- — the owner's "when the beat is not good it goes a bit its own way".
--
-- noct_ratio_any is a minimum fractional disagreement: dartBpm/nativeBpm at or
-- above 1 + noct_ratio_any counts as native-LOW evidence, on top of the two
-- subdivision tests. Still one-sided (native HIGH stays HalfTempoGuard's job),
-- still needs noct_min_frames consecutive frames and a credible Dart reference
-- (not railed, conf >= noct_min_dart_conf). Dart default 0 = off.
--
-- Expected on the B arm: src_nat drops in the passages where the two estimates
-- disagree persistently, avg_bpm tracks dbpm again, goff comes back towards
-- -50 ms. Watch that src_nat does not collapse to ~0 for the whole session —
-- that would mean 0.10 is too tight and native never gets to drive at all.

alter table public.dsp_version_config
  add column if not exists noct_ratio_any double precision;

comment on column public.dsp_version_config.noct_ratio_any is
  'NativeOctaveGuard: minimum fractional dartBpm/nativeBpm disagreement that counts as native-LOW regardless of subdivision. 0 = off, otherwise clamped to [0.05, 0.50]. Dart default 0.';

-- B arm for 1.4.8. Older builds ignore unknown keys.
-- Revert: update public.dsp_version_config set noct_ratio_any = 0 where app_version = '1.4.8';
update public.dsp_version_config set noct_ratio_any = 0.10 where app_version = '1.4.8';
