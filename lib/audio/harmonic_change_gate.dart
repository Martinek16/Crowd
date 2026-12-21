import 'dart:math' as math;

import '../core/dsp_params.dart';

/// Ballad / beatless harmonic transition gate driven by causal HCDF
/// (`harmonicFlux`) and Chroma Entropy (`chromaEntropy`) (issue-145, Phase 2).
///
/// Replaces `TexturalNovelty` as the primary calm-section trigger in
/// `introCalm`:
/// - Fires a soft color crossfade (`0.8-1.5 s`) ONLY when
///   `xi > max(0.28, mu + 1.8 * sigma)` (12 s rolling stats) AND
///   `chromaEntropy <= 0.88` (locks trigger during speech, applause, or noise).
/// - Hysteresis re-arms only after `xi` falls below `mu + 0.6 * sigma`.
/// - Beat-adaptive hold: `clamp(2 * T_beat, 1.2 s, 3.0 s)` when `R >= 0.30`,
///   or `2.2 s` when beatless.
class HarmonicChangeGate {
  bool _enabled = true;

  static const double minFluxFloor = 0.28;
  static const double fireSigmaK = 1.8;
  static const double rearmSigmaK = 0.6;
  static const double speechEntropyLock = 0.88;

  // 12 s rolling stats @ 10 Hz = 120 samples.
  static const int _winSize = 120;
  final List<double> _ring = List<double>.filled(_winSize, 0.0);
  int _idx = 0;
  int _count = 0;
  double _lastSampleMs = -1000.0;

  bool _armed = true;
  double _lastFireMs = -100000.0;

  bool get enabled => _enabled;
  bool get armed => _armed;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'hcg_enabled') ?? _enabled;
  }

  void reset() {
    for (var i = 0; i < _winSize; i++) {
      _ring[i] = 0.0;
    }
    _idx = 0;
    _count = 0;
    _lastSampleMs = -1000.0;
    _armed = true;
    _lastFireMs = -100000.0;
  }

  /// Evaluate one frame. Returns `true` on the exact edge where a soft calm
  /// chord/phrase color crossfade should trigger.
  bool process({
    required double nowMs,
    required double harmonicFlux,
    required double chromaEntropy,
    required double pulseConfidence,
    required double beatPeriodSec,
  }) {
    if (!_enabled ||
        !nowMs.isFinite ||
        !harmonicFlux.isFinite ||
        !chromaEntropy.isFinite) {
      return false;
    }

    final xi = harmonicFlux.clamp(0.0, 3.0);
    final ent = chromaEntropy.clamp(0.0, 1.0);

    // Sample rolling 12 s statistics at ~10 Hz (every 100 ms).
    if (nowMs - _lastSampleMs >= 95.0 || _count == 0) {
      _lastSampleMs = nowMs;
      _ring[_idx] = xi;
      _idx = (_idx + 1) % _winSize;
      if (_count < _winSize) _count++;
    }

    // Speech / applause / noise lock.
    if (ent > speechEntropyLock) {
      return false;
    }

    // Compute rolling mean & std over trailing 12 s window.
    var sum = 0.0;
    for (var i = 0; i < _count; i++) {
      sum += _ring[i];
    }
    final mu = _count > 0 ? sum / _count : 0.0;
    var varSum = 0.0;
    for (var i = 0; i < _count; i++) {
      final d = _ring[i] - mu;
      varSum += d * d;
    }
    final sigma = _count > 1 ? math.sqrt(varSum / _count) : 0.0;

    final fireThresh = math.max(minFluxFloor, mu + fireSigmaK * sigma);
    final rearmThresh = mu + rearmSigmaK * sigma;

    if (!_armed) {
      if (xi < rearmThresh) {
        _armed = true;
      }
      return false;
    }

    final holdSec = pulseConfidence >= 0.30
        ? (2.0 * beatPeriodSec.clamp(0.30, 1.20)).clamp(1.2, 3.0)
        : 2.2;
    final pastHold = ((nowMs - _lastFireMs) / 1000.0) >= holdSec;

    if (pastHold && xi > fireThresh) {
      _armed = false;
      _lastFireMs = nowMs;
      return true;
    }
    return false;
  }
}
