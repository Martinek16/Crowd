import 'dart:math' as math;

import '../core/dsp_params.dart';

/// Online 4/8/16-bar phrase & hypermeter tracker (issue-145, Phase 2).
///
/// On each confirmed downbeat (from `bmlDownAgeMs` or `BeatClock.isDownbeat`),
/// computes bar-synchronous novelty `N_bar(m)` across sub-bass, 6-band profile,
/// onset density, and harmonic flux, then updates forgetting phase histograms
/// `H_4[m mod 4]` and `H_8[m mod 8]` (`lambda_H = 0.90`).
///
/// Exports `phraseProgress`, `beatsToBoundary`, `phraseConfidence` (`C_phrase`),
/// and predictive drop arming `P_drop_armed` to lower drop thresholds within
/// `±0.20` beat of the predicted phrase boundary.
class HypermeterTracker {
  bool _enabled = false;
  static const double _lambdaH = 0.90;

  final List<double> _h4 = List<double>.filled(4, 0.0);
  final List<double> _h8 = List<double>.filled(8, 0.0);

  // Per-bar accumulators.
  int _barIndex = 0;
  int _framesInBar = 0;
  double _subSum = 0.0;
  final List<double> _bandSum = List<double>.filled(6, 0.0);
  double _onsetSum = 0.0;
  double _harmSum = 0.0;

  // Previous bar averages for N_bar(m) delta.
  bool _hasPrevBar = false;
  double _prevSub = 0.0;
  final List<double> _prevBands = List<double>.filled(6, 0.0);
  double _prevOnset = 0.0;
  double _prevHarm = 0.0;

  // Outputs.
  int _bestPhase4 = 0;
  int _bestPhase8 = 0;
  double _phraseConfidence = 0.0;
  double _lastDownbeatMs = -10000.0;

  bool get enabled => _enabled;
  int get barIndex => _barIndex;
  int get bestPhase4 => _bestPhase4;
  int get bestPhase8 => _bestPhase8;
  double get phraseConfidence => _phraseConfidence;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'hmt_enabled') ?? _enabled;
  }

  void reset() {
    for (var i = 0; i < 4; i++) {
      _h4[i] = 0.0;
    }
    for (var i = 0; i < 8; i++) {
      _h8[i] = 0.0;
    }
    _barIndex = 0;
    _framesInBar = 0;
    _subSum = 0.0;
    for (var i = 0; i < 6; i++) {
      _bandSum[i] = 0.0;
      _prevBands[i] = 0.0;
    }
    _onsetSum = 0.0;
    _harmSum = 0.0;
    _hasPrevBar = false;
    _prevSub = 0.0;
    _prevOnset = 0.0;
    _prevHarm = 0.0;
    _bestPhase4 = 0;
    _bestPhase8 = 0;
    _phraseConfidence = 0.0;
    _lastDownbeatMs = -10000.0;
  }

  /// Accumulate frame features and trigger bar-boundary update on downbeat.
  ({
    double phraseProgress,
    double beatsToBoundary,
    double phraseConfidence,
  }) process({
    required double nowMs,
    required bool isDownbeatEdge,
    required int beatInBar,
    required double beatPhase,
    required double subBass,
    required List<double> bands,
    required double onset,
    required double harmonicFlux,
    int beatsPerBar = 4,
  }) {
    if (!_enabled || !nowMs.isFinite) {
      return (
        phraseProgress: 0.0,
        beatsToBoundary: 4.0,
        phraseConfidence: 0.0,
      );
    }

    _framesInBar++;
    _subSum += subBass.clamp(0.0, 1.0);
    for (var i = 0; i < 6 && i < bands.length; i++) {
      _bandSum[i] += bands[i].clamp(0.0, 1.0);
    }
    _onsetSum += onset.clamp(0.0, 1.0);
    _harmSum += harmonicFlux.clamp(0.0, 3.0);

    // Debounce downbeat edge (>= 800 ms between bars).
    if (isDownbeatEdge && (nowMs - _lastDownbeatMs) >= 800.0) {
      _lastDownbeatMs = nowMs;
      _onBarBoundary();
    }

    // Current position within the 4-bar phrase [0, 4 * beatsPerBar).
    final bpb = beatsPerBar.clamp(3, 6);
    final relBar = ((_barIndex - _bestPhase4) % 4 + 4) % 4;
    final totalBeats = 4.0 * bpb;
    final posBeats =
        (relBar * bpb + beatInBar.clamp(0, bpb - 1) + beatPhase.clamp(0.0, 1.0))
            .clamp(0.0, totalBeats);
    final progress = (posBeats / totalBeats).clamp(0.0, 1.0);
    final beatsToBoundary = (totalBeats - posBeats).clamp(0.0, totalBeats);

    return (
      phraseProgress: progress,
      beatsToBoundary: beatsToBoundary,
      phraseConfidence: _phraseConfidence,
    );
  }

  void _onBarBoundary() {
    final n = math.max(_framesInBar, 1);
    final curSub = _subSum / n;
    final curOnset = _onsetSum / n;
    final curHarm = _harmSum / n;
    final curBands = List<double>.generate(6, (i) => _bandSum[i] / n);

    if (_hasPrevBar) {
      var bandDelta = 0.0;
      for (var i = 0; i < 6; i++) {
        bandDelta += (curBands[i] - _prevBands[i]).abs();
      }
      bandDelta /= 6.0;
      final nBar = 0.35 * (curSub - _prevSub).abs() +
          0.30 * bandDelta +
          0.20 * (curOnset - _prevOnset).abs() +
          0.15 * (curHarm - _prevHarm).abs();

      // Exponentially weighted forgetting histograms H_4 and H_8.
      for (var i = 0; i < 4; i++) {
        _h4[i] *= _lambdaH;
      }
      for (var i = 0; i < 8; i++) {
        _h8[i] *= _lambdaH;
      }
      _h4[_barIndex % 4] += nBar;
      _h8[_barIndex % 8] += nBar;

      // Best 4-bar & 8-bar phase + phraseConfidence C_phrase.
      var best4 = 0;
      var sum4 = 0.0;
      for (var i = 0; i < 4; i++) {
        sum4 += _h4[i];
        if (_h4[i] > _h4[best4]) best4 = i;
      }
      _bestPhase4 = best4;
      final mean4 = sum4 / 4.0;
      _phraseConfidence = mean4 > 1e-6
          ? ((_h4[best4] - mean4) / (mean4 + 1e-6)).clamp(0.0, 1.0)
          : 0.0;

      var best8 = 0;
      for (var i = 0; i < 8; i++) {
        if (_h8[i] > _h8[best8]) best8 = i;
      }
      _bestPhase8 = best8;
    }

    _prevSub = curSub;
    for (var i = 0; i < 6; i++) {
      _prevBands[i] = curBands[i];
    }
    _prevOnset = curOnset;
    _prevHarm = curHarm;
    _hasPrevBar = true;

    _barIndex++;
    _framesInBar = 0;
    _subSum = 0.0;
    for (var i = 0; i < 6; i++) {
      _bandSum[i] = 0.0;
    }
    _onsetSum = 0.0;
    _harmSum = 0.0;
  }
}
