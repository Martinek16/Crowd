# issue-2 — the screen's noise gate drops four native fields on quiet frames

**Status:** found while building the eval (2026-09-30). **Not changed.** For the analyst: it
needs an eval track that is quiet enough (a `quiet_` corpus track).

## Symptom (expected, not yet observed)

In a quiet or distant room the phase source for BarCadence can differ from a loud room
playing the same music.

## Evidence

`applyAnalyzedNoiseGate` (`lib/audio/analyzed_noise_gate.dart`) rebuilds `AudioFeatures`
whenever raw rms < 0.020 (`VisualizerScreen._noiseFloorRms`). The rebuild copies the tempo,
phase, beat, OSF, bass and stale fields. It does **not** copy `nativeSalience`,
`nativePllBpm`, `nativeBankBpm` or `nativeBankConf`, so on those frames all four are null.

Readers that change behaviour because of this:

- `SwapEffect` → `PhaseSourceSelector.pllLive(pllBpm: a.raw.nativePllBpm ?? a.nativeBpmRaw)`.
  `bl_phase_live` is ON on 1.6.7 (v2 row 8). On gated frames the PLL is judged against the
  bank's smoothed tempo instead of its own.
- `SwapEffect._srcAgree` has the same fallback (it only matters with `bl_src_consistency`,
  which is off).

Distant playback measures raw rms 0.003–0.008 (comment in `visualizer_effects.dart`, RMS
gate), so in that case the gate is closed most of the time.

`AudioAnalyzer` is not affected: it runs before the gate. `tools/replay_show.dart` never
applied the gate, so older offline results did not see this either. `make eval` does apply it.

## Proposed change (one)

Copy the four fields through in `applyAnalyzedNoiseGate`. They are not amplitude features,
the same reason the other native fields are already kept.

## Expected metric effect

On `quiet_` tracks: `on_beat` and `latency` unchanged or better. On loud tracks: byte-identical
event logs, because the gate never closes there.
