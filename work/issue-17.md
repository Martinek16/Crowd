# issue-17 — on phone audio the grid sits on the "and" (SPEC R1 on-beat, goal T1)

**Status:** REJECTED on the device 2026-10-04 — stays dark (`bl_pr` = 0), never enable. Implemented
(ec573f8), review PASS after 3 rounds, offline gate passed, device A/B `ab_pr` failed (below). Part of issue-15.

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

## Device A/B `ab_pr` (2026-10-04, 1.6.7+110, JBL at 0.80, near + crowd, ABBA, 4 tracks × 2 rooms)

Report `eval/reports/ab_pr.md`. Score B − A: edm_running +5.0 / +6.4, edm_detection −0.4 / +2.5,
straight +7.7 / −2.7, entertainer +11.2 / 0.0 — but the A1–A2 spread reaches 31 points and the
target metric (on_beat in the report) went DOWN in 6 of 8 cells (straight near 0.38 → 0.14).

Paired replay of the SAME 32 phone traces through Dart (`phone_eval.py --matrix ab_pr`, off vs
`bl_pr=1`, no run-to-run noise): total 52.27 → 51.21, in⅛ 0.228 → 0.181. The resolver changed 5
traces: 1 up (edm_detection near_1 0.08 → 0.39), 4 down — straight near_1 0.68 → 0.05, near_3
0.69 → 0.00, edm_detection near_3 0.43 → 0.06. It moved leaders that were ON the beat onto the
"and". On the 2026-10-03 recordings (matrix `base`, devreal_P) it helped; on these it hurts. These
were recorded at 0.80 volume AND under a blanket the owner put over the phone and the JBL (owner,
2026-10-04 evening): highs/b1 on the same near track −1…−2 dB on 10-03, −6…−10 dB in ab_pr, so the
band 1–4 balance it relies on had shifted. Either way it is not robust to the room.

Verdict (runbook: no T1 move on the device = revert, not retune): rejected. The score gain was the
run-to-run noise. Phase on the device is still at chance in both arms (in⅛ ≈ 0.2, chance 0.25) — the
dominant open defect of T1.
