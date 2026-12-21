import 'dart:math' as math;

import '../core/dsp_params.dart';

/// Output of [StructureClassifier] (issue-145, Phase 2).
class StructureFeatures {
  /// Snare-roll / subdivision acceleration ratio `R_sub = D_2 / max(D_6, 0.75)`.
  final double snareRollRatio;

  /// Raw buildup tension `T_raw in [0, 1]`.
  final double tensionRaw;

  /// Pre-drop breath score `S_predrop in [0, 1]`.
  final double preDropScore;

  /// Outro / ritardando score `S_outro in [0, 1]`.
  final double outroScore;

  const StructureFeatures({
    required this.snareRollRatio,
    required this.tensionRaw,
    required this.preDropScore,
    required this.outroScore,
  });

  static const StructureFeatures neutral = StructureFeatures(
    snareRollRatio: 1.0,
    tensionRaw: 0.0,
    preDropScore: 0.0,
    outroScore: 0.0,
  );
}

/// 6-feature `Outro` vs. `PreDropBreath` classifier + Snare Roll / Riser
/// detector (issue-145, Phase 2).
///
/// Exact formulas:
/// - `R_sub = D_2 / max(D_6, 0.75)` (200-4000 Hz onset density, last 2 beats
///   vs prior 6 beats).
/// - `T_raw = clip(0.40*clip((R_sub-1.25)/1.25) + 0.35*clip(m_c/0.07)
///                 + 0.25*V_sub*clip(E_hi/E_hi_ref))`.
/// - `S_predrop = (0.35*T_mem + 0.20*clip(m_c/0.08) + 0.20*C_sub
///                 + 0.15*A_phrase + 0.10*(1 - clip(-d_w/0.05)))
///                 * exp(-max(0, t_breath - 4*T_beat) / (5*T_beat))`.
/// - `S_outro = 0.30*clip(-m_rms/0.12) + 0.25*clip(-m_c/0.06)
///              + 0.20*(1 - T_mem) + 0.15*clip(-d_w/0.04) + 0.10*(1 - C_sub)`.
class StructureClassifier {
  bool _enabled = false;

  // Rolling 10 Hz feature history (45 samples = 4.5 s) for OLS slopes & 4 s d_omega.
  static const int _histCap = 45;
  final List<double> _tSec = List<double>.filled(_histCap, 0.0);
  final List<double> _cent = List<double>.filled(_histCap, 0.5);
  final List<double> _logRms = List<double>.filled(_histCap, -3.0);
  final List<double> _omega = List<double>.filled(_histCap, 2.0);
  int _histIdx = 0;
  int _histLen = 0;
  double _lastHistMs = -1000.0;

  // Band-limited (200-4000 Hz) onset timestamps for D_2 / D_6 snare-roll ratio.
  final List<double> _midOnsetsMs = <double>[];
  double _prevMidEnergy = 0.0;
  double _lastOnsetMs = -1000.0;

  // Fast/slow sub-bass & high-freq baselines for C_sub and V_sub.
  double _subFast = 0.0; // 0.3 s
  double _subSlow = 0.0; // 2.0 s
  double _subRef = 0.25;
  double _hiRef = 0.20;
  double _lastNowMs = -1.0;

  bool get enabled => _enabled;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'stc_enabled') ?? _enabled;
  }

  void reset() {
    _histIdx = 0;
    _histLen = 0;
    _lastHistMs = -1000.0;
    _midOnsetsMs.clear();
    _prevMidEnergy = 0.0;
    _lastOnsetMs = -1000.0;
    _subFast = 0.0;
    _subSlow = 0.0;
    _subRef = 0.25;
    _hiRef = 0.20;
    _lastNowMs = -1.0;
  }

  static double _clip01(double v) => v.isFinite ? v.clamp(0.0, 1.0) : 0.0;

  StructureFeatures process({
    required double nowMs,
    required double rawRms,
    required double subBass,
    required double midBandEnergy,
    required double highEnergy,
    required double spectralCentroid,
    required double bpm,
    required double tensionMemory,
    required double beatsToBoundary,
    required double phraseConfidence,
    required double breathElapsedSec,
  }) {
    if (!_enabled || !nowMs.isFinite) return StructureFeatures.neutral;

    final dtSec = (_lastNowMs < 0.0 || nowMs < _lastNowMs)
        ? 0.02
        : ((nowMs - _lastNowMs) / 1000.0).clamp(0.0, 0.25);
    _lastNowMs = nowMs;

    final safeBpm = bpm.isFinite ? bpm.clamp(50.0, 200.0) : 120.0;
    final tBeat = 60.0 / safeBpm;
    final curOmega = safeBpm / 60.0;
    final sub = subBass.clamp(0.0, 1.0);
    final hi = highEnergy.clamp(0.0, 1.0);
    final mid = midBandEnergy.clamp(0.0, 1.0);
    final cent = spectralCentroid.clamp(0.0, 1.0);
    final rms = rawRms.clamp(1e-4, 1.0);

    // 1. Sub-bass 0.3 s vs 2.0 s envelopes (for C_sub & V_sub).
    _subFast += (1.0 - math.exp(-dtSec / 0.30)) * (sub - _subFast);
    _subSlow += (1.0 - math.exp(-dtSec / 2.00)) * (sub - _subSlow);
    if (sub > 0.05) {
      _subRef += (1.0 - math.exp(-dtSec / 12.0)) * (sub - _subRef);
      _subRef = _subRef.clamp(0.08, 1.0);
    }
    if (hi > 0.04) {
      _hiRef += (1.0 - math.exp(-dtSec / 12.0)) * (hi - _hiRef);
      _hiRef = _hiRef.clamp(0.08, 1.0);
    }

    // 2. Band-limited (200-4000 Hz) snare/subdivision onset density D_2 / D_6.
    final midRise = mid - _prevMidEnergy;
    _prevMidEnergy = mid;
    if (midRise > 0.09 && (nowMs - _lastOnsetMs) >= 65.0) {
      _lastOnsetMs = nowMs;
      _midOnsetsMs.add(nowMs);
    }
    final win8Ms = 8.0 * tBeat * 1000.0;
    _midOnsetsMs.removeWhere((t) => (nowMs - t) > win8Ms);
    final win2Ms = 2.0 * tBeat * 1000.0;
    var count2 = 0;
    var count6 = 0;
    for (final t in _midOnsetsMs) {
      final age = nowMs - t;
      if (age <= win2Ms) {
        count2++;
      } else {
        count6++;
      }
    }
    final d2 = count2 / 2.0; // onsets per beat (last 2 beats)
    final d6 = count6 / 6.0; // onsets per beat (prior 6 beats)
    final rSub = d2 / math.max(d6, 0.75);

    // 3. Push 10 Hz sample for OLS slopes (m_c, m_rms) & 4 s tempo delta (d_w).
    if (nowMs - _lastHistMs >= 95.0 || _histLen == 0) {
      _lastHistMs = nowMs;
      _tSec[_histIdx] = nowMs / 1000.0;
      _cent[_histIdx] = cent;
      _logRms[_histIdx] = math.log(rms) / math.ln10; // log10 RMS
      _omega[_histIdx] = curOmega;
      _histIdx = (_histIdx + 1) % _histCap;
      if (_histLen < _histCap) _histLen++;
    }

    final slopeWinSec = (6.0 * tBeat).clamp(2.0, 4.0);
    final mC = _olsSlope(_cent, nowMs / 1000.0, slopeWinSec);
    final mRms = _olsSlope(_logRms, nowMs / 1000.0, slopeWinSec);
    final dOmega = _deltaOver(_omega, nowMs / 1000.0, 4.0);

    // 4. Raw buildup tension T_raw.
    final vSub = _clip01(1.0 - _clip01(_subFast / _subRef));
    final tRaw = _clip01(
      0.40 * _clip01((rSub - 1.25) / 1.25) +
          0.35 * _clip01(mC / 0.07) +
          0.25 * vSub * _clip01(hi / _hiRef),
    );

    // 5. Sharp sub-bass cut C_sub (0.3 s vs 2.0 s).
    final cSub = _clip01(1.0 - (_subFast / math.max(_subSlow, 0.08)));

    // 6. Phrase boundary alignment A_phrase.
    final aPhrase = _clip01(
      phraseConfidence * (beatsToBoundary <= 1.5 ? 1.0 : 0.25),
    );

    final tMem = _clip01(tensionMemory);
    final breathDecay = math.exp(
      -math.max(0.0, breathElapsedSec - 4.0 * tBeat) / (5.0 * tBeat),
    );

    final sPreDrop = _clip01(
      (0.35 * tMem +
              0.20 * _clip01(mC / 0.08) +
              0.20 * cSub +
              0.15 * aPhrase +
              0.10 * (1.0 - _clip01((-dOmega) / 0.05))) *
          breathDecay,
    );

    final sOutro = _clip01(
      0.30 * _clip01((-mRms) / 0.12) +
          0.25 * _clip01((-mC) / 0.06) +
          0.20 * (1.0 - tMem) +
          0.15 * _clip01((-dOmega) / 0.04) +
          0.10 * (1.0 - cSub),
    );

    return StructureFeatures(
      snareRollRatio: rSub,
      tensionRaw: tRaw,
      preDropScore: sPreDrop,
      outroScore: sOutro,
    );
  }

  double _olsSlope(List<double> ys, double nowSec, double winSec) {
    if (_histLen < 4) return 0.0;
    var n = 0;
    var sumX = 0.0;
    var sumY = 0.0;
    var sumXX = 0.0;
    var sumXY = 0.0;
    for (var i = 0; i < _histLen; i++) {
      final t = _tSec[i];
      if (nowSec - t > winSec) continue;
      final x = t - nowSec; // [-winSec, 0]
      final y = ys[i];
      n++;
      sumX += x;
      sumY += y;
      sumXX += x * x;
      sumXY += x * y;
    }
    if (n < 4) return 0.0;
    final denom = n * sumXX - sumX * sumX;
    if (denom.abs() < 1e-9) return 0.0;
    return (n * sumXY - sumX * sumY) / denom;
  }

  double _deltaOver(List<double> ys, double nowSec, double lookbackSec) {
    if (_histLen < 2) return 0.0;
    final newestIdx = (_histIdx - 1 + _histCap) % _histCap;
    final newest = ys[newestIdx];
    var bestIdx = newestIdx;
    var bestDist = double.infinity;
    final targetT = nowSec - lookbackSec;
    for (var i = 0; i < _histLen; i++) {
      final d = (_tSec[i] - targetT).abs();
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return newest - ys[bestIdx];
  }
}
