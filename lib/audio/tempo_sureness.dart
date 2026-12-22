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
/// The measure is the autocorrelation clarity of the native onset strength
/// over the last 4 s ([PulsePeriodicity]), mapped to 0..1. It does not use the
/// beat clock: its confidence stays high without music. It rises at once and
/// falls over a few seconds. A clear jump in low-heavy loudness after an
/// unsure stretch (the next song starting) sets it to 1 for [_holdSteps] so the
/// window has time to fill.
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
  double _jump = 1.6;

  static const double _stepMs = 250;
  static const int _window = 400; // 10 ms samples
  static const int _minSamples = 200;
  static const double _unsure = 0.5;
  static const int _historySteps = 60;
  static const int _holdSteps = 12;
  static const double _minLowShare = 0.33;

  final PulsePeriodicity _pulse = PulsePeriodicity(_window);
  final Queue<_Frame> _frames = Queue<_Frame>();
  final List<double> _unsureRms = [];
  double _nextStepMs = -1;
  double _sureness = 1;
  int _hold = 0;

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
    // 0 turns the fast return off.
    _jump = cfgDouble(cfg, 'tempo_sure_jump')?.clamp(0.0, 5.0) ?? _jump;
    if (!_enabled) reset();
  }

  void reset() {
    _pulse.reset();
    _frames.clear();
    _unsureRms.clear();
    _nextStepMs = -1;
    _sureness = 1;
    _hold = 0;
  }

  /// Feed every frame; returns [sureness].
  double onFrame({
    required double nowMs,
    required double rms,
    required List<double> bands,
    required double nativeOsf,
  }) {
    if (!_enabled || bands.length < 2) return 1;
    _pulse.onFrame(nowMs: nowMs, osf: nativeOsf);
    var all = 0.0;
    for (final b in bands) {
      if (b.isFinite) all += b;
    }
    final low = bands[0] + bands[1];
    _frames.add(
      _Frame(nowMs, rms.isFinite ? rms : 0, low.isFinite ? low : 0, all),
    );
    while (_frames.first.ms <= nowMs - 1000) {
      _frames.removeFirst();
    }
    if (_nextStepMs < 0) _nextStepMs = nowMs + _stepMs;
    if (nowMs >= _nextStepMs) {
      _nextStepMs = math.max(_nextStepMs + _stepMs, nowMs);
      _step();
    }
    return _sureness;
  }

  void _step() {
    // Nothing to judge yet: leave the show alone.
    final clarity = _pulse.filled < _minSamples
        ? null
        : _pulse.measure(_pulse.filled).$1;
    if (clarity == null) return;
    final raw = ((clarity - _lo) / (_hi - _lo)).clamp(0.0, 1.0);
    var s = math.max(raw, _sureness - _stepMs / _fallMs);

    var level = 0.0, low = 0.0, all = 0.0;
    for (final f in _frames) {
      level += f.rms;
      low += f.low;
      all += f.all;
    }
    level /= _frames.length;
    if (s < _unsure && _hold == 0) {
      if (_jump > 0 && _unsureRms.length > 8) {
        final sorted = [..._unsureRms]..sort();
        if (level > _jump * sorted[sorted.length ~/ 2] &&
            low > _minLowShare * all) {
          _hold = _holdSteps;
        }
      }
      if (_hold == 0) {
        _unsureRms.add(level);
        if (_unsureRms.length > _historySteps) _unsureRms.removeAt(0);
      }
    }
    if (_hold > 0) {
      _hold--;
      s = 1;
    }
    _sureness = s;
  }
}

class _Frame {
  const _Frame(this.ms, this.rms, this.low, this.all);
  final double ms, rms, low, all;
}
