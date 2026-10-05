# issue-16 — a phase snap winds BarCadence's period integral up (SPEC R1 on-beat, goal T1)

**Status:** fixed dark 2026-10-03 (`bl_snap_hold_freq`, default off), adversarial review PASS
(5 minors fixed). Offline eval gate passed; phone-trace replay mildly positive. Device A/B pending.
Part of issue-15.

## Symptom

real_fotf_edm_detection_mode: the swaps slide +177 → −54 ms over 24–81 s, jump to +119 at 92 s,
slide again — while the published tempo is right (128.0 vs reference 127.99) and the bass onset
tracker sits +0…+25 ms from the reference beat the whole time.

## Root cause

`bar_cadence.dart:567` sets the phase gain to 1 on a snap (`snapNextObservation()`); lines 576–577
scale the period (frequency) update by `(g/phaseGain)²` whenever `steadyWeight > 0`. With g = 1
that is (1/0.15)² ≈ 44×: one snap of e = +211 ms moved `_periodAdjMs` 6.27 → 23.66 ms (+5 % period,
clamped). The flywheel then walks ~20 ms/beat away from the tracker until three large errors reset
the steady weight and the integral unwinds at `bl_freq_gain` over ~18 s.

Snaps come from the phase-source selector entering a tracker (`visualizer_effects.dart:3155`), the
`bl_heard` hit (2872, live, often), calm exit (2653), evidence gate (2666). Corpus: 855 snaps, 228
with steady weight > 0, 89 move the period ≥ 1 %, on 33 of 78 tracks.

## Fix

`bl_snap_hold_freq` (≥ 0.5 = on, default 0): a snap moves the phase only; the period integral is
not touched on that observation. Loop gains unchanged (issue-8: never change them on eval alone);
the integral still learns from every normal observation.

## Evidence (offline replay, prototype)

Total 63.28 → 63.65, no track −2 or worse (worst x2 −1.70); band_drums_inout +9.8,
edm_detection +4.0, song_6 +3.6. Closed-loop test: worst |error| 8–60 beats after a +200 ms snap
141.75 ms → 13.25 ms.

## Result on the final code

- Offline (`eval/arm_shf`, 78 tracks × 2 runs, deterministic): total 63.28 → 63.65, no track −2 or
  worse (worst x2 −1.7, song_16 −1.2, songwriter −1.0); band_drums_inout +9.8, edm_detection +4.0,
  song_6 +3.6, song_8 +3.0; on_beat share 0.638 → 0.656; tempo unchanged.
- Phone traces (`tools/eval/phone_eval.py`, 13 real tracks recorded through the SM-G780G mic,
  `eval/phone/base2` vs `shf`): 46.22 → 46.66; entertainer +4.5 (on_beat 35 → 59),
  edm_detection +1.75 (34 → 46), mountain_king −1.2 (41 → 33), others within ±0.6.
- verify.py OK (analyze clean, test/audio + test/features/visualizer 1490 green).

## A/B expectation

Telemetry/show log: fewer long phase slides after a source change; `swap_in_eighth_share` up on
tracks with snaps. Revert: `bl_snap_hold_freq` = 0.

## Device A/B (`ab_shf`, 2026-10-04, APK 1.6.7+109, SM-G780G + JBL, near, ABBA, 4 tracks × 4 runs)

Report: `eval/reports/ab_shf.md`. A = live config, B = live + `bl_snap_hold_freq=1`.

| track | A score | B score | Δ | A1–A2 spread | on_beat A → B | tempo A → B |
|---|---|---|---|---|---|---|
| edm_running_breakdown | 31.9 | 40.8 | +9.0 | 3.5 | 0.20 → 0.25 | 0.26 → 0.29 |
| fotf_edm_detection_mode | 51.5 | 53.9 | +2.4 | 7.5 | 0.15 → 0.29 | 0.93 → 0.92 |
| fotf_straight_to_the_light | 66.7 | 67.8 | +1.1 | 2.4 | 0.09 → 0.11 | 0.93 → 0.93 |
| piano_entertainer | 61.9 | 62.2 | +0.3 | 2.9 | 0.37 → 0.48 | 0.66 → 0.58 |

B ≥ A on all four tracks, no cell below A; beyond the A–A spread only on edm_running (+9.0).
Runbook rule (target moves in ≥ 2/3 of cells beyond the spread) is NOT met — the lever is a bug fix
(the snap wound the period integral ×44), not a tuning lever, and it costs nothing on the device.
Paired replay of the SAME 16 phone traces (`phone_eval.py --matrix ab_shf`, off vs on): 53.77 →
53.76, 5 traces change by < 0.5 point, in⅛ 0.208 → 0.207. The +9.0 on edm_running above was
run-to-run noise. Verdict: NEUTRAL on the device — no visible effect either way; keep dark as a
correctness fix (the snap no longer winds the integral) only if the owner wants it, otherwise it
is a candidate for removal (CLAUDE.md eval rule 2). Phase is
still the problem on the device: `lag` is −100 … −200 ms in both arms (issue-17/18).
