# Issue 31: BeatClock Late-Window Leaky-Counter Restoration (`bc_confirm_window_frac`)

- **Status:** Done
- **Flag:** `bc_confirm_window_frac` (existing key, default `0.0` in Dart; active when `> 0.0`)

## Symptom

On tracks where `BeatClock` already tracks the right tempo and grid phase (`tempo` 98–99 %, `beat_f` 99.46 %), the confidence state machine remains trapped in `searching` / `drifting` for over 30 s:
- `synth_gs_d3_124_contrast` (124 BPM): `tempo` = 98.1 %, `beat_f` = 99.46 %. With `bc_confirm_window_frac = 0.0` (`eval/compare_main/score.json`), `BeatClock` never leaves `searching` across the entire 90 s track (92 `swap:fs` swaps, score = 61.16). Even with `bc_confirm_window_frac = 0.25` on `main`, `BeatClock` stays stuck in `drifting` until `32.45 s` (`latency_s = 4.88 s`, score = 82.00) because the kicks in the opening section arrive 1–2 frames after `phaseCrossed` and never advance `_confirmedBeats` past `1`.

## Evidence & Root Cause

In `lib/audio/beat_clock.dart` (`BeatClock.update`), when `phaseCrossed` fires without an onset on that exact ~21 ms frame, the provisional miss branch increments `_missesTotal++`, `_missedBeats++`, records `_pendingMissMs = nowMs`, zeros `_priorHits = 0`, and if `_confirmedBeats > 0`, decrements `_confirmedBeats--` (`-1`).

When `strongOnset` arrives 1–3 frames later within `windowMs = periodMs * _confirmWindowFrac`, the late-window conversion block undoes `_missesTotal--` and `_missedBeats--` and adds `_confirmsTotal++`, `_confirmsByOnset++`, but only increments `_confirmedBeats++` once (`+1`). Whenever `_confirmedBeats >= 1`, the net change for the confirmed beat is `-1 + 1 = 0`, trapping `_confirmedBeats` at `1` forever (never reaching `_confirmSearchingToDrifting = 2` or `_confirmDriftingToLocked = 4`).

## Change

Gated entirely on `_confirmWindowFrac > 0` (`windowMs > 0`), so default `bc_confirm_window_frac == 0.0` remains 100 % bit-identical:
1. Track `_pendingMissDecremented` and `_priorHitsBeforeMiss` when recording a provisional miss at `phaseCrossed`.
2. When a late `strongOnset` arrives within `windowMs` of `_pendingMissMs`, restore the provisional leaky-counter decrement (`if (_pendingMissDecremented && tempoCorroborated) _confirmedBeats++`) in addition to the confirmation increment (`_confirmedBeats++`), and restore `_priorHits = _priorHitsBeforeMiss + 1` when `_priorBpm > 0`.
3. Guard the leaky-counter restoration with `tempoCorroborated`:
   - When `nativeBpm` is present, require `(nativeBpmConf ?? 0.0) >= _consensusMinConf` and `(nativeBpm - _bpm).abs() <= _consensusDisagreeBpm` so early harmonic/octave disagreements (e.g. `synth_ballad_72` at `t = 2.07 s` where `nativeBpm = 194` vs `_bpm = 124`) cannot prematurely lock a half-beat phase offset.
   - Require `onsetStrength > _octaveJumpMinConf` and `(spectralKickWeight > 0.45 || _confirmsByNative > 0)` so weak pre-transient feet (`onsetStrength <= 0.65`) or treble-only snare/hi-hat build-ups at the spectral kick floor (`spectralKickWeight == 0.45` with zero native beat confirmations, e.g. `synth_gs_d1_128_builddrop` 0–5.5 s) do not prematurely lock the bar phase before the kick enters.
4. Consume `_lastStrongOnsetMs = -1e9` when used so a single onset cannot confirm two crossings across a phase jump. Clear `_pendingMissMs`, `_pendingMissDecremented`, and `_priorHitsBeforeMiss` on state transitions and in `reset()`.

## Eval Results (54-track corpus, live config `1.6.7.json`)

- `synth_gs_d3_124_contrast`: `82.00 -> 89.61` (`+7.61`, lock time reduced from `32.45 s` to `2.69 s`)
- All other 53 tracks: `0.00` diff (max regression `0.00`, well within the `<= 2.00` gate).
- Corpus total: `74.98 -> 75.12` (`+0.14`).
