# issue-9 — on a tempo ramp every tempo estimate lags ~3 % (SPEC R2)

**Status:** investigated 2026-10-01, no change. Priority low unless real material ramps this fast.

## Symptom

`synth_tempo_ramp_down_140_95` / `ramp_up_100_140` (45 BPM over ~60 s): swaps slide up to
230 ms early, then snap back; on_beat 25–56 % on eval and on the phone.

## Evidence

Every tempo source, logged every 0.5 s against the true beat period (eval, calm + warm + window):

| t | true | published | BEX | Dart IOI | periodicity | native |
|---|---|---|---|---|---|---|
| ramp down, 40 s | 121.2 | +2.8 % | +2.8 % | +1.8 % | +3.1 % | +2.3 % |
| ramp up, 40 s | 116.7 | −2.5 % | −2.5 % | −3.5 % | −1.2 % | −2.3 % |
| both, 80 s (ramp over) | — | ±0.4 % | ±0.4 % | ±2.4 % | ±0.3 % | octave |

The phase trackers run at the published tempo, so a 3 % tempo error becomes a phase that slides
~15 ms per beat until a re-snap — the sawtooth. `bp_tempo_hold` = 0 and `tc_consensus` = 1 give
byte-identical scores on these tracks (the lag is not in the arbiter). `bl_freq_gain` is what
partly follows the ramp today (issue-8).

## Root cause

All estimators average over multi-second windows; on a ramp of 0.7 BPM/s their output is the
tempo of ~4–5 s ago. Not a bug in one module.

## Options (not done)

1. Velocity compensation: published bpm + `BeatClock._bpmVelocity` × the estimator's group delay.
   New mechanism, Level 3 — needs a design and tests that try to break it on jumps (a jump must not
   be extrapolated).
2. Leave it: a DJ pitch ride of a few BPM over 30 s lags ~0.1–0.3 %, under the phase gain's reach.
   Worth doing only if live material (bands accelerating) shows it in the field.

**Revert:** nothing changed.
