# issue-8 — BarCadence's frequency term winds up on quiet, sparse material (SPEC R1 on-beat)

**Status:** CLOSED 2026-10-01 — the device contradicts the eval. Keep `bl_freq_gain` 0.006. No code
change. The eval is missing something the phone has (below).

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

## Device A/B (SM-G780G, APK abb3c0b, interleaved per track)

Both arms: calm + `bl_op_warm` + `bc_confirm_window_frac` 0.25 + `ng_floor_rms` 0.003 +
`se_silent_adaptive`; B adds `bl_freq_gain` 0.

| track | A (0.006) | B (0) |
|---|---|---|
| gs_d2_120_calm | 79.0 | 75.3 |
| break_t4_128_break | 91.2 | 93.6 |
| tempo_t2_124_jump128 | 71.5 | 71.7 |
| gs_t5_128_break100 | 83.2 | 81.9 |
| tempo_ramp_up_100_140 | 80.8 | 74.3 |
| tempo_ramp_down_140_95 | 70.9 | 68.0 |
| gs_d1_128_builddrop / break_drums_fade_124 | see eval/dev_fg* | |
| mean of 8 | **78.69** | 77.61 |

d2 on the phone, median swap offset per section 5–30 / 30–60 / 60–90 s: A −36 / −8 / +13 ms (no
drift at all), B −51 / −87 / −73 ms. Without the frequency term the phone runs a steady ~70 ms
early. The phone's reported tempo is only ~0.1 % high (120.1, 128.0, 124.1), which explains ~10 ms
at `steadyPhaseGain` 0.04, not 70 — the integrator is absorbing a constant offset the eval does not
have. Until the eval models that (device clock / delivery timing), eval-only evidence on the
BarCadence loop gains is not enough to change them.

**Revert:** nothing changed.
