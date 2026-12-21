# Issue 145: Unified Musical Engine v180 (Phase 1 & Phase 2)

## Goal
Replace fragmented reactive v179 heuristics with a unified, tempo-adaptive causal MIR & lighting architecture across all 4 effects (`Basic`, `Pulse`, `Flow`, `Flash`), screen brightness, rear LED torch, and evaluation/scoring (`tools/eval/` + `C:\Crowd\webapp\lib\engine\`).

## Phase 1 Scope
1. `SingleMasterClock` (`lib/audio/single_master_clock.dart`): 2D Kalman `[\phi, \omega]` with OOSM BTL fusion, adaptive covariance inflation ($d^2 > 9$), gated DSP kick fusion ($|y_\phi| < 0.18$), modality-specific predictive fire lead (`screenPhase` / `torchPhase`), and 2-speed Huber-EMA latency calibration (+ Android/iOS HAL torch latency feed).
2. `UnifiedMusicalState` & `MusicalStateEngine` (`lib/audio/unified_musical_state.dart`): 7-state machine (`silence`, `introCalm`, `groove`, `buildup`, `preDropBreath`, `drop`, `outro`), 45 s P90 energy, asymmetric `tensionMemory`, single `pulseConfidence` hysteresis (0.45 / 0.30).
3. `UnifiedBrightnessEnvelope` (`lib/features/visualizer/unified_brightness_envelope.dart`): Stevens' Power Law ($B^{1.364}$) OLED PWM-safe paint/shader dimming at 60/120 FPS, beat-scaled smoothing, `220 ms` pre-drop inhale, `25 ms` drop impact, respecting user `autoBrightness` toggle and `ThermalGuard` L0–L3, bypassing legacy `MusicalConductor.brightnessEnv` and 4000 ms decay.
4. Unified 4-effect choreography, `Flash` drop polarity fix (10–15 % / OFF in `preDropBreath`, forced 100 % HIGH 180–280 ms on `drop`, 35–50 % steady lighter in `introCalm`, `ThermalGuard >= L2` LED disable), and global WCAG 2.2 `FlashLimiter` (`<= 2.8` opposite cycles/s, `>= 360 ms`, half-time stride `> 168 BPM`, covering opaque `Pulse` rings).
5. Upgraded scoring ($Q_{\text{total}}$ with $G_{\text{WCAG}}$, $M_{\text{beat}}$, $M_{\text{drop}}$, $M_{\text{build}}$, $M_{\text{calm}}$, $M_{\text{cohesion}}$) in `tools/eval/` (all 4 effects) and `C:\Crowd\webapp\lib\engine\quality.ts` + `rules.ts`.

## Phase 2 Scope (Pending Phase 1 Gate)
- Native 8× decimation harmonic branch (Android Kotlin + iOS Swift: 6 kHz, 1024-pt 10 Hz FFT, causal HRPS, HPCP, 6D Tonnetz HCDF, chroma entropy gate).
- Ballad / beatless HCDF transition rules, 6-feature `Outro` vs. `PreDropBreath` classifier + snare-roll/riser detector, online 4/8/16-bar `HypermeterTracker`, and Commercial Production Configuration sync.

## Kill Switches & Revert
- Phase 1 kill switches: `smc_enabled`, `ums_enabled`, `ube_enabled` (default OFF in Dart until commercial config audit, or enabled via `assets/dsp_config_default.json` / Supabase `dsp_config`).
- Revert: `git checkout main` or disable `smc_enabled=0, ums_enabled=0, ube_enabled=0`.
