import 'dart:typed_data';

/// Short-term signal stability tracker for audio-reactive visual effects.
///
/// Maintains a sliding window (~2 seconds at 45 Hz = 90 frames) of BPM
/// readings and computes whether the audio is in **steady state** — i.e.,
/// the detected tempo has been consistent and confident for the past second
/// or more.
///
/// ## Why this matters
///
/// [SwapEffect] has two trigger paths:
///   1. PLL beat edge ([AnalyzedAudio.isBeat]) — fired once per beat cycle.
///   2. Heuristic pulses ([AnalyzedAudio.isPulse], kick detector) — fired
///      when onset energy spikes, regardless of phase.
///
/// During stable music the heuristic pulse path occasionally fires at
/// slightly different timings than the PLL beat edge (e.g. a snare at 0.3
/// phase). This causes colors to flip on a beat AND flip back on the snare,
/// so even though the music hasn't changed the colors appear random.
///
/// When [isInSteadyState] is true the effect can suppress the heuristic
/// pulse path entirely, leaving only the clean PLL beat edge. Result: colors
/// change exactly once per beat, consistently.
///
/// ## Algorithm
///
/// O(1) per frame — uses running sum + sum-of-squares (Welford-style) so
/// variance is always up to date without iterating the ring buffer.
class SignalMemory {
  /// Window length in frames (~2 s at 45 Hz; ~2.2 s at 40 Hz).
  static const int _kWindowFrames = 90;

  /// Minimum frames of data required before declaring steady state (~1 s).
  static const int _kMinFrames = 45;

  /// BPM variance threshold for "steady" — standard deviation < 3 BPM.
  /// 3² = 9.  Tighter than ±5 BPM to avoid marginal cases.
  double _kMaxVariance = 9.0;

  /// Minimum average BPM confidence for steady state.
  /// Lowered 0.30 → 0.22: real-device telemetry shows avg_conf 0.25–0.32 even
  /// when the clock is solidly locked. At 0.30, isInSteadyState was rarely true,
  /// leaving heuristic pulses (snare, hi-hat) permanently active and causing
  /// swaps at off-beat times during otherwise stable music.
  double _kMinConfMean = 0.22;

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _kMaxVariance = (cfg['sm_max_variance']  as num?)?.toDouble() ?? _kMaxVariance;
    _kMinConfMean = (cfg['sm_min_conf_mean'] as num?)?.toDouble() ?? _kMinConfMean;
  }

  final Float64List _bpmRing = Float64List(_kWindowFrames);
  final Float64List _confRing = Float64List(_kWindowFrames);

  int _head = 0;
  int _count = 0;

  // Running stats (O(1) per frame)
  double _bpmSum = 0.0;
  double _bpmSumSq = 0.0;
  double _confSum = 0.0;

  /// Record a new analysis frame.
  ///
  /// Frames with [bpm] ≤ 0 (BPM not yet detected) are skipped so the window
  /// only fills with frames that carry actual tempo information.
  void update(double bpm, double confidence) {
    if (bpm <= 0) return;

    // Subtract the slot we are about to overwrite when the ring is full.
    if (_count >= _kWindowFrames) {
      final old = _bpmRing[_head];
      final oldConf = _confRing[_head];
      _bpmSum -= old;
      _bpmSumSq -= old * old;
      _confSum -= oldConf;
    } else {
      _count++;
    }

    _bpmRing[_head] = bpm;
    _confRing[_head] = confidence;
    _bpmSum += bpm;
    _bpmSumSq += bpm * bpm;
    _confSum += confidence;
    _head = (_head + 1) % _kWindowFrames;
  }

  /// BPM population variance over the current window.
  double get _bpmVariance {
    if (_count < 2) return 9999.0;
    final n = _count.toDouble();
    final mean = _bpmSum / n;
    final v = (_bpmSumSq / n) - mean * mean;
    return v < 0 ? 0.0 : v; // guard against floating-point rounding
  }

  double get _confMean => _count > 0 ? _confSum / _count : 0.0;

  /// True when the signal has been stable for ~1+ seconds.
  ///
  /// Conditions (all must hold):
  /// - ≥ [_kMinFrames] frames of valid BPM data accumulated.
  /// - BPM variance < [_kMaxVariance] (std-dev < 3 BPM — tight tempo lock).
  /// - Average BPM confidence > [_kMinConfMean].
  ///
  /// Use this in [SwapEffect] to switch from multi-source heuristic
  /// triggering to strict PLL-beat-only triggering.
  bool get isInSteadyState {
    return _count >= _kMinFrames &&
        _bpmVariance < _kMaxVariance &&
        _confMean > _kMinConfMean;
  }

  /// Stability score 0–1 (1 = very stable). Useful for debug overlays.
  double get stabilityScore {
    if (_count < 10) return 0.0;
    final varScore = (1.0 - (_bpmVariance / 25.0)).clamp(0.0, 1.0);
    final confScore = (_confMean / 0.60).clamp(0.0, 1.0);
    return varScore * 0.7 + confScore * 0.3;
  }

  /// Clear all accumulated data (e.g. when the effect is reset or paused).
  void reset() {
    _head = 0;
    _count = 0;
    _bpmSum = 0.0;
    _bpmSumSq = 0.0;
    _confSum = 0.0;
    // Ring array slots need not be zeroed — stale values are overwritten
    // before they influence stats because _count tracks valid entries.
  }
}
