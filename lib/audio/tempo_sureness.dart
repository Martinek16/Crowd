import 'dart:collection';
import 'dart:math' as math;

import '../core/dsp_params.dart';
import 'pulse_periodicity.dart';

/// How sure are we that a steady tempo is playing? `tempo_sure_enabled`, dark.
///
/// Owner (2026-12-22): do not try to recognise talking. Music nearly always has
/// a steady tempo, talking, applause and crowd noise do not. The show should
/// raise the bar for a change as this falls (fewer, softer changes), never
/// switch into a special mode, and be back on the beat at once when the tempo
/// is back. Quiet singing, piano or a slow intro then need no exception.
///
/// The measure is autocorrelation clarity over the last 4 s ([PulsePeriodicity]),
/// the better of two signals: the native onset strength (beats up to 1 s apart)
/// and the rise of the band levels up to 1.5 s apart, which also hears soft and
/// slow playing (ballads, waltz). It does not use the beat clock: its confidence
/// stays high without music. It rises at once and falls over a few seconds.
///
/// Numbers and misses: work/issue-146.md. Fitted on clean files with
/// Android-harness features; not proven on a phone.
///
/// Pure Dart, injected time.
class TempoSureness {
  bool _enabled = false;
  double _lo = 0.10;
  double _hi = 0.45;
  double _fallMs = 4000;

  static const double _stepMs = 250;
  static const int _window = 400; // 10 ms samples
  static const int _minSamples = 200;
  static const int _slowLag = 150; // 1.5 s
  static const double _riseSmoothMs = 50;

  final PulsePeriodicity _onset = PulsePeriodicity(_window);
  final PulsePeriodicity _rise = PulsePeriodicity(_window, maxLag: _slowLag);
  final Queue<(double, double)> _rises = Queue<(double, double)>();
  List<double>? _prevBands;
  double _nextStepMs = -1;
  double _sureness = 1;

  bool get enabled => _enabled;

  /// 1 = steady tempo (change as usual), 0 = none (change rarely and softly).
  /// Always 1 while disabled, so a caller needs no flag check.
  double get sureness => _enabled ? _sureness : 1;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'tempo_sure_enabled') ?? _enabled;
    _lo = cfgDouble(cfg, 'tempo_sure_lo')?.clamp(0.0, 0.4) ?? _lo;
    _hi = cfgDouble(cfg, 'tempo_sure_hi')?.clamp(0.2, 0.9) ?? _hi;
    if (_hi < _lo + 0.05) _hi = _lo + 0.05;
    _fallMs =
        cfgDouble(cfg, 'tempo_sure_fall_ms')?.clamp(500.0, 20000.0) ?? _fallMs;
    if (!_enabled) reset();
  }

  void reset() {
    _onset.reset();
    _rise.reset();
    _rises.clear();
    _prevBands = null;
    _nextStepMs = -1;
    _sureness = 1;
  }

  /// Feed every frame; returns [sureness].
  double onFrame({
    required double nowMs,
    required List<double> bands,
    required double nativeOsf,
  }) {
    if (!_enabled) return 1;
    _onset.onFrame(nowMs: nowMs, osf: nativeOsf);
    var rise = 0.0;
    final prev = _prevBands;
    if (prev != null && prev.length == bands.length) {
      for (var i = 0; i < bands.length; i++) {
        final d = bands[i] - prev[i];
        if (d > 0 && d.isFinite) rise += d;
      }
    }
    _prevBands = List<double>.of(bands);
    _rises.add((nowMs, rise));
    while (_rises.first.$1 <= nowMs - _riseSmoothMs) {
      _rises.removeFirst();
    }
    var sum = 0.0;
    for (final (_, v) in _rises) {
      sum += v;
    }
    _rise.onFrame(nowMs: nowMs, osf: sum / _rises.length);
    if (_nextStepMs < 0) _nextStepMs = nowMs + _stepMs;
    if (nowMs >= _nextStepMs) {
      _nextStepMs = math.max(_nextStepMs + _stepMs, nowMs);
      _step();
    }
    return _sureness;
  }

  void _step() {
    // Nothing to judge yet: leave the show alone.
    if (_onset.filled < _minSamples) return;
    final clarity = math.max(
      _onset.measure(_onset.filled).$1,
      _rise.measure(_rise.filled).$1,
    );
    final raw = ((clarity - _lo) / (_hi - _lo)).clamp(0.0, 1.0);
    _sureness = math.max(raw, _sureness - _stepMs / _fallMs);
  }
}
