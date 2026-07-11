// lib/audio/device_threshold_normalizer.dart

/// Tracks a per-device rolling distribution of onset-strength (OSF) and
/// sub-bass energy and exposes trigger thresholds normalized to that device's
/// own range, clamped to absolute floors. EMA-only: one baseline EMA (slow)
/// and one decaying running-max per signal. No buffers, no allocations.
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

  void update({required double osf, required double subBass}) {
    assert(
      osf >= 0 && subBass >= 0 && !osf.isNaN && !subBass.isNaN,
      'DeviceThresholdNormalizer.update got invalid input: osf=$osf subBass=$subBass',
    );
    _osfBaseline += (osf - _osfBaseline) * baselineAlpha;
    _osfMax = osf > _osfMax ? osf : _osfMax * maxDecay;
    _subBaseline += (subBass - _subBaseline) * baselineAlpha;
    _subMax = subBass > _subMax ? subBass : _subMax * maxDecay;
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
  }
}
