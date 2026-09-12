import 'dart:math';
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
  double _elapsedMs = 0, _silenceMs = 0, _peakMs = 0;
  double _timeLong = 0, _timeShort = 0;
  double _gain = 1.0;
  double _targetGain = 1.0;

  // Peak hold — for clipping protection only
  double _peakHold = 0.0;
  int _peakHoldCounter = 0;

  // Silence detection
  int _silentFrames = 0;

  // Pre-allocated result object — reused every frame to avoid GC pressure
  final AutoGainResult _result = AutoGainResult(
    normalizedEnv: 0, normalizedOnset: 0,
    normalizedRms: 0, normalizedPeak: 0, gain: 1,
  );

  // Configuration
  static const double _minGain = 0.5;
  static const double _maxGain = 8.0;
  double _targetRms = 0.25; // Desired average RMS level — adjustable by VenueCalibrator
  static const int _peakHoldFrames = 15; // ~0.5s peak hold
  static const int _silenceThresholdFrames = 10;

  // ── Tunable parameters (remotely configurable via dsp_version_config) ─
  double _gainAttack            = 0.65;
  double _gainRelease           = 0.94;
  double _maxGainChangePerFrame = 0.04;
  double _peakClipThreshold     = 1.2;

  double get gain => _gain;

  /// Override the gain target RMS after venue calibration.
  /// [AudioAnalyzer] calls this once when [VenueCalibrator] finishes.
  void setTargetRms(double targetRms) {
    _targetRms = targetRms.clamp(0.10, 0.45);
  }

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _gainAttack            = (cfg['ag_attack']      as num?)?.toDouble() ?? _gainAttack;
    _gainRelease           = (cfg['ag_release']     as num?)?.toDouble() ?? _gainRelease;
    _maxGainChangePerFrame = (cfg['ag_max_change']  as num?)?.toDouble() ?? _maxGainChangePerFrame;
    _peakClipThreshold     = (cfg['ag_peak_clip']   as num?)?.toDouble() ?? _peakClipThreshold;
  }

  /// Process a new audio frame — returns the gain-adjusted values.
  AutoGainResult process(double rms, double peak, double env, double onset, {double? dtMs}) {
    if (dtMs != null) return _processTimed(rms, peak, env, onset, dtMs);
    // --- Zero-RMS guard: freeze gain during silence ---
    if (rms < 0.002) {
      _silentFrames++;
      if (_silentFrames > _silenceThresholdFrames) {
        _result.normalizedEnv   = (env   * _gain).clamp(0.0, 1.0);
        _result.normalizedOnset = (onset * _gain).clamp(0.0, 1.0);
        _result.normalizedRms   = (rms   * _gain).clamp(0.0, 1.0);
        _result.normalizedPeak  = (peak  * _gain).clamp(0.0, 1.0);
        _result.gain            = _gain;
        return _result;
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

    _result.normalizedEnv   = (env   * _gain).clamp(0.0, 1.0);
    _result.normalizedOnset = (onset * _gain).clamp(0.0, 1.0);
    _result.normalizedRms   = (rms   * _gain).clamp(0.0, 1.0);
    _result.normalizedPeak  = (peak  * _gain).clamp(0.0, 1.0);
    _result.gain            = _gain;
    return _result;
  }

  AutoGainResult _processTimed(double rms, double peak, double env, double onset, double dt) {
    dt = dt.clamp(0, 200);
    _elapsedMs += dt;
    _silenceMs = rms < 0.002 ? _silenceMs + dt : 0;
    if (_elapsedMs <= dt) { _timeLong = rms; _timeShort = rms; }
    _timeLong += (rms - _timeLong) * (1 - exp(-dt / 3000));
    _timeShort += (rms - _timeShort) * (1 - exp(-dt / 667));
    if (peak > _peakHold) { _peakHold = peak; _peakMs = 500; }
    else { _peakMs -= dt; if (_peakMs <= 0) _peakHold *= pow(0.95, dt * 30 / 1000); }
    final avg = _timeShort * 0.6 + _timeLong * 0.4;
    if (_elapsedMs >= 333 && avg > 0.002 && _silenceMs < 333) {
      _targetGain = (_targetRms / avg).clamp(_minGain, _maxGain);
      if (_peakHold * _gain > _peakClipThreshold) {
        _targetGain = min(_targetGain, _peakClipThreshold / (_peakHold + 0.001)).clamp(_minGain, _maxGain);
      }
      final decay = pow(_targetGain < _gain ? _gainAttack : _gainRelease, dt * 30 / 1000);
      final delta = (_targetGain - _gain) * (1 - decay);
      final limit = _maxGainChangePerFrame * dt * 30 / 1000;
      _gain += delta.clamp(-limit, limit);
    }
    _result.normalizedEnv = (env * _gain).clamp(0.0, 1.0);
    _result.normalizedOnset = (onset * _gain).clamp(0.0, 1.0);
    _result.normalizedRms = (rms * _gain).clamp(0.0, 1.0);
    _result.normalizedPeak = (peak * _gain).clamp(0.0, 1.0);
    _result.gain = _gain;
    return _result;
  }

  /// Reset all state.
  void reset() {
    _elapsedMs = 0; _silenceMs = 0; _peakMs = 0; _timeLong = 0; _timeShort = 0;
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
/// Mutable so [AutoGain] can reuse a single instance per session — no per-frame allocation.
class AutoGainResult {
  double normalizedEnv;
  double normalizedOnset;
  double normalizedRms;
  double normalizedPeak;
  double gain;

  AutoGainResult({
    required this.normalizedEnv,
    required this.normalizedOnset,
    required this.normalizedRms,
    required this.normalizedPeak,
    required this.gain,
  });
}
