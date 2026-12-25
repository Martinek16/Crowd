/// `fe_fast_pace` (issue-147, dark): when the music is loud, fast and the tempo
/// is sure, every effect changes on every beat instead of every second beat.
///
/// Owner, 2026-12-22: "fast music and DJ sets may change more often than today,
/// for example on every beat, when the music really calls for it; calmer parts
/// go back to fewer. The switch must follow the music and not flip."
///
/// Calmest sensible rule: all of tempo, sureness and loudness for [_inMs]
/// without a break to switch on; off only after [_outMs] below the (lower)
/// leave limits, or after 0.7 s of silence. Loudness is relative to the loudest
/// this session has been, decaying slowly, so it works at any mic level.
/// At most 170 BPM (above it the tempo heard is often double the real one): one
/// change per beat there is 1.4 light flashes per second,
/// under half of the 3 per second safety limit.
library;

import 'dart:math';

class FastPace {
  bool _enabled = false;
  double _minBpm = 126;
  double _inMs = 8000;
  double _outMs = 8000;
  double _level = 0.80;
  bool _double = false;
  // How much of the last seconds the model has named twice the shown tempo.
  static const double _doubleTauMs = 4000;
  static const double _doubleShare = 0.6;
  // Its own wait, shorter than `fe_fast_in_s`: the model names the double only
  // half to two thirds of the time.
  static const double _doubleInMs = 8000;
  double _twice = 0;

  static const double maxBpm = 170;
  static const double _inConf = 0.80;
  static const double _outConf = 0.60;
  static const double _refTauMs = 45000;
  static const double _fastTauMs = 1500;

  static const double _silentRms = 0.004;
  static const double _silenceMs = 700;

  double _fast = 0, _ref = 0, _soundMs = 0;
  double _sinceMs = -1, _lastMs = -1;

  /// The last slow tempo read with confidence: a fast reading at twice it is
  /// the same music heard double, not fast music.
  static const double _doubleMemoryMs = 60000;
  double _slowBpm = 0, _slowMs = 0;
  bool _active = false;

  bool get enabled => _enabled;
  bool get active => _enabled && _active;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? d(String k, double lo, double hi) {
      final v = cfg[k];
      return v is num && v.isFinite ? v.toDouble().clamp(lo, hi) : null;
    }

    final on = d('fe_fast_pace', 0, 1);
    if (on != null) _enabled = on >= 0.5;
    _minBpm = d('fe_fast_min_bpm', 110, 170) ?? _minBpm;
    _inMs = (d('fe_fast_in_s', 2, 30) ?? _inMs / 1000) * 1000;
    _outMs = (d('fe_fast_out_s', 2, 30) ?? _outMs / 1000) * 1000;
    _level = d('fe_fast_level', 0.5, 1.0) ?? _level;
    final twice = d('fe_fast_double', 0, 1);
    if (twice != null) _double = twice >= 0.5;
    if (!_enabled) reset();
  }

  void reset() {
    _fast = 0;
    _ref = 0;
    _soundMs = 0;
    _sinceMs = -1;
    _lastMs = -1;
    _slowBpm = 0;
    _slowMs = 0;
    _twice = 0;
    _active = false;
  }

  /// One frame; [nowMs] is the caller's clock.
  void update({
    required double nowMs,
    required double rms,
    required double bpm,
    required double confidence,
    double modelBpm = 0,
    double modelConf = 0,
  }) {
    if (!_enabled || !nowMs.isFinite || !rms.isFinite) return;
    final dt = _lastMs < 0 ? 16.0 : (nowMs - _lastMs).clamp(0.0, 200.0);
    _lastMs = nowMs;
    // Single frames between kicks read zero: only a real gap is silence.
    if (rms >= _silentRms) _soundMs = nowMs;
    _fast += (1 - exp(-dt / _fastTauMs)) * (rms - _fast);
    if (nowMs - _soundMs >= _silenceMs) {
      _active = false;
      _sinceMs = -1;
      return;
    }
    _ref = max(_ref * exp(-dt / _refTauMs), _fast);
    final loud = _ref > 0 && _fast >= _ref * (_active ? _level - 0.15 : _level);
    final sure = confidence >= (_active ? _outConf : _inConf);
    if (confidence >= _inConf && bpm >= 60 && bpm <= 100) {
      _slowBpm = bpm;
      _slowMs = nowMs;
    }
    // The model naming half of the shown tempo is the same evidence: 70 BPM
    // shown as 140 for a whole song, the model says 70 in between
    // (synth_song_23).
    if (modelConf >= _inConf &&
        modelBpm >= 60 &&
        modelBpm <= 100 &&
        (bpm - 2 * modelBpm).abs() <= 0.08 * bpm) {
      _slowBpm = modelBpm;
      _slowMs = nowMs;
      _active = false; // a pace just begun stays for SteadyPace's hold
    }
    final doubled = _slowBpm > 0 &&
        nowMs - _slowMs < _doubleMemoryMs &&
        (bpm - 2 * _slowBpm).abs() <= 0.08 * bpm;
    // `fe_fast_double`: the music went double time and the shown tempo, held
    // under the range's top, stayed (audit 190, Paradise City: 214 shown as
    // 107). A calm intro can read the same, and at a show's start it counts as
    // loud: only confidence and [_doubleInMs] stand against it.
    final isTwice = modelConf >= 0.5 &&
        bpm >= 90 &&
        (modelBpm - 2 * bpm).abs() <= 0.08 * modelBpm;
    _twice += (1 - exp(-dt / _doubleTauMs)) * ((isTwice ? 1 : 0) - _twice);
    final twiceQuick = _double && _twice >= _doubleShare && bpm <= maxBpm;
    final quick = twiceQuick ||
        (!doubled &&
            bpm >= (_active ? _minBpm - 6 : _minBpm) &&
            bpm <= maxBpm);
    final wants = loud && sure && quick;
    // [_sinceMs]: since when the other state has been asked for without a break.
    if (wants == _active) {
      _sinceMs = -1;
      return;
    }
    if (_sinceMs < 0) _sinceMs = nowMs;
    final inMs = twiceQuick ? min(_inMs, _doubleInMs) : _inMs;
    if (nowMs - _sinceMs >= (_active ? _outMs : inMs)) {
      _active = !_active;
      _sinceMs = -1;
    }
  }
}
