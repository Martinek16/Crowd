# issue-4 — the grid's beat is ~150 ms after the audio beat

**Status:** open. Owner (2026-09-30): wait for the real corpus, so the fix is measured on
real music. After this one comes issue-2.

## Symptom

The published grid (the native PLL phase that `AnalyzedAudio.beatPhase` carries) wraps
around 150 ms after the real beat. Swaps land on the beat only because the fire lead (target
90 ms plus the adaptive term) pulls them forward, and that takes several seconds to settle
(issue-5).

## Evidence

`make eval`, 2026-09-30, `synth_fotf_b3_124_house` (exact kicks at k·60/124 s):

- Grid beats minus reference beats: median **+152 ms**, IQR 134–172 ms.
- Raw beat F-measure 0.0 at ±70 ms, 1.0-class after the median is removed. The grid tracks
  the beat; it is only late.
- `grid_lag_ms` on the other pulse tracks: `synth_tempo_t2_124_jump128` +104.5 ms.
  All are in eval/score.json.

This is audio time, taken from the WAV's sample clock. No mic or display latency is
included, so the lag is the DSP's own.

## Root cause (to confirm)

Not traced yet. Candidates, in the order they sit in the chain:
1. The OSF peak detection and refractory.
2. The PLL phase anchor on OSF peaks (`updatePLL`).
3. The feature throttle (21 ms).

The analyst should compare `nativeBeatPhase` wraps against OSF peaks in `trace.run1.jsonl`.

## Proposed change

After the analysis, and only one change. The likely candidate is removing a constant delay
at its source, rather than a bigger lead.

## Expected metric effect

`grid_lag_ms` → ~0. `on_beat` from the first swaps on, which feeds issue-5. `latency` better.
