# Issue 65: Commercial Readiness Recovery (1.7.0+130..1.7.1+145 Audit Fixes & Self-Diagnosing Session Report)

## Context & Problem
A comprehensive audit of versions `1.7.0+130` (`a6abf21`) through `1.7.1+145` (`3392506`, Issues 50–64) and live `dsp_config` row 10 (`tools/eval/config/1.7.1.json`) revealed that back-and-forth config rollbacks (specifically Issue 56 `+137` resetting row 10 to `+130` and Issue 61 `+143`/`+144` reverting code while keeping dependent config flags enabled) left the production state failing 61/65 corpus tracks (`TOTAL 66.11, FAIL 61/65`):

1. **NO PULSE / Calm Inversion (`visualizer_effects.dart`, `1.7.1.json`):**
   - `calm_enabled: 0.0` with `calm_energy_thresh: 0.35` left `_pulseState.calm` permanently `false`. Mid-energy drumless passages never entered NO PULSE, while quiet passages (`_isCalmEnergy == true`) evaluated `pulseHolds = _pulseState.calm && !_density.rateEnabled` as `false` in `_calmBlocks`, allowing forced watchdog (`wd`) and textural max-hold (`txm`) swaps to fire during NO PULSE (violating SPEC R1 and CLAUDE.md Rule 7).
2. **Brightness Breathing Override (`visualizer_screen.dart`, `1.7.1.json`):**
   - `brt_decay_enabled: 1.0` short-circuited `_brtEnv` (`brt_env: 1.0`), stepping brightness unsmoothed on every colour swap and freezing flat in NO PULSE (violating SPEC R1, R3, R6).
3. **Stride & Refractory Contradictions (`bar_cadence.dart`, `visualizer_effects.dart`, `1.7.1.json`):**
   - `bl_accent_cadence: 1.0` allowed `BarCadence._tempoWant` to select `stride = 3` or `6` (violating SPEC R1: stride is `{1, 2, 4}`, never `3`).
   - `bl_prefer_stride_2: 1.0` prevented `OnsetDensityCadence` (`se_density_cadence: 1.0`) from ever selecting `stride = 1` above 75 BPM.
   - `_commitUnifiedSwap` applied `1.35 * beatPeriodMs` refractory (`b_gap`) even to `a.isDropEdge` and `fast_start` (`fs`), swallowing drop hits and startup beats.
4. **Tempo Dwell & BEX Hold Mismatch (`tempo_dwell.dart`, `1.7.1.json`):**
   - After `+143` reverted `+141`, `TempoDwell` never promoted `_committedEarned = true` during steady tracking, leaving the first song unprotected against alias jumps when `tdw_earned_only: 1.0`, while `aa_dwell_bypass_conf: 0.95` (unreachable) + `bex_hold_max_ms: 20000.0` stalled real track transitions for 8.5–26 s (violating SPEC R5).
5. **Telemetry & Session Close Bugs (Issues 63–64):**
   - `_closeSession()` called `reportPre = SessionReport.compute(...)` without `sessionEvents: sessionEvents`, leaving `dropped_beats_pct` permanently `null` and `cadence_drop` tier-1 escalation dead.
   - `_closeSession()` called `ref.read(sharedPreferencesProvider)` after `await DeviceChecker.loadDeviceIdentity()`, risking an unhandled `StateError` when the widget unmounted during navigation pop.
   - `SupabaseService._protectedEvents` omitted `'beat_sample'`, and `SessionEventLogger.logSwapBlocked` bypassed its 100 ms throttle whenever block reasons alternated.
6. **Self-Diagnosing Human-Readable Session Report (`session_report.dart`):**
   - To eliminate reliance on manual/AI log inspection in commercial operation, `SessionReport` now computes human-readable traffic-light diagnostics (`checks`) across 5 core areas (Calm/No-Pulse, Rhythm/Cadence, Tempo Stability, Brightness Smoothness, Group/System Health) plus automatic configuration conflict detection (`config_warnings`).

## Solution
1. **DSP & Visualizer Fixes:**
   - `lib/features/visualizer/visualizer_effects.dart`: Include `_isCalmEnergy` in `pulseHolds` inside `_calmBlocks`; gate `b_gap` behind `_barLock && _barCadence.symmetryGuard` and restore `strideMult = 0.70` for stride 1 in `_commitUnifiedSwap`.
   - `lib/features/visualizer/visualizer_screen.dart`: Record screen brightness envelope (`BetaTelemetryService.onVisualBrightness(value)`) in `_writeBrightness` (and remove colour luminance mixing from `swap.drawGate`), and apply `eff.calmBrightnessScale` in `_updateAutoBrightness`.
2. **Session Lifecycle, Telemetry & Self-Diagnosis (`session_report.dart`, `visualizer_screen.dart`, `beta_telemetry_service.dart`, `session_event_logger.dart`, `supabase_service.dart`):**
   - Read `device_grade` before the first `await` in `_closeSession()` and pass `sessionEvents` and `remoteConfig` to `SessionReport.compute` in `_uploadPartialReport` and `_closeSession()`.
   - Protect `'beat_sample'` in `SupabaseService._protectedEvents` and enforce a strict 100 ms minimum time throttle across alternating reasons in `SessionEventLogger.logSwapBlocked`.
   - Derive `syncDegraded` in `BetaTelemetryService._anomalyReasons` from `_snapshots` and unflushed `sync_stale` samples.
   - Add human-readable `checks` (4 traffic-light cards) and `config_warnings` (`detectConfigConflicts`) to `SessionReport.compute`.
3. **Config Alignment (`tools/eval/config/1.7.1.json` & live `dsp_config` row 10):**
   - Restore SPEC-compliant parameters (`calm_enabled: 1`, `calm_hi: 0.6`, `calm_start: 1`, `calm_energy_thresh: 0.0`, `bl_op_warm: 1`, `bc_confirm_window_frac: 0.25`, `bc_confirm_drifting: 1`, `brt_decay_enabled: 0`, `vsg_enabled: 0`, `bl_accent_cadence: 0`, `bl_prefer_stride_2: 0`, `bl_symmetry_guard: 1`, `se_rms_gate_enabled: 1`, `aa_tempo_dwell_enabled: 1`, `tdw_alias_require_dwell: 0`, `bex_hold_max_ms: 4000`, `tc_agree_ms: 4000`, `tc_fast_clar: 0.5`, `se_fire_lead_ms: 40.0`, `afl_min_lead_ms: -80.0`, `afl_quiet_boost: 0`, `aa_dwell_bypass_conf: 0.78`, `htg_min_bpm: 140.0`, `htg_hold_ms: 3000.0`, `bank_veto: 1.0`, `sl_dyn: 1`, `bl_very_slow_bpm: 85`).
