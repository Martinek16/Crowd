# Issue 60: Commercial Diagnostic Attribution (Sound vs Device vs App) & Acoustic Cadence Polish

## 1. Context & Commercial Readiness Objective
In production fleet deployment, the engineering team cannot listen to user music or watch individual devices. Diagnostic telemetry must definitively attribute any anomaly to one of three independent pillars:
1. **ZVOK (Acoustic Environment)**: Low SNR, silence between tracks, microphone clipping/saturation (>105 dB SPL), soft-transient masking (piano sustain pedal).
2. **NAPRAVA (Hardware & Platform)**: OS thermal throttling, UI frame drops (p95 > 33ms), battery saver mode, hardware buffer underruns.
3. **APLIKACIJA (DSP Pipeline & Visualizer)**: BeatClock search/drift, phase snap jumps, cadence stride blocks, watchdog rescues.

Without rigorous attribution, engineers make flawed assumptions (e.g. tuning DSP code to solve an acoustic silence or device throttling issue).

## 2. DSP & Visualizer Refinements
1. **Precise Block Telemetry Attribution (`visualizer_effects.dart`):**
   - Differentiate beat-interval refractory gap (`b_gap`) from symmetry guard (`sg`).
   - Audit block logging across all gauntlet stages (`calm`, `hd`, `sil`, `egd`, `rf`, `abs`, `b_gap`).
2. **Acoustic Cadence & Downbeat Flexibility (`bar_cadence.dart`):**
   - In `stride == 2`, when `preferStride2` is active, allow strong acoustic onsets (high OSF/energy contrast) on syncopated downbeats to execute without being suppressed by rigid barBeat modulo filters.
3. **Smooth Phase Gliding over Harsh Snapping:**
   - Damping phase snap steps during low-energy/acoustic passages to eliminate visible visual twitching.
4. **Timing Alignment Calibration (`se_fire_lead_ms`):**
   - Align lead target from 70 ms to 45 ms in config, centering `goff` around 0 ms (eliminating -52 ms early bias).

## 3. Webapp 3-Pillar Diagnostics (`C:\Crowd\webapp`)
- Ensure per-session timeline and executive summary clearly separate:
  - Acoustic Environment Health (Sound)
  - Hardware Platform Health (Device)
  - Application DSP Health (App)
- Cross-correlate swap block reasons with timestamped event timeline.
