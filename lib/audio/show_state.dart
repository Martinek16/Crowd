import 'dart:math' as math;

import '../core/dsp_params.dart';
import 'speech_calm_gate.dart';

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
    this.over = false,
    this.noPulse = false,
    this.maxGapMs = ShowStateEngine.calmGapMs,
    this.pace = CalmStep.none,
    this.guarded = false,
    this.unproven = false,
    this.slowGapMs = 0,
    this.light = ShowLight.usual,
    this.punch = false,
    this.musicRef = 0,
    this.musicNow = 0,
  });

  /// The loudness "the music is over" compares: this music's own level and the
  /// level now (rms, smoothed). Read only by the show log.
  final double musicRef;
  final double musicNow;

  /// How far the pace has stepped down for want of a beat (`scg_enabled`).
  final CalmStep pace;

  /// Shortest time between two changes while [slow]: a bit under four beats.
  final double slowGapMs;

  /// The calm gate is on: it, not a safety net, answers for a missing beat.
  final bool guarded;

  /// A first hit opened the gate and no beat is heard yet: beats count, a
  /// forced change waits (it came 4.5 s after a loud word on a 188 show).
  final bool unproven;

  /// The brightness step the music is on, for `ube_enabled`.
  final ShowLight light;

  /// A sudden hit well above the music of the last seconds, true for
  /// [ShowStateEngine.punchMs]. A lit torch goes to full on it; it changes no
  /// colour and switches nothing on or off.
  final bool punch;

  /// [punch] that a light may follow: not while the beat or the music is gone,
  /// so a spoken word lifts nothing.
  bool get litPunch => punch && !noPulse && light.index >= ShowLight.calm.index;

  /// No beat to follow: colours and torch stand, the brightness breathes.
  bool get locked => pace == CalmStep.hold;

  /// A change every four beats at most.
  bool get slow => pace != CalmStep.none;

  /// No beat is heard, so a forced change would be a change without a reason
  /// (SPEC R1/R6); the brightness breathes instead. Not in a calm part with a
  /// beat: there the nets are what keeps the show from standing still. With
  /// the gate off always false: the nets work as before.
  bool get noForced => guarded && (slow || holds || over || unproven);

  /// The longest a calm or barred state may space two changes. 4 s while there
  /// is any sound (`sst_flow_enabled`): on the owner's phone 24 of the 32
  /// stretches of 6 s and more with loud sound were the 8 s.
  final double maxGapMs;

  /// The music has stopped (`sst_flow_enabled` only): long silence, or a wait
  /// that ran out into a room far quieter than the music. Effects go to their
  /// low side (second colour, torch off) and stay there.
  final bool over;

  /// Sound, but the beat model has heard no beat in it for a while: SPEC R1's
  /// NO PULSE. The brightness breathes and the colour watchdog rests; a change
  /// on a beat or a first hit passes as always. Not for the torch, which has no
  /// brightness to breathe with.
  final bool noPulse;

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
    if (holds || over || locked) return false;
    if (hit || lastChangeMs <= 0) return true;
    if (slow && nowMs - lastChangeMs < slowGapMs) return false;
    return nowMs - lastChangeMs >=
        math.min(calm ? ShowStateEngine.calmGapMs : barGapMs, maxGapMs);
  }
}

/// The brightness steps.
enum ShowLight {
  /// The music is over.
  rest,

  /// The beat is gone and awaited.
  breath,

  /// Nothing to follow: slow breathing.
  open,
  calm,
  usual,
  full,

  /// The climax: a short spell above loud, when the music steps up to it.
  peak,
}

/// The three levels the loudness moves between.
enum _Level { calm, usual, full }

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
/// Brightness has three levels (calm, usual, full) and stays on one until the
/// music really changes; small differences are ignored. It glides between
/// them; only a confirmed drop moves it fast, charged to the flash budget
/// through [chargeFast] (refused = it glides like any other change).
///
/// Pure Dart, injected time.
class ShowStateEngine {
  static const double normalLevel = 0.70;
  static const double calmLevel = 0.50;
  static const double fullLevel = 0.95;

  /// [ShowLight.peak]: how long it lasts, and the shortest time from the start
  /// of one to the start of the next, so it stays rare and never flickers.
  static const double peakMs = 6000;
  static const double peakGapMs = 30000;
  double _peakAtMs = -peakGapMs;

  /// [ShowState.punch]: how long it is reported, the shortest time between
  /// two, and how far above the last seconds and the whole music the sound has
  /// to jump.
  static const double punchMs = 200;
  static const double punchGapMs = 1000;
  static const double _punchRise = 2.0;
  static const double _punchRel = 1.5;
  /// It also has to beat what the last seconds already reached: a slow steady
  /// kick jumps over its own average every time, but not over the kick before.
  static const double _punchOver = 1.15;
  double _punchAtMs = -punchGapMs;

  /// The loudest frame of each of the last half seconds, newest last.
  final List<double> _peaks = [];
  double _peakSlotMs = 0;

  /// A level is kept at least this long before loudness alone may move it.
  static const double levelHoldMs = 4000;

  /// The tempo must stay unsure this long before the bar rises, and once it
  /// has fallen it stays down this long: the pace never goes up and down.
  static const double _barInMs = 3000;
  static const double _barRestMs = 8000;

  /// Longest wait for the beat; then the show is calm (slow changes).
  static const double maxQuietMs = 16000;
  static const double calmGapMs = 8000;

  /// Sureness from here up asks for no bar at all.
  static const double sureEnough = 0.6;
  static const double unsureUnder = 0.35;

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
  static const double _hitGapMs =
      1000; // a stray hit must not spend the real one

  /// Share of the music's mean low end the confirm window needs.
  static const double _confirmLow = 0.8;
  static const double _afterCalmMs = 15000;

  /// This much music before the gate closes makes its level worth keeping.
  static const double _afterMusicMs = 10000;
  static const double _breakGapMs = 3000;

  /// Less low end than this after a hit in a closed gate: it was a word.
  static const double _wordLow = 0.5;
  static const double _warmUpMs = 5000;
  static const double _silenceCalmMs = 1500;

  /// `sst_flow_enabled` (issue-156, dark): lights never wait while music
  /// plays. Measured on the owner's build-185 shows: most of the sticking was
  /// this engine — one change per 8 s on an "unsure" tempo and waits of up to
  /// 16 s for the bass, both with loud music.
  ///  * No bar while music clearly plays: loud, low end there, and the tempo
  ///    was sure within [_sureMemoryMs] (talk and applause have no low end).
  ///  * The wait for the beat ends after `sst_wait_ms` (a riser's length), or
  ///    after [_earlyMs] when it is loud with a clear beat again. The first
  ///    returning hit still counts.
  ///  * A gap shorter than `sst_wait_min_ms` is no wait at all: nothing is
  ///    held, and no hit is forced unless the low end all but vanished. On the bench with a poor microphone, short
  ///    dips tripled the odd steps (173: 1.6 %, 185: 5.0 %, with this 1.8 %).
  static const double _earlyMs = 4000;
  static const double _earlyHeldMs = 2000;
  static const double _overRel = 0.15; // room noise against the music
  static const double _flowGapMs = 4000;
  static const double _clearCutLow = 0.08; // share of the music's low end
  static const double _playRel = 0.7;
  static const double _playLow = 0.6;

  /// `sst_quiet_enabled` (issue-159, dark): music that is only softer keeps
  /// going. The wait and the calm after it were judged against the loud part
  /// before: on the owner's first 186 show nearly every gap over 4 s was a
  /// quiet passage read as "the beat is gone". With this on, a part whose
  /// loudness (3 s) is under [_hitRel] of the music's is no wait, calm is for
  /// silence and a room far below the music only, and changes with sound are
  /// never spaced further than [_quietGapMs] plus one beat. A riser stays loud
  /// and is waited for as before; the returning first hit still counts.
  static const double _quietGapMs = 2000;

  /// Also with `sst_quiet_enabled`: the music is not over while sound goes on
  /// unbroken with the low end this music has, well above the quietest the room
  /// has been. An outro at 7 % of the music's level stood still for 31 s on a
  /// 2026-12-24 show. Talk breaks off and has little low end, an empty room is
  /// its own floor.
  static const double _onEven = 0.5;
  static const double _onLow = 0.4;
  static const double _onRoom = 10;
  static const double _onAfterMs = 3000;
  static const double _onMemoryMs = 2000;

  /// Also with `sst_quiet_enabled`: the model under this for this long is
  /// [ShowState.noPulse]: 3-9 % of the sound on 13 phone shows. It must begin
  /// before the watchdog's 4.5 s are over, and the model itself goes on for
  /// ~3 s after the last beat.
  static const double _pulseConf = 0.3;
  static const double _noPulseMs = 800;

  /// `sst_steady_level_enabled` (issue-159, dark): the loudness alone moves
  /// the brightness only after a long, clear change.
  static const double _steadyHoldMs = 8000;
  static const double _steadyLouderMs = 3000;
  static const double _steadySofterMs = 8000;
  static const double _steadySofterArc = 0.5;

  /// `scg_enabled`: one slow breath without a beat, and the fastest a drop may
  /// lift the brightness, per second.
  static const double breathPeriodMs = 6400;
  static const double _breathDepth = 0.15;
  static const double _fastPerS = 0.70;

  /// With the steady flag the drop light comes only after a real break: a gap
  /// (riser or quiet part) of [_breakMs] and more.
  static const double _breakMs = 4000;

  bool _enabled = false;
  bool get enabled => _enabled;
  bool _flow = false;
  bool _quiet = false;
  bool _steady = false;
  double _waitMs = 8000;
  double _sureMemoryMs = 30000; // `sst_sure_memory_ms`
  double _minWaitMs = 2000; // `sst_wait_min_ms`
  double _lastSureMs = -1;
  double _clearSinceMs = -1;
  bool _waitOver = false; // this wait has ended, a hit is still awaited
  double _lastBreakMs = -100000;
  bool _softer = false; // a quieter part (`sst_quiet_enabled`)

  /// Is there a beat at all (`scg_enabled`, issue-177)?
  final SpeechCalmGate calmGate = SpeechCalmGate();

  /// Music has played: what it was like is kept while the gate is closed, so
  /// its first hit can be told from a loud word.
  bool _afterMusic = false;
  double _musicMs = 0;
  double _breathMs = 0;
  bool _wasDoubtful = false;

  /// Charges one fast brightness step to the flash budget.
  bool Function(int nowMs)? chargeFast;

  double _lastMs = -1;
  double _fast = 0; // rms, ~0.3 s
  double _slow = 0; // rms, ~3 s: the part of the song playing now
  double _ref = 0; // rms of this music, ~20 s
  double _lowFast = 0; // low end, ~0.3 s
  double _lowRef = 0; // low end of this music, ~20 s
  double _pulseMs = -1; // the model last heard a beat
  double _room = double.infinity; // the quietest it has been, ~0.3 s
  double _roomMs = 0;
  double _onSinceMs = -1;
  double _onAtMs = -100000;
  double _lowGoneSinceMs = -1;
  double _deepSinceMs = -1;
  bool _gone = false; // the beat is gone, a hit is awaited
  double _goneSinceMs = 0;
  double _gapLow = 1; // the deepest the low end went in this gap
  double _hitMs = -100000;
  double _confirmSum = 0;
  int _confirmN = 0;
  bool _confirming = false;
  double _calmMs = -100000; // last frame that was calm
  double _startMs = -1;
  double _silentSinceMs = -1;
  double _dropMs = -100000;
  double _fastMoveMs = -100000;
  bool _barred = false; // the tempo is unsure: changes are rare
  double _unsureSinceMs = -1;
  double _barOffMs = -100000;
  _Level _step = _Level.usual;
  double _stepSinceMs = 0;
  double _stepRef = 0; // the loudness that step stands for
  double _louderSinceMs = -1;
  double _softerSinceMs = -1;
  bool _moving = false; // a fast move in progress
  double _level = normalLevel;
  ShowMode _mode = ShowMode.normal;
  double _sinceMs = 0;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = cfgBool(cfg, 'sst_enabled') ?? _enabled;
    if (on != _enabled) reset();
    _enabled = on;
    calmGate.applyRemoteConfig(cfg);
    _flow = cfgBool(cfg, 'sst_flow_enabled') ?? _flow;
    _quiet = cfgBool(cfg, 'sst_quiet_enabled') ?? _quiet;
    _steady = cfgBool(cfg, 'sst_steady_level_enabled') ?? _steady;
    _waitMs =
        cfgDouble(cfg, 'sst_wait_ms')?.clamp(4000.0, maxQuietMs) ?? _waitMs;
    _minWaitMs =
        cfgDouble(cfg, 'sst_wait_min_ms')?.clamp(0.0, 3500.0) ?? _minWaitMs;
    _sureMemoryMs =
        cfgDouble(cfg, 'sst_sure_memory_ms')?.clamp(5000.0, 60000.0) ??
        _sureMemoryMs;
  }

  void reset() {
    _lastMs = -1;
    _fast = 0;
    _slow = 0;
    _ref = 0;
    _lowFast = 0;
    _lowRef = 0;
    _pulseMs = -1;
    _room = double.infinity;
    _roomMs = 0;
    _onSinceMs = -1;
    _onAtMs = -100000;
    _lowGoneSinceMs = -1;
    _deepSinceMs = -1;
    _gone = false;
    _goneSinceMs = 0;
    _hitMs = -100000;
    _confirming = false;
    _calmMs = -100000;
    _startMs = -1;
    _silentSinceMs = -1;
    _dropMs = -100000;
    _peakAtMs = -peakGapMs;
    _punchAtMs = -punchGapMs;
    _peaks.clear();
    _peakSlotMs = 0;
    _fastMoveMs = -100000;
    _moving = false;
    _barred = false;
    _unsureSinceMs = -1;
    _barOffMs = -100000;
    _lastSureMs = -1;
    _clearSinceMs = -1;
    _waitOver = false;
    _softer = false;
    _lastBreakMs = -100000;
    _step = _Level.usual;
    _stepSinceMs = 0;
    _stepRef = 0;
    _louderSinceMs = -1;
    _softerSinceMs = -1;
    _level = normalLevel;
    _mode = ShowMode.normal;
    _sinceMs = 0;
    calmGate.reset();
    _afterMusic = false;
    _musicMs = 0;
    _breathMs = 0;
    _wasDoubtful = false;
  }

  /// [low] is the raw bass of the frame on any fixed scale. [modelConf] is the
  /// beat model's own word, 0 = it hears no beat; null = there is no model.
  ShowState update({
    required double nowMs,
    required double rms,
    required double low,
    required bool silent,
    required bool breath,
    required double bpm,
    double sureness = 1,
    double? beatConf,
    double? modelConf,
    double? chromaEntropy,
  }) {
    final dt = _lastMs < 0 ? 0.0 : ((nowMs - _lastMs) / 1000).clamp(0.0, 0.25);
    _lastMs = nowMs;
    final r = rms.isFinite ? rms.clamp(0.0, 1.0) : 0.0;
    final l = low.isFinite && low > 0 ? low : 0.0;
    final guarded = calmGate.enabled;
    var pace = calmGate.update(
      nowMs: nowMs,
      sureness: sureness,
      beatConf: beatConf,
      chromaEntropy: chromaEntropy,
    );
    if (pace == CalmStep.none && !silent) _musicMs += dt * 1000;
    if (_musicMs >= _afterMusicMs) _afterMusic = true;
    // Talking teaches nothing about how loud the music is.
    final learns = !(pace == CalmStep.hold && _afterMusic);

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
    } else if (!silent && learns) {
      final warm = nowMs - _startMs < _warmUpMs;
      _ref += (r - _ref) * _alpha(dt, warm ? 1 : (r > _ref ? 20 : 45));
      _lowRef += (l - _lowRef) * _alpha(dt, warm ? 1 : (l > _lowRef ? 20 : 45));
    }
    _slow += (r - _slow) * _alpha(dt, 3);
    // The first two seconds of a microphone are no measure of the room, nor is
    // a microphone that gives plain zeros. The floor is forgotten in ~10 min:
    // the phone may be somewhere else by then.
    _roomMs = r > 0 ? _roomMs + dt * 1000 : 0;
    if (_roomMs >= 2000) {
      _room = math.min(_room * math.exp(dt / 600), _fast);
    }
    _onSinceMs =
        !silent &&
            _slow >= _onRoom * _room &&
            _fast >= _onEven * _slow &&
            _lowFast * _ref >= _onLow * _lowRef * _fast
        ? (_onSinceMs < 0 ? nowMs : _onSinceMs)
        : -1;
    if (_onSinceMs >= 0 && nowMs - _onSinceMs >= _onAfterMs) _onAtMs = nowMs;
    final rel = _ref > 0 ? _fast / _ref : 1.0;
    final lowRel = _lowRef > 0 ? _lowFast / _lowRef : 1.0;
    final warm = _startMs < 0 || nowMs - _startMs < _warmUpMs;

    if (_peaks.isEmpty || nowMs - _peakSlotMs >= 500) {
      _peaks.add(r);
      if (_peaks.length > 8) _peaks.removeAt(0);
      _peakSlotMs = nowMs;
    } else {
      _peaks.last = math.max(_peaks.last, r);
    }
    // The two newest hold the hit itself, on its way up.
    var before = 0.0;
    for (var i = 0; i < _peaks.length - 2; i++) {
      before = math.max(before, _peaks[i]);
    }
    if (!silent &&
        !warm &&
        pace != CalmStep.hold &&
        // The frame itself, not `_fast`: smoothed, the jump came 0.2-0.3 s
        // after the hit.
        r >= _punchRise * _slow &&
        r >= _punchRel * _ref &&
        r >= _punchOver * before &&
        nowMs - _punchAtMs >= punchGapMs) {
      _punchAtMs = nowMs;
    }

    _deepSinceMs = rel < _holdRel
        ? (_deepSinceMs < 0 ? nowMs : _deepSinceMs)
        : -1;
    _lowGoneSinceMs = lowRel < _goneLow
        ? (_lowGoneSinceMs < 0 ? nowMs : _lowGoneSinceMs)
        : -1;
    // Very quiet music is not silence: with a clear beat it stays music.
    // Sureness falls only seconds after a song ends, so it needs the level too.
    final still =
        silent && !(_flow && rel >= _holdRel && sureness >= sureEnough);
    _silentSinceMs = still ? (_silentSinceMs < 0 ? nowMs : _silentSinceMs) : -1;
    final longSilent =
        _silentSinceMs >= 0 && nowMs - _silentSinceMs >= _silenceCalmMs;

    // The beat goes: quiet, or no low end for a while.
    final goes =
        !warm &&
        ((_deepSinceMs >= 0 && nowMs - _deepSinceMs >= _goneMs) ||
            (_lowGoneSinceMs >= 0 && nowMs - _lowGoneSinceMs >= _goneLowMs) ||
            (breath && rel < 0.75));
    final loud = !silent && r >= _hitRel * _ref && l >= _hitLow * _lowRef;
    var hit = false;
    final minWait = _flow ? _minWaitMs : 0.0;
    // A short gap still gets its first hit when the low end really went.
    if (_gone) _gapLow = math.min(_gapLow, lowRel);
    final shown =
        _gone && (nowMs - _goneSinceMs >= minWait || _gapLow < _clearCutLow);
    if (_gone) {
      if (loud) {
        _gone = false;
        _deepSinceMs = -1;
        _lowGoneSinceMs = -1;
        if (shown &&
            nowMs - _hitMs >= _hitGapMs &&
            (pace != CalmStep.hold || _afterMusic)) {
          hit = true;
          _hitMs = nowMs;
          _confirming = true;
          _confirmSum = 0;
          _confirmN = 0;
          // Between two sentences it is quiet too, but not for long. Once the
          // gate has closed the music's own level is kept, and a hit up there
          // is the music.
          if (guarded &&
              _afterMusic &&
              (pace == CalmStep.hold ||
                  nowMs - _goneSinceMs >= _breakGapMs)) {
            calmGate.openForHit(nowMs);
            pace = CalmStep.none;
          }
        }
      } else if (rel >= 0.8 && lowRel >= 0.8) {
        _gone = false; // it came back softly
      }
    } else if (goes && nowMs - _hitMs >= confirmMs) {
      _gone = true;
      _goneSinceMs = nowMs;
      _gapLow = lowRel;
    }

    // A drop: the low end stayed after the first hit. Speech and a new song
    // after a pause are not drops.
    var newDrop = false;
    if (_confirming) {
      _confirmSum += l;
      _confirmN++;
      if (nowMs - _hitMs >= confirmMs) {
        _confirming = false;
        final stays = _confirmSum / _confirmN >= _confirmLow * _lowRef;
        if (_confirmSum / _confirmN < _wordLow * _lowRef) calmGate.hitWasNone();
        if (stays &&
            nowMs - _calmMs > _afterCalmMs &&
            (!_steady || nowMs - _lastBreakMs < 3000) &&
            nowMs - _dropMs >= dropGapMs) {
          _dropMs = nowMs;
          newDrop = true;
        }
      }
    }
    final beatMs = bpm > 40 && bpm.isFinite ? 60000 / bpm : 500.0;
    final waited = _gone ? nowMs - _goneSinceMs : 0.0;

    // The bar for a change: up only after a while of unsure tempo, down at
    // once, and then left down for a while.
    final sureRaw = sureness.isFinite ? sureness.clamp(0.0, 1.0) : 1.0;
    if (!warm && !silent && sureRaw >= sureEnough) _lastSureMs = nowMs;
    final playing =
        _flow &&
        !silent &&
        rel >= _playRel &&
        lowRel >= _playLow &&
        _lastSureMs >= 0 &&
        nowMs - _lastSureMs <= _sureMemoryMs;
    _unsureSinceMs = sureRaw < unsureUnder
        ? (_unsureSinceMs < 0 ? nowMs : _unsureSinceMs)
        : -1;
    if (_barred && (sureRaw >= sureEnough || hit || playing)) {
      _barred = false;
      _barOffMs = nowMs;
    } else if (!_barred &&
        !playing &&
        _unsureSinceMs >= 0 &&
        nowMs - _unsureSinceMs >= _barInMs &&
        nowMs - _barOffMs >= _barRestMs &&
        nowMs - _hitMs >= _afterHitMs) {
      _barred = true;
    }

    // With `sst_flow_enabled`: is the wait over although no hit came?
    // A snare-roll riser is loud and clear too: the low end tells them apart.
    _clearSinceMs = rel >= 0.8 && lowRel >= 0.5 && sureRaw >= sureEnough
        ? (_clearSinceMs < 0 ? nowMs : _clearSinceMs)
        : -1;
    if (!_gone) {
      _waitOver = false;
    } else if (_flow &&
        (waited >= _waitMs ||
            (waited >= _earlyMs &&
                _clearSinceMs >= 0 &&
                nowMs - _clearSinceMs >= _earlyHeldMs))) {
      _waitOver = true;
    }
    // With `sst_quiet_enabled`: softer music is neither a wait nor calm.
    final quiet = _flow && _quiet;
    // In at [_hitRel], out only at [_playRel]: a level near the limit must not
    // flap between waiting and playing.
    _softer =
        quiet && !silent && _slow < (_softer ? _playRel : _hitRel) * _ref;
    final softer = _softer;
    // Music (not talk) goes on after the wait: normal changes, not calm ones.
    // Judged over seconds, so a level near the limit does not flap.
    final plays = quiet
        ? !silent && _slow >= _overRel * _ref
        : !silent &&
              _slow >= _hitRel * _ref &&
              (lowRel >= 0.5 || sureRaw >= sureEnough);

    final ShowMode mode;
    var sure = 1.0;
    if (longSilent) {
      mode = ShowMode.calm;
    } else if (_gone &&
        waited >= minWait &&
        !_waitOver &&
        !softer &&
        waited < maxQuietMs) {
      mode = ShowMode.quietBeforeDrop;
    } else if (_gone && waited >= minWait && !((_waitOver || softer) && plays)) {
      // It did not come back: calm, so the show moves again, slowly.
      mode = ShowMode.calm;
    } else if (nowMs - _dropMs < 8 * beatMs) {
      mode = ShowMode.drop;
      sure = 0.9;
    } else {
      mode = ShowMode.normal;
    }
    // Only real silence spoils the next drop, not a long wait.
    if (longSilent) _calmMs = nowMs;
    if (mode != _mode) _sinceMs = nowMs;
    if (_gone && waited >= _breakMs) {
      _lastBreakMs = nowMs;
    }
    _mode = mode;

    // Which of the three levels the music is on.
    void go(_Level to) {
      if (to == _step) return;
      _step = to;
      _stepSinceMs = nowMs;
      _stepRef = _slow;
      _louderSinceMs = -1;
      _softerSinceMs = -1;
    }

    // True once [now] has held for [ms] without a break.
    bool held(double since, double ms) => since >= 0 && nowMs - since >= ms;
    final arc = _ref > 0 ? _slow / _ref : 1.0;
    final wasFull = _step == _Level.full;
    if (newDrop) {
      go(_Level.full);
    } else if (mode == ShowMode.calm ||
        mode == ShowMode.quietBeforeDrop ||
        pace == CalmStep.hold) {
      go(_Level.calm);
    } else if (hit || (_wasDoubtful && pace == CalmStep.none && _slow >= _holdRel * _ref)) {
      // The beat is back, so is the light (SPEC R3).
      go(_Level.usual);
    } else if (!warm) {
      final settled =
          nowMs - _stepSinceMs >= (_steady ? _steadyHoldMs : levelHoldMs);
      // What the step stands for is learnt in its first seconds.
      if (!settled) {
        if (_step == _Level.full) _stepRef = math.max(_stepRef, _slow);
        if (_step == _Level.calm) _stepRef = math.min(_stepRef, _slow);
      }
      final doubtful = _barred || pace == CalmStep.slow;
      final (louder, softer) = switch (_step) {
        _Level.usual => (arc > 1.25, arc < (_steady ? _steadySofterArc : 0.7) || doubtful),
        _Level.full => (false, _slow < 0.8 * _stepRef || doubtful),
        _Level.calm => (
          !doubtful && (_slow > 1.3 * _stepRef || arc > 0.95),
          false,
        ),
      };
      _louderSinceMs = louder
          ? (_louderSinceMs < 0 ? nowMs : _louderSinceMs)
          : -1;
      _softerSinceMs = softer
          ? (_softerSinceMs < 0 ? nowMs : _softerSinceMs)
          : -1;
      if (settled &&
          held(_louderSinceMs, _steady ? _steadyLouderMs : 2000)) {
        go(_step == _Level.calm ? _Level.usual : _Level.full);
      } else if (settled &&
          held(_softerSinceMs, _steady ? _steadySofterMs : 4000)) {
        go(_step == _Level.full ? _Level.usual : _Level.calm);
      }
    }
    // The music has just stepped up to loud, or dropped: that is its peak.
    if (_step == _Level.full &&
        (!wasFull || newDrop) &&
        nowMs - _peakAtMs >= peakGapMs) {
      _peakAtMs = nowMs;
    }
    if (_pulseMs < 0 || modelConf == null || modelConf >= _pulseConf) {
      _pulseMs = nowMs;
    }
    final noPulse = quiet && !silent && nowMs - _pulseMs >= _noPulseMs;
    // Without a sure beat the brightness always moves: a slow breath, on
    // whichever level the light is.
    _breathMs = pace == CalmStep.none && !noPulse ? 0 : _breathMs + dt * 1000;
    _wasDoubtful = pace != CalmStep.none;
    final target =
        switch (_step) {
          _Level.calm => calmLevel,
          _Level.usual => normalLevel,
          _Level.full => fullLevel,
        } -
        _breathDepth *
            (0.5 - 0.5 * math.cos(2 * math.pi * _breathMs / breathPeriodMs));

    if (newDrop &&
        target > _level &&
        (chargeFast?.call(nowMs.round()) ?? true)) {
      _moving = true;
      _fastMoveMs = nowMs;
    }
    if (_moving) {
      final step = (target - _level) * _alpha(dt, 0.10);
      // Neither a rise nor a drop inside the fast window may read as a jump
      // (SPEC R3: 0.08 in 100 ms), even after a late frame.
      final cap = _fastPerS * math.min(dt, 0.1);
      _level += guarded ? step.clamp(-cap, cap) : step;
      if (nowMs - _fastMoveMs >= (guarded ? 1000 : 400)) _moving = false;
    } else {
      // A straight glide that ends exactly on the level and stays there.
      final most = (target > _level ? 0.15 : 0.10) * dt;
      _level += (target - _level).clamp(-most, most);
    }
    _level = _level.clamp(0.0, 1.0);

    final over =
        _flow &&
        (longSilent ||
            (_gone &&
                waited >= _waitMs &&
                _slow < _overRel * _ref &&
                sureRaw < sureEnough &&
                !(_quiet && nowMs - _onAtMs < _onMemoryMs)));
    return ShowState(
      pace: pace,
      guarded: guarded,
      unproven: guarded && calmGate.awaitsProof(nowMs),
      slowGapMs: pace == CalmStep.none
          ? 0
          : (4 * beatMs <= 4500 ? 3.75 : 1.75) * beatMs,
      light: over
          ? ShowLight.rest
          : pace != CalmStep.none
          ? ShowLight.open
          : mode == ShowMode.quietBeforeDrop
          ? ShowLight.breath
          : switch (_step) {
              _Level.calm => ShowLight.calm,
              _Level.usual => ShowLight.usual,
              _Level.full =>
                nowMs - _peakAtMs < peakMs ? ShowLight.peak : ShowLight.full,
            },
      mode: mode,
      sure: sure,
      level: _level,
      punch: nowMs - _punchAtMs < punchMs,
      sinceMs: _sinceMs,
      hit: hit,
      sureness: _barred ? 0 : 1,
      maxGapMs: _flow && !silent
          ? (quiet ? _quietGapMs : _flowGapMs)
          : calmGapMs,
      over: over,
      noPulse: noPulse,
      musicRef: _ref,
      musicNow: _slow,
    );
  }

  static double _alpha(double dt, double tau) => 1 - math.exp(-dt / tau);
}
