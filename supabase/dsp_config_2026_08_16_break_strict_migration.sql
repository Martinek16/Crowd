-- Strict breakdown classification (ms_break_strict).
--
-- MusicalSectionDetector entered breakSection whenever the instantaneous RMS
-- sat below 1.5x its own ~1 s running average — true except on a big
-- transient. Measured on 2026-08-16: beta_dsp_log.break_pct averages 0.7 in
-- every 1.4.7 session (7cd2357c, f0f6aee0, c3de9c15), i.e. the app believed
-- 70 % of ordinary music was a breakdown.
--
-- Harmless while nothing acted on it. ColorMetronome does: session 7cd2357c
-- measured stride 4 (cm_break_stride) in 30 of 68 locked 10 s windows at
-- 130-150 BPM and full RMS — one colour every ~2 s, the "changes too rarely"
-- the owner reported. Immediate mitigation was cm_break_stride = 1 (config
-- only); this is the root cause.
--
-- With ms_break_strict the test is inverted to what the knob's description
-- always claimed — RMS must sit ms_break_rms_mult BELOW a genuinely long
-- (tau ~ 8 s) baseline. Also affects the two other consumers of the state:
-- audio_analyzer's softPassage (:890) and sectionThreshBoost (:1073), which is
-- why it ships behind a flag rather than as a straight fix.
--
-- Expected: break_pct 0.7 -> well under 0.2. Watch avg_thresh and the swap
-- counts in the same sessions — the threshold boost stops applying on ordinary
-- music, so onsets may gate slightly differently.

alter table public.dsp_version_config
  add column if not exists ms_break_strict double precision;

comment on column public.dsp_version_config.ms_break_strict is
  'MusicalSectionDetector: 1 = a break needs RMS a factor (ms_break_rms_mult) BELOW an ~8 s baseline; 0 = legacy test that is true almost always (break_pct 0.7 measured). Dart default 0.';

-- B arm for 1.4.8. Older builds ignore unknown keys, so this is inert until an
-- APK carrying the change is installed.
-- Revert: update public.dsp_version_config set ms_break_strict = 0 where app_version = '1.4.8';
update public.dsp_version_config set ms_break_strict = 1 where app_version = '1.4.8';
