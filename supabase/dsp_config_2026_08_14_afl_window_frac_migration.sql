-- 2026-08-14 — afl_window_frac: beat-relative acceptance window for the goff
-- samples that drive AdaptiveFireLead. Dark launch (0 = inert, bit-exact
-- legacy path). Owner report: "ni konsistentna, nekaj casa zadeva potem pa
-- mesa" — the swap hits for a while, then scatters.
--
-- Measurement (sessions 49316a46, 111 windows; 653d8e0c, 47 windows):
--   * goff_sd WITHIN a 10 s window averages 108-122 ms and peaks at 190-210 ms,
--     while the sd of the per-window MEAN is only 27-32 ms. The offset is
--     scattered, not merely mis-estimated — a bias lever cannot fix this.
--   * the dominant sphase bin WANDERS: bins 6/7 (before the beat) at t=70-130 s,
--     bins 0/1 (after) at t=260-270 and 320-340, bin 5 (mid-beat) at t=390-400,
--     fully scattered at t=430.
--   * the emitted lead swings 47 -> 120 (clamp) -> 49 ms within one minute;
--     per-window goff swings -119 to +35 ms.
--   * rescue paths are NOT involved: uc 640 of 644 swaps, wd 1, tx 3, ucm 0.
--     The scatter lives in the chain's own lead, not in the watchdog.
--   * the worst windows (goff_sd 190-210 ms) sit at bpm ~= 90 — the half-tempo
--     region, where the beat is 645 ms.
--
-- Cause: AdaptiveFireLead.addSample accepts any |goff| <= 400 ms. That is wider
-- than a quarter beat at every tempo this material runs and wider than half a
-- beat below 75 BPM. When the grid sits an octave low the onsets arrive in two
-- humps — one at the grid beat, one half a beat away — and an EMA over both
-- settles in the VALLEY between them, i.e. at a lead that is wrong for every
-- onset. That is exactly "hits for a while, then mixes".
--
-- The lever: reject a sample further than afl_window_frac of a beat from the
-- grid. Such a sample is closer to the mid-point than to the beat, so it is
-- evidence about a DIFFERENT onset, not about alignment. 0.25 = a quarter beat.
-- The fixed +-400 ms filter still applies on top.
--
-- A/B expectation: goff_sd drops (the within-window scatter is the target
-- metric), the per-window dominant sphase bin stops wandering and the emitted
-- lead stops swinging into its 120 ms clamp. avg_bpm, swaps/beat and the
-- beat-gap histogram must NOT move — this lever only filters what the lead
-- loop learns from.
--
-- REVERT: update public.dsp_version_config
--            set afl_window_frac = 0 where app_version = '1.4.7';

alter table public.dsp_version_config
  add column if not exists afl_window_frac double precision default 0;

update public.dsp_version_config
  set afl_window_frac = 0.25
  where app_version = '1.4.7';
