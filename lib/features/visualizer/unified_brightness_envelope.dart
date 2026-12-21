import 'dart:math' as math;

import '../../audio/unified_musical_state.dart';
import '../../core/device/device_checker.dart';
import '../../core/dsp_params.dart';

/// Thermal guard tiers mapped from native `ThermalState`.
///
/// - L0/L1: Full OS brightness (1.0), rear LED enabled.
/// - L2 (`serious`): OS brightness capped to 0.82, rear LED disabled (screen
///   fallback for `Flash`).
/// - L3 (`critical`): OS brightness capped to 0.60, painted APL capped <= 0.35,
///   rear LED disabled.
enum ThermalGuardLevel {
  l0Nominal,
  l1Fair,
  l2Serious,
  l3Critical;

  static ThermalGuardLevel fromThermalState(ThermalState s) => switch (s) {
    ThermalState.nominal => ThermalGuardLevel.l0Nominal,
    ThermalState.fair => ThermalGuardLevel.l1Fair,
    ThermalState.serious => ThermalGuardLevel.l2Serious,
    ThermalState.critical => ThermalGuardLevel.l3Critical,
  };

  double get osBrightnessCap => switch (this) {
    ThermalGuardLevel.l0Nominal => 1.0,
    ThermalGuardLevel.l1Fair => 0.95,
    ThermalGuardLevel.l2Serious => 0.82,
    ThermalGuardLevel.l3Critical => 0.60,
  };

  /// Rear LED torch is cleanly disabled at L2+ (falls back to screen flash).
  bool get allowRearTorch =>
      this == ThermalGuardLevel.l0Nominal || this == ThermalGuardLevel.l1Fair;

  /// Average Picture Level (paint gain) ceiling at L3 critical thermal state.
  double get maxPaintGain =>
      this == ThermalGuardLevel.l3Critical ? 0.35 : 1.0;
}

/// Unified OLED PWM-safe brightness envelope (issue-145).
///
/// Runs at render frame rate (60/120 FPS) from [UnifiedMusicalState], applying
/// all musical brightness modulation in the paint/shader pass via Stevens'
/// Power Law (`V_sRGB = B_env^1.364`, `B_env in [0.14, 1.00]`) while keeping
/// OS hardware brightness locked high (subject only to [ThermalGuardLevel]).
///
/// Guardrails:
/// 1. When active (`ube_enabled = 1`), completely bypasses legacy
///    `MusicalConductor.brightnessEnv` and legacy 4000 ms decay — zero double
///    smoothing.
/// 2. Respects the user's `Brightness follows the music` toggle: when
///    `autoBrightnessEnabled == false`, outputs `B_env = 1.0` (`srgbGain = 1.0`,
///    capped only by `ThermalGuardLevel.maxPaintGain` at L3).
class UnifiedBrightnessEnvelope {
  bool _enabled = false;
  double _bEnv = 0.55;
  double _lastNowMs = -1.0;

  static const double minBrightness = 0.14;
  static const double maxBrightness = 1.00;
  static const double stevensExponent = 1.364;

  bool get enabled => _enabled;
  double get brightness => _bEnv;

  /// Linear sRGB paint gain (`V_sRGB = B_env^1.364`) ready for
  /// `VisualizerPainter.dimGain` (`ContentDim.modulateGrey`).
  double get srgbGain => stevensGain(_bEnv);

  static double stevensGain(double bEnv) =>
      math.pow(bEnv.clamp(minBrightness, maxBrightness), stevensExponent)
          .toDouble()
          .clamp(0.0, 1.0);

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'ube_enabled') ?? _enabled;
  }

  void reset({double initialBrightness = 0.55}) {
    _bEnv = initialBrightness.clamp(minBrightness, maxBrightness);
    _lastNowMs = -1.0;
  }

  /// Compute the target brightness and beat-scaled `(tauUpSec, tauDownSec)` for
  /// a given [UnifiedMusicalState]. Pure helper for testing & inspection.
  static ({double target, double tauUpSec, double tauDownSec}) profileFor(
    UnifiedMusicalState s,
  ) {
    final e = s.energy.clamp(0.0, 1.0);
    final t = s.tension.clamp(0.0, 1.0);
    final tMem = s.tensionMemory.clamp(0.0, 1.0);
    final tBeat = s.beatPeriodSec.clamp(0.30, 1.20);

    return switch (s.section) {
      UnifiedSection.silence => (
        target: 0.14,
        tauUpSec: 0.80,
        tauDownSec: 2.50,
      ),
      UnifiedSection.introCalm => (
        target: (0.22 + 0.30 * e).clamp(0.14, 1.0),
        tauUpSec: (1.2 * tBeat).clamp(0.45, 0.90),
        tauDownSec: (3.0 * tBeat).clamp(1.20, 2.40),
      ),
      UnifiedSection.groove => (
        target: (0.40 + 0.42 * e).clamp(0.14, 0.85),
        tauUpSec: (0.35 * tBeat).clamp(0.12, 0.24),
        tauDownSec: (1.8 * tBeat).clamp(0.65, 1.20),
      ),
      UnifiedSection.buildup => (
        target: (0.45 + 0.30 * e + 0.10 * t).clamp(0.14, 0.90),
        tauUpSec: (0.40 * tBeat).clamp(0.14, 0.26),
        tauDownSec: (1.5 * tBeat).clamp(0.55, 1.00),
      ),
      UnifiedSection.preDropBreath => (
        target: (0.32 * (1.0 - 0.45 * tMem)).clamp(0.16, 0.32),
        tauUpSec: 0.15,
        tauDownSec: 0.22, // rapid 220 ms collective inhale
      ),
      UnifiedSection.drop => (
        target: (0.86 +
                0.14 * e +
                0.12 * math.exp(-s.timeSinceDropSec / (5.0 * tBeat)))
            .clamp(0.14, 1.0),
        tauUpSec: 0.025, // instant 25 ms impact spike
        tauDownSec: (1.5 * tBeat).clamp(0.50, 0.90),
      ),
      UnifiedSection.outro => (
        target: (0.14 + 0.48 * e).clamp(0.14, 1.0),
        tauUpSec: 0.50,
        tauDownSec: (4.5 * tBeat).clamp(1.80, 3.00),
      ),
    };
  }

  /// Advance the brightness envelope by `dtSec` (at 60/120 FPS) and return the
  /// Stevens-mapped sRGB paint gain (`[0, 1]`).
  double step({
    required UnifiedMusicalState state,
    required double dtSec,
    required bool autoBrightnessEnabled,
    ThermalGuardLevel thermal = ThermalGuardLevel.l0Nominal,
  }) {
    final dt = dtSec.isFinite ? dtSec.clamp(0.0, 0.25) : 0.01667;

    // Guardrail #2: respect user's "Brightness follows the music" toggle.
    if (!autoBrightnessEnabled) {
      _bEnv = maxBrightness;
      return math.min(1.0, thermal.maxPaintGain);
    }

    final p = profileFor(state);
    final tau = p.target >= _bEnv ? p.tauUpSec : p.tauDownSec;
    final alpha = tau <= 1e-6 ? 1.0 : 1.0 - math.exp(-dt / tau);
    _bEnv = (_bEnv + alpha * (p.target - _bEnv))
        .clamp(minBrightness, maxBrightness);

    return math.min(stevensGain(_bEnv), thermal.maxPaintGain);
  }

  /// Convenience step using monotonic millisecond timestamps.
  double stepAt({
    required UnifiedMusicalState state,
    required double nowMs,
    required bool autoBrightnessEnabled,
    ThermalGuardLevel thermal = ThermalGuardLevel.l0Nominal,
  }) {
    if (!nowMs.isFinite) return math.min(srgbGain, thermal.maxPaintGain);
    final dtSec = (_lastNowMs < 0.0 || nowMs < _lastNowMs)
        ? 0.01667
        : ((nowMs - _lastNowMs) / 1000.0).clamp(0.0, 0.25);
    _lastNowMs = nowMs;
    return step(
      state: state,
      dtSec: dtSec,
      autoBrightnessEnabled: autoBrightnessEnabled,
      thermal: thermal,
    );
  }
}
