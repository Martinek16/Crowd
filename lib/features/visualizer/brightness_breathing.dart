import 'dart:math' as math;

import '../../core/dsp_params.dart';

/// Pure Dart module for dynamic breathing screen brightness (Issue 59).
///
/// Models psychoacoustic contrast:
/// - Screen brightness resets to [_swapBaseBrightness] on each color swap,
///   derived from current music energy and tempo.
/// - During a color hold between swaps, brightness smoothly breathes downward
///   (decays exponentially with time constant [tauMs]) towards [decayFloor].
/// - Fast tempos (short holds) experience minimal decay, maintaining high brightness.
/// - Slow tempos / quiet passages (long holds) decay deeper, producing dramatic
///   dynamic contrast when the next beat triggers a color swap.
/// - The brightness jump on color swap is imperceptible as a flicker due to
///   saccadic and chromatic masking across the palette swap seam.
class BrightnessBreathing {
  /// Remote flag `brt_decay_enabled` (default false / dark-launched).
  bool enabled = false;

  /// Time constant for hold decay in ms (`brt_decay_tau_ms`, clamped 800..8000).
  double tauMs = 2500.0;

  /// Maximum decay depth as fraction of available span (`brt_decay_depth`, clamped 0.05..0.60).
  double depth = 0.30;

  /// Grace period in ms before hold decay initiates (`brt_decay_delay_ms`, clamped 0..1000).
  double holdDelayMs = 250.0;

  double _swapBaseBrightness = 0.5;
  double _lastSwapMs = -1.0;

  double get swapBaseBrightness => _swapBaseBrightness;
  double get lastSwapMs => _lastSwapMs;

  /// Called upon committing a new visual color swap.
  void onColorSwap({
    required double nowMs,
    required double bpm,
    required double energy,
    required double floor,
    required double ceiling,
    bool isBoosting = false,
  }) {
    final bpmFactor = bpm > 0 ? ((bpm - 70.0) / 70.0).clamp(0.0, 1.0) : 0.5;
    final energyFactor = energy.clamp(0.0, 1.0);
    final swapLvl = (0.5 * energyFactor + 0.5 * bpmFactor).clamp(0.0, 1.0);
    _swapBaseBrightness = floor + swapLvl * (ceiling - floor);
    if (isBoosting) {
      _swapBaseBrightness = ceiling;
    }
    _lastSwapMs = nowMs;
  }

  /// Calculates current target brightness at [nowMs].
  double targetBrightness({
    required double nowMs,
    required double floor,
    required double ceiling,
  }) {
    if (!enabled || _lastSwapMs < 0) {
      return _swapBaseBrightness.clamp(floor, ceiling);
    }
    final holdMs = math.max(0.0, nowMs - _lastSwapMs);
    final decayFloor =
        floor + (1.0 - depth) * (_swapBaseBrightness - floor);
    final decayTime = math.max(0.0, holdMs - holdDelayMs);
    final decay = math.exp(-decayTime / tauMs);
    final target = decayFloor + (_swapBaseBrightness - decayFloor) * decay;
    return target.clamp(floor, ceiling);
  }

  void reset() {
    _swapBaseBrightness = 0.5;
    _lastSwapMs = -1.0;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    enabled = cfgBool(cfg, 'brt_decay_enabled') ?? enabled;
    final t = cfgDouble(cfg, 'brt_decay_tau_ms');
    if (t != null && t.isFinite) tauMs = t.clamp(800.0, 8000.0);
    final d = cfgDouble(cfg, 'brt_decay_depth');
    if (d != null && d.isFinite) depth = d.clamp(0.05, 0.60);
    final h = cfgDouble(cfg, 'brt_decay_delay_ms');
    if (h != null && h.isFinite) holdDelayMs = h.clamp(0.0, 1000.0);
  }
}
