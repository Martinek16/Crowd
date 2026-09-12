-- 2026-09-13 — report metrics that survive an OSF rescale.
--
-- Two fixes from the 2026-09-06…09-12 field window:
--
-- 1. sr_osf_gate_rel_k — good_ratio anchored to the session's own median
--    adaptive threshold instead of an absolute OSF value. native_superflux_enabled
--    arriving on 09-12 rescaled the running-max-normalised OSF (osf_avg 0.31–0.39
--    → 0.10–0.20, beat p50 0.59 → 0.41, p90 unchanged at ≈0.99), so the absolute
--    gate reported a 38 % good_ratio drop for a detector whose onset contrast had
--    actually improved (p90/p50 1.53 → 2.43). At k = 1.0 the metric reads
--    0.594 / 0.598 / 0.573 / 0.607 across 09-06, 09-07, 09-08, 09-12.
--    0 = off (absolute sr_osf_gate_lo/mid/hi). Report/score only — never visuals.
--
-- 2. app_sessions.app_build — the semantic version selects the config row and
--    groups every aggregate, and on 09-12 six sessions reported 1.4.9 while
--    running the 1.5.x pipeline. The build number separates them.

alter table dsp_version_config
  add column if not exists sr_osf_gate_rel_k double precision;

comment on column dsp_version_config.sr_osf_gate_rel_k is
  'Good-beat gate as k x osf_gate_eff_p50 (report score only). 0/null = absolute sr_osf_gate_lo/mid/hi.';

alter table app_sessions
  add column if not exists app_build text;

comment on column app_sessions.app_build is
  'pubspec build number of the running APK. Distinguishes builds that report the same app_version.';

-- Live for the builds that carry the Dart code (1.5.2+). Set to 0 to revert.
update dsp_version_config set sr_osf_gate_rel_k = 1.0 where app_version = '1.5.2';

-- native_superflux_enabled back to 0 on every live row.
--
-- It is in docs/ab_flags.md under "Retired (tested, failed, we do not repeat it)":
-- killed on 1.2.3 and again on 1.4.1 (2026-07-29) for halving the normalised OSF
-- distribution at the same loudness with no gain in sharpness, while bpm jumps rose
-- 0.38 -> 0.67/min and good_ratio fell 0.43 -> 0.335. It was live again on 1.4.9+
-- and the 2026-09-12 field window reproduced the signature a third time:
--   good_ratio      0.403 / 0.412 / 0.397 -> 0.262
--   bpm_jump/min    0.20  / 0.29  / 0.25  -> 0.59
--   avg_bpm_conf    0.818 / 0.829 / 0.813 -> 0.792
-- (09-06 / 09-07 / 09-08 -> 09-12, same phone, same source, sessions > 2 min.)
-- The p90/p50 "contrast" improvement is the same artifact: p90 sits at the running
-- max (0.99 in all 20 sessions), so halving the median raises the ratio without
-- anything getting sharper.
--
-- Revert (only with a reason the two earlier kills did not cover):
--   update dsp_version_config set native_superflux_enabled = 1 where app_version = '<v>';
update dsp_version_config set native_superflux_enabled = 0
 where app_version in ('1.4.9', '1.5.0', '1.5.1', '1.5.2');
