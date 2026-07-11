# Android Audio→Visual Pipeline — How It Works (2026-07-06)

End-to-end reference for the Android beat pipeline after the 2026-07-06 pass:
mic → native Kotlin DSP → AudioFeatures → unified beat chain → colour/pulse →
telemetry. Covers every feature added in this pass, all remote keys, and the
**every-beat mandate**.

## The every-beat mandate (hard product rule)

> The effect must fire on **every** beat — never every other beat.

Everything below is designed around this. Concretely:

- The unified chain FIREs on every grid beat; every FIRE pulses brightness.
- Colour stride defaults to 1 (colour on every FIRE).
- The anti-strobe floor is 250 ms — passes every beat up to 240 BPM.
- Fast-lock colour folding (`se_color_fold_min_ms`) defaults to **0 = OFF**,
  because any fold window that catches 192-BPM octave locks also folds
  legitimate 158+ BPM music. It exists only as a remote emergency lever.
- Octave problems are fixed **at the source** (native octave demotion +
  bass-alternation guard), not by skipping beats downstream.

## 1. Capture (native, `AudioReactivePlugin.kt`)

- `AudioRecord`, mono 16-bit, 48 kHz (fallback 44.1 kHz), buffer ≥ 512 frames.
- Source priority: `UNPROCESSED` → `CAMCORDER` → `MIC`. `VOICE_RECOGNITION`
  is intentionally never used (hardware AGC/NR deforms transients).
- Audio thread runs at buffer rate: 512 samples / 48 kHz ≈ **93.75 Hz**.
- Foreground service keeps capture alive (API 26+).

### Capture-latency compensation (NEW)

`System.currentTimeMillis()` at send time includes HAL buffering + resampler
+ queueing, so emitted timestamps used to read 20–120 ms later than the sound
hit the mic. Now:

- `framesReadTotal` counts frames read since start.
- ~1×/s, `AudioRecord.getTimestamp(..., TIMEBASE_MONOTONIC)` maps a frame
  position to the monotonic clock. Capture time of the newest sample =
  `ts.nanoTime + (framesReadTotal − ts.framePosition)/sampleRate`.
- `captureLatencyMs = (now − captureTime) + (fftSize/2)/sampleRate` (analysis
  window centre), clamped 0–250 ms.
- **Only the emitted `t` is compensated** (`t = now − captureLatencyMs`); all
  internal timing (refractory, PLL, throttles) stays on uncompensated `now`,
  so a constant shift cannot destabilise anything.
- Kill switch: `native_ts_comp_enabled` (default ON). Telemetry:
  `dspCaptureLatencyMs`.

## 2. Spectral analysis (native)

Per 512-sample buffer:

- Hann window → 512-pt radix-2 FFT → 256 magnitude bins (93.75 Hz each).
- 6 band energies (sub-bass 20–60 / bass 60–250 / low-mid / mid / high-mid /
  treble). Sub-bass is replaced by a 2048-pt FFT over a ring buffer (23.4 Hz
  resolution), computed every 3rd buffer.
- Spectral centroid, spectral flux, RMS/peak envelope.
- **Silence gate**: RMS < `native_silence_rms` (0.003) ⇒ OSF gated to 0,
  `osfRunningMax` frozen (prevents the post-breakdown normalization storm),
  and after ~0.7 s of silence alternation stats are reset.

### Onset Strength Function (OSF) — with whitening + SuperFlux (NEW)

`computeMelWeightedOsf`:

1. **Per-bin adaptive whitening** (`native_whitening_enabled`, default ON):
   each bin is divided by its own slowly-decaying peak
   (`peak = max(mag, peak×0.997)`, floor 1e-4, ≈3 s half-life). A loud
   sustained pad/bassline can no longer mask kick transients, and OSF
   contrast survives hardware-AGC volume squash.
2. **SuperFlux max-filter** (`native_superflux_enabled`, default ON): the
   positive diff is taken against `max(prevFrame[i−2..i+2])` instead of
   `prevFrame[i]`, so vibrato/pitch slides that move energy one bin over do
   not count as onsets — only genuinely new energy does.
3. **Mel weighting**: <200 Hz ×4 (kick), <1 kHz ×2 (snare), <4 kHz ×1,
   above that pink-noise decay.
4. Normalized by `osfRunningMax` (decay ×0.998/frame, frozen in silence)
   → OSF ∈ [0, 1].

## 3. Tempo tracking (native)

- **Resonant filter bank**: 29 candidates, 60–200 BPM in 5-BPM steps. Each
  resonator EMA-accumulates OSF autocorrelation at its lag (decay 0.94,
  ≈8 s half-life). Groove prior +20% for 80–155 BPM.
- **Confidence**: peak score vs *active* resonators only (≥15% of best);
  `confRaw > 1.5` additionally gates competitive inhibition (rivals drained
  ×0.75) so a dominant lock consolidates fast but transitions aren't fought.
- **Octave stickiness**: a clean 2×/½× challenger must persist
  `native_octave_sticky_frames` (~3 s) before the output blend accepts it.
- **BPM memory**: last confident tempo; re-locks after breakdowns from 2
  matching onsets.

### Octave demotion + bass guard (NEW guard)

A 2× lock (192 reported for true 96) is detected by **beat-strength
alternation**: per-beat-window max OSF is EMA'd into even/odd parity slots;
when the weak parity < `native_alt_ratio` (0.55) × strong at ≥
`native_alt_min_bpm` (130) with ≥8 beats of evidence, the lock is demoted to
half tempo (resonator mass transferred, 10 s refractory).

**New bass guard (every-beat mandate)**: OSF alternation alone can falsely
halve a *true* 140+ BPM tempo whose snares are quiet — which made the effect
fire every other beat. Now the bass band (60–250 Hz) is tracked in the same
even/odd parity slots, and demotion additionally requires
`bassWeak < native_alt_bass_ratio (0.6) × bassStrong` (or no bass at all).
A genuine 2× lock alternates KICK energy; if both parities carry real bass,
the "weak" beats are quiet snares over a steady kick → tempo is true →
**never halved**.

## 4. Beat triggers (native PLL)

PLL oscillator blends toward the detected tempo and free-runs through
breakdowns. Shared refractory: `max(native_refractory_pct (0.60) × period,
native_refractory_min_ms (280))`.

Three trigger sites (all latch `nativeIsBeat` + `pendingBeatCount` so no beat
is lost between feature frames):

1. **Direct onset**: `osf > threshold`. Threshold is now **adaptive** (NEW,
   `native_adaptive_osf_enabled`, default ON): a ~4 s ring of gated OSF
   (music frames only) is re-sorted every 16 buffers and
   `thresh = p50 + k×(p90−p50)` with `k = native_adaptive_osf_k` (1.5),
   clamped to `[0.35, native_osf_beat_thresh]`. It can only **lower** the
   fixed 0.72 — restoring beats when hardware AGC at max speaker volume
   squashes normalized peaks to 0.5–0.65 (the "max-volume beat collapse").
   Telemetry: `dspAdaptiveOsfThresh`.
2. **Phase crossing**: `pllPhase < 0.10` with `conf > 0.45` (converged PLL
   only) — carries beats through quiet passages.
3. **Fast re-lock**: first strong onset after a breakdown snaps phase to 0.
4. **Bass veto** (post-filter): `bands[1] < native_bass_veto_min` (0.13)
   cancels the beat — hi-hats/ghost notes have no kick energy.

## 5. Dart side: AudioFeatures → unified beat chain

Feature events (30/60 Hz per QualityProfile) become `AudioFeatures` →
`AudioAnalyzer` → `SwapEffect` (visualizer_effects.dart). The **unified
chain** (FIRE/COAST/RESET) is the sole live swap authority (path tags
'uc'/'ucm'); textural novelty ('tx'/'txm') owns the beatless regime; a 7 s
watchdog ('wd') guarantees never-freeze.

- **FIRE**: every grid beat → VSM brightness pulse (lerp toward white,
  gain 0.30) on **every** fire; colour swap when stride (default 1) + colour
  gate pass.
- **Colour gate** (`colorSwapAllowed`): absolute floor 250 ms + tempo-relative
  `se_color_min_gap_frac` (0.7) × beat — rejects mid-beat glitch swaps only,
  never on-grid beats.
- **COAST**: grid continues through short signal loss. **RESET**: re-anchor.

### Closed-loop adaptive fire lead (NEW, `adaptive_fire_lead.dart`)

The chain fires `lead` ms before the grid beat. Instead of a hand-tuned
remote value, the lead adapts from measured **goff** (grid-vs-music offset,
sampled on gated-onset rising edges while locked):

`lead = clamp(se_lead_target_early_ms (85) + emaGoff, 0, 120)`

EMA α 0.04, 12 ms deadband, 8-sample warm-up, ±400 ms outlier rejection.
Validated on device: goff ≈ −44 with lead 40 → total ≈ 85 ms early reads
on-beat after the ~70–100 ms mic→pixel path. Keys: `se_lead_auto_enabled`
(ON), `se_lead_target_early_ms`.

### Colour folding (OFF by default — every-beat mandate)

`colorFoldStride = ceil(se_color_fold_min_ms / beatMs).clamp(1, 8)` would put
colour back on the true beat during a fast octave lock, but any useful window
also folds legit fast tempi → **default 0 = disabled**. Remote emergency
lever only (e.g. 320 folds only >187 BPM grids).

### Beatless energy pulses (NEW)

In the textural regime, a gated-onset rising edge (≥0.5) triggers a
brightness pulse (0.7) with a `se_energy_pulse_min_gap_ms` (300) floor — the
screen breathes with energy even when no beat grid exists. Keys:
`se_energy_pulse_enabled` (ON), `se_energy_pulse_min_gap_ms`.

## 6. Config plumbing

- `AudioConfig.fromProfile(QualityProfile)` → `toMap()` merges
  `DspParams.nativeConfigMap()` → sent on `start`.
- `QualityProfile`: safe 30 Hz / balanced 60 / high 60 features.
  **NEW**: when no profile is persisted, the first-launch CPU-benchmark grade
  (`DeviceChecker`, DeviceGrade.low) seeds the initial profile to `safe` —
  previously the benchmark never reached the audio config. Self-test and
  runtime monitor can still upgrade afterwards.
- Mid-session: remote config fetch → `pushNativeConfig(nativeConfigMap())`
  (visualizer_screen.dart) → `setConfig` → `applyConfig` in Kotlin.
- All new keys are **dark-launched**: defaults ON in code, keys not in the
  Supabase select — remote rows are pure kill switches.

### New remote keys (this pass)

| Key | Default | Purpose |
|---|---|---|
| `native_ts_comp_enabled` | 1 | AudioTimestamp latency compensation |
| `native_whitening_enabled` | 1 | Per-bin adaptive whitening |
| `native_superflux_enabled` | 1 | SuperFlux max-filter onset diff |
| `native_adaptive_osf_enabled` | 1 | Adaptive direct-onset threshold |
| `native_adaptive_osf_k` | 1.5 | k in p50 + k×(p90−p50) |
| `native_alt_bass_ratio` | 0.6 | Bass guard on octave demotion (1.0 = off) |
| `se_lead_auto_enabled` | 1 | Closed-loop adaptive fire lead |
| `se_lead_target_early_ms` | 85 | Target fire-before-onset distance |
| `se_color_fold_min_ms` | **0 (OFF)** | Emergency colour fold (every-beat mandate) |
| `se_energy_pulse_enabled` | 1 | Beatless energy pulses |
| `se_energy_pulse_min_gap_ms` | 300 | Pulse rate floor in beatless regime |

## 7. Telemetry additions

- `dspCaptureLatencyMs` — measured mic→emit latency.
- `dspAdaptiveOsfThresh` — current direct-onset threshold.
- Existing: `dspOsf`, `dspOsfMax`, `dspBpm`, `dspTempoConf`, `dspBands`,
  `dspIsSilent`, `dspOctaveHalves`, goff samples via the Dart chain.

## 8. Latency budget (why the fire lead ≈ 85 ms)

| Stage | Typical |
|---|---|
| Sound → mic → our read | 20–120 ms (now measured + compensated in `t`) |
| DSP + feature throttle | ≤ 1 frame (16–33 ms) |
| Dart analysis + chain | < 5 ms |
| Frame render + display | 16–50 ms |

The adaptive lead closes the loop over the whole path using goff, so every
device converges on the same perceived alignment without hand tuning.
