# Issue 34: Sector 3 — Festival Audio DSP Robustness Pipeline

## 1. Context & Motivation
Crowd is deployed at massive music festivals and club environments where acoustic conditions violate the assumptions of standard mobile audio DSP:
1. **Extreme SPL (110 dB+ SPL) & Microphone Saturation (Clipping):**
   - At high SPL, phone MEMS/electret microphones saturate into hard clipping. The recorded waveform squares off, crest factor drops towards 1.0, and peak/RMS envelope derivatives flatten to zero. Traditional onset detection fails precisely during the loudest festival peaks.
   - **Solution:** `AcousticClippingReconstructor` monitors crest factor, peak saturation, and band dynamics to detect clipping and reconstruct synthetic onset dynamics and harmonic crests.
2. **Muffled Microphone (Pocket / Hand Covering Mic):**
   - In real crowds, users frequently cover the bottom microphone with their palm or hold the phone in a pocket.
   - Acoustic consequence: Severe low-pass filter (> 500 Hz attenuated by 15–30 dB), collapse of spectral centroid (< 0.20), but near-unimpaired mechanical/acoustic coupling of sub-bass (20–100 Hz).
   - **Solution:** `MuffledMicCompensator` detects low spectral tilt / centroid collapse and dynamically tilts analysis weighting towards sub-bass energy to preserve beat tracking and prevent false silence declaration.
3. **Crowd Vocal & Scream Gate:**
   - During breakdowns and build-ups, audience cheering, screaming, and sing-alongs introduce loud, aperiodic energy concentrated in vocal formant bands (300–2500 Hz).
   - Without discrimination, vocal screams inject false onsets into the IOI histogram and PLL, corrupting tempo and phase right before the drop.
   - **Solution:** `VocalScreamGate` isolates mid-band energy dominance accompanied by the absence of fundamental sub-bass rhythm, rejecting vocal screams from steering the rhythmic grid.
4. **Instantaneous Drop Recovery:**
   - After extended breakdowns or silence, the drop hits with a massive broadband sub-bass kick.
   - Standard proportional-only PLL phase tracking requires 2–4 beats to converge, losing the critical initial visual flash of the drop.
   - **Solution:** `DropRecoveryController` detects breakdown-to-drop transition (calm/breakdown state followed by massive sub-bass attack) and forces instantaneous grid phase alignment on the first drop beat with refractory lockouts.

---

## 2. Component Architecture

### A. Acoustic Clipping Reconstructor (`lib/audio/acoustic_clipping_reconstructor.dart`)
- **Inputs:** `rms`, `peak`, `env`, `bands`, `nowMs`
- **Detection:**
  - `isClipping`: declared when `peak >= acr_clip_thresh` (default 0.98) and crest factor `peak / (rms + 1e-4) <= acr_crest_min` (default 1.18) or sustained peak saturation.
- **Dynamics Reconstruction:**
  - Tracks inter-frame sub-bass and bass flux $\Delta B(t)$.
  - Synthesizes reconstructed onset: expands flat-topped energy into high-energy impulse transients scaled by `acr_expansion_gain`.
  - Normalizes reconstructed envelope to maintain downstream detector responsiveness.
- **Dark Launch Config:**
  - `acr_enabled` (0/1, default 0)
  - `acr_clip_thresh` (0.80..1.0, default 0.98)
  - `acr_crest_min` (1.0..2.0, default 1.18)
  - `acr_expansion_gain` (1.0..4.0, default 1.8)
  - `acr_decay_alpha` (0.01..0.5, default 0.15)
- **Methods:** `applyRemoteConfig(cfg)`, `reset()`, `process(...)`

### B. Muffled Microphone Compensator (`lib/audio/muffled_mic_compensator.dart`)
- **Inputs:** `bands` (6-band: [sub, bass, low_mid, mid, high_mid, treble]), `spectralCentroid`, `nowMs`
- **Detection:**
  - Calculates spectral tilt: ratio of treble/high-mid energy to sub/bass energy.
  - Monitors prolonged centroid drop below `mmc_centroid_thresh` (default 0.22) while low frequency energy remains active.
- **Compensation:**
  - Dynamically boosts sub-bass weighting factor for onset calculation: `effectiveSubBassBoost = baseBoost * mmc_bass_boost`.
  - Adjusts noise floor gate to prevent pocketed phones from entering false silence while low rumble is clearly rhythmic.
- **Dark Launch Config:**
  - `mmc_enabled` (0/1, default 0)
  - `mmc_centroid_thresh` (0.05..0.40, default 0.22)
  - `mmc_tilt_thresh` (0.01..0.30, default 0.08)
  - `mmc_sub_boost` (1.0..4.0, default 2.2)

### C. Vocal & Scream Gate (`lib/audio/vocal_scream_gate.dart`)
- **Inputs:** `bands`, `onset`, `isBreakdown`, `nowMs`
- **Detection:**
  - Vocal formant concentration: ratio of mid energy `(bands[2] + bands[3]) / (totalEnergy + 1e-4)`.
  - Absence of rhythmic anchor: `bands[0] < vsg_sub_bass_max`.
  - Temporal aperiodicity: short burst consistency without sub-bass pulse.
- **Gating Action:**
  - Attenuates onset passed to `BeatDetector` and `BeatClock` during scream events by factor `vsg_suppression_factor` (default 0.15).
- **Dark Launch Config:**
  - `vsg_enabled` (0/1, default 0)
  - `vsg_mid_ratio_thresh` (0.40..0.90, default 0.65)
  - `vsg_sub_bass_max` (0.01..0.30, default 0.12)
  - `vsg_suppression_factor` (0.0..0.5, default 0.15)

### D. Instantaneous Drop Recovery (`lib/audio/drop_recovery.dart`)
- **Inputs:** `subBass`, `rms`, `isCalm` / `isBreakdown`, `beatClockState`, `nowMs`
- **Trigger:**
  - Breakdown or quiet history for $\ge drop\_calm\_ms$ (default 1200 ms).
  - Massive sudden energy spike: $\Delta \text{sub\_bass} \ge drop\_sub\_thresh$ (default 0.45) and $\Delta \text{rms} \ge drop\_rms\_thresh$ (default 0.35).
- **Action:**
  - Issues instant phase-snap to `BeatClock` (align phase to 0.0 at drop onset timestamp).
  - Enforces refractory lockout of 2000 ms to prevent multi-triggering on subsequent beats.
- **Dark Launch Config:**
  - `drop_rec_enabled` (0/1, default 0)
  - `drop_calm_ms` (500..5000, default 1200)
  - `drop_sub_thresh` (0.20..0.80, default 0.45)
  - `drop_refractory_ms` (1000..5000, default 2000)

---

## 3. Implementation & Verification Plan
1. **Module 1 (`AcousticClippingReconstructor`):** [DONE]
   - Implemented in `lib/audio/acoustic_clipping_reconstructor.dart`.
   - Registered `acr_*` in `lib/core/dsp_params.dart`.
   - Unit tests in `test/audio/acoustic_clipping_reconstructor_test.dart` (7/7 green).
2. **Module 2 (`MuffledMicCompensator`):** [DONE]
   - Implemented in `lib/audio/muffled_mic_compensator.dart`.
   - Registered `mmc_*` in `lib/core/dsp_params.dart`.
   - Unit tests in `test/audio/muffled_mic_compensator_test.dart` (7/7 green).
3. **Module 3 (`VocalScreamGate`):** [DONE]
   - Implemented in `lib/audio/vocal_scream_gate.dart`.
   - Registered `vsg_*` in `lib/core/dsp_params.dart`.
   - Unit tests in `test/audio/vocal_scream_gate_test.dart` (8/8 green).
4. **Module 4 (`DropRecoveryController`):** [DONE]
   - Implemented in `lib/audio/drop_recovery.dart`.
   - Registered `drop_rec_*` in `lib/core/dsp_params.dart`.
   - Unit tests in `test/audio/drop_recovery_test.dart` (8/8 green).
5. **Integration & Wiring:** [DONE]
   - Fully wired in `lib/audio/audio_analyzer.dart` with dark-launch fallbacks.
6. **Verification Gate:**
   - `flutter analyze --no-pub`: No issues found! (0 errors, 0 warnings, 0 infos).
   - `flutter test test/audio`: 1255 tests passed (100% green).
