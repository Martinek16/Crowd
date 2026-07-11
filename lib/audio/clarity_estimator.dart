import 'beat_clock.dart';

/// Derives a continuous [clarity] and [gridTrust] from existing per-frame
/// signals. EMA-only — no buffers, no allocations. Pure function of inputs
/// plus an internal time-since-lock accumulator (BeatClock has no lock-time
/// getter, so recency is tracked here).
class ClarityEstimator {
  ClarityEstimator({
    this.clarityAlpha = 0.08,
    this.gridDecayMs = 6000.0,
  });

  /// EMA smoothing factor for clarity, applied once per frame. Tuned for the
  /// ~22 ms (45 Hz) feature frame; clarity's time constant is frame-rate
  /// dependent (it does not scale by dtMs, unlike gridTrust). Larger = snappier.
  final double clarityAlpha;

  /// How long after losing a high-confidence lock gridTrust stays high before
  /// decaying to ~0. Mutable: set between frames from remote config
  /// (clar_grid_trust_decay_ms); not safe to mutate concurrently with update().
  double gridDecayMs;

  double _clarity = 0.0;
  double _gridTrust = 0.0;
  double _msSinceLock = double.infinity;

  double get clarity => _clarity;
  double get gridTrust => _gridTrust;

  /// [snr] is gatingMask (0..1) from audio_analyzer. [state] is the flywheel
  /// confidence. [dtMs] is the frame delta in milliseconds.
  void update({
    required double snr,
    required double bpmConfidence,
    required BeatConfidence state,
    required double dtMs,
  }) {
    // "High-confidence lock" — mirrors the high tier in visualizer_effects.dart
    // beatTrigger(): a strong PLL confidence (>0.52) counts as locked in ANY
    // flywheel state, OR a moderate confidence (>0.28) while flywheel-locked.
    final locked = (state == BeatConfidence.locked && bpmConfidence > 0.28) ||
        bpmConfidence > 0.52;
    if (locked) {
      _msSinceLock = 0.0;
    } else if (_msSinceLock.isFinite) {
      _msSinceLock += dtMs;
    }

    final decay = gridDecayMs <= 0 ? 1.0 : (_msSinceLock / gridDecayMs);
    _gridTrust = (1.0 - decay).clamp(0.0, 1.0);

    final instant = (snr.clamp(0.0, 1.0)) * (bpmConfidence.clamp(0.0, 1.0));
    _clarity += (instant - _clarity) * clarityAlpha;
    _clarity = _clarity.clamp(0.0, 1.0);
  }

  void reset() {
    _clarity = 0.0;
    _gridTrust = 0.0;
    _msSinceLock = double.infinity;
  }
}
