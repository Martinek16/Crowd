import 'dart:math' as math;

import '../core/dsp_params.dart';

/// What the music is doing, as every effect sees it (issue-148).
enum ShowMode { normal, quietBeforeDrop, drop, calm }

/// One frame's shared decision. Effects only turn it into a look; none of them
/// listens or decides for itself.
class ShowState {
  const ShowState({
    required this.mode,
    required this.sure,
    required this.level,
    required this.sinceMs,
  });

  final ShowMode mode;

  /// How sure the engine is of [mode], 0..1. A doubtful mode does less.
  final double sure;

  /// Brightness, 0..1 of the show's own range. Usual music sits at
  /// [ShowStateEngine.normalLevel]; only a sure drop reaches 1.
  final double level;

  /// Audio time at which [mode] began.
  final double sinceMs;

  /// Colour (and torch) stay as they are: the breath before a drop. Never
  /// longer than [ShowStateEngine.maxQuietMs].
  bool get holds => mode == ShowMode.quietBeforeDrop && sure >= 0.5;

  /// Talking, a song's end, silence: changes continue, but slowly.
  bool get calm => mode == ShowMode.calm && sure >= 0.5;

  /// Whether the effects may show a drop now. A doubtful one is not shown.
  bool get showsDrop => mode == ShowMode.drop && sure >= 0.5;

  /// Whether a colour / torch change may happen now, given the previous one.
  /// Calm never freezes: after [ShowStateEngine.calmGapMs] a change passes.
  bool allowsChange(num nowMs, num lastChangeMs) {
    if (holds) return false;
    if (!calm || lastChangeMs <= 0) return true;
    return nowMs - lastChangeMs >= ShowStateEngine.calmGapMs;
  }
}

/// Combines what the other modules already hear into one [ShowState]
/// (issue-148). It detects nothing of its own except the loudness arc.
///
/// Inputs: the beat clock's tempo, the raw loudness, the drop edge and the
/// pre-drop breath from the analyzer, silence, and (when a detector gives it)
/// calm with its sureness. Why the drop is re-judged here: the live drop
/// detector fires far more often than music drops, so a drop with no quiet
/// part before it lifts the light only a little, and drops are spaced out.
///
/// Brightness moves slowly. Only a drop, or a real sudden jump or fall of the
/// loudness, moves it fast, and each fast move is charged to the flash budget
/// through [chargeFast]; refused = it glides like any other change.
///
/// Pure Dart, injected time.
class ShowStateEngine {
  static const double normalLevel = 0.70;
  static const double maxQuietMs = 8000;
  static const double calmGapMs = 8000;
  static const double dropGapMs = 8000;

  /// A quiet part is this long at least; a gap between two kicks is not one.
  static const double minQuietMs = 1000;

  /// Loudness under this share of the music's is a quiet part that holds.
  static const double _holdRel = 0.5;
  static const double _dropRel = 0.9;
  static const double _afterCalmMs = 15000;
  static const double _warmUpMs = 5000;
  static const double _minJumpMs = 500;
  static const double _fastGapMs = 2000;
  static const double _silenceCalmMs = 1500;

  bool _enabled = false;
  bool get enabled => _enabled;

  /// Charges one fast brightness step to the flash budget.
  bool Function(int nowMs)? chargeFast;

  double _lastMs = -1;
  double _fast = 0; // rms, ~0.3 s
  double _slow = 0; // rms, ~3 s: the part of the song playing now
  double _ref = 0; // rms of this music, ~20 s
  double _lastQuietMs = -100000; // end of the last real quiet part
  double _lowSinceMs = -1;
  double _deepSinceMs = -1;
  double _calmMs = -100000; // last frame that was calm
  double _startMs = -1;
  double _jumpSinceMs = -1;
  double _silentSinceMs = -1;
  double _breathSinceMs = -1;
  double _dropMs = -100000;
  double _dropSure = 0;
  double _fastMoveMs = -100000;
  bool _moving = false; // a fast move in progress
  double _level = normalLevel;
  ShowMode _mode = ShowMode.normal;
  double _sinceMs = 0;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = cfgBool(cfg, 'sst_enabled') ?? _enabled;
    if (on != _enabled) reset();
    _enabled = on;
  }

  void reset() {
    _lastMs = -1;
    _fast = 0;
    _slow = 0;
    _ref = 0;
    _lastQuietMs = -100000;
    _lowSinceMs = -1;
    _deepSinceMs = -1;
    _calmMs = -100000;
    _startMs = -1;
    _jumpSinceMs = -1;
    _silentSinceMs = -1;
    _breathSinceMs = -1;
    _dropMs = -100000;
    _dropSure = 0;
    _fastMoveMs = -100000;
    _moving = false;
    _level = normalLevel;
    _mode = ShowMode.normal;
    _sinceMs = 0;
  }

  ShowState update({
    required double nowMs,
    required double rms,
    required bool silent,
    required bool dropEdge,
    required bool breath,
    required double bpm,
    bool calm = false,
    double calmSure = 0,
  }) {
    final dt = _lastMs < 0 ? 0.0 : ((nowMs - _lastMs) / 1000).clamp(0.0, 0.25);
    _lastMs = nowMs;
    final r = rms.isFinite ? rms.clamp(0.0, 1.0) : 0.0;

    // Loudness arc. The reference follows the music in ~20 s and a much
    // quieter sound only in ~45 s: a breakdown barely moves it, while a
    // quieter song or a phone moved further away stops reading as "quiet".
    // The first seconds only learn the level, so the show starts at usual.
    _fast += (r - _fast) * _alpha(dt, 0.3);
    if (_ref <= 0) {
      if (!silent) {
        _ref = r;
        _startMs = nowMs;
        _slow = r;
        _fast = r;
      }
    } else if (!silent) {
      final warm = nowMs - _startMs < _warmUpMs;
      _ref += (r - _ref) * _alpha(dt, warm ? 1 : (r > _ref ? 20 : 45));
    }
    _slow += (r - _slow) * _alpha(dt, 3);
    final rel = _ref > 0 ? _fast / _ref : 1.0;
    if (rel < 0.6) {
      if (_lowSinceMs < 0) _lowSinceMs = nowMs;
      if (nowMs - _lowSinceMs >= minQuietMs) _lastQuietMs = nowMs;
    } else {
      _lowSinceMs = -1;
    }

    // Deep quiet while music was playing: the breath before a drop, also when
    // the analyzer does not flag one.
    if (rel < _holdRel && !silent) {
      if (_deepSinceMs < 0) _deepSinceMs = nowMs;
    } else {
      _deepSinceMs = -1;
    }

    _silentSinceMs = silent ? (_silentSinceMs < 0 ? nowMs : _silentSinceMs) : -1;
    final longSilent =
        _silentSinceMs >= 0 && nowMs - _silentSinceMs >= _silenceCalmMs;

    if (breath) {
      if (_breathSinceMs < 0) _breathSinceMs = nowMs;
    } else {
      _breathSinceMs = -1;
    }

    // A drop: sure only after a quiet part and back at the music's loudness
    // (a quieter song stays under it); an unsure one never blocks a sure one
    // that follows.
    if (dropEdge && !silent) {
      // Speech and a new song after a pause are not drops.
      final sure = nowMs - _lastQuietMs <= 3000 &&
              math.max(r, _fast) >= _dropRel * _ref &&
              nowMs - _calmMs > _afterCalmMs
          ? 0.9
          : 0.35;
      if (nowMs - _dropMs >= dropGapMs || sure > _dropSure) {
        _dropMs = nowMs;
        _dropSure = sure;
      }
    }
    final beatMs = bpm > 40 && bpm.isFinite ? 60000 / bpm : 500.0;
    final inDrop = nowMs - _dropMs < 8 * beatMs;

    final ShowMode mode;
    final double sure;
    final double target;
    if (calm || longSilent) {
      mode = ShowMode.calm;
      sure = longSilent ? 1.0 : calmSure.clamp(0.0, 1.0);
      target = normalLevel - 0.30 * sure;
    } else if (inDrop && _dropSure >= 0.5) {
      mode = ShowMode.drop;
      sure = _dropSure;
      target = normalLevel + (1 - normalLevel) * sure;
    } else if ((breath && rel < 0.75 && nowMs - _breathSinceMs < maxQuietMs) ||
        (_deepSinceMs >= 0 &&
            nowMs - _deepSinceMs >= _minJumpMs &&
            nowMs - _deepSinceMs < maxQuietMs &&
            nowMs - _calmMs > _afterCalmMs)) {
      mode = ShowMode.quietBeforeDrop;
      sure = ((1 - rel) / 0.5).clamp(0.0, 1.0);
      target = normalLevel - 0.20 * sure;
    } else {
      mode = ShowMode.normal;
      sure = 1;
      final warm = nowMs - _startMs < _warmUpMs;
      final arc = _ref > 0 && !warm ? _slow / _ref - 1 : 0.0;
      target = normalLevel + (arc * 0.5).clamp(-0.20, 0.15);
    }
    if (mode == ShowMode.calm && sure >= 0.5) _calmMs = nowMs;
    if (mode != _mode) _sinceMs = nowMs;
    final newDrop = mode == ShowMode.drop && _dropMs == nowMs;
    _mode = mode;

    // Fast only for a sure drop or a sudden jump / fall of the loudness.
    final jumped = !silent && _ref > 0 && (rel > 1.8 || rel < 0.35);
    _jumpSinceMs =
        jumped ? (_jumpSinceMs < 0 ? nowMs : _jumpSinceMs) : -1;
    final sudden = jumped && nowMs - _jumpSinceMs >= _minJumpMs;
    // Drops are spaced by [dropGapMs] already. The sink before a drop is
    // never fast.
    final wantsFast = newDrop ||
        (sudden &&
            mode != ShowMode.quietBeforeDrop &&
            nowMs - _fastMoveMs >= _fastGapMs);
    if (wantsFast &&
        (target - _level).abs() >= 0.10 &&
        (chargeFast?.call(nowMs.round()) ?? true)) {
      _moving = true;
      _fastMoveMs = nowMs;
    }

    final up = target > _level;
    if (_moving) {
      _level += (target - _level) * _alpha(dt, 0.10);
      if (nowMs - _fastMoveMs >= 400) _moving = false;
    } else {
      final step = (target - _level) * _alpha(dt, up ? 1.5 : 2.5);
      final max = (up ? 0.12 : 0.08) * dt;
      _level += step.clamp(-max, max);
    }
    _level = _level.clamp(0.0, 1.0);

    return ShowState(mode: mode, sure: sure, level: _level, sinceMs: _sinceMs);
  }

  static double _alpha(double dt, double tau) => 1 - math.exp(-dt / tau);
}
