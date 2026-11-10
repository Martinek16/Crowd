# Issue 60: Commercial Diagnostic Attribution (Sound vs Device vs App) & Acoustic Cadence Polish

## 1. Context & Commercial Readiness Objective
In production fleet deployment, the engineering team cannot listen to user music or watch individual devices. Diagnostic telemetry must definitively attribute any anomaly to one of three independent pillars:
1. **ZVOK (Acoustic Environment)**: Low SNR, silence between tracks, microphone clipping/saturation (>105 dB SPL), soft-transient masking (piano sustain pedal).
2. **NAPRAVA (Hardware & Platform)**: OS thermal throttling, UI frame drops (p95 > 33ms), battery saver mode, hardware buffer underruns.
3. **APLIKACIJA (DSP Pipeline & Visualizer)**: BeatClock search/drift, phase snap jumps, cadence stride blocks, watchdog rescues.

Without rigorous attribution, engineers make flawed assumptions (e.g. tuning DSP code to solve an acoustic silence or device throttling issue).

## 2. DSP, Visualizer & Telemetry Refinements (1.7.0+141)
1. **Metrical Alias & Harmonic Stability across BEX / Dwell / Consensus / BpTempoHold (`lib/audio/`):**
   - `BeatExplanation.best(int nowUs)`: evict stale events older than `_windowUs` when attacks have paused (`nowUs - _events.last > _windowUs ~/ 2`), clearing `_recent` when `< _minEvents` remain so frozen windows cannot stay `stable: true` indefinitely.
   - `AudioAnalyzer`:
     - Only update `_bexHeldBpm` from `bexTake` on fresh 250 ms BEX decisions (or initial bootstrap), preventing intermediate 20 ms frames from overwriting downstream overrides (`_octRelease`, `_bankVeto`, `_consensus`).
     - Fold out-of-range BEX candidates (`< minBpm * 0.90` or `> maxBpm * 1.03`) by whole octaves into `[minBpm, maxBpm]`.
     - Preserve `_bexLastStableBpm` across `bex_hold_max_ms` expiry so a fallback reading on a `2x`, `0.5x`, `3:2` or `2:3` harmonic of the song's true tempo folds back to the song tempo instead of ping-ponging on metrical aliases.
     - Pass `bexAnchorForConsensus` into `TempoConsensus` and call `_bpHold.adopt(...)` on downstream overrides (`_octRelease`, `_bankVeto`, `_consensus`).
   - `TempoDwell`:
     - Promote `_committedEarned = true` once a tempo tracks within `±8%` for `>= kPlainDwellMs` (2.5 s), so steady tracks earn full 6.0 s alias protection (`kAliasDwellMs`).
     - Require `conf >= bypassConf` on the challenger itself (in addition to `_confEma >= bypassConf`) and enable `tdw_alias_require_dwell = 1` in live config so weak or aliased challengers cannot inherit the committed tempo's confidence EMA to bypass dwell on frame 1.
2. **Precise Block Telemetry & SessionReport Silence Attribution (`visualizer_effects.dart`, `session_report.dart`):**
   - Differentiate beat-interval refractory gap (`b_gap`) from symmetry guard (`sg`).
   - Exclude silent windows (`silent_pct > 0.50` or `rms_db < -35 dBFS`) from `SessionReport._computeLockQuality` so idle/silent time does not trigger false `Low lock stability` warnings (e.g. `#dcab47fa`).
   - Add 1-window post-silence warmup grace on `bpm_jump` in `SessionReport._scanFindings`.
3. **Smooth Phase Gliding over Harsh Snapping (`bar_cadence.dart`):**
   - Damp `_snapNext` phase gain to `0.5` during `calm` passages to eliminate visible phase twitches on quiet/acoustic material.
4. **Timing Alignment Calibration (`se_fire_lead_ms`, `se_lead_target_early_ms`):**
   - Lower `se_fire_lead_ms` from `70.0` to `45.0` ms and `se_lead_target_early_ms` from `90` to `55` ms in live `dsp_config` row 10 and `tools/eval/config/1.7.0.json`, centering `goff` around `0..-20 ms` (eliminating `-54.9 ms` early bias).

## 3. Webapp 3-Pillar Diagnostics (`C:\Crowd\webapp`)
- Ensure per-session timeline and executive summary clearly separate:
  - Acoustic Environment Health (Sound)
  - Hardware Platform Health (Device)
  - Application DSP Health (App)
- Cross-correlate swap block reasons with timestamped event timeline.
