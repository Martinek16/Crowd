/// `btl_bridge` (issue-147, dark): keeps the beat through the seconds after a
/// gap, while the model's window is still filling.
///
/// Measured on the engine clip: after the beat returns the model needs about
/// 5 s, and reads eighths meanwhile. Within one song the tempo after a break
/// is nearly always the tempo before it, and the returning kick is the beat:
/// so the grid is put on the first strong low hit at the remembered tempo,
/// corrected by each following hit that lies close to its place, and handed
/// back to the model once both agree for a few hits. If the hits do not fit,
/// it is a new song and the distance between them is the start.
library;

import 'dart:math' as math;

class GapBridge {
  bool _enabled = false;

  static const double _minGapMs = 1500, _gapBeats = 3;
  static const double _refractoryMs = 250, _peakTauMs = 10000;
  static const double _minAttack = 0.15, _strongFrac = 0.5;
  static const double _near = 0.2, _gain = 0.5;
  // A gap is the low band itself going away, not only its attacks.
  static const double _presentFrac = 0.35, _minLevel = 0.1;
  static const double _maxMs = 10000;
  static const int _agreeHits = 4;

  double _lastMs = -1, _lastBass = 0, _peak = 0, _hitMs = -1;
  double _level = 0, _presentMs = -1;
  final List<double> _memory = [];
  bool _gap = false;
  bool _active = false;
  double _bpm = 0, _phase = 0, _sinceMs = 0;
  int _agree = 0, _anchors = 0;
  final List<double> _gaps = [];

  bool get enabled => _enabled;
  bool get active => _enabled && _active;
  double get bpm => _bpm;
  double get phase => _phase;

  /// Grows each time the grid is put down anew.
  int get anchors => _anchors;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final v = cfg['btl_bridge'];
    if (v is num && v.isFinite) _enabled = v >= 0.5;
    if (!_enabled) reset();
  }

  void reset() {
    _lastMs = -1;
    _lastBass = 0;
    _peak = 0;
    _hitMs = -1;
    _level = 0;
    _presentMs = -1;
    _memory.clear();
    _gaps.clear();
    _gap = false;
    _active = false;
    _anchors = 0;
  }

  static double _wrap(double p) => p - p.roundToDouble();

  double _remembered() {
    final s = [..._memory]..sort();
    return s[s.length ~/ 2];
  }

  /// One frame. [bass] is the low band; [bpm] the tempo published this frame;
  /// [modelBpm] and [modelPhase] are null while the model has no reading.
  void onFrame({
    required double nowMs,
    required double bass,
    required double bpm,
    double? modelBpm,
    bool modelSure = false,
    double leadMs = 15,
  }) {
    if (!_enabled || !nowMs.isFinite || !bass.isFinite) return;
    final dt = _lastMs < 0 ? 0.0 : (nowMs - _lastMs).clamp(0.0, 200.0);
    _lastMs = nowMs;
    final attack = math.max(0.0, bass - _lastBass);
    _lastBass = bass;
    _peak *= math.exp(-dt / _peakTauMs);
    final strong = attack >= _minAttack &&
        attack >= _strongFrac * _peak &&
        (_hitMs < 0 || nowMs - _hitMs >= _refractoryMs);
    _peak = math.max(_peak, attack);
    if (_active) _phase = (_phase + dt / 60000.0 * _bpm) % 1.0;

    final period = _memory.isEmpty ? 500.0 : 60000.0 / _remembered();
    _level = math.max(_level * math.exp(-dt / _peakTauMs), bass);
    if (bass >= _minLevel && bass >= _presentFrac * _level) _presentMs = nowMs;
    if (_hitMs >= 0 &&
        nowMs - _presentMs >= math.max(_minGapMs, _gapBeats * period)) {
      _gap = true;
      _active = false;
    }
    if (strong) {
      _onHit(nowMs, bpm, modelSure ? modelBpm : null, leadMs);
      _hitMs = nowMs;
    }
    if (!_active) return;
    // The model hears half of the remembered tempo: the memory was a double.
    final half = modelBpm != null && (modelBpm * 2 - _bpm).abs() <= 0.08 * _bpm;
    if (half) {
      _active = false;
      _memory.clear();
    }
    if (nowMs - _sinceMs >= _maxMs) _active = false;
    if (strong && modelBpm != null && modelSure) {
      // The model is sure of the tempo again: its own beat is the better one.
      final agrees = (modelBpm - _bpm).abs() <= 0.06 * _bpm;
      _agree = agrees ? _agree + 1 : 0;
      if (_agree >= _agreeHits) _active = false;
    }
  }

  /// Eight or more hits read at nearly one tempo, the last ones included.
  bool _steady() {
    if (_memory.length < 8) return false;
    final m = _remembered();
    final close = _memory.where((b) => (b - m).abs() <= 0.04 * m).length;
    // And lately too: a song that speeds up has no tempo to carry over.
    final lately = _memory
        .sublist(_memory.length - 8)
        .where((b) => (b - m).abs() <= 0.04 * m)
        .length;
    return close >= 0.6 * _memory.length && lately >= 6;
  }

  void _onHit(double nowMs, double bpm, double? sureBpm, double leadMs) {
    if (_gap) {
      _gap = false;
      if (!_steady()) return; // nothing sure to bridge with
      final before = _remembered();
      // A model that is sure of this tempo was never lost: leave it alone.
      if (sureBpm != null && (sureBpm - before).abs() <= 0.06 * before) return;
      _bpm = before;
      _place(nowMs, leadMs);
      return;
    }
    if (!_active) {
      // Tempo memory: only what is published while the low hits keep coming.
      if (_hitMs >= 0 && bpm >= 60 && bpm <= 200) {
        _memory.add(bpm);
        if (_memory.length > 48) _memory.removeAt(0);
      }
      return;
    }
    final error = _wrap(_phase);
    if (error.abs() <= _near) _phase = (_phase - _gain * error) % 1.0;
    _gaps.add(nowMs - _hitMs);
    if (_gaps.length > 4) _gaps.removeAt(0);
    if (_gaps.length == 4) _checkNewSong(nowMs, leadMs);
  }

  /// Four evenly spaced hits that are not the old tempo, nor half or double of
  /// it: a new song, so start from their distance.
  void _checkNewSong(double nowMs, double leadMs) {
    final s = [..._gaps]..sort();
    final mid = (s[1] + s[2]) / 2;
    if (mid <= 0 || s.first < 0.93 * mid || s.last > 1.07 * mid) return;
    var next = 60000.0 / mid;
    while (next < 80) {
      next *= 2;
    }
    while (next > 170) {
      next /= 2;
    }
    for (final k in const [0.5, 1.0, 2.0]) {
      if ((next - k * _bpm).abs() <= 0.07 * k * _bpm) return;
    }
    _bpm = next;
    _memory.clear();
    _place(nowMs, leadMs);
  }

  void _place(double nowMs, double leadMs) {
    _active = true;
    _sinceMs = nowMs;
    _phase = (leadMs * _bpm / 60000.0) % 1.0;
    _agree = 0;
    _gaps.clear();
    _anchors++;
  }
}
