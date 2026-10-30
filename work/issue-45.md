# Issue 45 — Drop Impact Recovery, Sub-Bass Band Fusion, and Color Symmetry Guard

## Problem Statement & Context
Following user testing and telemetry analysis (`probe_latest_change.jsonl`):
1. **Missed Drops & Post-Breakdown Phase Uncertainty:**
   - Drops following build-ups or silence were consistently missed or late.
   - *Root cause 1 (Frequency Band Mismatch):* `MusicalSectionDetector.process` and `DropRecoveryController.process` received only `features.bands[0]` (20–60 Hz). Hardware phone microphones steeply attenuate below 80–120 Hz, leaving `bands[0]` chronically below 0.08, making `subBass > 0.25` mathematically impossible to satisfy.
   - *Root cause 2 (Decoupled Drop Recovery):* `DropRecoveryController.triggered` only snapped `BeatClock.snapToPhase(0.0)` but was not wired into `AnalyzedAudio.isDropEdge`.
   - *Root cause 3 (Flywheel Coast Lockout):* `BarCadence` coasts for 8000 ms (`bl_coast_ms: 8000`), asserting `barCadenceLeads(nowMs) == true`. Because `a.isDropEdge` was never true, `takeHit` was blocked by `(!barCadenceLeads || a.isDropEdge)`.
2. **Asymmetric Color Flicker ("vedno barva 1, barva 2 samo za hip na beat in takoj nazaj"):**
   - Telemetry showed intervals of 112s to 173s on Color 1, with sudden `wd` (watchdog) or `blh` swaps to Color 2 immediately followed 139ms–241ms later by regular engine blocks (`'abs'`) or immediate flip back to Color 1 if $> 334$ ms.
   - *Root cause:* When an external/forced swap (`blh`, `wk`, `wd`, `tx`) committed, `BarCadence` was never notified. Its flywheel schedule `_nextMs` continued ticking toward its previously scheduled beat. If `_nextMs` arrived 350 ms later, `_barCadence.onFrame` committed a swap back to Color 1, leaving Color 2 on screen for only a fraction of a second while Color 1 lasted for bars.

## Proposed Changes

### 1. `lib/audio/bar_cadence.dart`
- Add `noteExternalSwap(double nowMs, {double? bpm})`:
  - When an external swap commits outside `BarCadence`'s own onFrame edge, pushes `_nextMs` forward so that the next scheduled beat cannot occur earlier than `nowMs + 0.85 * period - leadMs`.
  - Resets `_count = 0` to align subsequent swaps with the stride, guaranteeing 50/50 display duration symmetry and eliminating sub-beat bounce back.

### 2. `lib/audio/audio_analyzer.dart`
- Compute `dropSubBass` using low-band fusion (`bands[0] + bands[1]` or 60–250 Hz kick energy) gated by `drop_band_combo` (or `drop_rec_enabled`).
- Feed `dropSubBass` to `_sectionDetector.process` and `_dropRecovery.process`.
- Wire `dropRes.triggered` into `isDropEdge`:
  `final isDrop = _sectionDetector.consumeDropEdge() || dropRes.triggered;`

### 3. `lib/features/visualizer/visualizer_effects.dart`
- In `_commitUnifiedSwap`:
  - When `path != 'bl'`, notify `_barCadence.noteExternalSwap(nowMs.toDouble(), bpm: a.bpm)`.
- In `takeHit` / pre-drop resume:
  - If a breakdown/calm gap was observed ($\ge 1000$ ms) followed by an onset surge, allow `takeHit` to commit and snap phase.

### 4. `lib/core/dsp_params.dart`
- Register `drop_band_combo` (default 0.0, range 0.0..1.0, recommended 1.0).
- Register `bl_symmetry_guard` (default 0.0, range 0.0..1.0, recommended 1.0).

### 5. Verification & Review
- Offline unit tests in `test/audio/bar_cadence_test.dart` verifying `noteExternalSwap` prevents sub-beat bounce-back.
- Unit tests in `test/audio/drop_recovery_test.dart` and `test/audio/musical_section_test.dart` verifying low-band drop detection.
- `flutter analyze --no-pub` (zero issues, 0 errors, 0 warnings, 0 infos).
- `flutter test` (full suite: 2350+ tests passing).
- `python .claude/hooks/verify.py` (PASS on analyze + all 5 owning targets).
- Adversarial review fixes:
  - `lib/audio/audio_analyzer.dart`: Removed `_dropBandCombo = false;` from `reset()` so remote configuration persists across audio session interruptions.
  - `docs/DSP_CONFIG.md`: Added documentation for `drop_band_combo` and `bl_symmetry_guard`.
- Eval gate:
  - `python tools/eval/eval.py --tracks synth_drop_edm_128` (score 71.90, deterministic=True).

### 6. Field-Test Follow-up: Host/Follower Silence Deadlock & `HeardGate.gapBeforeMs`
- **Root cause of device freeze (`eval/wonder_probe.jsonl`, `eval/wonder2.jsonl`):**
  1. `SetupScreen.initState` unconditionally launches `VisualizerScreen(role: VisualizerRole.host)`. Because `_gridSyncEnabled` defaulted to `true` in `visualizer_screen.dart` (and `grid_sync_enabled` was omitted from `dsp_config` row 10), `_gridActiveHost` set `eff.followerMode = true` as soon as `BeatClock` left `searching`, completely bypassing `BarCadence` (`if (followerMode) return;` at line 2828 of `visualizer_effects.dart`).
  2. When a session started in a quiet room before lock, `AcousticEvidence.update()` set `eff._evidence.isSilent = true`. Once music started and `BeatClock` left `searching`, `eff.followerMode` became `true` on that frame, causing `SwapEffect.onAnalyzedAudio` to return at line 2828 *before* `_evidence.update()` at line 3018. This permanently froze `eff.isSilent` at `true`, blocking both `_handleHostGridTick` and `applyHostSwap` for the entire song.
  3. On `HeardGate`, `onFrame` at line 2775 zeroed `quietMs(nowMs)` on any frame with `_heardOnset == true`, making `_heard.quietMs(nowMs) >= 1000.0` at line 3032 unreachable on onset frames; fixed by exposing `HeardGate.gapBeforeMs` and checking `_heardOnset && _heard.gapBeforeMs >= 1000.0`.
- **Fixes:**
  - `lib/features/visualizer/visualizer_effects.dart`: Update `_rmsGate` and `_evidence.update(a, nowMs, dtMsFollower)` before `if (followerMode) return;` so `eff.isSilent` never deadlocks in follower mode; check `_heardOnset && _heard.gapBeforeMs >= 1000.0` for `isBreakPause`.
  - `lib/audio/heard_gate.dart`: Expose `gapBeforeMs` getter.
  - `lib/features/visualizer/visualizer_screen.dart`: Default `_gridSyncEnabled = false` so host/solo sessions always run `BarCadence` unless `grid_sync_enabled >= 0.5` is set via remote config.

### 7. Field-Test Round 2 (`eval/wonder3.jsonl`): Post-Calm / Drop Resume & Stride 1/2 Stability
- **Findings from `eval/wonder3.jsonl` (622.7s session, 350 swaps `{'bl': 330, 'blh': 15, 'wd': 5}`):**
  1. **`stride = 4` and mid-song stride jumps:** `probe_on` had `calm_enabled=1` (`PulseState`), which remained `calm = true` 92% of the time on phone mic input, forcing `BarCadence._stride = 4` (305/330 swaps) and blocking 22 startup/post-calm swaps (`blk: calm`). Disabling `calm_enabled` (`calm_enabled=0`, matching production `dsp_config` row 10) and combining `stridePerSong` with `strideCap` in `BarCadence._tempoWant` ensures `stride` is only `1` or `2` and stays locked until the tempo actually changes (`_reseed(bpm)` via `bl_jump_pct` or `_snapBeats`).
  2. **Main-beat alignment after external swap (`blh` / `wk`):** When an external swap fired on Main Beat 0 before `BarCadence` had initialized `_stride` (`_stride == 0`), the next `BarCadence` tick 1 beat later (the in-between off-beat of a double-time song) saw `restart = true` and set `_count = 0`, swapping on the off-beat and skipping every main beat when `_stride == 2`. Fixed via `_externalAnchor` in `BarCadence`: when `symmetryGuard && _externalAnchor` is true on `restart`, `_onBeat` sets `_count = 1` (1 beat after the external swap), so `_stride == 2` skips the off-beat and swaps on Main Beat 2 (`2 % 2 == 0`).
  3. **Slow post-calm / drop resume (`618.83s` kick waited 3.08s until `621.91s`):**
     - `a.raw.nativeIsBeat` is the free-running native PLL phase wrap that ticks every ~450 ms even in complete silence. Feeding `nbEdge` into `_heardOnset` without checking `!silentFrame` and `(a.raw.nativeOsf ?? a.gatedOsf) >= 0.30` reset `HeardGate._lastOnsetMs` every ~450 ms during silence, keeping `HeardGate.gapBeforeMs` at ~200 ms.
     - Early return at `!rmsGateOpen` (`visualizer_effects.dart:2901`) prevented `_evidence.update` from running during silence, freezing `_evidence.isSilent = false` and `_wasSilent = false` across 12s of silence.
     - Added `_lastKickOnsetMs` (`kickGapMs >= 1500.0` + 4-beat swap drought) so drumless vocal/guitar breakdowns before a drop also trigger `isBreakPause` on the first kick of the drop.
     - In `audio_analyzer.dart`, passed `max(features.rms, agResult.normalizedEnv)` to `_dropRecovery.process` when `_dropBandCombo` is enabled instead of raw `features.rms` (`0.02–0.10`).

### 8. Field-Test Round 3 (`eval/wonder4.jsonl`): Octave Transition & Drifting Tempo Reseed
- **Findings from `eval/wonder4.jsonl` (1464.9s / 24.4 min session, 2183 swaps, 50.7%/49.3% color symmetry, 0 ms post-silence startup latency):**
  1. **Trapped `stride = 2` at `120 BPM` (`27.3s – 331.7s`):** When `stridePerSong` overrode `strideCap`'s hysteresis band and `jumpPct > 0` suppressed `_offBeats` while `conf < jumpMinConf` (`0.55 < 0.75`), a tempo change from `172 BPM` to `120 BPM` during `drifting` glided `_anchorBpm` down without reseeding, keeping `stride = 2` for 5 minutes at `120 BPM`. Fixed by restoring `strideCap`'s hysteresis band `[capBpm - capBand, capBpm]` in `_tempoWant` and counting `_offBeats` when `symmetryGuard && !_jumpOk && (bpm / _anchorBpm - 1).abs() > _snapFrac`.
  2. **Harmonic `148.8 BPM` excursions during `120 BPM` tracks (`558s – 576s`, `728s – 776s`):** Raised `bl_stride_cap_bpm = 155`, `bl_stride_cap_band = 15`, and `bl_jump_beats = 6.0` in `probe_on` so `148.8 BPM` stays in the `[140, 155]` hysteresis deadband and never flips `stride = 1 -> 2` mid-song.
  3. **Octave flips (`89.4 BPM` stride 1 ↔ `174.0 BPM` stride 2):** Added seamless `1x <-> 2x` octave transition in `BarCadence._onBeat` when `symmetryGuard && strideCap` are active, preserving the visual swap period (`stride * beatMs`) and phase across `2x` and `0.5x` detector flips without a 1.5-beat reseed hitch.
- **Version bump:** Bumped `pubspec.yaml` to `1.6.9+121` for clean telemetry separation in the web app.

### 9. Field-Test Follow-up: Enforce 1-Beat Cadence & Stride Cap Tuning
- **Fleet Diagnostic Analysis (`v1.6.9+119` Cohort, 6 sessions, 2.7h):**
  - High BPM jump count on SM-G780G (83% of sessions) due to octave harmonics (80 <-> 160 BPM).
  - Telemetry and user report showed cadence falling back to stride 4 or stride 2 under certain ambient conditions (`calm_enabled`, `OnsetDensityCadence`, or `cm_target_ms: 1100`).
- **Remediation Plan:**
  - Enforce `strideCap` (`bl_stride_cap: 1.0`, `bl_stride_cap_bpm: 170.0`) so the visualizer commits to stride 1 on every primary musical beat across typical song tempos (< 170 BPM).
  - Keep `calm_enabled: 0.0` to eliminate forced 4-beat stride stalls (`calmStride = 4`) during low-energy passages.
  - Disable density-driven stride inflation (`se_density_cadence: 0.0`) and disable wall-clock metronome divisions (`cm_stride_two: 1.0`, `cm_target_ms: 0.0`).
  - Bumped version to `1.6.9+121` for fresh fleet tracking cohort.

### 10. Fleet Diagnostic Follow-up: Silence & Octave False BPM Jump Guards
- **Findings from Fleet Telemetry (`v1.6.9+121` Cohort, 3 sessions, 54 min):**
  - Lock ratio (98–99%), 0 freeze escapes, 0% frame drops, and 6450+ swaps proved visual pipeline stability.
  - Subsystem marked FAILING due to 16–23 `bpm_jump` findings per session.
  - Root cause: `SessionReport` scanner checked raw snapshot BPM deltas unconditionally, triggering false `high`/`mid` alarms during silence (`silent_pct > 0.50`), acoustic pauses (`rms_db < -35`), and natural harmonic octave transitions (75 ↔ 150 BPM).
  - Similarly, `visualizer_screen.dart` logged `bpm_jump` on every frame unconditionally.
- **Fixes:**
  - `lib/core/session_report.dart`: Suppress `bpm_jump` findings when either adjacent snapshot is in silence (`silent_pct > 0.50`) or acoustic pause (`rms_db < -35.0`). Classify harmonic octave transitions (2x or 0.5x ratio) as `sev: 'low'` with cause `'BPM octave transition (1x ↔ 2x)'` so they do not fault the subsystem.
  - `lib/features/visualizer/visualizer_screen.dart`: Guard frame-level `_sessionEventLogger.logBpmJump` with `!_isSilent && analyzed.bpmConfidence >= 0.60`.
  - `test/core/session_report_test.dart`: Added unit test coverage for silent windows, acoustic pauses, and octave shifts. All 22 tests pass.
  - `C:\Crowd\webapp\lib\fleetReport.ts`: Added support for `d.from` and `d.to` formatting (`120 → 155 BPM`). All 108 vitest tests pass.

### 11. Quiet Audio Fire Lead Compensation & Lead Floor Uncap
- **Findings from Field Test (`v1.6.9+122` Cohort, Session `f64bb635`, 1197s / 20 min):**
  - Score jumped to 85–92, lock ratio 91.4–96.4% EXCELLENT, 0 freeze escapes, 1923 swaps, 0.0% frame drops.
  - User reported: when music gets quiet, visual color swaps lag behind the beat ("zamuja na zamike ko je bolj potiho").
  - Root cause: Shallow rising slopes of low-RMS acoustic onsets crossed detection threshold late, resulting in `goff` measuring -80ms to -109ms. `AdaptiveFireLead` interpreted this as early grid and reduced `lead` from 109ms down to 60.5ms (the hard clamp in `visualizer_effects.dart: aflMinLead.clamp(-80.0, 60.0)`). This cut 48.5ms of lead anticipation right when shallow onsets needed more anticipation, making swaps fire perceptibly late.
- **Fixes:**
  - `lib/core/dsp_params.dart`: Raised `afl_min_lead_ms` max from 60.0 to 120.0 (defaultValue: -80.0, range -80.0..120.0). Registered `afl_quiet_boost` (default 1.0, 0..1), `afl_quiet_boost_ms` (default 25.0, 0..60.0), `afl_quiet_rms_thresh` (default 0.18, 0.05..0.40).
  - `lib/features/visualizer/visualizer_effects.dart`: Raised `afl_min_lead_ms` clamp ceiling to 120.0. Added dynamic quiet lead boost in `sharedFireLeadMs`: scales up to +`_quietLeadBoostMs` when `_lastAudioRms < _quietRmsThresh`. Tracked `_lastAudioRms = a.raw.rms` per frame.
  - `test/features/visualizer/quiet_lead_boost_test.dart`: Added unit tests verifying dynamic quiet scaling, unscaled loud audio, and kill-switch behavior. All tests pass.

### 12. Long-Session Lifecycle & Duration Persistence Fix
- **Findings from 4-Hour Acoustic Session (`d7bf3182`, 14400s):**
  - Lock ratio 97.7%, 21,226 swaps, 0 freezes, 0 watchdog escapes, 0.02% dropped frames, and perceived A2V latency plummeted from ~125ms to 20.7ms (proving the quiet lead fix).
  - Telemetry issue: `app_sessions.duration_s` and `ended_at` were `null` because the final `updateAppSession` and mid-session `patchAppSessionProgress` bundled the core metadata with the cumulative `events` list (which grew to 5,000 items / several megabytes). The resulting massive JSON payload caused HTTP timeouts or PostgREST errors, preventing `duration_s` from ever landing.
- **Fixes:**
  - `lib/core/supabase_service.dart`:
    - Decoupled `corePayload` (`ended_at`, `duration_s`, `peak_members`, `venue_profile`, `report`, `frame_p95_ms`) from `events`. Core session finalization executes first in a guaranteed lightweight call (<10 KB).
    - Added `capEvents` helper to downsample long event logs (preserving the head 200 items for session start/calibration and tail items for latest anomalies/session end) so events never exceed 1,200 items (<250 KB).
    - In `patchAppSessionProgress`, separated progress heartbeat (`duration_s`, `report`) from events checkpoint, capping mid-session events to 400.
  - `test/core/supabase_service_events_test.dart`: Added unit tests for `capEvents` (bounds checking, downsampling preservation, empty lists). All tests pass.
  - Bumped version to `1.6.9+124`.

### 13. Same-Beat Double Flip Prevention & Musical Stride 2 Cadence (1.6.9+125)
- **Findings from Live Acoustic & Instrumental Testing (Sessions `36357ada`, `4e50dc69`, `a5bea59b`):**
  - User feedback:
    1. Screen was swapping too fast and hyperactive (88–104 swaps/min, `gap_p50 = 501 ms` = a swap every half second).
    2. Slower music (<120 BPM) was paradoxically swapping faster than fast music (>140 BPM).
    3. The screen sometimes flipped twice on the exact same instrument beat ("za isti beat instrumenta dvakrat obrne").
  - Root cause analysis:
    1. In `VisualizerEffects.applyRemoteConfig`, `_barCadence.strideCap` was forced to `true` by default when `bl_stride_cap` was omitted. With `capBpm = 170`, every tempo under 170 BPM was forced to Stride 1 (swapping on every single beat, 100–120 swaps/min).
    2. In `_commitUnifiedSwap`, both `blh` (onset hit) and `bl` (BarCadence grid edge) passed `forced: true`. This completely bypassed `_visualRefractoryBlocks`, leaving only the 334 ms photosensitivity floor (`_absoluteFloorBlocks`). At 80–120 BPM (where 1 beat is 500–750 ms), an onset hit at t=0 followed by a flywheel edge at t=350 ms both committed, flipping the screen twice within 350 ms on the exact same note.
    3. `_barCadence.symmetryGuard` was false by default, so `noteExternalSwap` never pushed the flywheel's next crossing forward.
- **Fixes:**
  - `lib/features/visualizer/visualizer_effects.dart`:
    - In `_commitUnifiedSwap`: Added beat-relative refractory floor `minColorGap = max(_absoluteMinSwapGapMs, beatPeriodMs * 0.70)` when `symmetryGuard` is active. Blocks any collision closer than 70% of a beat, eliminating the double-flip on the same beat.
    - In `applyRemoteConfig`: Enabled `symmetryGuard = true` by default (controllable via `bl_symmetry_guard`). Default `strideCap = false` (controllable via `bl_stride_cap`). Set default `slowBpm = 85.0` and `fastBpm = 105.0` so typical tempos (100–160 BPM) use Stride 2 (every second beat, ~50–60 swaps/min, 1.0–1.2s per color), creating a calm, musical, and non-distracting visual show.
  - `test/features/visualizer/swap_stride_cap_test.dart`: Updated baseline tests and added unit test verifying double-flip suppression within 70% beat interval. All 12 tests pass.
  - Bumped version to `1.6.9+125`.

