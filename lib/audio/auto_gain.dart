import 'dart:typed_data';

/// Automatic gain normalization for variable audio environments.
///
/// Uses a dual-window approach: a short window for fast reaction to sudden
/// volume changes, and a longer window for overall level stability.
/// Peak is used only for hard clipping protection, not in the gain target.
///
/// Both windows use O(1) circular ring buffers with running sums —
/// no per-frame allocations, no O(n) removeAt(0) shifts.
class AutoGain {
  // O(1) circular ring buffer — full window (was: List<double> + removeAt(0))
  static const int _windowSize = 90; // ~3 seconds at 30Hz
  static const int _shortWindow = 20; // ~0.7 seconds — fast reaction window
  final Float64List _rmsRing = Float64List(_windowSize);
  int _rmsRingHead = 0;
  int _rmsRingCount = 0;
  double _rmsFullSum = 0.0;

  // O(1) short-window ring buffer (separate from full — avoids O(shortWindow) scan)
  final Float64List _shortRing = Float64List(_shortWindow);
  int _shortRingHead = 0;
  int _shortRingCount = 0;
  double _shortRingSum = 0.0;

  // Current gain factor
  double _gain = 1.0;
  double _targetGain = 1.0;

  // Peak hold — for clipping protection only
  double _peakHold = 0.0;
  int _peakHoldCounter = 0;

  // Silence detection
  int _silentFrames = 0;

  // Configuration
  static const double _minGain = 0.5;
  static const double _maxGain = 8.0;
  double _targetRms = 0.25; // Desired average RMS level — adjustable by VenueCalibrator
  static const double _gainRelease = 0.94; // Volume decreasing — gain goes up
  static const double _gainAttack = 0.65; // Volume increasing — gain goes down (faster, prevents initial explosion)
  static const double _maxGainChangePerFrame = 0.04; // Tighter rate limit (prevents gain pumping)
  static const int _peakHoldFrames = 15; // ~0.5s peak hold
  static const int _silenceThresholdFrames = 10;
  static const double _peakClipThreshold = 1.2; // If normalized > this, force reduce gain

  double get gain => _gain;

  /// Override the gain target RMS after venue calibration.
  /// [AudioAnalyzer] calls this once when [VenueCalibrator] finishes.
  void setTargetRms(double targetRms) {
    _targetRms = targetRms.clamp(0.10, 0.45);
  }

  /// Process a new audio frame — returns the gain-adjusted values.
  AutoGainResult process(double rms, double peak, double env, double onset) {
    // --- Zero-RMS guard: freeze gain during silence ---
    if (rms < 0.002) {
      _silentFrames++;
      if (_silentFrames > _silenceThresholdFrames) {
        return AutoGainResult(
          normalizedEnv: (env * _gain).clamp(0.0, 1.0),
          normalizedOnset: (onset * _gain).clamp(0.0, 1.0),
          normalizedRms: (rms * _gain).clamp(0.0, 1.0),
          normalizedPeak: (peak * _gain).clamp(0.0, 1.0),
          gain: _gain,
        );
      }
    } else {
      _silentFrames = 0;
    }

    // --- Peak hold for clipping protection ---
    if (peak > _peakHold) {
      _peakHold = peak;
      _peakHoldCounter = _peakHoldFrames;
    } else {
      _peakHoldCounter--;
      if (_peakHoldCounter <= 0) {
        _peakHold *= 0.95;
      }
    }

    // --- O(1) full-window ring buffer update ---
    if (_rmsRingCount < _windowSize) {
      _rmsFullSum += rms;
      _rmsRingCount++;
    } else {
      _rmsFullSum += rms - _rmsRing[_rmsRingHead];
    }
    _rmsRing[_rmsRingHead] = rms;
    _rmsRingHead = (_rmsRingHead + 1) % _windowSize;

    // --- O(1) short-window ring buffer update ---
    if (_shortRingCount < _shortWindow) {
      _shortRingSum += rms;
      _shortRingCount++;
    } else {
      _shortRingSum += rms - _shortRing[_shortRingHead];
    }
    _shortRing[_shortRingHead] = rms;
    _shortRingHead = (_shortRingHead + 1) % _shortWindow;

    // Compute gain target from dual-window RMS (no peak in formula)
    if (_rmsRingCount >= 10) {
      final fullAvg = _rmsFullSum / _rmsRingCount;
      final shortAvg = _shortRingSum / _shortRingCount;
      final avgRms = shortAvg * 0.6 + fullAvg * 0.4;

      if (avgRms > 0.002) {
        _targetGain = (_targetRms / avgRms).clamp(_minGain, _maxGain);
      }
    }

    // Hard clipping protection: if peak * gain would exceed threshold, force reduce
    if (_peakHold * _gain > _peakClipThreshold) {
      final safeGain = _peakClipThreshold / (_peakHold + 0.001);
      if (safeGain < _targetGain) {
        _targetGain = safeGain.clamp(_minGain, _maxGain);
      }
    }

    // Smooth gain changes with rate limiting
    double newGain;
    if (_targetGain < _gain) {
      // Volume increasing → reduce gain fast (avoid clipping)
      newGain = _gain * _gainAttack + _targetGain * (1 - _gainAttack);
    } else {
      // Volume decreasing → increase gain
      newGain = _gain * _gainRelease + _targetGain * (1 - _gainRelease);
    }

    // Rate limit: prevent visible gain pumping
    final gainDelta = newGain - _gain;
    if (gainDelta.abs() > _maxGainChangePerFrame) {
      newGain = _gain + _maxGainChangePerFrame * gainDelta.sign;
    }
    _gain = newGain;

    return AutoGainResult(
      normalizedEnv: (env * _gain).clamp(0.0, 1.0),
      normalizedOnset: (onset * _gain).clamp(0.0, 1.0),
      normalizedRms: (rms * _gain).clamp(0.0, 1.0),
      normalizedPeak: (peak * _gain).clamp(0.0, 1.0),
      gain: _gain,
    );
  }

  /// Reset all state.
  void reset() {
    _rmsRing.fillRange(0, _windowSize, 0.0);
    _rmsRingHead = 0;
    _rmsRingCount = 0;
    _rmsFullSum = 0.0;
    _shortRing.fillRange(0, _shortWindow, 0.0);
    _shortRingHead = 0;
    _shortRingCount = 0;
    _shortRingSum = 0.0;
    _gain = 1.0;
    _targetGain = 1.0;
    _peakHold = 0.0;
    _peakHoldCounter = 0;
    _silentFrames = 0;
  }
}

/// Result of auto-gain normalization.
class AutoGainResult {
  final double normalizedEnv;
  final double normalizedOnset;
  final double normalizedRms;
  final double normalizedPeak;
  final double gain;

  const AutoGainResult({
    required this.normalizedEnv,
    required this.normalizedOnset,
    required this.normalizedRms,
    required this.normalizedPeak,
    required this.gain,
  });
}
