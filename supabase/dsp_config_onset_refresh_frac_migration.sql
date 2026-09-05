-- Unified beat chain: beat-relative tolerance for the drought-refresh onset test.
--
-- The chain decides a beat-less passage has started when no live evidence has
-- arrived for se_weak_grace_beats. One of the two things that count as live
-- evidence is "an onset landed ON the grid", and that test reused the emission
-- window, which narrows to 0.06 * beat once the lock settles (30 ms at 120 BPM).
-- Measured onset scatter is far wider: goff_sd ~75 ms against a ~400 ms beat in
-- session 233c8e3d. On-beat onsets therefore failed the test, the drought
-- engaged on nothing worse than a loudness dip, and the colour stopped for
-- several consecutive beats. In that session every 10 s window with wkd > 0 ran
-- 0.13-0.64 colour swaps per beat against 0.64-1.01 for every window with
-- wkd = 0.
--
-- Dart default 0 = legacy (reuse the emission window), clamp 0-0.5.
-- NULL leaves the Dart default untouched, so other versions are unaffected.

alter table public.dsp_version_config
  add column if not exists se_onset_refresh_frac double precision;

comment on column public.dsp_version_config.se_onset_refresh_frac is
  'Unified beat chain: beat-relative tolerance for the onset test that refreshes the weak-drought clock (Dart default 0 = reuse the emission window, clamp 0-0.5). Higher = an on-beat onset keeps counting as live evidence despite grid jitter, so the drought stops engaging on loudness dips.';

-- B arm for 1.4.7: 0.20 of a beat (80 ms at 150 BPM) — wide enough to cover the
-- measured ~75 ms onset scatter, still less than half a beat so a genuine
-- off-grid solo note is rejected and the trumpet-solo protection survives.
update public.dsp_version_config set se_onset_refresh_frac = 0.20 where app_version = '1.4.7';
