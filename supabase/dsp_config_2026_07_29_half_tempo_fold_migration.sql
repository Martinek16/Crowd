-- Enable half-tempo folding — 2026-07-29
--
-- Owner decision this date replaced the EVERY-BEAT mandate in CLAUDE.md with
-- an EVIDENCE-FIRST cadence: swap only on evidence the tempo is right, a very
-- fast grid is a suspect rather than an achievement, firing on every OTHER
-- beat is acceptable, and holding is better than changing at the wrong
-- moment. That permits the fold the old rule forbade.
--
-- Why this is now the right lever. Field sessions park the grid at ~186-190
-- BPM for whole sessions (96 % of windows in fe951790, 93 % in 6cf34d0b)
-- while reporting lock: EXCELLENT, and the swap layer then thins the visual
-- back to roughly half via the min-gap. Average swap RATE therefore looks
-- correct in telemetry while every swap is phased off a doubled grid — which
-- is exactly what "rushes / lags" looks like on screen.
--
-- Why it failed last time, and the fix. The guard's own header records that
-- enabling it once folded a CORRECT grid: "at moderate/low SNR the weak
-- off-beat onsets drop below _onsetMin, the parity looks asymmetric, and the
-- guard folds a correct grid to half tempo" (session 88adf487). The cause is
-- arithmetic: htg_onset_min defaulted to 0.5 while this fleet's measured
-- osf_avg is 0.18-0.33 — the support threshold sat ABOVE the average onset,
-- so genuine off-beat onsets never counted as support and every high grid
-- looked doubled. Lowering it to 0.25, just under the observed mean, makes
-- the parity test measure what it was designed to measure: a truly EMPTY
-- off-parity beat, not merely a quiet one.
--
-- The second half of that old complaint — "the half-rate effect cadence reads
-- as static" — is no longer a defect: the owner explicitly accepts changing
-- on every other beat.
--
-- Bounds kept deliberately tight:
--   htg_min_bpm 160  — only high grids are candidates; a 90 BPM grid can
--                      never be folded to 45.
--   htg_hold_ms 6000 — 50 % more sustained evidence than the 4000 default.
--   htg_weak 0.30    — the dropped parity must be nearly empty, not just weaker.
-- The guard already self-releases if the folded grid loses onset support
-- (< 40 %), with a 30 s refractory before re-arming.
--
-- A/B expectation: sessions parked at 180-190 BPM drop to ~90-95; bpm_jump
-- rate falls; swaps per real beat rises toward 1.0. Guard: if a genuinely
-- fast track gets halved and the visual feels sluggish, set htg_enabled = 0.

update public.dsp_version_config set
    htg_enabled   = 1,
    htg_onset_min = 0.25,
    htg_min_bpm   = 160,
    htg_hold_ms   = 6000,
    htg_strong    = 0.65,
    htg_weak      = 0.30
  where app_version = '1.4.0';
