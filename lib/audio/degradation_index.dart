import 'dart:math';
import 'dart:typed_data';

/// Continuous acoustic-degradation index: 0 = close/sharp, 1 = far/smeared.
///
/// Motivation (v1.3.0 fleet): only 51.6 % of beats clear all gates and the
/// OSF single-gate failure alone is 46.6 % — yet the gate constants are the
/// same at 5 cm and at 5 m. The physical mechanism of distance degradation
/// is that reverb SMEARS onsets (lower, wider OSF peaks) while periodicity
/// survives; SNR drops with distance; and clarity (loud × tempo-confident)
/// collapses. This module fuses those three signals into one slow, bounded
/// index that consumers use to proportionally relieve their thresholds:
///
///   * UnifiedBeatChain fire-clarity: kChainFireClarity·(1 − relief·index)
///   * AudioAnalyzer native gate conf/clarity floors: same pattern
///   * BeatDetector adaptive onset threshold: slight lowering at high index
///
/// Inputs, each smoothed / windowed:
///   1. gateSnr        — rms / noiseFloor, EMA (τ ≈ 2 s). Low = degraded.
///   2. OSF sharpness  — p95/median of the raw OSF over a ~4 s ring window
///                       (128 samples at 30 Hz). Smeared onsets flatten the
///                       distribution so the ratio drops. Percentiles are
///                       recomputed every 250 ms on a pre-allocated scratch
///                       (insertion sort, zero heap allocations per frame).
///   3. clarity        — ClarityEstimator output, already an EMA upstream;
///                       lightly re-smoothed here for symmetry.
///
/// Each maps linearly onto [0,1] degradation between fixed, documented
/// bounds; the weighted mean is then rate-limited to [_maxStepPerS] per
/// second so consumers can never lurch. Until the OSF window has
/// [_minSamples] sightings the index is pinned at 0 (cold start = today's
/// behaviour). Silent frames freeze the index entirely: silence is not
/// distance evidence, and gates must not come back relieved after a break.
///
/// Dark-launched: `dgi_enabled=1` turns it on; while disabled [index] is
/// hard 0.0, which makes every consumer bit-exact with today (they all
/// apply `threshold · (1 − relief · index)`).
class DegradationIndex {
  bool _enabled = false;

  // Fusion weights (normalized internally; dgi_w_*).
  double _wSnr = 1.0;
  double _wSharp = 1.0;
  double _wClar = 1.0;

  /// Max index movement per second (dgi_max_step_per_s).
  double _maxStepPerS = 0.25;

  // ── Fixed mapping bounds (deliberately NOT remote levers) ────────────────
  // snr ≥ hi → 0 degradation, snr ≤ lo → 1. Knee of the onset gate sits at
  // ~0.8; close-mic sessions run snr 3+.
  static const double _snrLo = 1.0;
  static const double _snrHi = 3.0;
  // p95/median of OSF: spiky close-mic distributions run ≥ 6; reverb-smeared
  // ones compress toward ~1–2.
  static const double _sharpLo = 2.0;
  static const double _sharpHi = 6.0;
  // Clarity: 0.45 = kChainFireClarity (strong evidence), ≤ 0.10 = none.
  static const double _clarLo = 0.10;
  static const double _clarHi = 0.45;

  // EMA time constant for snr/clarity smoothing.
  static const double _emaTauMs = 2000.0;

  // OSF sharpness ring (~4 s at 30 Hz) + scratch for the periodic sort.
  static const int _ringSize = 128;
  static const int _minSamples = 32;
  static const double _sortIntervalMs = 250.0;
  final Float64List _osfRing = Float64List(_ringSize);
  final Float64List _scratch = Float64List(_ringSize);
  int _head = 0;
  int _count = 0;
  double _msSinceSort = 0.0;

  double _snrEma = -1.0; // -1 = unseeded
  double _clarEma = -1.0;
  double _sharpRatio = -1.0; // -1 = not yet computed
  double _index = 0.0;

  bool get enabled => _enabled;

  /// The current index. Hard 0.0 while disabled so consumers are bit-exact
  /// with legacy behaviour under the dark-launch flag.
  double get index => _enabled ? _index : 0.0;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['dgi_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    _wSnr = ((cfg['dgi_w_snr'] as num?)?.toDouble() ?? _wSnr).clamp(0.0, 5.0);
    _wSharp =
        ((cfg['dgi_w_sharp'] as num?)?.toDouble() ?? _wSharp).clamp(0.0, 5.0);
    _wClar =
        ((cfg['dgi_w_clar'] as num?)?.toDouble() ?? _wClar).clamp(0.0, 5.0);
    _maxStepPerS =
        ((cfg['dgi_max_step_per_s'] as num?)?.toDouble() ?? _maxStepPerS)
            .clamp(0.02, 1.0);
  }

  /// One update per analyzed frame. [snr] = gateSnr, [osf] = raw (ungated)
  /// OSF so the gate cannot flatten the very distribution we measure,
  /// [clarity] = ClarityEstimator output (previous frame is fine — it is an
  /// EMA), [isSilent] freezes the index.
  void update({
    required double snr,
    required double osf,
    required double clarity,
    required double dtMs,
    required bool isSilent,
  }) {
    if (!_enabled || isSilent) return;
    final dt = dtMs.clamp(1.0, 200.0);
    final alpha = 1.0 - exp(-dt / _emaTauMs);

    _snrEma = _snrEma < 0 ? snr : _snrEma + (snr - _snrEma) * alpha;
    _clarEma =
        _clarEma < 0 ? clarity : _clarEma + (clarity - _clarEma) * alpha;

    _osfRing[_head] = osf.isFinite ? osf.clamp(0.0, 4.0) : 0.0;
    _head = (_head + 1) % _ringSize;
    if (_count < _ringSize) _count++;

    _msSinceSort += dt;
    if (_count >= _minSamples && _msSinceSort >= _sortIntervalMs) {
      _msSinceSort = 0.0;
      _recomputeSharpness();
    }

    // Cold start: no sharpness estimate yet → hold at 0 (today's behaviour).
    if (_sharpRatio < 0) return;

    final snrDeg = 1.0 - ((_snrEma - _snrLo) / (_snrHi - _snrLo)).clamp(0.0, 1.0);
    final sharpDeg =
        1.0 - ((_sharpRatio - _sharpLo) / (_sharpHi - _sharpLo)).clamp(0.0, 1.0);
    final clarDeg =
        1.0 - ((_clarEma - _clarLo) / (_clarHi - _clarLo)).clamp(0.0, 1.0);

    final wSum = _wSnr + _wSharp + _wClar;
    if (wSum <= 0) return;
    final target =
        ((_wSnr * snrDeg + _wSharp * sharpDeg + _wClar * clarDeg) / wSum)
            .clamp(0.0, 1.0);

    // Rate limit — the index (and every threshold hanging off it) never
    // moves faster than _maxStepPerS per second, in either direction.
    final maxStep = _maxStepPerS * (dt / 1000.0);
    _index += (target - _index).clamp(-maxStep, maxStep);
    _index = _index.clamp(0.0, 1.0);
  }

  void _recomputeSharpness() {
    for (var i = 0; i < _count; i++) {
      _scratch[i] = _osfRing[i];
    }
    // Insertion sort on the pre-allocated scratch — zero heap allocations,
    // same pattern as BeatDetector._updateAdaptiveThreshold.
    for (var i = 1; i < _count; i++) {
      final key = _scratch[i];
      var j = i - 1;
      while (j >= 0 && _scratch[j] > key) {
        _scratch[j + 1] = _scratch[j];
        j--;
      }
      _scratch[j + 1] = key;
    }
    final median = _scratch[_count ~/ 2];
    final p95 = _scratch[((_count - 1) * 95) ~/ 100];
    // Floor the median so a near-zero baseline cannot explode the ratio.
    _sharpRatio = p95 / max(median, 0.02);
  }

  void reset() {
    _head = 0;
    _count = 0;
    _msSinceSort = 0.0;
    _snrEma = -1.0;
    _clarEma = -1.0;
    _sharpRatio = -1.0;
    _index = 0.0;
  }
}
