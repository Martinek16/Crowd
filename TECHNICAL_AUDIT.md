# Crowd — Comprehensive Technical Audit

**Date:** 2026-02-25
**Scope:** Full codebase analysis — architecture, DSP, algorithms, visuals, networking
**Version:** 1.0.0+1

---

## Table of Contents

1. [Project Structure](#1-project-structure)
2. [Native Layer — Android](#2-native-layer--android)
3. [Native Layer — iOS](#3-native-layer--ios)
4. [Flutter Audio Pipeline](#4-flutter-audio-pipeline)
5. [Auto Gain](#5-auto-gain)
6. [Beat Detector](#6-beat-detector)
7. [Spectral Centroid & Energy Classification](#7-spectral-centroid--energy-classification)
8. [Visual Effects](#8-visual-effects)
9. [Auto-Brightness](#9-auto-brightness)
10. [Group Mode](#10-group-mode)
11. [Debug Overlay](#11-debug-overlay)
12. [Performance Characteristics](#12-performance-characteristics)
13. [Error Handling & Edge Cases](#13-error-handling--edge-cases)
14. [Configuration & Settings](#14-configuration--settings)
15. [Known Issues & Technical Debt](#15-known-issues--technical-debt)
16. [Master Constants Table](#16-master-constants-table)
17. [Health Scores](#17-health-scores)
18. [Prioritized Improvements](#18-prioritized-improvements)

---

## 1. Project Structure

### File Tree

| File | Responsibility |
|------|---------------|
| **lib/main.dart** | App entry point; error handling, SharedPreferences init, Riverpod scope |
| **lib/app/app.dart** | MaterialApp setup, theme (surface: `#F7F4EE`, accent: `#1FA2AD`), orientation lock |
| **lib/app/di.dart** | Riverpod dependency injection — all providers |
| **lib/common/constants.dart** | AppConstants — visualizer thresholds, cooldowns |
| **lib/common/models.dart** | VisualizerSettings, EffectStyle/ColorPalette/VisualizerRole enums, Group model, paletteColors map, resolveColors() |
| **lib/common/app_state.dart** | AppStateNotifier — persisted settings (SharedPreferences), debounced saves (500ms) |
| **lib/common/app_router.dart** | Custom page route (fade + slide, 280ms forward / 250ms reverse) |
| **lib/common/app_colors.dart** | Centralized color constants |
| **lib/common/app_input_decoration.dart** | Shared InputDecoration factory |
| **lib/core/logger.dart** | AppLogger — wraps `logger` package, level `warning` in all builds |
| **lib/core/binary_protocol.dart** | UDP packet serialization (7-byte header + payload) |
| **lib/core/udp_transport.dart** | Socket I/O in isolate; host on port 4444, broadcast to 255.255.255.255 |
| **lib/core/connectivity_checker.dart** | Static checks: hasLocalNetwork(), canBroadcast() |
| **lib/core/device/device_checker.dart** | First-launch CPU benchmark, device grading, runtime battery/thermal checks |
| **lib/domain/models/device_state.dart** | DeviceState data model (Equatable) |
| **lib/domain/models/wifi_aware_state.dart** | WifiAwareState + WifiAwarePeer models |
| **lib/platform/torch_service.dart** | Platform channel wrapper for torch on/off |
| **lib/platform/channels/device_state_channel.dart** | Device state MethodChannel/EventChannel wrapper |
| **lib/platform/channels/wifi_aware_channel.dart** | Wi-Fi Aware MethodChannel/EventChannel wrapper |
| **lib/audio/audio_reactive_bridge.dart** | Platform bridge → typed AudioEvent stream |
| **lib/audio/audio_features.dart** | AudioFeatures data class, binary serialization (44 bytes), bands3 getter |
| **lib/audio/audio_reactive_controller.dart** | Top-level orchestrator: bridge → analyzer → streams, fallback mode |
| **lib/audio/audio_analyzer.dart** | Central analysis: AutoGain + BeatDetector + centroid + energy classification → AnalyzedAudio |
| **lib/audio/auto_gain.dart** | Dual-window RMS-based automatic gain control |
| **lib/audio/beat_detector.dart** | IOI histogram BPM detection + phase tracking |
| **lib/audio/quality_profile.dart** | QualityProfile enum (safe/balanced/high), AudioConfig |
| **lib/audio/silence_detector.dart** | Startup-only silence detection (5s threshold, permanent disarm) |
| **lib/audio/simulated_audio_source.dart** | Synthetic 120 BPM audio at 30fps for fallback mode |
| **lib/performance/device_profiler.dart** | DeviceProfiler — model-name heuristic for initial quality guess |
| **lib/performance/performance_manager.dart** | Auto-optimization: self-test (4s), runtime up/downgrade, 60s stability windows |
| **lib/performance/performance_metrics.dart** | TelemetryData + PlatformInfo data classes |
| **lib/performance/runtime_monitor.dart** | FPS tracking (via SchedulerBinding), audio drop history |
| **lib/features/startup/startup_screen.dart** | Mic permission gate + first-launch profiling |
| **lib/features/home/home_screen.dart** | Landing screen: Start button, Join Group button |
| **lib/features/home/widgets/home_header.dart** | App logo/title widget |
| **lib/features/home/widgets/start_button.dart** | Animated start button |
| **lib/features/home/widgets/privacy_policy_modal.dart** | Privacy policy bottom sheet |
| **lib/features/home/privacy_policy_screen.dart** | Full-screen privacy policy |
| **lib/features/settings/settings_screen.dart** | Effect style, palette, auto-brightness, group mode toggles |
| **lib/features/settings/group_settings_screen.dart** | Host setup: event name, code, QR generation |
| **lib/features/settings/widgets/*.dart** | Segmented control, toggle switch, group lock widgets |
| **lib/features/visualizer/visualizer_screen.dart** | Main runtime: audio pipeline, effect rendering, group sync, gestures |
| **lib/features/visualizer/visualizer_effects.dart** | SwapEffect, PulseEffectV2, BarsEffect, FlashEffect |
| **lib/features/visualizer/visualizer_painter.dart** | CustomPainter — delegates to active effect |
| **lib/features/visualizer/visualizer_menu_modal.dart** | In-visualizer settings modal |
| **lib/features/visualizer/debug_overlay.dart** | Real-time debug HUD |
| **lib/features/visualizer/microphone_permission_view.dart** | Permission request UI |
| **lib/features/group_mode/group_controller.dart** | Group state management (StateNotifier) |
| **lib/features/group_mode/group_repository.dart** | Group hosting/joining logic, join rate limiting |
| **lib/features/group_mode/group_session.dart** | GroupSession data class |
| **lib/features/group_mode/group_state.dart** | GroupState data class |
| **lib/features/group_mode/group_mode_screen.dart** | Client join UI: code entry, QR scan, Wi-Fi Aware discovery |
| **lib/features/group_mode/group_card.dart** | Discovered room card widget |
| **lib/features/group_mode/discovered_room.dart** | DiscoveredRoom data class |
| **lib/features/group_mode/qr_scanner_screen.dart** | QR code scanner (mobile_scanner) |
| **lib/styles/visualizer_style.dart** | VisualizerStyle base class + FrameOutput (preview system) |
| **lib/styles/style_registry.dart** | StyleRegistry singleton (4 styles) |
| **lib/styles/basic_style.dart** | Preview: RMS → palette color mapping |
| **lib/styles/pulse_style.dart** | Preview: onset flash + envelope color |
| **lib/styles/flow_style.dart** | Preview: per-band frequency coloring |
| **lib/styles/flash_style.dart** | Preview: onset-triggered color flash |
| **lib/styles/color_palettes.dart** | 8 predefined palettes |
| **android/.../AudioReactivePlugin.kt** | Core DSP: FFT, bands, centroid, flux, onset |
| **android/.../AudioStatePlugin.kt** | Audio routing monitor |
| **android/.../DeviceStatePlugin.kt** | Battery, thermal, brightness, network monitor |
| **android/.../MainActivity.kt** | Plugin registration, multicast lock, torch |
| **android/.../WifiAwarePlugin.kt** | Wi-Fi Aware publish/subscribe/connect |
| **ios/.../AudioReactivePlugin.swift** | Core DSP via Accelerate vDSP |
| **ios/.../AudioStatePlugin.swift** | Audio routing + interruption handling |
| **ios/.../DeviceStatePlugin.swift** | Device state monitoring |
| **ios/.../AppDelegate.swift** | Plugin registration, torch |
| **ios/.../WifiAwareStub.swift** | Stub (Wi-Fi Aware not supported on iOS) |

### Core vs Peripheral

**Core files** (audio pipeline, rendering, group sync): `audio_reactive_bridge`, `audio_features`, `audio_reactive_controller`, `audio_analyzer`, `auto_gain`, `beat_detector`, `visualizer_screen`, `visualizer_effects`, `binary_protocol`, `udp_transport`, both native `AudioReactivePlugin` files.

**Peripheral files** (UI, settings, startup, previews): everything in `features/home/`, `features/settings/`, `features/startup/`, `styles/`, `common/app_colors`, `common/app_input_decoration`.

### Dead Code

| Item | Location |
|------|----------|
| `hasRecordAudioPermission()`, `requestRecordAudioPermission()`, `openAppSettings()` | `MainActivity.kt` — defined but never called from channel handlers |
| `isInterrupted` field | `AudioStatePlugin.kt` — always `false`, never set to `true` |
| `audioDrops` counter | `AudioReactivePlugin.swift` — declared, reported in telemetry, but never incremented |
| `joinChallenge` (0x11), `joinResponse` (0x12) packet types | `binary_protocol.dart` — defined but never sent/consumed |
| `discoveryPing` (0x01), `discoveryPong` (0x02) | `binary_protocol.dart` — defined, removed from flow |
| `flashDurationMs`, `flashCooldownMs`, `pulseDurationMs`, `barsSmoothingAlpha`, `onsetThreshold`, `envThreshold` | `constants.dart` — declared but unused by any effect |
| `lastFeatures` field | `VisualizerPainter` — passed in but never read |
| `_settingsSubscription` | `visualizer_screen.dart` — declared but never assigned |
| `packetLoss` field | `GroupState` — never populated with actual measurements |
| Style preview system (`lib/styles/`) | Never used at runtime; runtime uses Effect system exclusively |

---

## 2. Native Layer — Android

### Audio Configuration

| Parameter | Value |
|-----------|-------|
| Sample rate | **48000** Hz (primary), **44100** Hz (fallback) |
| FFT size | **512** (hardcoded) |
| Audio source | `VOICE_RECOGNITION` (primary), `MIC` (fallback) |
| Channel | Mono (`CHANNEL_IN_MONO`) |
| Encoding | 16-bit PCM (`ENCODING_PCM_16BIT`) |
| Buffer size | `max(minBuff, 1024)` bytes (512 samples × 2 bytes) |
| Read buffer | `ShortArray(512)` |
| Feature emission rate | **45 Hz** default (configurable) |
| Telemetry interval | **1000 ms** |

### FFT Implementation

- **Algorithm:** In-place Cooley-Tukey radix-2 DIT
- **Size:** 512 points, 9 stages
- **Window:** Hann: `0.5 * (1.0 - cos(2π * i / 511))`
- **Data type:** `FloatArray` for real and imaginary parts
- **Output:** 256 magnitude bins

### Frequency Bands

Band edges: `[20, 60, 250, 600, 2000, 6000, 20000]` Hz — 6 bands

| Band | Hz Range | Bin mapping |
|------|----------|------------|
| sub_bass | 20–60 | `loBin = max(1, floor(loFreq/binHz))`, `hiBin = min(255, floor(hiFreq/binHz))` |
| bass | 60–250 | |
| low_mid | 250–600 | |
| mid | 600–2000 | |
| high_mid | 2000–6000 | |
| treble | 6000–20000 | |

**Bin resolution:** `binHz = sampleRate / 512`
At 48kHz: `binHz = 93.75 Hz`. **Sub-bass band (20-60 Hz) always produces zero** because `hiBin(0) < loBin(1)`.

**Band energy:** `(sum_magnitudes / bin_count * 4.0).coerceIn(0, 1)`

### Spectral Centroid

```
weightedSum = Σ(i=1..255) [i * binHz * magnitudes[i]]
magnitudeSum = Σ(i=1..255) [magnitudes[i]]
if magnitudeSum < 0.0001 → return 0.5
centroidHz = weightedSum / magnitudeSum
logCentroid = ln(clamp(centroidHz, 100, 8000) / 100) / ln(80)
return clamp(logCentroid, 0, 1)
```

### Spectral Flux

**Half-wave rectified:**
```
flux = Σ(i=0..255) [max(0, magnitudes[i] - prev[i])] / 256
return (flux * 15.0).coerceIn(0, 1)
```

### Onset Detection

```
instantEnv = rms * 2.5
env = EMA(instantEnv, attack=0.3, release=0.05)
envOnset = max((env - prevEnv) * 5.0, 0.0)
onset = (envOnset * 0.4 + spectralFlux * 0.6).coerceIn(0, 1)
```

### RMS and Peak

- RMS: `sqrt(Σ(sample²) / readSize)`, where `sample = buffer[i] / 32767.0`
- Peak: `max(|sample|)` over all samples

### Threading

| Thread | Responsibility |
|--------|---------------|
| Recording thread (`Thread.MAX_PRIORITY`) | Audio capture, all DSP |
| Main thread (via `Handler(Looper.getMainLooper())`) | EventChannel/MethodChannel communication |

### EventChannel Message Format

**Feature event:**
```
type: "features" (String)
t: epoch_ms (Long)
env: 0-1 (Float)
onset: 0-1 (Float)
bands: [6 Floats, each 0-1]
rms: 0-1 (Float)
peak: 0-1 (Float)
spectralCentroid: 0-1 (Float)
spectralFlux: 0-1 (Float)
```

**Telemetry event:**
```
type: "telemetry" (String)
t: epoch_ms (Long)
sampleRate: Int
bufferSize: Int (always 512)
audioDrops: Int
avgDspMs: Double
route: "default" (hardcoded)
powerSaver: Boolean
thermal: "nominal" (hardcoded)
```

---

## 3. Native Layer — iOS

### Audio Configuration

| Parameter | Value |
|-----------|-------|
| Sample rate | **48000** Hz default, reads actual from `inputNode.outputFormat` |
| FFT size | **512** (constant) |
| Audio API | `AVAudioEngine` with `installTap` on input node |
| FFT library | **Apple Accelerate** (`vDSP_fft_zrip`, `kFFTRadix2`) |
| Window | Hann via `vDSP_hann_window` (normalized) |
| Buffer size | **512** frames default (configurable) |
| Feature rate | **45 Hz** default |
| Audio session | `.playAndRecord`, `.measurement` mode, options: `.defaultToSpeaker`, `.allowBluetooth`, `.mixWithOthers` |

### FFT Pipeline

1. Extract samples from channel 0, apply Hann window via `vDSP_vmul`
2. Zero-pad if needed, pack via `vDSP_ctoz`
3. Forward FFT via `vDSP_fft_zrip`
4. Magnitudes via `vDSP_zvabs` (sqrt of sum of squares)
5. Normalize by `1.0 / fftSize`

### RMS and Peak (Accelerate)

- RMS: `vDSP_measqv` (mean of squares), then `sqrt`
- Peak: `vDSP_maxmgv` (max absolute value)
- Boosted RMS sent as `min(rms * 2.5, 1.0)`

### Platform Differences from Android

| Aspect | Android | iOS |
|--------|---------|-----|
| FFT | Hand-coded Cooley-Tukey | Apple Accelerate vDSP |
| Audio API | `AudioRecord` | `AVAudioEngine` |
| DSP thread | Dedicated `Thread(MAX_PRIORITY)` | AVAudioEngine render thread (real-time) |
| Memory | Pre-allocated arrays | **New arrays per frame** (allocation on RT thread) |
| Interruption | Not handled | Handled via `AudioStatePlugin` (not in `AudioReactivePlugin`) |
| `audioDrops` | Tracked (negative reads) | **Never incremented** (always 0) |
| Wi-Fi Aware | Full implementation | Stub returning `notSupported` |
| Screen state | `isScreenOn` from broadcast | **Hardcoded `true`** |
| Telemetry route | Hardcoded `"default"` | First output port name or `"unknown"` |
| `isInterrupted` | Always `false` (dead code) | Properly tracked via interruption notification |
| Dedup on emit | String-based comparison (fragile) | Not applicable (different plugin) |

---

## 4. Flutter Audio Pipeline

### Data Flow

```
Native Platform (mic → DSP → EventChannel)
    ↓
AudioReactiveBridge (parses Map → AudioEvent)
    ↓
AudioReactiveController._onAudioEvent()
    ├→ featuresStream (raw AudioFeatures)
    └→ AudioAnalyzer.analyze()
         ├→ AutoGain.process(rms, peak, env, onset)
         ├→ BeatDetector.process(normalizedOnset, normalizedEnv, timestamp)
         ├→ Spectral centroid smoothing
         ├→ Energy level + hysteresis classification
         └→ AnalyzedAudio → analyzedStream
```

### Fallback Path

When native audio fails (except permission errors), `SimulatedAudioFeaturesSource` provides synthetic features at 30fps / 120 BPM.

### AudioReactiveBridge

- Method channel: `crowd/audio_reactive`
- Event channel: `crowd/audio_reactive_stream`
- `start()` timeout: **2 seconds**
- `getPlatformInfo()` timeout: **2 seconds**
- Stream is lazily created and cached; reset on `stop()`

### AudioReactiveController Lifecycle

1. `start()`: Initialize PerformanceManager → build config from profile → bridge.start() → subscribe to audioEventStream → start self-test
2. On bridge exception (non-permission): fallback to `SimulatedAudioFeaturesSource`
3. On stream error/done: `_recoverToFallback()` — cancel subscription, stop bridge, start simulation
4. `stop()`: cancel subscriptions, stop bridge/simulation, set state to idle

---

## 5. Auto Gain

**File:** `lib/audio/auto_gain.dart`

### Algorithm Parameters

| Parameter | Value | Description |
|-----------|-------|-------------|
| Short window | **20 frames** | ~0.7s fast-reaction window |
| Long window | **90 frames** | ~3s full history window |
| Peak hold duration | **15 frames** | ~0.5s peak hold |
| Blend formula | `shortAvg * 0.6 + fullAvg * 0.4` | Short-biased dual-window blend |
| Target RMS | **0.25** | Desired average RMS level |
| Gain clamp range | **[0.5, 8.0]** | Min/max gain multiplier |
| Attack α | **0.65** | EMA alpha when gain decreasing (volume up) |
| Release α | **0.94** | EMA alpha when gain increasing (volume down) |
| Rate limit | **0.04** per frame | Maximum gain change per frame |
| Zero-RMS threshold | **0.002** | Below this, frame is "silent" |
| Silence threshold frames | **10** | Frames of silence before gain freezes |
| Clipping protection threshold | **1.2** | If `peak * gain > 1.2`, force reduce gain |
| Peak hold decay | **0.95** per frame | After hold expires |
| Min history for computation | **10 frames** | Below this, no gain target is computed |

### Complete Algorithm

1. **Silence guard:** If `rms < 0.002`, increment `_silentFrames`. After 10 frames, freeze gain and return current values scaled by frozen gain.
2. **Peak hold:** Track peak with 15-frame hold, then 5% exponential decay.
3. **RMS history:** Append to circular buffer (max 90 entries).
4. **Dual-window target:** `avgRms = shortAvg * 0.6 + fullAvg * 0.4`. If `avgRms > 0.002`: `targetGain = (0.25 / avgRms).clamp(0.5, 8.0)`.
5. **Clipping protection:** If `peakHold * gain > 1.2`: `safeGain = 1.2 / (peakHold + 0.001)`, use as target if lower.
6. **EMA smoothing:** Attack (gain going down): α=0.65. Release (gain going up): α=0.94.
7. **Rate limit:** Clamp delta to ±0.04 per frame.
8. **Apply:** `(signal * gain).clamp(0.0, 1.0)` for env, onset, rms, peak.

---

## 6. Beat Detector

**File:** `lib/audio/beat_detector.dart`

### IOI Histogram

| Parameter | Value |
|-----------|-------|
| Bin size | **5 ms** |
| Range | **250–2000 ms** (30–240 BPM) |
| Total bins | **350** |
| Onset buffer size | **24** (circular) |

### Harmonic Voting

- **Primary vote weight:** `0.5 + recencyWeight * 0.5`, where `recencyWeight = (j + i) / (2.0 * bufferLength)`
- **Half interval (2× BPM):** weight = **0.3×** primary
- **Double interval (0.5× BPM):** weight = **0.3×** primary

### Histogram Smoothing

- Method: 3-bin weighted moving average
- Weights: `[1, 2, 1] / 4.0`
- Edge bins: unsmoothed

### BPM Confidence Formula

```
confidence = (bestScore / (totalScore * 0.1 + bestScore * 0.5)).clamp(0.0, 1.0)
```

### BPM Update Conditions

- If `confidence < 0.4`: decay `bpmConfidence *= 0.95`, no BPM update
- If `_bpm == 0`: snap directly to detected BPM
- If `0.75 < ratio < 1.25` (within 25%): EMA smooth `_bpm = _bpm * 0.80 + detected * 0.20`
- If ratio outside 25% AND `confidence > 0.5`: snap to new BPM, reset missed counter

### BPM EMA α

**0.80** (high = more smoothing, 20% new value per update)

### Valid BPM Range

**60–200 BPM**

### Beat Phase Tracking

```
elapsed = timestampMs - lastBeatTime
beatPhase = (elapsed / beatInterval) % 1.0
```

### Beat Prediction Trigger

Fires when `elapsed >= beatInterval * 0.85` AND `beatPhase < 0.15`.

### Phase Correction (3 Cases)

| Case | Condition | Action |
|------|-----------|--------|
| Near next beat | `phaseToNext < 0.25` | Snap: `lastBeatTime = now`, `phase = 0`, `isBeat = true`, reset missed counter |
| Near previous beat | `phaseToPrev < 0.25` | `isBeat = true`, reset missed counter, `lastBeatTime += phaseToPrev * interval * 0.5`, `phaseError *= 0.5` |
| Far from any beat | Neither | `phaseError += (phaseToPrev < 0.5 ? phaseToPrev : -phaseToNext) * 0.5 * 0.3`, clamped to [-0.15, 0.15] |

### Drift Correction

- If `|phaseError| > 0.01`: `lastBeatTime += phaseError * beatInterval * 0.05`, `phaseError *= 0.95`
- Hard snap if `|drift| > beatInterval * 0.3`

### Confidence Decay

- After **2** predicted beats without onset: `decayFactor = pow(0.85, missedCount - 2)`
- After **6** missed beats: `bpmConfidence *= 0.5`

### Dynamic Onset Gap

```
minOnsetGapMs = beatInterval > 0 ? max(40.0, beatInterval * 0.4) : 40.0
```

### Adaptive Onset Threshold

- Window: **40** recent onset values
- `newThreshold = (median * 2.0 + 0.08).clamp(0.05, 0.7)`
- EMA: `threshold = threshold * 0.90 + newThreshold * 0.10`

---

## 7. Spectral Centroid & Energy Classification

### Centroid Processing

**Native FFT path** (when `spectralCentroid != null`):
- If `normalizedRms > 0.02`: `smoothCentroid += (raw - smooth) * 0.2`
- If near-silence: `smoothCentroid += (0.5 - smooth) * 0.005` (drift to neutral)

**Fallback path** (from bands):
- Weighted centroid: `weighted = Σ(bands[i] * centerPosition[i])`, `total = Σ(bands[i])`
- If `total < 0.001`: return 0.5
- If `total > 0.005`: `smoothCentroid += (raw - smooth) * 0.15`
- Else: drift to 0.5 at α=0.005

### Energy Level

```
rawEnergy = normalizedRms * 0.6 + normalizedEnv * 0.4
```
- Attack α: **0.25** (`smooth = smooth * 0.75 + raw * 0.25`)
- Release α: **0.08** (`smooth = smooth * 0.92 + raw * 0.08`)

### Rolling Average

- Window: **1200 frames** (~30s at 40Hz)
- Minimum samples before computing: **40**
- Initial guess: **0.2**
- Clamped to [**0.05**, **0.8**]

### Energy Profile Hysteresis

| Transition | Threshold |
|-----------|-----------|
| calm → moderate | `avg * 0.8` |
| moderate → calm | `avg * 0.6` |
| moderate → intense | `avg * 1.8` |
| intense → moderate | `avg * 1.4` |

### Silence Handling

- `SilenceDetector`: threshold `env < 0.02`, duration **5 seconds**
- One-time use: once audio detected, permanently disarms
- All effects: raw `rms < 0.005` guard (independent of auto-gain)

---

## 8. Visual Effects

### 8.1 SwapEffect (EffectStyle.basic)

**Consumes:** `raw.rms`, `isBeat`, `bpm`, `bpmConfidence`, `normalizedOnset`, `normalizedEnv`

**Logic:** Beat-synced instant swap between color A and color B.

**State:** `_blend` (0.0 or 1.0), `_blendTarget`, `_lastTriggerMs`

- **Primary:** On `isBeat` with BPM-derived cooldown: `(30000/bpm).clamp(200, 1000)` ms
- **Fallback** (`bpmConfidence < 0.3`): `normalizedOnset >= 0.25` OR `normalizedEnv >= 0.35` with 400ms cooldown
- **Paint:** Instant color switch (no crossfade despite variable name). Full-screen rect, color A or B.

**BPM sync:** Yes (beat-triggered).

### 8.2 PulseEffectV2 (EffectStyle.pulse)

**Consumes:** `raw.rms`, `bpm`, `bpmConfidence`, `isBeat`, `normalizedEnv`, `normalizedOnset`

**Logic:** Concentric circles expand outward then contract on beat.

**State:** `_waves` (max 5 `_PulseWave`), `_lastWaveMs`, `_lifetimeMs` (default 900ms)

- **Lifetime:** `(60000/bpm).clamp(400, 1200)` when `bpmConfidence > 0.2`
- **5 concentric layers** per wave, stagger: 0.06 fractional delay
- **Radius curve:** Expand via `sin(t * π/2)` for first 55%, contract via `cos(t * π/2)` for remaining 45%
- **Outer glow:** `MaskFilter.blur(BlurStyle.normal, 20.0)`, alpha `outerLife * intensity * 0.1`
- **Paint:** Background = color A. Circles = color B at varying alpha (0.08 + 0.25×layerRatio).

**BPM sync:** Yes (wave spawn on beat, lifetime adapts to BPM).

**Known artifact:** `DateTime.now()` read in paint() vs audio timestamp could cause timing drift on slow frames.

### 8.3 BarsEffect (EffectStyle.flow)

**Consumes:** `raw.rms`, `normalizedEnv`, `spectralCentroid`

**Logic:** Smooth vertical gradient. Centroid controls midpoint, envelope controls A/B blend.

**State:** `_blend`, `_blendTarget`, `_gradientPos`, `_gradientTarget`, `_env`, `_spectralCentroid`

- **Blend tracking:** 3% per frame (very slow)
- **Gradient position tracking:** 2% per frame
- **Gradient midpoint:** `0.3 + spectralCentroid * 0.4`, clamped to [0.2, 0.8]
- **Paint:** 3-stop linear gradient [A, lerp(A,B,blend), B] with radial glow at midpoint
- **Glow:** alpha `0.08 + env * 0.15` (max 0.25), radius `height * (0.3 + env * 0.2)`

**BPM sync:** None. Entirely envelope/centroid driven.

**Known artifact:** Frame-rate-dependent smoothing (3%/2% per frame, not time-corrected).

### 8.4 FlashEffect (EffectStyle.flash)

**Consumes:** `raw.rms`, `isBeat`, `bpm`, `bpmConfidence`, `normalizedOnset`, `normalizedEnv`

**Logic:** Toggles physical device torch on beat. Screen stays black.

**State:** `active` (bool, public)

- Same trigger logic as SwapEffect (primary beat + fallback)
- **Paint:** Full-screen solid black (`0xFF000000`). Ignores colors A and B.
- **Torch:** Controlled externally via `TorchService.setTorch(active)` from visualizer_screen

**BPM sync:** Yes (same pattern as SwapEffect).

### Dual Style System

The codebase contains two parallel style systems:
1. **Runtime Effects** (`visualizer_effects.dart`): Used during visualization. 2-color model (A, B).
2. **Preview Styles** (`lib/styles/`): Used for settings previews. Multi-color palettes, `FrameOutput`. Never used at runtime.

These are completely independent. The preview styles have different visual behavior from the runtime effects despite sharing names.

---

## 9. Auto-Brightness

### Configuration

| Parameter | Value |
|-----------|-------|
| Drives brightness | `AnalyzedAudio.energyLevel` |
| Target formula | `(0.15 + energyLevel * 0.85).clamp(0.15, 1.0)` |
| Attack α | **0.4** (fast response to loud) |
| Release α | **0.08** (slow fade to dim) |
| Min brightness | **0.05** (final), **0.15** (target floor) |
| Max brightness | Battery-capped via `DeviceChecker.quickCheck().targetBrightness` |
| Update throttle | **100ms** (10Hz max) |
| Platform API | `screen_brightness` package |

### Battery Cap Logic (DeviceChecker)

| Condition | Target Brightness |
|-----------|------------------|
| Low power mode ON | **0.5** |
| Battery > 50% | **1.0** |
| Battery > 20% | **0.8** |
| Battery ≤ 20% | **0.6** |

Final brightness = `(smoothBrightness * maxBrightness).clamp(0.05, 1.0)`

### Lifecycle

- Original brightness saved on enter, restored on exit
- Skipped entirely in flash mode
- Re-setup on resume from background

---

## 10. Group Mode

### UDP Configuration

| Parameter | Value |
|-----------|-------|
| Port | **4444** |
| Host bind | `0.0.0.0:4444` |
| Client bind | `0.0.0.0:0` (ephemeral) |
| Broadcast address | `255.255.255.255` |
| Transport | Dart isolate with `RawDatagramSocket` |

### Packet Wire Format (7-byte header)

| Offset | Size | Type | Field |
|--------|------|------|-------|
| 0 | 1 | Uint8 | Packet type ID |
| 1 | 4 | Uint32 LE | Sequence number |
| 5 | 2 | Uint16 LE | Payload length |
| 7 | N | raw | Payload |

### 61-Byte Sync Payload

**Section 1: AudioFeatures (44 bytes) — 11 × Float32:**

| Offset | Field |
|--------|-------|
| 0 | env |
| 4 | onset |
| 8 | bands[0] (sub_bass) |
| 12 | bands[1] (bass) |
| 16 | bands[2] (low_mid) |
| 20 | bands[3] (mid) |
| 24 | bands[4] (high_mid) |
| 28 | bands[5] (treble) |
| 32 | rms |
| 36 | peak |
| 40 | spectralCentroid (default 0.5 if null) |

**Section 2: Beat Data (17 bytes):**

| Offset | Size | Type | Field |
|--------|------|------|-------|
| 44 | 4 | Float32 LE | bpm |
| 48 | 4 | Float32 LE | beatPhase |
| 52 | 4 | Float32 LE | bpmConfidence |
| 56 | 4 | Float32 LE | energyLevel |
| 60 | 1 | Uint8 | isBeat (0 or 1) |

### Client Receive Logic

- Parses sync payload, reconstructs `AnalyzedAudio`
- Smooths features: `alpha = 0.7` new / 0.3 old for env, bands, rms
- Onset and peak kept sharp (no smoothing)
- Runs local auto-gain normalization for display
- Uses host's BPM/beatPhase/confidence/energy directly

### beatPhase Interpolation

**No interpolation exists.** Between sync ticks (30-60Hz), beatPhase is stale. Effects see the same value for multiple render frames, creating a "staircase" pattern.

### Sequence Number Gap Handling

Gaps are detected but **no recovery action is taken**. No retransmission, no interpolation, no loss counter.

### Heartbeat

| Parameter | Value |
|-----------|-------|
| Host send interval | **3 seconds** |
| Client timeout | **10 seconds** |

On timeout: connection-lost overlay (85% black, wifi-off icon, spinner, "Reconnecting...", Exit button). On packet arrival: overlay dismissed. Heartbeat is **one-directional** (host→client only).

### Backward Compatibility

| Payload Size | Format |
|-------------|--------|
| ≥ 61 bytes | New: 44-byte audio + 17-byte beat data |
| ≥ 28 bytes | Legacy v2: 7 floats (env, onset, 3 bands, rms, peak) — client runs local beat detection |
| ≥ 20 bytes | Legacy v1: 5 floats (env, onset, 3 bands) |
| < 20 bytes | Invalid, returns null |

### QR Code Format

- URL: `https://crowdapp.live/join/XXXXXX`
- Raw: any string, last 6 chars used as event code
- Generated with `pretty_qr_code` package, error correction level H

### Join Rate Limiting

- Max **5** attempts per source per **60-second** window

---

## 11. Debug Overlay

### Trigger

Long press on visualizer screen toggles `_debugOverlayVisible`. Haptic: `heavyImpact()`.

### Displayed Fields

**AUDIO:**
| Field | Source | Format |
|-------|--------|--------|
| RMS | `a.normalizedRms` | 3 decimals |
| PEAK | `a.raw.peak` | 3 decimals |
| ENV | `a.normalizedEnv` | 3 decimals |
| GAIN | `a.gainFactor` | 2 decimals + "x". Color: green <2, yellow <5, red ≥5 |
| ONSET | `a.normalizedOnset` | 3 decimals |
| FLUX | `a.raw.spectralFlux` | 3 decimals or "---" |

**BANDS:** 6-band or 3-band labels with numeric + 8-char Unicode bar chart.

**BEAT:**
| Field | Source | Format |
|-------|--------|--------|
| BPM | `a.bpm` | 1 decimal or "---" |
| CONF | `a.bpmConfidence` | 2 decimals. Color: red <0.3, yellow <0.6, green ≥0.6 |
| PHASE | `a.beatPhase` | 3 decimals + 20-char phase bar |
| BEAT | `a.isBeat` | Filled/empty circle |
| IOI | hardcoded | "---/24" (placeholder, never populated) |

**ANALYSIS:** CENTROID (3 dec), ENERGY (profile name)

**PERF:**
| Field | Source | Format |
|-------|--------|--------|
| FRAME | `frameTimeMs` | 1 decimal, ms. Color: green <12, yellow <16, red ≥16 |
| MODE | `isSimulated` | "live" or "simulated" (red) |
| GROUP | `groupMode` | "host", "client", or "off" |

### Rendering

- `StatelessWidget` at top of screen, `IgnorePointer`
- Background: `Color(0xB3000000)` (70% black)
- Font: monospace, 10px, `Colors.white70`, line height 1.35
- Updates every render frame (via `ValueListenableBuilder` on repaint notifier)

---

## 12. Performance Characteristics

### Estimated Latency Per Pipeline Stage

| Stage | Estimated Latency | Notes |
|-------|-------------------|-------|
| Mic → native buffer full | **10.7 ms** | 512 samples / 48000 Hz |
| Native DSP (FFT + bands + centroid + flux) | **0.5–2.0 ms** | iOS vDSP faster; Android manual FFT |
| EventChannel serialization + transfer | **0.5–1.0 ms** | Map serialization, platform channel overhead |
| Dart deserialization | **< 0.5 ms** | Map parsing, type casting |
| AudioAnalyzer processing | **< 0.5 ms** | AutoGain + BeatDetector + energy |
| Effect state update | **< 0.1 ms** | Simple arithmetic |
| CustomPainter render | **0.5–2.0 ms** | PulseEffectV2 most expensive (circles + blur) |
| **TOTAL end-to-end** | **~13–17 ms** | |

### Frame Budget Analysis (16.6ms @ 60fps)

The render ticker fires at display refresh rate. Audio processing happens asynchronously on the audio callback thread (native) and Dart isolate (event stream). The paint() call is the only synchronous work per frame. With PulseEffectV2 (5 waves × 5 layers + glow), paint() could take 1-2ms. Well within budget.

**Bottleneck:** iOS allocates new arrays per audio callback on the real-time render thread, risking priority inversion and audio glitches.

### Memory

| Buffer | Size | Bounded? |
|--------|------|----------|
| `_rmsHistory` (AutoGain) | Max 90 entries | Yes (trimmed) |
| `_onsetTimestamps` (BeatDetector) | Max 24 entries | Yes (trimmed) |
| `_energyHistory` (AudioAnalyzer) | Max 1200 entries | Yes (trimmed) |
| `_recentOnsets` (BeatDetector) | Max 40 entries | Yes (trimmed) |
| `_waves` (PulseEffectV2) | Max 5 entries | Yes (capped) |
| `_fpsHistory` (RuntimeMonitor) | Max 5 entries | Yes |
| `_audioDropHistory` (RuntimeMonitor) | Max 10 entries | Yes |
| IOI histogram (BeatDetector) | 350 bins, allocated per call | Transient, not growing |

All buffers are properly bounded. No growing/leaking buffers detected.

---

## 13. Error Handling & Edge Cases

### Microphone Permission Denied

- **Startup:** `StartupScreen` blocks navigation; shows "Allow Microphone" or "Open Settings" (permanently denied)
- **Settings:** `SettingsScreen._requestMicPermission()` shows dialog for permanently denied, SnackBar for denied
- **Visualizer:** If bridge throws permission-related error, it is rethrown (not caught by fallback)
- **Client mode:** No mic needed (receives audio from host)

### Audio Stream Dies Mid-Session

- `_onStreamError` / `_onStreamDone` → `_recoverToFallback()`: cancels subscription, stops bridge, starts `SimulatedAudioFeaturesSource`
- **Watchdog timer:** 4 seconds without features → restart audio pipeline
- State remains `running`; `_isUsingFallback = true`

### Very Quiet Input (Near-Silence)

- All effects: `raw.rms < 0.005` → skip (no visual change)
- AutoGain: `rms < 0.002` for 10+ frames → freeze gain
- BeatDetector: onset threshold adapts down via median tracking; minimum threshold 0.05
- Spectral centroid: drifts to neutral 0.5 at α=0.005
- SilenceDetector: `env < 0.02` for 5s at startup → silence overlay (one-time only)

### Very Loud / Clipping Input

- AutoGain clipping protection: if `peak * gain > 1.2`, force reduce gain to `1.2 / (peak + 0.001)`
- Native: RMS and peak clamped to [0, 1]
- Gain attack is fast (α=0.65) to respond quickly to volume increases

### BPM Cannot Be Determined

- `bpmConfidence` stays near 0; effects use fallback triggers
- SwapEffect/PulseEffectV2/FlashEffect: fallback to `normalizedOnset >= 0.25 || normalizedEnv >= 0.35` with fixed cooldown
- BarsEffect: no beat dependency, operates on envelope/centroid

### Group Mode Host Disconnects

- Client heartbeat timeout: 10 seconds → connection-lost overlay
- Overlay has "Exit" button and shows "Reconnecting..."
- If host packet arrives again, overlay dismisses (auto-recovery)

### App Goes to Background

- Android: `DeviceStatePlugin.setForeground(false)` via `onPause()`
- Visualizer: torch off, audio stopped, UDP stopped via `didChangeAppLifecycleState`
- On resume: permission re-check, silence detector reset, brightness re-setup, audio restart
- **Risk:** No foreground service on Android — audio thread may be killed by OS

---

## 14. Configuration & Settings

### User-Configurable Settings

| Setting | Type | Default | Range | Persisted | Affects |
|---------|------|---------|-------|-----------|---------|
| Effect style | `EffectStyle` enum | `basic` | basic, pulse, flow, flash | SharedPreferences (`visualizer_settings` JSON) | Visual effect selection |
| Color palette | `ColorPalette` enum | `prestige` | 8 palettes (incl. custom) | SharedPreferences | Effect colors |
| Custom color 1 | `Color` | `#00E5FF` | Any color | SharedPreferences | Custom palette first color |
| Custom color 2 | `Color` | `#FF4081` | Any color | SharedPreferences | Custom palette second color |
| Auto brightness | `bool` | `false` | on/off | SharedPreferences | Screen brightness follows energy |
| Group mode enabled | `bool` | `false` | on/off | SharedPreferences | Enables host/client mode |
| Group role | `VisualizerRole` | `host` | host, client | SharedPreferences | Role in group session |
| Quality level | `int` | `1` | 0 (safe), 1 (balanced), 2 (high) | SharedPreferences | Feature rate, UI quality |

### Persistence

- All settings serialized as JSON string in `SharedPreferences` under key `visualizer_settings`
- Save debounced at **500ms** (`AppStateNotifier._scheduleSave()`)
- Quality profile persisted separately under key `audio_quality_profile`
- Device profile cached under keys `first_analysis_done`, `device_grade`, `max_refresh_rate`, `wifi_aware_supported`, `cpu_score`, `min_buffer_size`

### Settings That Could Cause Issues

- **Quality level `safe` (0):** Forces 20Hz feature rate and 2048 buffer — adequate but lower responsiveness
- **Custom palette with very similar colors:** SwapEffect would be invisible (no visual change on swap)
- **Auto brightness OFF in dark room:** Screen stays at max brightness regardless of audio (battery drain)

---

## 15. Known Issues & Technical Debt

### No TODO/FIXME Comments

Zero TODO/FIXME/HACK/XXX comments found across the entire codebase.

### Hardcoded Magic Numbers

Over 150 magic numbers are embedded throughout the code (see Master Constants Table below). Key ones that should be configurable:
- FFT size (512) — prevents sub-bass resolution at 48kHz
- Band edge frequencies — not tunable
- All EMA alpha values in AutoGain and BeatDetector
- Cooldown durations in effects
- Brightness thresholds

### Android/iOS Asymmetries

| Feature | Android | iOS |
|---------|---------|-----|
| `audioDrops` tracking | Works | Never incremented |
| Audio interruption handling | Not implemented | Handled in AudioStatePlugin |
| `isScreenOn` | Real value | Hardcoded `true` |
| Array allocation | Pre-allocated in init | **Per-frame on RT thread** |
| FFT | Hand-coded Cooley-Tukey | Accelerate vDSP (optimized) |
| Telemetry `route` | Hardcoded `"default"` | Actual output port name |
| Telemetry `thermal` | Hardcoded `"nominal"` | Actual thermal state |
| Foreground service | Missing (audio at risk of OS kill) | Not applicable (AVAudioEngine handles it) |
| Wi-Fi Aware | Full implementation | Stub |
| DeviceState change detection | Map structural equality | String-based comparison (fragile) |
| `isInterrupted` | Always false (dead) | Properly tracked |

### Backward-Compat Code

- `AudioFeatures.fromRawBytes()` handles 3 wire format generations (20, 28, 44+ bytes)
- `bands3` getter provides 3-band backward compat from 6-band data
- Both can be cleaned up once all clients are on current version

### Algorithmic Approximations

- **Sub-bass detection:** Impossible at 512-point FFT / 48kHz (93.75 Hz resolution). Would need 2048+ FFT or separate low-frequency analysis.
- **Spectral centroid normalization:** Log mapping with hardcoded 100-8000 Hz range — doesn't adapt to actual content.
- **BPM detection via IOI histogram:** Works for steady tempos but struggles with tempo changes, syncopation, and music without clear onsets.
- **Energy profile classification:** Relative to rolling average, which takes ~30s to stabilize. First 30s of a session may misclassify.
- **PCM normalization:** Division by 32767 (not 32768) creates minor asymmetry for negative values.

---

## 16. Master Constants Table

| Constant | Value | File | Purpose |
|----------|-------|------|---------|
| FFT size | 512 | Native plugins | FFT window size |
| Sample rate (primary) | 48000 | Native plugins | Audio sample rate |
| Sample rate (fallback) | 44100 | Android plugin | Fallback sample rate |
| Feature Hz (default) | 45 | Native plugins | Feature emission rate |
| Band edges | [20,60,250,600,2000,6000,20000] | Native plugins | 6-band frequency boundaries |
| Band magnitude scale | 4.0 | Native plugins | Band energy visual scaling |
| Spectral flux scale | 15.0 | Native plugins | Flux visual scaling |
| Centroid guard | 0.0001 | Native plugins | Min magnitude sum |
| Centroid default | 0.5 | Native plugins | Returned on silence |
| Centroid log low | 100.0 Hz | Native plugins | Log normalization floor |
| Centroid log high | 8000.0 Hz | Native plugins | Log normalization ceiling |
| Envelope boost | 2.5 | Native plugins | RMS → instantEnv multiplier |
| Envelope attack | 0.3 | Native plugins | Envelope attack α |
| Envelope release | 0.05 | Native plugins | Envelope release α |
| Envelope onset scale | 5.0 | Native plugins | Envelope delta multiplier |
| Onset env weight | 0.4 | Native plugins | Envelope component weight |
| Onset flux weight | 0.6 | Native plugins | Spectral flux component weight |
| PCM divisor | 32767.0 | Android plugin | 16-bit to float conversion |
| Hann denominator | 511 | Native plugins | fftSize - 1 |
| Telemetry interval | 1000 ms | Native plugins | Between telemetry events |
| Thread join timeout | 500 ms | Android plugin | Thread termination wait |
| Debounce (native) | 100 ms | Android state plugins | Event debounce |
| AutoGain short window | 20 | auto_gain.dart | Fast-reaction window |
| AutoGain long window | 90 | auto_gain.dart | Full history window |
| AutoGain min gain | 0.5 | auto_gain.dart | Minimum gain multiplier |
| AutoGain max gain | 8.0 | auto_gain.dart | Maximum gain multiplier |
| AutoGain target RMS | 0.25 | auto_gain.dart | Desired RMS level |
| AutoGain attack α | 0.65 | auto_gain.dart | Gain decrease smoothing |
| AutoGain release α | 0.94 | auto_gain.dart | Gain increase smoothing |
| AutoGain rate limit | 0.04 | auto_gain.dart | Max gain change/frame |
| AutoGain peak hold | 15 frames | auto_gain.dart | Peak hold duration |
| AutoGain silence frames | 10 | auto_gain.dart | Frames before freeze |
| AutoGain clip threshold | 1.2 | auto_gain.dart | Clipping protection |
| AutoGain zero-RMS | 0.002 | auto_gain.dart | Silence detection threshold |
| AutoGain peak decay | 0.95 | auto_gain.dart | Peak hold decay rate |
| AutoGain blend | 0.6/0.4 | auto_gain.dart | Short/long window blend |
| AutoGain min history | 10 | auto_gain.dart | Min samples for computation |
| BeatDetector max onsets | 24 | beat_detector.dart | Circular buffer size |
| BeatDetector hist min | 250 ms | beat_detector.dart | Min IOI (240 BPM) |
| BeatDetector hist max | 2000 ms | beat_detector.dart | Max IOI (30 BPM) |
| BeatDetector hist bin | 5 ms | beat_detector.dart | IOI bin width |
| BeatDetector hist bins | 350 | beat_detector.dart | Total histogram bins |
| BeatDetector min BPM | 60 | beat_detector.dart | Valid BPM floor |
| BeatDetector max BPM | 200 | beat_detector.dart | Valid BPM ceiling |
| BeatDetector BPM α | 0.80 | beat_detector.dart | BPM EMA smoothing |
| BeatDetector threshold α | 0.90 | beat_detector.dart | Onset threshold smoothing |
| BeatDetector max missed | 6 | beat_detector.dart | Before confidence halved |
| BeatDetector phase snap | 0.25 | beat_detector.dart | Phase snap window |
| BeatDetector correction | 0.5 | beat_detector.dart | Phase correction strength |
| BeatDetector median window | 40 | beat_detector.dart | Onset median tracking |
| BeatDetector min gap | 40.0 ms | beat_detector.dart | Base min onset gap |
| BeatDetector gap ratio | 0.4 | beat_detector.dart | Gap as fraction of interval |
| BeatDetector harmonic wt | 0.3 | beat_detector.dart | Harmonic voting weight |
| BeatDetector min conf | 0.4 | beat_detector.dart | Min confidence for update |
| BeatDetector conf decay | 0.95 | beat_detector.dart | Low-confidence decay |
| BeatDetector snap conf | 0.5 | beat_detector.dart | Confidence for tempo snap |
| BeatDetector ratio bounds | 0.75/1.25 | beat_detector.dart | Smooth update range |
| BeatDetector miss decay | 0.85 | beat_detector.dart | Per-missed-beat decay base |
| BeatDetector miss start | 2 | beat_detector.dart | Missed before decay starts |
| BeatDetector predict | 0.85 | beat_detector.dart | Beat trigger threshold |
| BeatDetector predict phase | 0.15 | beat_detector.dart | Phase threshold for trigger |
| BeatDetector drift snap | 0.3 | beat_detector.dart | Drift threshold (frac) |
| BeatDetector phase error | 0.3 | beat_detector.dart | Far-onset accumulation |
| BeatDetector error clamp | ±0.15 | beat_detector.dart | Phase error bounds |
| BeatDetector drift thresh | 0.01 | beat_detector.dart | Drift correction activation |
| BeatDetector drift rate | 0.05 | beat_detector.dart | Drift correction fraction |
| BeatDetector error decay | 0.95 | beat_detector.dart | Per-frame error decay |
| BeatDetector adapt mult | 2.0 | beat_detector.dart | Median × 2 for threshold |
| BeatDetector adapt add | 0.08 | beat_detector.dart | Additive threshold constant |
| BeatDetector adapt clamp | 0.05/0.7 | beat_detector.dart | Threshold clamp range |
| Centroid smooth α (active) | 0.2 | audio_analyzer.dart | Native path active |
| Centroid smooth α (silence) | 0.005 | audio_analyzer.dart | Drift to neutral |
| Centroid smooth α (fallback) | 0.15 | audio_analyzer.dart | Band-based path active |
| Centroid RMS threshold | 0.02 | audio_analyzer.dart | Active vs silence |
| Centroid min total | 0.001 | audio_analyzer.dart | Min band energy |
| Energy blend | 0.6/0.4 | audio_analyzer.dart | RMS vs env |
| Energy attack α | 0.25 | audio_analyzer.dart | Fast response |
| Energy release α | 0.08 | audio_analyzer.dart | Slow decay |
| Energy history | 1200 | audio_analyzer.dart | ~30s at 40Hz |
| Energy min samples | 40 | audio_analyzer.dart | Min for rolling avg |
| Energy initial avg | 0.2 | audio_analyzer.dart | Starting guess |
| Energy avg clamp | 0.05/0.8 | audio_analyzer.dart | Rolling avg bounds |
| Hysteresis calm→mod | avg × 0.8 | audio_analyzer.dart | Transition up |
| Hysteresis mod→calm | avg × 0.6 | audio_analyzer.dart | Transition down |
| Hysteresis mod→intense | avg × 1.8 | audio_analyzer.dart | Transition up |
| Hysteresis intense→mod | avg × 1.4 | audio_analyzer.dart | Transition down |
| Silence threshold | 0.02 (env) | silence_detector.dart | Amplitude floor |
| Silence duration | 5 seconds | silence_detector.dart | Before declaring silence |
| Effect silence guard | 0.005 (rms) | visualizer_effects.dart | Skip effect on silence |
| Fallback onset threshold | 0.25 | visualizer_effects.dart | Onset trigger |
| Fallback env threshold | 0.35 | visualizer_effects.dart | Envelope trigger |
| Fallback confidence | 0.3 | visualizer_effects.dart | BPM confidence cutoff |
| Cooldown (swap/flash) | 400 ms | constants.dart | Fallback cooldown |
| Pulse max waves | 5 | visualizer_effects.dart | Max concurrent pulses |
| Pulse layers | 5 | visualizer_effects.dart | Concentric rings |
| Pulse stagger | 0.06 | visualizer_effects.dart | Layer delay fraction |
| Pulse lifetime default | 900 ms | visualizer_effects.dart | Default wave lifetime |
| Pulse lifetime range | 400–1200 ms | visualizer_effects.dart | BPM-adapted range |
| Pulse blur sigma | 20.0 | visualizer_effects.dart | Outer glow blur |
| Bars blend speed | 0.03 | visualizer_effects.dart | Color blend per frame |
| Bars gradient speed | 0.02 | visualizer_effects.dart | Position per frame |
| Brightness attack α | 0.4 | visualizer_screen.dart | Fast brightness response |
| Brightness release α | 0.08 | visualizer_screen.dart | Slow brightness decay |
| Brightness throttle | 100 ms | visualizer_screen.dart | Max update rate |
| Brightness target floor | 0.15 | visualizer_screen.dart | Min target value |
| Brightness final min | 0.05 | visualizer_screen.dart | Absolute minimum |
| Watchdog timeout | 4 seconds | visualizer_screen.dart | Audio restart trigger |
| Heartbeat send | 3 seconds | visualizer_screen.dart | Host interval |
| Heartbeat timeout | 10 seconds | visualizer_screen.dart | Client timeout |
| Hint timer | 3 seconds | visualizer_screen.dart | Tap hint duration |
| Sync smooth alpha | 0.7 | visualizer_screen.dart | Network jitter reduction |
| UDP port | 4444 | group_repository.dart | Group sync port |
| Join rate limit | 5 per 60s | group_repository.dart | Per-source limit |
| Join timeout | 5 seconds | group_mode_screen.dart | Join ACK wait |
| Event code length | 6 chars | group_settings_screen.dart | Alphanumeric code |
| Self-test duration | 4 seconds | performance_manager.dart | Initial performance test |
| Upgrade wait | 60 seconds | performance_manager.dart | After profile change |
| Stability window | 60 seconds | performance_manager.dart | Before upgrade attempt |
| FPS drop threshold | 50 fps | runtime_monitor.dart | Persistent drop detection |
| DSP perf threshold | 5.0 ms | performance_metrics.dart | Performance issue flag |
| Save debounce | 500 ms | app_state.dart | Settings save delay |
| Bridge start timeout | 2 seconds | audio_reactive_bridge.dart | Platform call timeout |
| Device check timeout | 500 ms | device_checker.dart | quickCheck timeout |
| CPU benchmark | 200 ms | device_checker.dart | Benchmark duration |
| Simulated BPM | 120 | simulated_audio_source.dart | Fallback tempo |
| Simulated FPS | 30 | simulated_audio_source.dart | Fallback frame rate |

---

## 17. Health Scores

| Component | Score | Justification |
|-----------|-------|---------------|
| AutoGain | **8/10** | Well-designed dual-window algorithm with proper clipping protection; could use time-based smoothing |
| BeatDetector | **7/10** | Solid IOI histogram approach; struggles with tempo changes; missing sub-beat detection |
| AudioAnalyzer | **8/10** | Clean orchestration of all subsystems; adaptive energy classification is clever |
| Native Android DSP | **7/10** | Correct FFT implementation; sub-bass blind spot; missing foreground service |
| Native iOS DSP | **6/10** | Uses Accelerate (fast) but allocates on RT thread; no interruption recovery in plugin |
| SwapEffect | **7/10** | Simple and effective; misnamed `_blend` variable; instant swap (no transition) |
| PulseEffectV2 | **8/10** | Beautiful sonar effect; good BPM adaptation; minor timing drift risk |
| BarsEffect | **7/10** | Smooth ambient effect; frame-rate-dependent smoothing is a flaw |
| FlashEffect | **7/10** | Functional; public `active` field breaks encapsulation |
| Group Sync | **6/10** | Works for basic use; no beatPhase interpolation; broadcast-only; no client disconnect detection |
| Debug Overlay | **8/10** | Comprehensive real-time info; IOI field is placeholder |
| Auto-Brightness | **8/10** | Well-tuned asymmetric smoothing with battery-aware capping |
| Performance Manager | **7/10** | Auto-optimization with self-test; model-name heuristic is fragile |
| Error Handling | **7/10** | Good fallback chain; some error swallowing; no foreground service on Android |
| State Management | **8/10** | Clean Riverpod architecture; debounced persistence; proper lifecycle |
| Binary Protocol | **8/10** | Efficient 61-byte payload; proper backward compat; clean serialization |

---

## 18. Prioritized Improvements

### Critical

1. **Android foreground service for audio capture** — Without it, the OS may kill the audio thread when backgrounded on API 26+.
2. **iOS: Pre-allocate FFT arrays** — Allocating `windowedSamples`, `realPart`, `imagPart`, `magnitudes` on the real-time audio thread every callback risks glitches.
3. **Sub-bass resolution** — 512-point FFT at 48kHz cannot resolve frequencies below 93.75 Hz. Consider a ring buffer with 2048+ FFT for low-frequency analysis, or a dedicated low-pass analysis path.

### High Priority

4. **Client beatPhase interpolation** — Currently staircases between sync ticks. Interpolate based on received BPM and elapsed time.
5. **Time-based smoothing** — BarsEffect (0.03/0.02 per frame) and auto-brightness vary with frame rate. Convert to `delta_time`-based smoothing.
6. **iOS interruption handling in AudioReactivePlugin** — The audio engine doesn't recover from phone calls or Siri. Add `interruptionNotification` observer.
7. **Android telemetry hardcodes** — `route` and `thermal` are hardcoded to `"default"` and `"nominal"` in AudioReactivePlugin, even though DeviceStatePlugin tracks both properly.

### Medium Priority

8. **Unicast optimization for group sync** — Currently broadcasts all packets to `255.255.255.255`. Track connected client addresses and send targeted packets.
9. **Bidirectional heartbeat** — Host cannot detect disconnected clients. Add client→host heartbeat.
10. **Unify style systems** — Runtime Effects and Preview Styles are completely independent. Consolidate to avoid behavioral discrepancies.
11. **Remove dead code** — Unused constants in `AppConstants`, unused methods in `MainActivity.kt`, `isInterrupted` always-false, `audioDrops` never-incremented on iOS.
12. **Sequence gap metrics** — `packetLoss` field exists in `GroupState` but is never populated. Count actual gaps.

### Low Priority

13. **DeviceState iOS change detection** — String-based dictionary comparison is fragile. Use proper structural comparison.
14. **Debug overlay IOI field** — Currently hardcoded "---/24". Wire up to actual BeatDetector onset buffer.
15. **WiFi Aware network callback cleanup** — `requestNetwork()` callback is never unregistered in `WifiAwarePlugin.kt`.
16. **MulticastLock reference counting** — Multiple acquires without matching releases will leak locks.
17. **Clean up backward-compat byte formats** — Legacy 20/28-byte formats in `AudioFeatures.fromRawBytes()` can be removed once all clients are updated.
