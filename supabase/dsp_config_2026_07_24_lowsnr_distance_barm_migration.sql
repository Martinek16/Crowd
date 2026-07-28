-- Low-SNR / distance cold-start sensitivity B-arm (1.3.1).
--
-- PROBLEM (field report 2026-07-24): the app locks and fires beautifully when a
-- speaker (JBL Flip 6, directional) sits ON the mic, but locking COLD from ~2 m
-- away — the real "public" scenario, music already playing when the app opens —
-- degrades or never starts. This is a low-SNR bootstrap failure, not a loudness
-- one: the adaptive machinery (native adaptive OSF, Dart IOI adaptive threshold,
-- noise-floor tracker) can SUSTAIN a lock once acquired, but at cold start it is
-- chicken-and-egg — nothing fires, so nothing warms up. The binding constraints
-- are the FIXED thresholds that gate the first beats:
--
--   1. native_osf_beat_thresh = 0.70  — a distant kick's normalized OSF peaks at
--      ~0.45-0.60, never reaching 0.70, so the native PLL never fires. Adaptive
--      OSF only LOWERS this after ~2-4 s of distribution fill (Android only).
--   2. native_adaptive_osf_ios = 0    — iOS has NO adaptive lowering at all; it
--      is pinned to the fixed 0.70 forever.
--   3. aa_ng_knee = 0.8               — the Dart SNR gate zeroes onsetForDetector
--      until rms/noiseFloor >= 0.8; a quiet distant source sits below the knee,
--      so even the Dart IOI detector is starved.
--
-- This arm shifts all three into a low-SNR regime for 1.3.1 ONLY, so we can see
-- whether cold-start-at-distance becomes usable. It is intentionally MULTI-lever
-- (get it working first, then isolate the one that mattered) — each column below
-- can be reverted independently to NULL to peel a lever back.
--
-- No app code changed: every key already exists in DspParams with hard clamps,
-- fans out through applyRemoteConfig / nativeConfigMap, and is dark-launched.
-- The DB simply never carried columns for them, so config could not push them.
--
-- Guard metrics vs the close-mic baseline (must NOT regress):
--   * false beats during real silence / crowd chatter — the lower gate + lower
--     OSF threshold are the risk here; silence hysteresis (mask <0.15 enter,
--     >=0.20 exit) + native_silence_rms still guard, but WATCH for phantom swaps
--     in breakdowns.
--   * BPM jumps/min must NOT rise; lock% >= 93; freeze <= 0.3%; wd ~0.
--   * swaps/min in the close-mic case must stay ~ baseline (no new false onsets).
-- Target improvement: cold-start lock succeeds at ~2 m from a directional speaker
-- (measure: time-to-first-lock and lock% for sessions that start below the old
-- gate). If close-mic guards hold and distance improves -> isolate + promote.
-- If close-mic regresses -> raise native_osf_beat_thresh / aa_ng_knee back first
-- (they carry the false-beat risk), keep native_adaptive_osf_ios (warmup-only).
--
-- Dark-launch safety: every column is nullable; NULL leaves the compiled-in Dart
-- default for all other versions and until the UPDATE runs. upsertDspVersionConfig
-- does not write any of these columns, so a session start will not clobber them.

alter table public.dsp_version_config
  add column if not exists native_osf_beat_thresh  double precision;
alter table public.dsp_version_config
  add column if not exists native_adaptive_osf_ios double precision;
alter table public.dsp_version_config
  add column if not exists aa_ng_knee              double precision;

comment on column public.dsp_version_config.native_osf_beat_thresh is
  'Normalized OSF above which the native PLL fires a beat. Dart default 0.70 (close-mic). Lower = quieter/distant kicks fire at cold start, before adaptive OSF warms up; risk is false beats in near-silence. Clamp [0.45, 0.90]. NULL = Dart default.';
comment on column public.dsp_version_config.native_adaptive_osf_ios is
  'iOS-only gate for the adaptive OSF threshold (p50+k*(p90-p50), lowers-only). iOS activates it only when BOTH native_adaptive_osf_enabled and this are >=0.5; Android ignores. >=0.5 on. NULL = Dart default (0 = iOS stuck on fixed threshold).';
comment on column public.dsp_version_config.aa_ng_knee is
  'SNR ratio (rms/noiseFloor) where the Dart noise gate starts to open; fully open at knee+aa_ng_slope. Dart default 0.8. Lower = the gate passes onsets from low-SNR distant sources instead of zeroing them. Clamp [0.3, 1.5]. NULL = Dart default.';

-- B-arm: low-SNR / distance sensitivity profile for the current build only.
update public.dsp_version_config set
    native_osf_beat_thresh  = 0.55,   -- 0.70 -> 0.55 : distant kick fires cold
    native_adaptive_osf_ios = 1,      -- iOS gets adaptive lowering (Android already on)
    aa_ng_knee              = 0.60     -- 0.80 -> 0.60 : open Dart gate for low SNR
  where app_version = '1.3.1';
