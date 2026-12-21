# Issue 140 — On-device Beat This! Live (INT8 ONNX) across iOS + Android + Dart

## Motivation
Offline benchmark on all 13 real corpus tracks (`corpus/real_*`) showed Beat This! Live (MIT, ISMIR 2026) improves mean Beat F-measure from **0.43 -> 0.94**, cuts lock latency from **5–23 s -> 0.1–1.3 s**, eliminates octave flips, and hits **87 %** downbeat accuracy. Dynamic INT8 quantization shrinks the model from **9.03 MB -> 3.32 MB** and nearly doubles CPU speed (134 ms -> 73 ms on desktop CPU) with **zero accuracy loss** in 5 s phone sliding-window mode (240 ms step).

Crucial finding from real corpus eval: Beat This! Live continues tracking musical pulse on solo piano, fingerpicked guitar, and melodic breakdowns without drums (`no_pulse` under SPEC R1). Therefore Beat This! Live drives **tempo + beat phase + downbeat** only, while Crowd's existing `PulseState` / `calm_enabled` remains the `NO PULSE` gate.

## Architecture (zero duplication, dark-launched)
1. **Model asset:** `assets/models/beat_this_live_int8.onnx` (3.32 MB, MIT license, fixed `[1, 250, 128]` 5 s Slaney log-mel input -> `[1, 250]` beat & downbeat logits).
2. **Native ONNX runners (loaded lazily ONLY when `native_btl_enabled >= 0.5`):**
   - **Android:** `BeatThisLiveEngine.kt` (`onnxruntime-android`), invoked via a nullable interface from `AudioReactivePlugin.kt` so `tools/jvm-harness` compiles cleanly without Android ONNX dependencies.
   - **iOS:** `BeatThisLiveEngine` in `ios/Runner/AudioReactivePlugin.swift` (`pod 'onnxruntime-objc'`), using Apple `vDSP` FFT + Slaney mel filterbank on a dedicated background `DispatchQueue`.
   - Both run 48 kHz -> 22.05 kHz resampling, 1024/441 Hann STFT (`normalized="frame_length"`), 128 Slaney mel bins, `log1p(1000 * x)`, 250-frame ring, ONNX inference every 240 ms, and SCLM peak-picking (`shift=1`, `threshold=1.0`, `cooldown=5`).
   - Emit 5 lightweight fields on the existing 21 ms feature map: `btlBpm`, `btlConf`, `btlBeatAgeMs`, `btlDownAgeMs`, `btlRunMs`.
3. **Dart integration (`lib/audio/beat_this_live_tracker.dart` + `audio_analyzer.dart`):**
   - Pure-Dart `BeatThisLiveTracker` (clamped `btl_*` config keys, `reset()`, non-finite guards).
   - `native_btl_enabled=0` (default): 0 MB RAM, 0 % CPU, 100 % byte-identical to `1.0.0+168`.
   - `native_btl_enabled=1`, `btl_tempo_src=0`: shadow mode (runs & exposes telemetry, visuals unchanged).
   - `native_btl_enabled=1`, `btl_tempo_src=1`: overrides `effectiveBpm`, `effectiveConf`, `effectivePhase` in `AudioAnalyzer` while preserving `PulseState` `NO PULSE` composure and `ShowClock` / `AdaptiveFireLead`.

## A/B expectation
- `native_btl_enabled=1`, `btl_tempo_src=1` on iPhone 12 / Android: *On the beat* jumps from ~61 % toward 85–95 %, tempo jumps drop near 0, lock latency <= 1.5 s, `btlRunMs` < 80 ms.

## Revert
- Remote kill switch: `native_btl_enabled=0`, `btl_tempo_src=0`.
- Code revert: `git revert <commit>`.
