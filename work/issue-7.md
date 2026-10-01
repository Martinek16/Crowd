# issue-7 — the colour freezes when the music is quiet (CLAUDE.md rule 7, SPEC G12)

**Status:** change made, dark (`ng_floor_rms`, `se_silent_adaptive`), on `infra/eval-system`.
Offline confirmed; first device A/B done (below), reviewer PASS (83065ea).

## Symptom

Device-test 2026-09-30/10-01 on SM-G780G: with the speaker 8.5 dB quieter (phone raw rms median
0.009 instead of 0.024–0.035; at night 0.002–0.009) one colour held for 20–85 s on 8 of 12
tracks while a steady beat played (`synth_tempo_ramp_up_100_140`: 1 swap in 90 s). Same arm on
the louder run the evening before: longest hold ~5 s. Confirmed again on APK `cd75a30`
(`eval/device_ngA`).

## Evidence

- Not the flags: the bisect on the same APK froze with `calm_enabled` alone, with
  `bl_op_warm`, and with `bc_confirm_window_frac`. Only the mic level changed (`rms`/`pk` rows).
- Reproduced offline: the played ramp at −26 dB (file rms ≈ 0.009) gives 2 swaps vs 179 at
  full level. The block reason is `hd` (`bl_heard`) 175 times.
- `pulse_max_hold_s` (new eval metric) on the device runs: ~5 s before, 20–85 s after.

## Root cause

`applyAnalyzedNoiseGate` (screen floor raw rms 0.020, fixed since the first commit) scales
`nativeOsf` by rms / floor (0.45 at 0.009) and drops `nativeIsBeat` under 0.6. BeatPresence's
onset edge needs `nativeOsf` ≥ 0.55, so no onset is ever "heard"; `bl_heard` (live = 1) then
blocks every BarCadence swap and the watchdog. The room itself reads raw rms 0.0001, so the
floor sits ~200× above the ambient noise of this phone, and where it sits relative to music
depends on each phone's microphone sensitivity.

## Change (one)

`ng_floor_rms` (`analyzed_noise_gate.dart`, `noiseFloorFromConfig`): the floor becomes a remote
key, default 0.020, clamp [0.0005, 0.05]. The eval runner applies it the same way.

Tried and dropped: `ng_native_pass` (let only the native onset through the gate): quiet corpus
73.05, holds > 5 s on 11 tracks — the other gated features still starve BarCadence.

## Result (offline: the corpus at −26 dB, calm on)

| arm | total | tracks with a hold > 5 s in `pulse` |
|---|---|---|
| floor 0.020 (live) | 76.32 | 17 |
| 0.003 | 77.45 | 5 |
| 0.001 | 77.89 | 5 |
| 0.0005 | 77.98 | 5 |

Proposed B arm: 0.001. It is ~10× this room's noise and well below any music level measured, so
the absolute floor no longer decides; silence is left to the effect's noise-floor-relative
`_rmsGate`, BeatPresence's `silent` test and calm — which do not depend on the microphone's
sensitivity. Pink-noise control: 0.0005 and 0.003 behave the same (calm grid swaps only).

Left over (not this gate): quiet passages with no OSF edges at all (ballad, the build of
`d1_128_builddrop` 13–30 s, the intros of `drop_edm_128` and `d3_124_contrast`) still hold 11–29 s.

## Device A/B (SM-G780G, APK 425497d, 2026-10-01, interleaved per track)

A = calm + `bl_op_warm` + `bc_confirm_window_frac` 0.25; B = A + `ng_floor_rms` 0.001. The speaker was
at a medium level this time (raw rms 0.013–0.048), so neither arm froze (longest hold ≤ 5 s).

| track | A | B |
|---|---|---|
| drop_edm_128 | 65.9 | **93.1** |
| fotf_b3_124_house | 78.5 | 85.8 |
| tempo_ramp_up_100_140 | 76.8 | 78.8 |
| vocal_bridge_124_98 | 85.1 | 86.2 |
| gs_d1_128_builddrop | 83.2 | 82.3 |
| break_drums_fade_124 | **81.4** | 65.8 |
| speech_n3 / piano_s1 | 100 / 100 | 100 / 100 |
| mean | 83.85 | 86.50 |

drums_fade: in B the fading drum tail (reference `no_pulse`) is still heard as a pulse, so 7 swaps
land under 4 beats apart there; the 0.020 floor used to mute that tail into calm. One run per arm —
the same signal gave on_beat 58 vs 96 % on fotf between arms, so single-track deltas are noisy.

## Proposal for the owner (SPEC is owner-only)

The eval had no never-freeze measure in `pulse`: the 85 s hold above scored 82.8, because
`on_beat`, `beat_f` and `tempo` do not look at how often the colour changes. `pulse_max_hold_s`
is now reported per track (not scored, not gated). Proposed SPEC Known-gap row and gate: a colour
hold > 5 s in `pulse` (watchdog 4.5 s) = FAIL. (Added to SPEC.md as G12 by mistake in `cd75a30`,
removed again — owner to decide.)

## Second absolute level: `silent` (2026-10-01)

With the floor out of the way the d1 groove at −26 dB still held 13–30 s: raw rms 0.0014, native
OSF ≥ 0.55 on 4.6 % of frames (full level: 4.9 %), yet `SwapEffect` marks a frame silent at raw
rms < 0.004 and BeatPresence drops its edges. Change (dark): `se_silent_adaptive` — silent = the
adaptive `_rmsGate` shut (noise-floor-relative, previous frame), fixed 0.004 when off.
Tests: `test/features/visualizer/silent_adaptive_wiring_test.dart` (quiet groove heard, loud
unchanged, near-silent room and a flat hum not heard).

| quiet corpus (−26 dB) | total | holds > 5 s |
|---|---|---|
| `ng_floor_rms` 0.001 | 77.89 | 5 |
| + `se_silent_adaptive` | 77.69 | 4 (drop_edm 29 → 1 s, d1 25 → 6.8 s) |

Full-level corpus: `se_silent_adaptive` changes nothing.

The two flags belong together: the effect's rms gate is fed the rms AFTER the screen gate, so with
`ng_floor_rms` at 0.020 `se_silent_adaptive` alone only opens at raw rms ≥ ~0.005. `ng_floor_rms` (any value 0.001–0.006)
moves `d2_120_calm` −10.6 and `d3_124_contrast` +4.4: the quiet middle of d2 is no longer muted,
and BarCadence's frequency integrator winds up on it — see work/issue-8.md.

Same 0.004 is used for BeatPresence inside `audio_analyzer.dart` (`bp_tempo_hold`) — not changed.

**Revert:** remove `ng_floor_rms` (Dart default 0.020) and `se_silent_adaptive`.
