# 05 — Audio Analysis, Visual Decision Loop & Offline Eval Audit

## 1. Audio & DSP Module Inventory (`lib/audio/`: 80 Dart files + 21 Visualizer Files)

*Note: `CLAUDE.md` states `lib/audio/` has `~50` modules; actual file count is **80 `.dart` files**.*

| Classification (against `1.7.3.json`) | Count | Modules & Key Observations |
|---|---:|---|
| **Always-On Core Pipeline** | 25 | `audio_analyzer.dart` (2,547 L), `beat_detector.dart` (981 L), `beat_clock.dart` (1,047 L), `pulse_detector.dart` (531 L), `auto_gain.dart`, `venue_calibrator.dart`, `noise_floor_gate.dart`, `analyzed_noise_gate.dart`, `device_threshold_normalizer.dart`, `clarity_estimator.dart`, `musical_section.dart`, `pipeline_watchdog.dart`, `visual_boredom_detector.dart`, `silence_detector.dart`, `signal_memory.dart`, `textural_novelty.dart`, `transient_guard.dart`, `unified_beat_chain.dart` (511 L), `adaptive_fire_lead.dart`, `swap_color_gate.dart`, `beat_twin_detector.dart`, `beat_drift_monitor.dart`, `beat_presence.dart`, `pulse_periodicity.dart`, `onset_phase_tracker.dart`. |
| **Flag-Active Modules (`>= 0.5`)** | 24 | `bar_cadence.dart` (1,204 L, `cm_bar_lock=1`, `bl_prefer_stride_2=1`), `phase_source_selector.dart` (`bl_phase_live=1`), `heard_gate.dart` (`bl_heard=1`), `antiphase_guard.dart` (`bc_antiphase=1`), `beat_explanation.dart` (`bex_enabled=1`, `bex_tempo_src=1`), `tempo_dwell.dart` (`aa_tempo_dwell_enabled=1`), `octave_release.dart` (`bex_oct_release=1`), `bank_veto.dart` (`bank_veto=1`, `bank_veto_down=1`), `bp_tempo_hold.dart` (`bp_tempo_hold=1`), `tempo_consensus.dart` (`tc_consensus=1`, `tc_period=1`), `half_tempo_guard.dart`, `native_octave_guard.dart`, `tempo_octave_arbiter.dart`, `tempo_floor_guard.dart`, `grid_phase_bias.dart`, `accent_profile.dart`, `degradation_index.dart`, `no_sub_bass.dart`, `regime_hysteresis.dart`, `beat_anticipator.dart`, `color_metronome.dart` (rarely reached under `cm_bar_lock=1`), plus Sector 3 live ON: `acoustic_clipping_reconstructor.dart` (`acr_enabled=1`), `muffled_mic_compensator.dart` (`mmc_enabled=1`), `drop_recovery.dart` (`drop_rec_enabled=1`). |
| **Dark / Disabled in `1.7.3.json`** | 11 | `pulse_state.dart` (`calm_enabled=0`), `evidence_gate.dart` (`0`), `density_heard.dart` (`bl_dh_rate` off), `section_level.dart` (`sl_dyn=0`, `sl_jump` off), `onset_density_cadence.dart` (`se_density_cadence=0`), `phase_resolver.dart` (`bl_pr` off), `vocal_scream_gate.dart` (`vsg_enabled=0`), `attack_detector.dart` (`atk_enabled=0` for shadow; used inside `AudioAnalyzer`), `latency_calibration.dart` (`se_lat_cal_enabled=0`), `host_grid_steer.dart` (off), `grid_flip_floor.dart` (off). |
| **Shadow / Telemetry-Only** | 7 | `grid_engine.dart` (1,932 L, partial, runs only inside `grid_shadow`), `grid_shadow.dart` (`grid_shadow=1`), `grid_trace.dart`, `grid_offset_probe.dart`, `onset_peak_goff.dart`, `swap_hearing_probe.dart`, `swap_quality_monitor.dart`. |
| **Group Sync & Infra** | 12 | `audio_features.dart`, `audio_reactive_bridge.dart`, `audio_reactive_controller.dart`, `quality_profile.dart`, `session_clock.dart`, `simulated_audio_source.dart`, `basic_show.dart`, `basic_show_link.dart`, `clock_sync.dart`, `grid_descriptor.dart`, `swap_scheduler.dart`, `time_sync.dart` (`ts2_enabled` off). |
| **Dead Code** | 1 | `scheduled_cue_engine.dart` (207 L, 0 production imports in `lib/`). |

**Flag Debt (Fact):** `lib/core/dsp_params.dart` (2,279 L) registers **211** central keys, while `tools/eval/config/1.7.3.json` ships **235** keys (24+ parsed directly by modules, invisible to `remote_cfg n`). **16 keys in `1.7.3.json` have 0 literal references anywhere in `lib/`, `android/`, or `ios/`** (e.g., `bpm_conf_min`, `bpm_smoothing`, `grid_*`, `se_warmup_*`, `thresh_*`), and `docs/FLAGS_AUDIT.md` documents 54 dead columns and 319 all-NULL columns in the frozen 504-column legacy table.

---

## 2. Native Capture & DSP Parity: Android vs. iOS

Comparing `AudioReactivePlugin.kt` (2,567 L) + `OctaveDemotion.kt` vs. `AudioReactivePlugin.swift` (1,095 L):

| Capability | Android (`AudioReactivePlugin.kt`) | iOS (`AudioReactivePlugin.swift`) | Commercial Impact |
|---|---|---|---|
| **Audio Tap & Sample Retention** | Blocking `AudioRecord.read(..., 512)` at 48/44.1 kHz → exact 10.67 ms hop (`:768-831`). | `installTap(onBus: 0, bufferSize: 512)` (`:516`), then **`min(frames, 512)`** (`:528`) silently **discards all samples past 512** when CoreAudio delivers 1,024–4,800 frame buffers! | **CRITICAL:** Up to **89% of audio is dropped** on iOS, collapsing FFT/OSF to ~10 Hz. |
| **Resonator Bank (`nb_v2=1`)** | 71 candidates (60–200 BPM, 2-BPM step), 400-slot ring (4.27 s), fractional lag, 3-period comb, emits `bankBpm`, `bankConf`, `nativeSalience`. | **Stuck on v1** (`:69-82, 856-944`): 29 candidates (5-BPM step), 180-slot ring, integer lag, different groove prior & inhibition; **never emits `bankBpm`/`bankConf`**. | **CRITICAL:** `bank_veto`, `TempoConsensus` bank voter, and 2-BPM resolution fail on iOS. |
| **Resonator Time Base** | Exact sample hop `fftSize * 1000 / sr` (`:1711`). | Wall-clock delta (`:863-866`) — the exact bug Android documented as causing a **5.7% systematic BPM bias**. | **HIGH:** Systematic tempo error & jitter sensitivity on iOS. |
| **RMS & FFT Scaling** | Raw `rms`; unscaled FFT magnitudes. | Emits **`rms * 2.5` (+8 dB shift!)** (`:673`); main FFT scales `1/fftSize` while sub-bass FFT does not. | **HIGH:** Breaks every downstream Dart threshold (`applyAnalyzedNoiseGate`, `VenueCalibrator`, `AutoGain`, `calm_energy_thresh`) on iOS. |
| **Onset Peak Hold & Whitening** | Peak-holds `featureOsfPeak` across buffers (`:1150`); implements `native_whitening` & SuperFlux & `OctaveDemotion`. | Point-samples OSF (drops transients between emits); **no whitening, no SuperFlux, no `OctaveDemotion`**. | **HIGH:** Missed drum transients and octave errors on iOS. |
| **Timestamps & Calibration** | `AudioRecord.getTimestamp` latency compensation + full loopback `calibrateLatency`. | Raw `Date()` (`:1042`); ignores `AVAudioTime`; `calibrateLatency` unimplemented (`MissingPluginException`). | **MEDIUM:** Uncompensated capture latency on iOS. |
| **Mid-Show `setConfig`** | Live atomic-ish update (4/27 keys clamped), **0 audio interruption** (`:455-459`). | Calls **`restartAudio()`** whenever `isRunning` (`:255-261`), wiping `AVAudioEngine` and all DSP state ~700 ms into every show! | **HIGH:** Guaranteed audio/DSP reset glitch at 0.7 s on every iOS show. |
| **Config Keys & Thread Safety** | Accepts **27 DSP keys** + `featureHz`; `onCancel` stops encoding. No route-change restart inside `AudioReactivePlugin.kt`. | Accepts **14 DSP keys** (13 ignored); `onCancel` does not call `stop()`; shared config/BPM fields lack locks/atomics across main & audio threads. | **MEDIUM-HIGH:** Data races, capture leak, silent config divergence. |

---

## 3. Root Cause of the Repeated "Fix → Break → Fix" Cycle

Git history reveals chronic oscillation (`1.7.0+130` → `+134` → `+135` → `+137` baseline restore → `+143` baseline restore → `+144` freeze → `Issue 65` rollback failure → `Issue 66` flip). Four concrete architectural causes drive this:

1. **8–12 Sequential Tempo Overwrites + Uncoupled Phase (`audio_analyzer.dart:1320-1818`):**
   - `effectiveBpm` is overwritten sequentially by: Source Arbiter + `NativeOctaveGuard` → `BeatExplanation` (`bex_tempo_src`) → `HalfTempoGuard` → `TempoDwell` + `TempoFloorGuard` → `OctaveRelease` → `BankVeto` → `BpTempoHold` → `TempoConsensus` + `PulsePeriodicity` → `BeatClock`.
   - Stages actively fight each other (Issue 71 had to patch `BankVeto` with `bank_veto_cooldown_ms` specifically to stop 25 Hz `BankVeto ↔ TempoConsensus` ping-pong).
   - Meanwhile, **`effectivePhase` comes from the native PLL (`:1626`), which runs at the bank's tempo**, not the published `effectiveBpm`. As a result, `BeatClock`'s raw beat F-measure (`beat_f_raw` in `eval/score.json`) has a **median of only `0.228`** and `grid_lag_ms` swings **−230.5 to +258.3 ms**, forcing `SwapEffect` to build a second parallel phase/flywheel stack (`PhaseSourceSelector` + 4 `OnsetPhaseTracker`s + `AntiphaseGuard` + `BarCadence`).
2. **Priority Gauntlet in `SwapEffect` (`visualizer_effects.dart`, 5,003 lines):**
   - **6 stride authorities** (`BarCadence._tempoWant` with 5 nested modes, `EvidenceGate`, `SectionLevel.dynRate`, `DensityHeard`, `OnsetDensityCadence`, `ColorMetronome`/`UnifiedBeatChain`) and **7 pulse/sound gates** (`applyAnalyzedNoiseGate`, `SwapEffect._rmsGate`, `AcousticEvidence`, `HeardGate`, `PulseState`, inline `_isCalmEnergy`, `BeatPresence`/`EvidenceGate`, `RegimeHysteresis`) compete in a first-match-wins `onAnalyzedAudio()` chain (`:2849-3960`). Changing one gate shifts which code path owns a frame and introduces unintended regressions.
3. **Live vs. Eval Execution Divergence:**
   - `make eval` runs with `--clock audio` and a fresh `AudioAnalyzer` per track (`run_eval.dart:105`).
   - Live phones run with **`se_audio_clock` absent/OFF** (wall-clock `DateTime.now()` in `visualizer_screen.dart:3403`, `_updateAutoBrightness:2016`, `PulseEffectV2:4350`) and **`show_fresh_analyzer` absent/OFF** (reusing one `AudioAnalyzer` across shows).
4. **Conflicting Flag Settings:** `1.7.3.json` enables `bl_prefer_stride_2=1.0` (`min_bpm=55.0`) + `calm_energy_thresh=0.14` while leaving all 5 dedicated calm/density modules (`calm_enabled`, `evidence_gate`, `bl_dh_rate`, `sl_dyn`, `se_density_cadence`) OFF—diverging from `docs/SPEC.md` R1/G1/G3.

---

## 4. Offline Evaluation (`make eval`) & Corpus Audit

*Source: `eval/score.json` (generated at commit `71da662`, 8 commits behind HEAD, using `1.7.2.json` = `1.7.3.json`, `--clock audio`).*

| Metric / Gate | Measured Value (`eval/score.json`) | SPEC.md Target | Status |
|---|---|---|---|
| **Total Score** | **67.42 / 100** | ≥ main, no track -2 | **Degraded** (down from 78.12 at `fcafd31`) |
| **Determinism (R7)** | `true` (audio clock) | 100% deterministic | **PASS offline** (`se_audio_clock` still OFF live!) |
| **Track Pass Rate** | **14 PASS / 51 FAIL** (65 synth tracks) | 0 gate failures | **FAIL** |
| **Real Music Tracks** | **0 / 13 scored** (8 missing `audio.wav`, 5 `audio_sha256` mismatch) | Real-world music corpus | **CRITICAL BLIND SPOT** |
| **Calm Gate (R1 `no_pulse`)** | **Mean 6.06 / 100** (**39 / 65 FAIL**) | 0 violations in `no_pulse` | **FAIL** (`969× under_4_beats:bl`, `30× forced:wd`, `11× blh`, `9× off_grid:blh`) |
| **Startup Gate (R5)** | **Mean 21.25 / 100** (**36 / 65 FAIL**; median **5.81 s**, max **60.45 s**) | ~2 s target, **≤ 5.0 s max** | **FAIL** |
| **Beat F-measure (R2)** | Mean **65.88** (lag-removed); **`beat_f_raw` median 0.228** | Tight beat alignment | **Weak raw phase coupling** |
| **Tempo Strict / Octave (R2)** | Strict **86.67%**, Octave-tol **91.2%** | ≥95% underlying pulse | 4.5% octave + 8.8% non-octave error |
| **On-Beat Swaps (R1)** | Mean **70.22%** (median offset −14.0 ms) | ±70 ms of main beat | Moderate |
| **Stride (R1)** | Legal share **99.28%** (**94.4% stride-2**, 13× stride-3) | 1/2/4 by **onset density** | Passes legality by forcing stride-2 (`bl_prefer_stride_2=1`), violating density rule |
| **Brightness (R3) & Colour (R4)** | **100.0** / **100.0** | Smooth, no steps, 2 colors | Note: `run_eval.dart` only models `brt_env`, NOT `BrightnessBreathing` (`brt_decay_enabled`) |

---

## 5. Lab vs. Live Acoustic Fidelity Gaps

Even if synthetic eval were green, 7 real-world factors are unmodeled in `make eval`:
1. **0% real music currently evaluated** (missing WAVs & SHA mismatches in `corpus/real_*`).
2. **MEMS mic bass roll-off & concert clipping:** Digital WAVs never stress `AcousticClippingReconstructor`, `MuffledMicCompensator`, or `NoSubBass` (all 3 live ON in `1.7.3.json`!) under actual acoustic distortion.
3. **Venue reverberation:** Smears drum attacks over 100–500 ms, raising OSF noise floor and destabilizing `AttackDetector` / `BeatExplanation`.
4. **OEM HAL AGC / limiters:** Android `UNPROCESSED` falls back silently on many OEMs to `MIC`/`CAMCORDER` with hidden AGC pumping.
5. **Crowd speech, cheering & clapping:** `VocalScreamGate` (`vsg_enabled=0`) is OFF; clean synthetic tracks previously caused `calm_enabled` to pass offline (+7 pts) while failing on live vocals (`tools/eval/README.md:127-128`).
6. **Cold-start & config timing:** Eval injects native config at `t=0` and Dart config at fixed `700 ms`, masking network latency variance (up to 2 s), LKG cache, `DspLearner` per-device overrides, and iOS's `restartAudio()` wipe.
7. **Display latency variance:** `scoring.json` assumes a single `38 ms` constant measured on one Samsung `SM-G780G` (120 Hz); 60 Hz panels, thermal throttling, and uncompensated iOS `Date()` capture timestamps add ±30–100 ms spread.
