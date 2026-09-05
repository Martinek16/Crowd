// lib/audio/device_threshold_normalizer.dart

/// Tracks a per-device rolling distribution of onset-strength (OSF) and
/// sub-bass energy and exposes trigger thresholds normalized to that device's
/// own range, clamped to absolute floors. EMA-only: one baseline EMA (slow)
/// and one decaying running-max per signal. No buffers, no allocations.
///
/// ── Session-percentile extension (dtn_ext_*, dark-launched 2026-07-27) ────
/// Device parity: the same fixed gate constants produce wildly different
/// pass rates across phone models (v1.3.0 fleet: ucm 20–55 % of sessions,
/// goff spread model-dependent) because each mic's clarity / native-conf /
/// rms distributions sit in different ranges. The extension self-normalizes
/// three more thresholds with the SAME baseline+running-max percentile
/// pattern as osfTrigger/subBassTrigger:
///   * [clarityTrigger]    — device-relative clarity gate floor,
///   * [nativeConfTrigger] — device-relative raw native tempo-conf floor,
///   * [nfAbsMinTrigger]   — device-relative noise-floor absolute minimum
///                           (running-MIN + low percentile toward baseline).
/// Each is clamped to an absolute floor and only valid once [extActive]
/// (min-sample count) — before that, and while dtn_ext_enabled is off,
/// consumers keep their static thresholds bit-exact.
class DeviceThresholdNormalizer {
  DeviceThresholdNormalizer({
    this.osfFloor = 0.78,
    this.subBassFloor = 0.30,
    this.percentile = 0.85,
    this.baselineAlpha = 0.005, // ~ multi-second time constant
    this.maxDecay = 0.999,      // running-max bleeds down slowly
  });

  double osfFloor;
  double subBassFloor;

  /// Fraction of the way from baseline to running-max that counts as a
  /// device-relative "strong" event. Remote: dtn_osf_percentile.
  double percentile;

  final double baselineAlpha;
  final double maxDecay;

  double _osfBaseline = 0.0;
  double _osfMax = 0.0;
  double _subBaseline = 0.0;
  double _subMax = 0.0;

  // ── Extension state (dtn_ext_*) ──────────────────────────────────────────
  bool _extEnabled = false;        // dtn_ext_enabled
  double _clarPercentile = 0.85;   // dtn_clar_percentile
  double _clarFloor = 0.25;        // dtn_clar_floor
  double _confPercentile = 0.85;   // dtn_conf_percentile
  double _confFloor = 0.08;        // dtn_conf_floor
  double _nfPercentile = 0.10;     // dtn_nf_percentile
  int _minSamples = 300;           // dtn_min_samples (~10 s at 30 Hz)
  int _extSamples = 0;

  double _clarBaseline = 0.0;
  double _clarMax = 0.0;
  double _confBaseline = 0.0;
  double _confMax = 0.0;
  double _rmsBaseline = 0.0;
  double _rmsMin = -1.0; // -1 = unseeded

  /// True once the extension is enabled AND enough samples were seen for the
  /// session distributions to mean anything. Consumers must keep their static
  /// thresholds until this is true.
  bool get extActive => _extEnabled && _extSamples >= _minSamples;

  /// Device-relative clarity gate floor, never below [_clarFloor]. Consumers
  /// should additionally cap at their static threshold so parity can only
  /// relax a gate, never tighten it on healthy devices.
  double get clarityTrigger {
    final rel = _clarBaseline + (_clarMax - _clarBaseline) * _clarPercentile;
    return rel > _clarFloor ? rel : _clarFloor;
  }

  /// Device-relative raw native tempo-conf floor, never below [_confFloor].
  /// Same consumer-side cap rule as [clarityTrigger].
  double get nativeConfTrigger {
    final rel = _confBaseline + (_confMax - _confBaseline) * _confPercentile;
    return rel > _confFloor ? rel : _confFloor;
  }

  /// Device-relative noise-floor absolute minimum: just above the quietest
  /// rms this device has produced, bounded to the aa_nf_abs_min clamp range.
  double get nfAbsMinTrigger {
    final lo = _rmsMin < 0 ? 0.0 : _rmsMin;
    final rel = lo + (_rmsBaseline - lo) * _nfPercentile;
    return rel.clamp(0.0005, 0.005);
  }

  // ── Relax-only accessors ─────────────────────────────────────────────────
  // THE invariant of this extension: device parity may only ever LOOSEN a
  // gate, never tighten one. A phone that is merely loud (so its session
  // percentiles all sit high) must not end up with stricter thresholds than
  // the static defaults — that turns "parity" into a regression on exactly
  // the devices that were working.
  //
  // The rule lives here, in one place, because re-deriving it at each call
  // site got it wrong once already: the nf-abs-min consumer used the raw
  // trigger and could RAISE the floor in a session that never goes quiet,
  // closing the SNR gate and starving beat detection.
  double _relax(double staticFloor, double trigger) =>
      extActive && trigger < staticFloor ? trigger : staticFloor;

  /// Clarity gate floor, never above [staticFloor].
  double clarityFloor(double staticFloor) => _relax(staticFloor, clarityTrigger);

  /// Raw native tempo-conf gate floor, never above [staticFloor].
  double nativeConfFloor(double staticFloor) =>
      _relax(staticFloor, nativeConfTrigger);

  /// Noise-floor absolute minimum, never above [staticFloor].
  double nfAbsMin(double staticFloor) => _relax(staticFloor, nfAbsMinTrigger);

  /// Apply dtn_ext_* remote config (clamped). Legacy dtn_osf_* keys are
  /// applied field-directly by AudioAnalyzer, unchanged.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['dtn_ext_enabled'] as num?)?.toDouble();
    if (en != null) _extEnabled = en >= 0.5;
    _clarPercentile =
        ((cfg['dtn_clar_percentile'] as num?)?.toDouble() ?? _clarPercentile)
            .clamp(0.5, 0.99);
    _clarFloor = ((cfg['dtn_clar_floor'] as num?)?.toDouble() ?? _clarFloor)
        .clamp(0.10, 0.45);
    _confPercentile =
        ((cfg['dtn_conf_percentile'] as num?)?.toDouble() ?? _confPercentile)
            .clamp(0.5, 0.99);
    _confFloor = ((cfg['dtn_conf_floor'] as num?)?.toDouble() ?? _confFloor)
        .clamp(0.03, 0.40);
    _nfPercentile =
        ((cfg['dtn_nf_percentile'] as num?)?.toDouble() ?? _nfPercentile)
            .clamp(0.0, 0.5);
    _minSamples = ((cfg['dtn_min_samples'] as num?)?.toInt() ?? _minSamples)
        .clamp(50, 3000);
  }

  /// Device-relative OSF trigger, never below [osfFloor].
  double get osfTrigger {
    final rel = _osfBaseline + (_osfMax - _osfBaseline) * percentile;
    return rel > osfFloor ? rel : osfFloor;
  }

  /// Device-relative sub-bass trigger, never below [subBassFloor].
  double get subBassTrigger {
    final rel = _subBaseline + (_subMax - _subBaseline) * percentile;
    return rel > subBassFloor ? rel : subBassFloor;
  }

  void update({
    required double osf,
    required double subBass,
    double? clarity,
    double? nativeConf,
    double? rms,
  }) {
    assert(
      osf >= 0 && subBass >= 0 && !osf.isNaN && !subBass.isNaN,
      'DeviceThresholdNormalizer.update got invalid input: osf=$osf subBass=$subBass',
    );
    _osfBaseline += (osf - _osfBaseline) * baselineAlpha;
    _osfMax = osf > _osfMax ? osf : _osfMax * maxDecay;
    _subBaseline += (subBass - _subBaseline) * baselineAlpha;
    _subMax = subBass > _subMax ? subBass : _subMax * maxDecay;

    // Extension distributions — tracked whenever fed (cheap EMAs) so a
    // mid-session enable starts from warm statistics; activation itself is
    // gated by [extActive].
    if (clarity != null && clarity.isFinite && clarity >= 0) {
      _clarBaseline += (clarity - _clarBaseline) * baselineAlpha;
      _clarMax = clarity > _clarMax ? clarity : _clarMax * maxDecay;
    }
    if (nativeConf != null && nativeConf.isFinite && nativeConf >= 0) {
      _confBaseline += (nativeConf - _confBaseline) * baselineAlpha;
      _confMax = nativeConf > _confMax ? nativeConf : _confMax * maxDecay;
    }
    if (rms != null && rms.isFinite && rms >= 0) {
      _rmsBaseline += (rms - _rmsBaseline) * baselineAlpha;
      if (_rmsMin < 0 || rms < _rmsMin) {
        _rmsMin = rms;
      } else {
        // Bleed the min slowly back toward the baseline so an early one-off
        // dead frame cannot pin it at 0 for the whole session.
        _rmsMin += (_rmsBaseline - _rmsMin) * (1.0 - maxDecay);
      }
    }
    _extSamples++;
  }

  /// Warm-start from the venue-calibration startup scan so triggers are
  /// meaningful in the first seconds.
  void seed({required double osfBaseline, required double osfMax}) {
    _osfBaseline = osfBaseline;
    _osfMax = osfMax;
  }

  void reset() {
    _osfBaseline = 0.0;
    _osfMax = 0.0;
    _subBaseline = 0.0;
    _subMax = 0.0;
    _extSamples = 0;
    _clarBaseline = 0.0;
    _clarMax = 0.0;
    _confBaseline = 0.0;
    _confMax = 0.0;
    _rmsBaseline = 0.0;
    _rmsMin = -1.0;
  }
}
