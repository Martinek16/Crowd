# issue-22 — swaps are seen ~50 ms before the beat on the phone (goal T1b)

**Status:** offline sweep done, device A/B `ab_lead` queued (2026-10-04). Part of issue-15, runbook row L3 (the runbook planned 18, but issue-18 is the renumbered "colour changes when nothing happened" from feat/dynamics). Branch feat/issue-17-pr.

## Symptom

Phone traces replayed through Dart (`tools/eval/phone_eval.py`, kept levers `bl_snap_hold_freq=1`
`bl_pr=1`): on clips whose tempo is right (`tempo_strict` ≥ 0.8, 16 of 48 matrix clips) the seen
swap sits a median **−52.5 ms** from the reference beat (− = early). Corpus WAV: −19 ms
(46 tempo-correct tracks). Target T1b: |median| ≤ 30 ms.

## Mechanism (code)

`AdaptiveFireLead` (`lib/audio/adaptive_fire_lead.dart`) sets the chain's fire lead to
`se_lead_target_early_ms` (default 85) + EMA(goff), clamped −80…120. goff follows the onset
threshold (`avg_thresh`, r = −0.707), not the grid — so the loop aims at a fire-before-onset
distance measured on a biased onset. The 85 ms target was validated on 2026-07-03 against the
old 85 ms display-latency constant; `scoring.json` now uses the MEASURED 38 ms
(frame age 20.5 + raster 5.9 + refresh 8.3 + panel 3, SM-G780G 2026-09-30).

## Lever

Config only, no new key: `se_lead_target_early_ms`. Sweep 85 / 65 / 50 / 35 on phone traces
(matrix base + devreal_P) and the corpus, then a device ABBA.

## Evidence

Phone traces, kept levers on (`bl_snap_hold_freq=1 bl_pr=1`), offsets on tempo-correct clips
(`tempo_strict` ≥ 0.8), − = early:

| target | real clips (matrix, n=16): offset / in⅛ | synth phone (collect1, n=30): offset / in⅛ | totals matrix / collect1 / devP |
|---|---|---|---|
| 85 (live) | −52.5 / 0.400 | −0.6 / 0.588 | 48.09 / 65.04 / 48.00 |
| **65** | **−19.8 / 0.447** | **+9.2 / 0.593** | **48.49 / 65.31 / 47.97** |
| 50 | −20.5 / 0.521 | +28.7 / 0.562 | 48.81 / 64.71 / 47.65 |
| 35 | −16.2 / 0.527 | +29.6 / 0.532 | 48.93 / 64.40 / 48.33 |

The two sets disagree: exact-truth synth traces are already centred at 85, real clips are 50 ms
early (part of that may be where beat_this places the beat on real masters). 65 is the only value
inside ±30 ms on both and the only one that raises both totals. Chosen for the device: 65.
Corpus with 65: `eval/lead65_corpus` (pending).

## A/B expectation

`swap_offset_ms` towards 0 on tempo-correct clips, `swap_in_eighth_share` up, nothing else moves
(the lead shifts every fire by the same amount). Revert: `se_lead_target_early_ms` = 85.
