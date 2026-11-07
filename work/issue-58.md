# Issue 58: Rhythmic Pillar Cadence (Stride 2) & Telemetry Octave Loop Elimination

## 1. Problem Description
User field testing on build 1.7.0+138 reported:
1. Swapping in "empty air" where there is no major beat or reason to change color ("sevedno se kdaj v prazno zamenja kjer ni vecjega beata oz nekaj da bi spremenil").
2. The internal webapp showed:
   `Event cap (5000) reached at 15:43 — events after this point were dropped; spans and rates are truncated.`

## 2. Root Cause Analysis
1. **Octave Ping-Pong Telemetry Flood (Root Cause of Event Cap 5000):**
   - Telemetry audit of session `82263b88-9ce8-4cfb-8a95-478b1c724fdd` revealed that at t=943382 ms (15:43), `analyzed.bpm` began oscillating between `80.0` and `157.5` on **every single frame** (every 20 ms / 50 Hz).
   - `BankVeto.onFrame` was active (`bank_veto: 1.0` in live config). When published BPM was 157.5 and native bank was 80.0, `BankVeto` vetoed it to 80.0. On the next frame, the primary estimator published 157.5 again, creating an infinite 50 Hz ping-pong loop.
   - Every single frame emitted `bpm_jump` and `bank_veto` without rate-limiting, flooding ~50-100 events per second until `SessionEventLogger._maxEvents` (5000) was hit.
   - This 50 Hz BPM oscillation violently warped `BarCadence`'s flywheel back and forth between a 750 ms period and a 380 ms period, causing false, unmusical visual swaps.
2. **Cadence Defaulting to Stride 1 (Root Cause of Swapping "v prazno"):**
   - In Supabase config row 10, `bl_prefer_stride_2` was absent/0.
   - For typical tempos (e.g. 126 BPM), `BarCadence` picked `stride = 1` (every single beat), swapping color on beat 1, beat 2, beat 3, beat 4.
   - On beats 2 and 4 (which are unaccented in-between beats in pop/dance music without a downbeat kick or snare), swapping felt like changing into "empty air".

## 3. Changes Applied
1. **Live Remote Config (`dsp_config` row 10 & `tools/eval/config/1.7.0.json`):**
   - `bank_veto: 0.0`: permanently disabled the experimental BankVeto module, eliminating the 50 Hz ping-pong oscillation.
   - `bl_prefer_stride_2: 1.0`: enabled stride-2 cadence across standard music tempos (>= 75 BPM). Swaps now lock to beats 1 and 3 (the rhythmic pillars), eliminating swaps on weak in-between beats.
2. **Visualizer Screen (`visualizer_screen.dart`):**
   - Added 2-second rate-limiting on `bank_veto` and `bpm_jump` logging (`_lastBankVetoLogMs` and `_lastBpmJumpLogMs`), preventing high-frequency event spam even under worst-case audio inputs.

## 4. Verification
- `flutter analyze --no-pub`: 0 issues found (ran in 14.4s).
- `flutter test test/features/visualizer/swap_stride_cap_test.dart test/core/session_event_logger_test.dart`: All 48 tests passed.
- Built release APK `1.7.0+139` via `scripts/build_apk.sh` and deployed to connected device `SM-G780G`.
