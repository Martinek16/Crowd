# issue-15 — the show works in every condition: fixed goals, test matrix, weak points first

**Status:** goals set 2026-10-03, baseline running. Branch `feat/all-conditions` (from
`feat/dynamics` 889190f, worktree `C:\Crowd\crowd_test`). Nothing merged to main.

## Owner (2026-10-03)

"Do what you think is best so that it works in the end. Check everything, mostly the weak
points: exact — not late, not early — clear changes, no freezing. Dynamic, not the same thing
every time. First set the goals, then bring in all the agents, and do not keep changing things
in between."

## Goals — frozen for this effort

The goals are SPEC.md rules turned into pass/fail numbers. They do not move while the work runs;
only the owner changes them. "Clear beat" = `fotf_`, `drop_`, `band_`, `edm`, `gs_*`, `synth_song_*`
pulse parts; "hard" = piano, guitar, waltz, orchestral, ballad, rubato.

| id | what the owner sees | metric (tools/eval/metrics.py) | target |
|---|---|---|---|
| T1 | on time, not late, not early | `on_beat` in pulse | clear ≥ 80, hard ≥ 60 (device) |
| T1b | | `grid_lag_ms` (signed, the grid against the beat) | \|median over tracks\| ≤ 30 ms on the device |
| T2 | follows the real tempo | `tempo` strict ±4 % | clear ≥ 90, hard: octave-tolerant ≥ 80 |
| T3 | never freezes while music plays | `pulse_max_hold_s` | ≤ 5 s on every pulse track |
| T4 | calm when there is no beat | `calm` gate (no forced swap, on grid, ≥ 4 beats) | 0 FAIL on tracks whose reference is checked |
| T5 | starts fast | `latency` gate: first stable swap | ≤ 5 s on every track; median ≤ 2.5 s |
| T6 | clear, regular changes | `stride` | ≥ 95 |
| T7 | every room | device score per condition vs. medium/near | no track −10 or worse, no FAIL that appears only in one condition |
| T8 | real phone mic | `field_eval.py` on the field traces | no hold > 5 s; NO PULSE share on clear-beat traces ≤ 10 % |
| T9 | same input, same show | `deterministic` | true on every track |

## Method — so nothing churns

1. Baseline once: offline eval on the whole corpus (synth 52 + synth_mus 14 + real 13), field_eval,
   device matrix on the installed build. Every later number is compared against it.
2. Reference check first: a real track's score counts only after its `reference.png` and pulse
   segments are checked (overrides.json where the tracker is wrong).
3. Weak points ranked by (goals missed × tracks affected). One lever at a time, worst first.
4. Every lever: its own `work/issue-<n>.md`, dark flag, unit tests that try to break it, offline eval
   ≥ base with no track −2, field_eval not worse, then the device — two arms back to back, two
   repetitions each, the same conditions. Adversarial review before it counts as done.
5. A lever that does not move its goal on the device is reverted, not tuned again.

## Conditions matrix (device)

To be fixed by the field-test protocol below (volume × distance × background noise).

## Baseline

(pending)
