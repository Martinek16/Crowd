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
    this.hit = false,
    this.sureness = 1,
  });

  /// How sure we are that a steady tempo plays, 0..1 (`TempoSureness`). Lower
  /// = a higher bar for a change: fewer and softer, never stopped.
  final double sureness;

  /// Shortest time between two changes that [sureness] asks for.
  double get barGapMs =>
      ShowStateEngine.calmGapMs *
      (1 - sureness / ShowStateEngine.sureEnough).clamp(0.0, 1.0);

  /// True on the one frame where the sound comes back after a real quiet
  /// part: the first beat. Effects change on it, whatever their cadence says.
  final bool hit;

  final ShowMode mode;

  /// How sure the engine is of [mode], 0..1. A doubtful mode does less.
  final double sure;

  /// Brightness, 0..1 of the show's own range. Usual music sits at
  /// [ShowStateEngine.normalLevel]; only a sure drop reaches 1.
  final double level;

  /// Audio time at which [mode] began.
  final double sinceMs;

  /// The beat is gone and expected back: effects rest on their low side
  /// (second colour, torch off) and wait. Never longer than
  /// [ShowStateEngine.maxQuietMs].
  bool get holds => mode == ShowMode.quietBeforeDrop && sure >= 0.5;

  /// Silence, or a beat that did not come back: changes continue, but slowly.
  bool get calm => mode == ShowMode.calm && sure >= 0.5;

  /// Whether the effects may show a drop now. A doubtful one is not shown.
  bool get showsDrop => mode == ShowMode.drop && sure >= 0.5;

  /// Whether a colour / torch change may happen now, given the previous one.
  /// Calm never freezes: after [ShowStateEngine.calmGapMs] a change passes.
  bool allowsChange(num nowMs, num lastChangeMs) {
    if (holds) return false;
    if (hit || lastChangeMs <= 0) return true;
    return nowMs - lastChangeMs >=
        (calm ? ShowStateEngine.calmGapMs : barGapMs);
  }
}

/// Combines what the other modules already hear into one [ShowState]
/// (issue-150). Its own listening: the loudness arc and the low end.
///
/// The one rule that matters most (owner): when the beat goes away — usually
/// a rising sound with no kick — the lights go to their low side and wait, and
/// the returning first hit lands on the main colour with the light on. Which
/// hit that is cannot be known for sure when it happens, so the reaction is in
/// two steps: the change is immediate ([ShowState.hit], costs one ordinary
/// change if wrong); the extra brightness of a drop comes only after the low
/// end has stayed for [confirmMs] (mode drop). The live drop detector drives
/// nothing here: it fires about nine false drops a minute (issue-146).
///
/// Brightness moves slowly. Only a confirmed drop, or a real sudden jump or
/// fall of the loudness, moves it fast, and each fast move is charged to the
/// flash budget through [chargeFast]; refused = it glides like any other.
///
/// Pure Dart, injected time.
class ShowStateEngine {
  static const double normalLevel = 0.70;

  /// Longest wait for the beat; then the show is calm (slow changes).
  static const double maxQuietMs = 16000;
  static const double calmGapMs = 8000;

  /// Sureness from here up asks for no bar at all.
  static const double sureEnough = 0.7;

  /// After the first hit the bar is off for this long: the measure looks back
  /// some seconds and has not caught up with the returned beat yet.
  static const double _afterHitMs = 4000;
  static const double dropGapMs = 8000;
  static const double confirmMs = 600;

  /// The loudness arc counts a part as quiet after this long.
  static const double minQuietMs = 1000;

  /// Loudness under this share of the music's, or low end under [_goneLow],
  /// means the beat is gone — after [_goneMs] / [_goneLowMs].
  static const double _holdRel = 0.5;
  static const double _goneMs = 500;
  static const double _goneLow = 0.3;
  static const double _goneLowMs = 1000;

  /// The first hit: low end and loudness of the raw frame, against the music's.
  static const double _hitLow = 0.8;
  static const double _hitRel = 0.6;
  static const double _hitGapMs = 1000; // a stray hit must not spend the real one

  /// Share of the music's mean low end the confirm window needs.
  static const double _confirmLow = 0.8;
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
  double _lowFast = 0; // low end, ~0.3 s
  double _lowRef = 0; // low end of this music, ~20 s
  double _lowGoneSinceMs = -1;
  double _deepSinceMs = -1;
  bool _gone = false; // the beat is gone, a hit is awaited
  double _goneSinceMs = 0;
  double _hitMs = -100000;
  double _confirmSum = 0;
  int _confirmN = 0;
  bool _confirming = false;
  double _calmMs = -100000; // last frame that was calm
  double _startMs = -1;
  double _jumpSinceMs = -1;
  double _silentSinceMs = -1;
  double _dropMs = -100000;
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
    _lowFast = 0;
    _lowRef = 0;
    _lowGoneSinceMs = -1;
    _deepSinceMs = -1;
    _gone = false;
    _goneSinceMs = 0;
    _hitMs = -100000;
    _confirming = false;
    _calmMs = -100000;
    _startMs = -1;
    _jumpSinceMs = -1;
    _silentSinceMs = -1;
    _dropMs = -100000;
    _fastMoveMs = -100000;
    _moving = false;
    _level = normalLevel;
    _mode = ShowMode.normal;
    _sinceMs = 0;
  }

  /// [low] is the raw bass of the frame on any fixed scale.
  ShowState update({
    required double nowMs,
    required double rms,
    required double low,
    required bool silent,
    required bool breath,
    required double bpm,
    double sureness = 1,
  }) {
    final dt = _lastMs < 0 ? 0.0 : ((nowMs - _lastMs) / 1000).clamp(0.0, 0.25);
    _lastMs = nowMs;
    final r = rms.isFinite ? rms.clamp(0.0, 1.0) : 0.0;
    final l = low.isFinite && low > 0 ? low : 0.0;

    // The references follow the music in ~20 s and something much quieter
    // only in ~45 s: a breakdown barely moves them, while a quieter song or a
    // phone moved further away stops reading as "gone". The first seconds only
    // learn the level.
    _fast += (r - _fast) * _alpha(dt, 0.3);
    _lowFast += (l - _lowFast) * _alpha(dt, 0.3);
    if (_ref <= 0) {
      if (!silent) {
        _ref = r;
        _lowRef = l;
        _startMs = nowMs;
        _slow = r;
        _fast = r;
        _lowFast = l;
      }
    } else if (!silent) {
      final warm = nowMs - _startMs < _warmUpMs;
      _ref += (r - _ref) * _alpha(dt, warm ? 1 : (r > _ref ? 20 : 45));
      _lowRef +=
          (l - _lowRef) * _alpha(dt, warm ? 1 : (l > _lowRef ? 20 : 45));
    }
    _slow += (r - _slow) * _alpha(dt, 3);
    final rel = _ref > 0 ? _fast / _ref : 1.0;
    final lowRel = _lowRef > 0 ? _lowFast / _lowRef : 1.0;
    final warm = _startMs < 0 || nowMs - _startMs < _warmUpMs;

    _deepSinceMs = rel < _holdRel
        ? (_deepSinceMs < 0 ? nowMs : _deepSinceMs)
        : -1;
    _lowGoneSinceMs = lowRel < _goneLow
        ? (_lowGoneSinceMs < 0 ? nowMs : _lowGoneSinceMs)
        : -1;
    _silentSinceMs = silent ? (_silentSinceMs < 0 ? nowMs : _silentSinceMs) : -1;
    final longSilent =
        _silentSinceMs >= 0 && nowMs - _silentSinceMs >= _silenceCalmMs;

    // The beat goes: quiet, or no low end for a while.
    final goes = !warm &&
        ((_deepSinceMs >= 0 && nowMs - _deepSinceMs >= _goneMs) ||
            (_lowGoneSinceMs >= 0 && nowMs - _lowGoneSinceMs >= _goneLowMs) ||
            (breath && rel < 0.75));
    final loud = !silent && r >= _hitRel * _ref && l >= _hitLow * _lowRef;
    var hit = false;
    if (_gone) {
      if (loud) {
        _gone = false;
        _deepSinceMs = -1;
        _lowGoneSinceMs = -1;
        if (nowMs - _hitMs >= _hitGapMs) {
          hit = true;
          _hitMs = nowMs;
          _confirming = true;
          _confirmSum = 0;
          _confirmN = 0;
        }
      } else if (rel >= 0.8 && lowRel >= 0.8) {
        _gone = false; // it came back softly
      }
    } else if (goes && nowMs - _hitMs >= confirmMs) {
      _gone = true;
      _goneSinceMs = nowMs;
    }

    // A drop: the low end stayed after the first hit. Speech and a new song
    // after a pause are not drops.
    var newDrop = false;
    if (_confirming) {
      _confirmSum += l;
      _confirmN++;
      if (nowMs - _hitMs >= confirmMs) {
        _confirming = false;
        if (_confirmSum / _confirmN >= _confirmLow * _lowRef &&
            nowMs - _calmMs > _afterCalmMs &&
            nowMs - _dropMs >= dropGapMs) {
          _dropMs = nowMs;
          newDrop = true;
        }
      }
    }
    final beatMs = bpm > 40 && bpm.isFinite ? 60000 / bpm : 500.0;
    final waited = _gone ? nowMs - _goneSinceMs : 0.0;

    final ShowMode mode;
    final double sure;
    final double target;
    final steady = nowMs - _hitMs < _afterHitMs || !sureness.isFinite
        ? 1.0
        : sureness.clamp(0.0, 1.0);
    if (longSilent) {
      mode = ShowMode.calm;
      sure = 1;
      target = normalLevel - 0.30;
    } else if (_gone && waited < maxQuietMs) {
      mode = ShowMode.quietBeforeDrop;
      sure = 1;
      target = normalLevel - 0.20;
    } else if (_gone) {
      // It did not come back: calm, so the show moves again, slowly.
      mode = ShowMode.calm;
      sure = 1;
      target = normalLevel - 0.20;
    } else if (nowMs - _dropMs < 8 * beatMs) {
      mode = ShowMode.drop;
      sure = 0.9;
      target = normalLevel + (1 - normalLevel) * sure;
    } else {
      mode = ShowMode.normal;
      sure = 1;
      final arc = _ref > 0 && !warm ? _slow / _ref - 1 : 0.0;
      target = normalLevel +
          (arc * 0.5).clamp(-0.20, 0.15) -
          0.20 * (1 - steady / sureEnough).clamp(0.0, 1.0);
    }
    // Only real silence spoils the next drop, not a long wait.
    if (longSilent) _calmMs = nowMs;
    if (mode != _mode) _sinceMs = nowMs;
    _mode = mode;

    // Fast only for a confirmed drop or a sudden jump / fall of the loudness.
    final jumped = !silent && _ref > 0 && (rel > 1.8 || rel < 0.35);
    _jumpSinceMs = jumped ? (_jumpSinceMs < 0 ? nowMs : _jumpSinceMs) : -1;
    final sudden = jumped && nowMs - _jumpSinceMs >= _minJumpMs;
    // The sink before a drop is never fast.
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

    return ShowState(
        mode: mode,
        sure: sure,
        level: _level,
        sinceMs: _sinceMs,
        hit: hit,
        sureness: steady);
  }

  static double _alpha(double dt, double tau) => 1 - math.exp(-dt / tau);
}
