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

  /// Compute the continuous, cliff-free target brightness, organic time
  /// constants, and per-second slew-rate caps for a given [UnifiedMusicalState].
  ///
  /// Design (field feedback v180): brightness must breathe invisibly with the
  /// music — zero jarring section-boundary jumps or 25 ms strobe steps.
  static ({
    double target,
    double tauUpSec,
    double tauDownSec,
    double maxSlewUpPerSec,
    double maxSlewDownPerSec,
  }) profileFor(UnifiedMusicalState s) {
    final e = s.energy.clamp(0.0, 1.0);
    final r = s.pulseConfidence.clamp(0.0, 1.0);
    final t = s.tension.clamp(0.0, 1.0);
    final tMem = s.tensionMemory.clamp(0.0, 1.0);
    final tBeat = s.beatPeriodSec.clamp(0.30, 1.20);

    // Continuous cliff-free musical base across introCalm / groove / buildup:
    // no sudden step when pulseConfidence crosses the rhythmic threshold.
    final continuousBase = (0.22 + 0.46 * e + 0.14 * r).clamp(0.18, 0.84);

    return switch (s.section) {
      UnifiedSection.silence => (
        target: 0.16,
        tauUpSec: 1.50,
        tauDownSec: 3.50,
        maxSlewUpPerSec: 0.16,
        maxSlewDownPerSec: 0.12,
      ),
      UnifiedSection.introCalm => (
        target: continuousBase,
        tauUpSec: (3.0 * tBeat).clamp(1.20, 2.20),
        tauDownSec: (6.0 * tBeat).clamp(2.60, 4.20),
        maxSlewUpPerSec: 0.16,
        maxSlewDownPerSec: 0.12,
      ),
      UnifiedSection.groove => (
        target: continuousBase,
        tauUpSec: (2.4 * tBeat).clamp(1.00, 1.80),
        tauDownSec: (5.0 * tBeat).clamp(2.20, 3.60),
        maxSlewUpPerSec: 0.18,
        maxSlewDownPerSec: 0.14,
      ),
      UnifiedSection.buildup => (
        target: (continuousBase + 0.08 * t).clamp(0.22, 0.88),
        tauUpSec: (2.0 * tBeat).clamp(0.90, 1.60),
        tauDownSec: (4.5 * tBeat).clamp(2.00, 3.20),
        maxSlewUpPerSec: 0.20,
        maxSlewDownPerSec: 0.14,
      ),
      UnifiedSection.preDropBreath => (
        // Smooth collective inhale (never a jarring snap).
        target: (0.36 * (1.0 - 0.35 * tMem)).clamp(0.20, 0.36),
        tauUpSec: 0.60,
        tauDownSec: 0.70,
        maxSlewUpPerSec: 0.30,
        maxSlewDownPerSec: 0.45,
      ),
      UnifiedSection.drop => (
        // Smooth, powerful lift on genuine drop (never a harsh 25 ms strobe).
        target: (0.86 +
                0.14 * e +
                0.10 * math.exp(-s.timeSinceDropSec / (6.0 * tBeat)))
            .clamp(0.20, 1.0),
        tauUpSec: 0.25,
        tauDownSec: (3.5 * tBeat).clamp(1.60, 2.80),
        maxSlewUpPerSec: 0.85,
        maxSlewDownPerSec: 0.18,
      ),
      UnifiedSection.outro => (
        target: (0.16 + 0.42 * e).clamp(0.16, 0.72),
        tauUpSec: 1.50,
        tauDownSec: (7.0 * tBeat).clamp(3.00, 4.80),
        maxSlewUpPerSec: 0.14,
        maxSlewDownPerSec: 0.10,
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
    final rising = p.target >= _bEnv;
    final tau = rising ? p.tauUpSec : p.tauDownSec;
    final alpha = tau <= 1e-6 ? 1.0 : 1.0 - math.exp(-dt / tau);
    final rawDelta = alpha * (p.target - _bEnv);
    final maxStep = (rising ? p.maxSlewUpPerSec : p.maxSlewDownPerSec) * dt;
    final clampedDelta = rawDelta.clamp(-maxStep, maxStep);
    _bEnv = (_bEnv + clampedDelta).clamp(minBrightness, maxBrightness);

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
