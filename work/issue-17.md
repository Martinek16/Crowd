# issue-17 — on phone audio the grid sits on the "and" (SPEC R1 on-beat, goal T1)

**Status:** implemented (ec573f8), adversarial review PASS after 3 rounds, offline gate passed,
device A/B `ab_pr` running on 1.6.7+110 (2026-10-04). Dark flag `bl_pr`. Part of issue-15.

## Symptom

Phone clips (device matrix, SM-G780G + JBL): swaps are locked (vector strength 0.41) but often half
a beat off — straight_to_the_light +146…+240 ms in every room. Swaps within ±⅛ beat: 0.26 (chance 0.25).

## Root cause

On phone audio the selector's `nb` / `osf` trackers lead (`bass` rarely reaches confidence) and put
their beat on the "and" 50 % (matrix) / 68 % (devP) of the time: through a small speaker and a phone
mic the off-beat bass dominates the low band and off-beat hats the top band. The existing guard for
this (`bl_pl_antiphase`, rolling AntiphaseGuard) reads the b0+b1 rise — the band that peaks on the
"and" — so it never changed a trace (ab_flags).

## Fix

`PhaseResolver` takes `_apLive`'s slot: decides the side (0 or ½ beat) of an `nb`/`osf` leader from a
whitened sum of rises in bands 1–4 (sub band and hats excluded) folded in a 16-bin
OnsetPhaseTracker; flip after a hold + histogram ratio + 5-of-8 per-beat votes; a flip snaps the
phase only (`snapNextObservation(phaseOnly: true)` — never winds the period integral, issue-16).
Removed: `bl_pl_antiphase`, `_apLive*`, `AntiphaseGuard.rolling` / `bc_antiphase_rolling`.
Knobs: `bl_pr` (enable, default 0), `bl_pr_ratio` (1.3, 1.1–3), `bl_pr_hold_beats` (4, 1–32).

## Evidence (prototype "v5", with bl_snap_hold_freq=1)

The whitened band 1–4 attack is on the beat 80 % (matrix) / 85 % (devP) of frames, −7 / −2 ms.
Offline 63.65 → 63.78, no track −2 (edm_running +7.5, straight +2.2). Phone in⅛ 0.260 → 0.277
(42 clips), 0.306 → 0.399 (devP); random onsets: 0 flips in 8 seeds × 96 beats.

## Evidence on the shipped code (ec573f8, both arms `bl_snap_hold_freq=1`, 2026-10-04)

| set | off | `bl_pr=1` | in⅛ off → pr | on_beat off → pr | worst track |
|---|---|---|---|---|---|
| corpus `eval/i17f_off` / `i17f_pr3` (78) | 63.65 | 63.71 | 0.612 → 0.616 | 0.656 → 0.660 | 0.0 (none −2) |
| phone matrix `eval/phone/i17f_*` (66 clips) | 47.73 | 48.09 | 0.297 → 0.311 | 0.323 → 0.339 | entertainer −0.4 |
| phone devreal_P `i17fdp_*` (13 tracks) | 46.66 | 48.00 | 0.306 → 0.399 | 0.344 → 0.440 | 0.0 |

Best: straight_to_the_light +15.3 (devP), +10.8 (matrix clip); edm_detection +9.2; tempo unchanged
everywhere. The review fixes (leader switch without snap, 200 ms gap clamp, same-leader tempo reset
snaps phase-only, `pr_flip` event) did not change any eval number.

Review (adversarial-reviewer): round 1 MAJOR — a leader switch at k=2 requested a gain-1 snap
(two half-beat lurches in ~4 s); round 2 MAJOR — the same-leader tempo reset then lost its
phase-only snap and would wind the period integral; round 3 PASS.

## A/B expectation

`swap_in_eighth_share` up on clear-beat phone material where nb/osf lead; no change where bass leads
(collect1 synth identical). Device A/B decides; no T1 move = revert, not retune. Revert: `bl_pr` = 0.
