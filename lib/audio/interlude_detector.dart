import 'dart:collection';
import 'dart:math' as math;

import '../core/dsp_params.dart';
import 'pulse_periodicity.dart';

/// Why the show should be calm.
enum InterludeReason {
  none,

  /// Near silence: the song ended or has not started.
  quiet,

  /// Sound without a beat: talking, applause, crowd noise.
  talk,
}

class InterludeState {
  const InterludeState(this.calm, this.confidence, this.reason);
  static const none = InterludeState(false, 0, InterludeReason.none);

  final bool calm;

  /// 0..1: how sure the detector is that no music is playing.
  final double confidence;
  final InterludeReason reason;
}

/// Is this a break between songs (end of song, applause, singer talking)?
/// `interlude_enabled`, dark. Owner: the lights keep flashing through the
/// singer's talk at a concert; it must calm down and come back with the next
/// song (work/issue-146.md).
///
/// Every 250 ms a small logistic model judges the last 3 s: pulse clarity,
/// share of quiet frames (speech has gaps), low-band share, chroma entropy,
/// harmonic flux, brightness of the spectrum, low-band attacks, flatness.
/// Loudness is deliberately NOT an input, so a quiet song after a loud one is
/// not "ended" just for being quiet. Near silence is judged separately.
/// Weights fitted offline on clean files with Android-harness features; not
/// yet proven on a phone.
///
/// It only reports. The caller must keep the colour moving slowly while calm:
/// this class may say calm for as long as the talk lasts.
///
/// Pure Dart, injected time.
class InterludeDetector {
  bool _enabled = false;
  double _on = 0.85;
  double _off = 0.60;
  double _enterMs = 3000;
  double _exitMs = 500;
  double _silenceRms = 0.008;

  static const double _stepMs = 250;
  static const double _windowMs = 3000;
  static const double _silenceMs = 2000;
  static const double _rearmMs = 2000;

  static const List<double> _mu = [
    0.566709, 0.223626, 0.397688, 0.204741, 0.113221, 0.611428, //
    0.0744238, 0.804832, 0.251946, 0.0819991, 0.116959,
  ];
  static const List<double> _sd = [
    0.316945, 0.178859, 0.168817, 0.273934, 0.159727, 0.208227, //
    0.0291411, 0.176146, 0.192555, 0.101096, 0.187758,
  ];
  static const List<double> _w = [
    -3.42075, 1.53385, 0.704798, 3.55084, -1.12095, 1.16162, //
    0.0862108, 0.125961, -1.60646, -1.63156, -0.798635,
  ];
  static const double _bias = -8.09869;

  final PulsePeriodicity _pulse = PulsePeriodicity(600);
  final Queue<_Frame> _frames = Queue<_Frame>();
  final List<double> _kicks = [];
  List<double>? _prevBands;
  double _startMs = -1;
  double _nextStepMs = 0;
  double _loudMs = 0;
  double _lastKickRiseMs = -1e9;
  double _smooth = 0;
  double _heldMs = 0;
  double _calmAtMs = 0;
  double _leftCalmMs = -1e9;
  bool _talk = false;
  InterludeState _state = InterludeState.none;

  bool get enabled => _enabled;
  InterludeState get state => _state;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'interlude_enabled') ?? _enabled;
    _on = cfgDouble(cfg, 'interlude_on')?.clamp(0.5, 0.99) ?? _on;
    _off = cfgDouble(cfg, 'interlude_off')?.clamp(0.1, 0.9) ?? _off;
    _enterMs =
        cfgDouble(cfg, 'interlude_enter_ms')?.clamp(1000.0, 10000.0) ??
            _enterMs;
    _exitMs =
        cfgDouble(cfg, 'interlude_exit_ms')?.clamp(250.0, 5000.0) ?? _exitMs;
    _silenceRms = cfgDouble(cfg, 'interlude_silence_rms')?.clamp(0.0, 0.05) ??
        _silenceRms;
    if (!_enabled) reset();
  }

  void reset() {
    _pulse.reset();
    _frames.clear();
    _kicks.clear();
    _prevBands = null;
    _startMs = -1;
    _nextStepMs = 0;
    _loudMs = 0;
    _lastKickRiseMs = -1e9;
    _smooth = 0;
    _heldMs = 0;
    _calmAtMs = 0;
    _leftCalmMs = -1e9;
    _talk = false;
    _state = InterludeState.none;
  }

  InterludeState onFrame({
    required double nowMs,
    required double rms,
    required List<double> bands,
    required double nativeOsf,
    required double chromaEntropy,
    required double harmonicFlux,
    required double spectralCentroid,
  }) {
    if (!_enabled || bands.length < 2) return InterludeState.none;
    if (_startMs < 0) {
      _startMs = nowMs;
      _loudMs = nowMs;
      _nextStepMs = nowMs + _windowMs;
    }
    final level = rms.isFinite ? rms : 0.0;
    if (level >= _silenceRms) _loudMs = nowMs;

    var lowRise = 0.0;
    final prev = _prevBands;
    if (prev != null && prev.length == bands.length) {
      lowRise = math.max(0, bands[0] + bands[1] - prev[0] - prev[1]);
      if (bands[0] - prev[0] > 0.15 && bands[1] - prev[1] > 0.15) {
        if (nowMs - _lastKickRiseMs > 200) _kicks.add(nowMs);
        _lastKickRiseMs = nowMs;
        if (_kicks.length > 5) _kicks.removeAt(0);
      }
    }
    _prevBands = List<double>.of(bands);
    _pulse.onFrame(nowMs: nowMs, osf: nativeOsf);
    _frames.add(_Frame(nowMs, level, List<double>.of(bands), lowRise,
        chromaEntropy, harmonicFlux, spectralCentroid));
    while (_frames.first.ms < nowMs - _windowMs) {
      _frames.removeFirst();
    }

    final silent = nowMs - _loudMs >= _silenceMs;
    final beat = !silent && _evenBeat(nowMs);
    if (nowMs >= _nextStepMs) {
      _nextStepMs = math.max(_nextStepMs + _stepMs, nowMs);
      _smooth += (_probability() - _smooth) * 0.25;
      _decide(nowMs, beat);
    }
    if (silent) {
      _state = const InterludeState(true, 1, InterludeReason.quiet);
    } else {
      _state = InterludeState(
          _talk, _smooth, _talk ? InterludeReason.talk : InterludeReason.none);
    }
    return _state;
  }

  void _decide(double nowMs, bool beat) {
    if (!_talk) {
      final want = _smooth > _on && !beat && nowMs - _leftCalmMs > _rearmMs;
      _heldMs = want ? _heldMs + _stepMs : 0;
      if (_heldMs >= _enterMs) {
        _talk = true;
        _calmAtMs = nowMs;
        _heldMs = 0;
      }
      return;
    }
    _heldMs = _smooth < _off ? _heldMs + _stepMs : 0;
    // The beat is back: do not wait for the 3 s window to refill.
    if (_heldMs >= _exitMs || (beat && nowMs - _calmAtMs > 1000)) {
      _talk = false;
      _heldMs = 0;
      _leftCalmMs = nowMs;
      _smooth = math.min(_smooth, _off);
    }
  }

  /// Four evenly spaced low-end attacks, the last one just now.
  bool _evenBeat(double nowMs) {
    if (_kicks.length < 5 || nowMs - _kicks.last > 600) return false;
    if (_kicks.first < nowMs - 4000) return false;
    final mean = (_kicks.last - _kicks.first) / 4;
    if (mean < 250 || mean > 1100) return false;
    for (var i = 1; i < _kicks.length; i++) {
      if ((_kicks[i] - _kicks[i - 1] - mean).abs() > 0.12 * mean) return false;
    }
    return true;
  }

  double _probability() {
    final n = _frames.length;
    if (n == 0) return 0;
    var rms = 0.0;
    for (final f in _frames) {
      rms += f.rms;
    }
    rms /= n;
    final bandN = _frames.first.bands.length;
    final mean = List<double>.filled(bandN, 0);
    var gaps = 0.0, rise = 0.0, ent = 0.0, flux = 0.0, cent = 0.0;
    for (final f in _frames) {
      if (f.rms < 0.5 * rms) gaps += 1;
      rise += f.lowRise;
      ent += f.entropy;
      flux += f.flux;
      cent += f.centroid;
      for (var i = 0; i < bandN && i < f.bands.length; i++) {
        mean[i] += f.bands[i] / n;
      }
    }
    gaps /= n;
    rise /= n;
    ent /= n;
    flux /= n;
    cent /= n;
    var sum = 0.0, logSum = 0.0;
    for (final b in mean) {
      sum += b;
      logSum += math.log(b + 0.001);
    }
    final low = (mean[0] + mean[1]) / (sum + 1e-9);
    final flat = math.exp(logSum / bandN) / (sum / bandN + 0.001);
    final clarity = n > 50 ? _pulse.measure(_pulse.filled).$1 : 0.0;
    final x = [
      clarity, gaps, low, ent, flux, cent, rise, flat, //
      clarity * low, gaps * gaps, ent * ent,
    ];
    var z = _bias;
    for (var i = 0; i < x.length; i++) {
      final v = x[i].isFinite ? x[i] : _mu[i];
      z += (v - _mu[i]) / _sd[i] * _w[i];
    }
    return 1 / (1 + math.exp(-z.clamp(-30.0, 30.0)));
  }
}

class _Frame {
  const _Frame(this.ms, this.rms, this.bands, this.lowRise, this.entropy,
      this.flux, this.centroid);
  final double ms, rms, lowRise, entropy, flux, centroid;
  final List<double> bands;
}
