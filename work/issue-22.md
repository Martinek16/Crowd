# issue-22 — swaps are seen ~50 ms before the beat on the phone (goal T1b)

**Status:** lever rejected 2026-10-04 (lead target fails the eval gate); the real-clip offset is OPEN — not reference bias. Part of issue-15, runbook row L3 (the runbook planned 18, but issue-18 is the renumbered "colour changes when nothing happened" from feat/dynamics). Branch feat/issue-17-pr.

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
early. 65 is the only value
inside ±30 ms on both and the only one that raises both totals. Chosen for the device: 65.
Corpus with 65 (`eval/lead65_corpus` vs `eval/i17f_pr3`): total 63.71 → 63.75, median offset
−18 → +8 ms, but **3 tracks below −2**: song_6 −6.3 (on_beat 0.83 → 0.41, offset −1.4 → +27.9),
vocal_beat_stops_120 −4.6 (−0.5 → +25.0), song_14 −4.5; song_11 +8.8 (−36.9 → +24.2).

## Verdict — lever rejected (2026-10-04)

Every set with EXACT truth puts the 85 ms target on the beat: corpus WAV tracks that were on the
beat sit at −0.5 … −1.4 ms, collect1 (synth through the phone mic) −0.6 ms. Moving the target
fails the eval gate on those tracks. `ab_lead` removed from the device queue before it ran.

Reference bias checked and REJECTED: beat_this (`final0`, the tracker behind the real-track
references) against the generator's exact beats on 9 synth tracks (edm, house, accents, open hat,
songs 1/6/11, band drums, piano chords): median +0.0 ms over 1358 beats, per track −13 … +12 ms
(script: `make_reference.track_beats` vs `reference.json` beats).

Open: why real masters read ~50 ms early and synth does not. Lead hypothesis to test next: the
adaptive lead is closed on goff, measured at the gated-onset RISING EDGE; on real masters
(soft attacks, sidechain swells, pre-beat risers) that edge comes earlier relative to the beat
than on synthetic one-sample attacks, so the loop fires earlier. A fix would have to change what
the loop measures (onset peak, not threshold crossing) — Level 3, needs the architect; the
target knob cannot fix it.

## A/B expectation

`swap_offset_ms` towards 0 on tempo-correct clips, `swap_in_eighth_share` up, nothing else moves
(the lead shifts every fire by the same amount). Revert: `se_lead_target_early_ms` = 85.
