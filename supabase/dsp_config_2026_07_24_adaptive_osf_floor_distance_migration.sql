-- Adaptive-OSF floor: distance-only swap-density lever (1.3.1).
--
-- FIELD REPORT (2026-07-24, follow-up to the low-SNR B-arm): with the B-arm on,
-- the app is usable at distance, but the user observes that the FURTHER the
-- phone is from the source, the FEWER effect swaps happen. Close-mic it swaps
-- only on the biggest beats (BY DESIGN and well-liked); past ~1 m the swap rate
-- progressively drops. This is the SNR ceiling: the native adaptive OSF
-- threshold is `p50 + k*(p90-p50)` clamped to [floor, osfBeatThresh]. The FLOOR
-- (hard-coded 0.35 until now) only binds when the OSF distribution is compressed
-- and low — i.e. AT DISTANCE. Close-mic the threshold is p90-driven (~0.55) and
-- never reaches the floor, so lowering the floor changes distant behavior ONLY.
--
-- This arm exposes the floor as `native_adaptive_osf_floor` (new code: parsed in
-- both AudioReactivePlugin.kt/.swift, clamped in DspParams, dark-launched at the
-- old 0.35 default) and lowers it to 0.28 for 1.3.1. Effect: weak distant kicks
-- that previously sat between 0.28 and 0.35 now clear the adaptive threshold and
-- fire, producing more swaps far from the source. Close-mic swaps/min unchanged.
--
-- Guard metrics vs the current B-arm baseline (must NOT regress):
--   * close-mic swaps/min unchanged (the floor must not bind there — if it does,
--     something upstream compressed the close-mic distribution; investigate).
--   * false beats in true silence stay ~0: the adaptive ring only fills on
--     non-silent frames (`!isSilent` guard), so the silence gate still caps this.
--   * BPM jumps/min must NOT rise materially; lock% >= 93; wd ~0.
-- Target: at ~1-2 m the effect keeps changing (more swaps than the B-arm alone),
-- with the light show still looking clean (judge by visuals, not raw counts).
-- If distant swaps look chaotic/ungrounded -> raise the floor back toward 0.35.
--
-- Dark-launch safety: nullable column; NULL leaves the compiled-in 0.35 default
-- for all other versions and until the UPDATE runs. upsertDspVersionConfig does
-- not write this column, so a session start will not clobber it. The native
-- clamp uses min(floor, osfBeatThresh) so an out-of-order value can never make
-- the coerce/ clamp bounds invert.

alter table public.dsp_version_config
  add column if not exists native_adaptive_osf_floor double precision;

comment on column public.dsp_version_config.native_adaptive_osf_floor is
  'Lower clamp of the native adaptive OSF threshold (p50+k*(p90-p50) clamped to [floor, osfBeatThresh]). The floor only binds when the OSF distribution is compressed and low (i.e. at distance/low SNR); close-mic the threshold is p90-driven and never reaches it. Lower = weak distant kicks fire => more effect swaps far from the source, close-mic unchanged. Dart default 0.35. Clamp [0.20, 0.50]. NULL = Dart default.';

-- Distance swap-density arm for the current build only.
update public.dsp_version_config set
    native_adaptive_osf_floor = 0.28   -- 0.35 -> 0.28 : weak distant kicks fire
  where app_version = '1.3.1';
