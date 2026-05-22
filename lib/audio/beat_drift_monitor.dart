// Predicted-vs-actual beat drift monitor.
//
// The flywheel (BeatClock) keeps predicting beats even when the actual
// onsets stop matching its grid — that is its job during a vocal bridge or
// a brief mute. But when real audio resumes at a *different* tempo, the
// flywheel can keep firing on the old grid for several seconds before
// admitting it has lost lock. That delay is exactly the "responds for two
// claps then freezes" feel the user reported.
//
// This monitor compares each predicted beat-fire time to the actual time
// the PLL fired, EMAs the signed drift, and answers two questions:
//
//   • Is the flywheel slightly off and a phase nudge would help?
//     (small drift, accumulating in one direction)
//   • Has the flywheel clearly lost the groove and we should re-search?
//     (drift exceeds the lock-loss floor)
//
// Cost is O(1) per beat — one ring update, one EMA tick, one compare.
// There is no per-frame work; SwapEffect drops a single sample whenever a
// real PLL beat fires.
library;

class BeatDriftMonitor {
  static const int _ringSize = 4;

  // Per-beat signed drift (actual - predicted, milliseconds). Positive
  // means the real onset arrived *after* our prediction (flywheel too
  // fast); negative means it arrived early (flywheel too slow).
  final List<double> _drift = List<double>.filled(_ringSize, 0.0);
  int _count = 0;
  int _head = 0;
  double _ema = 0.0;
  // Smoothing: 0.45 favours the most recent two beats (which is what the
  // ear hears) without being so reactive that a single jittery PLL sample
  // re-locks the clock.
  static const double _emaAlpha = 0.45;

  // Tunables — millisecond thresholds that map to perceptual breakpoints.
  //
  //   • _nudgeThresholdMs: under ~25ms the eye treats the swap as on-beat.
  //     Above it, repeated swaps feel "lazy" or "ahead". A micro phase
  //     correction recovers without dropping the cadence.
  //   • _lockLossMs: above ~60ms the swap is on the wrong side of the
  //     beat — better to admit the lock is gone, drop cadence to full,
  //     and let the searching path rebuild from the next bar.
  double _nudgeThresholdMs = 25.0;
  double _lockLossMs       = 60.0;
  // Require at least this many beat samples before reporting drift —
  // otherwise the very first beat after a mute always reads as a "miss"
  // because there was no prior prediction to compare against.
  int _minSamples = 3;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _nudgeThresholdMs = (cfg['bdm_nudge_ms']     as num?)?.toDouble() ?? _nudgeThresholdMs;
    _lockLossMs       = (cfg['bdm_lock_loss_ms'] as num?)?.toDouble() ?? _lockLossMs;
    _minSamples       = (cfg['bdm_min_samples']  as num?)?.toInt()    ?? _minSamples;
    if (_lockLossMs <= _nudgeThresholdMs) {
      _lockLossMs = _nudgeThresholdMs + 20.0;
    }
  }

  /// Record a beat sample. Call once per actual PLL beat fire.
  ///
  /// [predictedMs] — the wall-clock time the previous frame predicted this
  ///   beat would arrive (i.e. previous frame's `nowMs + msToNextBeat`).
  /// [actualMs]    — the wall-clock time the PLL beat actually fired.
  void recordBeat({required int predictedMs, required int actualMs}) {
    if (predictedMs <= 0) return; // no prediction → nothing to compare
    final d = (actualMs - predictedMs).toDouble();
    final i = _head % _ringSize;
    _drift[i] = d;
    _head++;
    if (_count < _ringSize) _count++;
    // EMA over signed drift — sign carries which way the flywheel is
    // wrong, magnitude carries by how much. abs() is taken at query time.
    _ema = (_emaAlpha * d) + ((1.0 - _emaAlpha) * _ema);
  }

  /// Mean signed drift over the recent beats (ms).
  double get meanDriftMs {
    if (_count == 0) return 0.0;
    final n = _count < _ringSize ? _count : _ringSize;
    var sum = 0.0;
    for (var k = 0; k < n; k++) {
      sum += _drift[k];
    }
    return sum / n;
  }

  /// True when accumulated drift exceeds the perceptual nudge threshold —
  /// SwapEffect should ask BeatClock for a small phase correction. Stays
  /// false until enough samples are gathered to avoid false positives.
  bool get needsNudge {
    if (_count < _minSamples) return false;
    return _ema.abs() >= _nudgeThresholdMs && _ema.abs() < _lockLossMs;
  }

  /// True when drift has crossed the lock-loss floor — the flywheel grid
  /// no longer matches the audio. SwapEffect / BeatClock should drop to
  /// `searching` so the next bar rebuilds from real onsets.
  bool get lockLost {
    if (_count < _minSamples) return false;
    return _ema.abs() >= _lockLossMs;
  }

  /// Sign of the EMA drift: +1 (flywheel too fast — predict later),
  /// -1 (flywheel too slow — predict earlier), 0 (no data / on-beat).
  int get driftSign {
    if (_count < _minSamples) return 0;
    if (_ema.abs() < 1.0) return 0;
    return _ema > 0 ? 1 : -1;
  }

  void reset() {
    _count = 0;
    _head = 0;
    _ema = 0.0;
    for (var i = 0; i < _ringSize; i++) {
      _drift[i] = 0.0;
    }
  }
}
