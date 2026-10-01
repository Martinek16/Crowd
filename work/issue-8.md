# issue-8 — BarCadence's frequency term winds up on quiet, sparse material (SPEC R1 on-beat)

**Status:** found offline 2026-10-01, no code change. Candidate: config `bl_freq_gain` (existing
key, Dart default 0.006). Device A/B pending.

## Symptom

`synth_gs_d2_120_calm` (house 0–30 s, kick 0.2 + hat on the "and" 30–60 s, house 60–90 s) at
full level: with the quiet middle no longer muted by the screen gate (`ng_floor_rms` at any
value 0.001–0.006, work/issue-7.md) the swaps slide from +22 to +120 ms late over 30–60 s and stay
+80–110 ms late through the loud house at 60–90 s. on_beat 96 → 40 %, score 83.5 → 73.0.

## Evidence

- Same phase source in both arms (`bass` tracker, `blsw` rows), same lead (59.4 ms), clock
  `locked` throughout — the phase observations are not what changed.
- The slide is linear (~1 % of the period per beat), the signature of a period error, and it
  survives 30 s of clean kicks afterwards: an integrator that wound up, not a phase error.
- `bl_freq_gain` = 0 on the same arm: the slide is gone (−37…+24 ms throughout), score 83.61.

## Root cause

`_periodAdjMs += freqGain · e` (`bar_cadence.dart:577/646`) integrates every observed phase
error into the period, also while the observations come from a quiet, sparse passage whose
phase evidence is weak. The integral then holds the flywheel off the grid; the proportional term
(`steadyPhaseGain` 0.04 in a steady section) is too weak to pull it back.

## Measured (eval, calm + `bl_op_warm` + `bc_confirm_window_frac` 0.25 + `ng_floor_rms` 0.003 + `se_silent_adaptive`)

| `bl_freq_gain` | 27 tracks | 8 affected tracks |
|---|---|---|
| 0.006 (default) | 80.94 | 77.52 |
| 0.004 | — | 78.54 |
| 0.002 | — | 78.97 |
| 0 | **81.58** | **79.63** |

At 0: `t4_128_break` +6.4, `d2_120_calm` +10.6, `t2_124_jump128` +5.1, `t5_128_break100` +3.1;
`ramp_up_100_140` −3.6, `ramp_down_140_95` −2.6, `d1_128_builddrop` −3.0 (the integrator is
what follows a ramp — reported bpm lags ~3 % there, see the ramp finding in the CHANGELOG).

## Options

1. Config only: `bl_freq_gain` = 0 (removes the term; ramps pay ~3 points).
2. Anti-windup: integrate only on trusted observations (e.g. not in calm, not while the phase
   source is below its confidence) — keeps the ramp benefit. Needs a design + tests.

**Revert:** remove the key (Dart default 0.006).
