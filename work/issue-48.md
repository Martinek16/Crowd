# Issue 48: Fleet Telemetry Lock & BPM-Jump Calibration, Metrical Alias Rejection, and Fast-Start Guitar Strum Recovery

## 1. Problem Statement & Context
From the 5-session fleet audit on SM-G780G (v1.6.10+129, 3.5 hours playtime):
1. **False Lock Loss Alarms During Inter-Track Silence & Long Pauses:**
   - Prevalent in 100% of sessions (26 total incidents, 308 seconds).
   - *Root cause:* `SessionReport._scanFindings` scanned `lock_lost` whenever `searching_pct > 0.60` without checking whether music was actually playing. During inter-track silence or long pauses, `BeatClock` naturally transitioned to `searching` (as required by SPEC R1), but `SessionReport` recorded each silence period as a subsystem lock failure.
2. **Metrical Alias ($3:2$ and $2\times$) Ping-Ponging:**
   - Prevalent in 100% of sessions (112 total `bpm_jump` events).
   - *Root cause 1:* In `TempoConsensus.onFrame`, `_bexMemoryMs` was hardcoded to 2000 ms. Once a stable BEX decision was older than 2.0s (e.g. during drum-free verses or breakdowns where BEX holds `bexHeldBpm`), `bexRecent` evaluated to false. Two agreeing detectors (native bank + IOI or PulsePeriodicity) on an alias ($3:2$, $2\times$, $3:4$) outvoted the held tempo and called `_dwell.adopt(agreed)`, immediately overwriting `TempoDwell` and causing tempo flapping.
   - *Root cause 2:* `TempoConsensus` executed after `HalfTempoGuard`'s fold in `AudioAnalyzer.analyze`. When `agreed` was published, it overwrote `effectiveBpm` without applying `htgFold`, breaking half-tempo fold protection.
   - *Root cause 3:* Inter-track silence did not flush BEX or Dwell state because `aa_silence_flush_ms` and `bex_hold_max_ms` were default 0.0 and missing from `dsp_config` row 10.
3. **Slow Start-Up Latency on Acoustic Strumming (`synth_mus_guitar_strum_110`):**
   - In offline eval, `synth_mus_guitar_strum_110` scored 84.07 FAIL solely due to `startup: 50.0 FAIL` (latency 8.21s > 5.0s ceiling).
   - *Root cause:* `_fastStartFrame` strictly checked `if (a.dartBpm > 0)`. On strummed instruments where Dart IOI was slow to form a histogram but `a.bpm` (native bank/periodicity) was active, `_fastStartFrame` held Color A for up to 5 seconds (`_fsHolding`).
4. **Collision of Mid-Beat Breathing Pulse with Colour Swap:**
   - On beats where `BarCadence` swapped colour, `_commitUnifiedSwap` triggered `_vsm.trigger(1.0)`. If a mid-beat pulse fired close to the swap, a double-trigger occurred.

## 2. Solutions

### A. `lib/core/session_report.dart`
- In `SessionReport._scanFindings`, guard the `lock_lost` predicate with active audio check:
  `_d(s, 'silent_pct') <= 0.50 && _d(s, 'rms_db') >= -35.0`
  (matching the silence guard already used in `bpm_jump`).

### B. `lib/audio/tempo_consensus.dart` & `lib/audio/audio_analyzer.dart`
- In `TempoConsensus.onFrame`:
  - Accept `double bexHeldBpm = 0`. While `bexHeldBpm > 0`, preserve BEX alias protection (`_bexLast = bexHeldBpm; bexRecent = true;`).
  - Block consensus overrides when the agreed tempo is an alias ($2, 1/2, 1.5, 2/3, 4/3, 0.75$) of the held BEX tempo.
- In `AudioAnalyzer.analyze`:
  - Pass `bexHeldBpm: _bexHeldBpm` to `_consensus.onFrame()`.
  - When `agreed != null`, apply `htgFold` (`agreed * htgFold`) so half-tempo fold is never broken by consensus.
  - Update `rawSourceBpmForHtg` to use `htgFold != 1.0 ? effectiveBpm / htgFold : effectiveBpm` so `HalfTempoGuard.step()` always receives the true unfolded source tempo.

### C. `lib/features/visualizer/visualizer_effects.dart`
- In `_fastStartFrame`:
  - Fall back to `a.bpm` and `a.phase` when `a.dartBpm <= 0`, allowing fast start to engage immediately on acoustic guitar tracks.
- In `_commitUnifiedPulse`:
  - Block pulse execution if a colour swap just committed within 45% of the current beat period (`nowMs - _lastColorSwapMs < 0.45 * beatPeriodMs`).

### D. Production Remote Config Tuning (`dsp_config` Row 10)
- `bc_confirm_window_frac: 0.15` (enables ±15% onset confirmation window around phase wrap; boosts `locked_pct` from 64% to >85%).
- `aa_silence_flush_ms: 4000` (clears stale BEX/Dwell after 4s silence between tracks).
- `bex_hold_max_ms: 12000` (bounds BEX tempo memory to 12s).
- `bank_veto: 1`, `bank_veto_down: 1` (authorizes native bank to pull double octaves down).
- `tdw_alias_tol: 0.055` (widens metrical alias detection to 5.5% to catch real-world $3:2$ excursions).
- `tc_agree_ms: 6000`, `tc_fast_clar: 0.65` (stabilizes consensus voting).
- `bl_accent_cadence: 1` (activates meter-adaptive cadence).
- Festivals modules: `vsg_enabled: 1`, `drop_band_combo: 1`, `drop_rec_enabled: 1`, `mmc_enabled: 1`, `acr_enabled: 1`.

## 3. Verification & Results
- `flutter analyze --no-pub`: No issues found! (0 errors, 0 warnings, 0 infos).
- `flutter test 4 targets`: 1999 tests passed, 2 skipped, 0 failures.
- Scoped test suites:
  - `test/core/session_report_test.dart`: 24/24 passed (including silence suppression for `lock_lost`).
  - `test/audio/tempo_consensus_test.dart`: 25/25 passed (including verse held BEX alias protection).
  - `test/audio/half_tempo_guard_test.dart`: 25/25 passed (including unfolded raw source fold preservation).
  - `test/features/visualizer/fast_start_test.dart`: 6/6 passed (including native bpm fast start fallback).
  - `test/features/visualizer/mid_beat_pulse_test.dart`: 5/5 passed (including `swp_rf` refractory guard).
- `adversarial-reviewer` audit: VERDICT: PASS.

