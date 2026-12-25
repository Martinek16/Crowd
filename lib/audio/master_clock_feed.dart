import 'dart:math' as math;

import 'single_master_clock.dart';

/// Decides what [SingleMasterClock] may believe (issue-175, dark `smc_enabled`).
///
/// The clock itself only filters. Before it, three things made it jump: the
/// same model reading was taken in again on every audio frame, the model's raw
/// tempo went past every guard the tracker has, and at the start the old
/// trackers named a tempo (174-194 BPM) that was wrong six times out of seven.
///
/// So here every reading counts once; the tempo is the tracker's (folded, with
/// its dwell); a beat that is suddenly somewhere else has to repeat itself
/// before the clock moves there; and the start waits for two beats that agree.
///
/// Exactly one clock leads at any time: this one from its first two beats until
/// [coastMs] after the last reading, the old trackers otherwise ([leads]): on a
/// phone where the model does not run, and in music where it hears no beat.
///
/// Pure Dart, injected time.
class MasterClockFeed {
  MasterClockFeed(this.clock, {this.coastMs = 20000});

  final SingleMasterClock clock;

  /// Two beats of the start agree when gap and tempo match within this.
  static const double startTol = 0.15;

  /// The start is held at most this long; then the old trackers take over.
  static const double startHoldMaxMs = 5000;

  /// ... and only this long when the model has not said anything at all (its
  /// first word comes after about 1 s of sound).
  static const double noModelHoldMs = 2500;

  /// ... and up to this long while the sound itself has no steady tempo
  /// ([startSure]).
  static const double startDoubtMaxMs = 10000;

  /// The second witness of a start: how steady the hits that can be heard are
  /// (`TempoSureness`). The model can name a wrong tempo and be sure of it
  /// (0.92 on a live intro, audit 190). Over 312 starts on the 78 recordings
  /// four of the six under 0.6 were wrong, of the rest one in ten. On while
  /// [SingleMasterClock.startFoldBpm], the other guard of the start, is.
  static const double startSure = 0.6;

  static const double startMinConf = 0.10;

  /// ... and for the beat that confirms the first one.
  static const double startAgreeConf = 0.04;

  /// A start made on weaker readings is a guess for its first [startHoldMaxMs]:
  /// when the first reading this sure names a tempo more than [_guessTempo]
  /// away, that one is taken whole and not blended in over some seconds.
  static const double startProofConf = 0.5;
  static const double _guessTempo = 0.06;

  /// The model dates a beat this much after it is heard: it stamps the end of
  /// its analysis window, not the middle (23 ms), plus its own rounding.
  /// Measured on 44 recordings against the reference beats: median 46 ms.
  static const double modelLateMs = 46;

  /// How long the clock runs on without a reading. On four phone shows
  /// (issue-175) 8 s left 55 % of the tempo jumps on the way to the old
  /// trackers and back; 20 s took most of them away, 40 s hardly more.
  final double coastMs;
  static const double _soundRms = 0.005;
  static const double _jumpTempo = 0.08;
  static const double _otherTempo = 0.12;
  static const double _jumpBeat = 0.20;
  static const int _jumpRepeats = 3;
  static const double _octaveMs = 6000;
  static const double _octaveUpMs = 12000;

  static const double _bassTauMs = 4000;
  static const double _bassMin = 1.0;
  static const double _halfwayRatio = 3.0;
  static const double _halfwayHoldMs = 3000;

  double _soundFromMs = -1;
  double _lastReadingMs = -1; // a reading the clock went by
  double _lastHeardMs = -1; // any sure reading
  bool _modelSpoke = false;
  bool _running = false;
  bool _startOver = false;
  bool _startDoubt = false; // the second witness said no, see [startSure]
  bool _doubts = false; // ... on this frame

  double _seenBpm = 0, _seenConf = -1, _seenBeatMs = -1;
  double _startBeatMs = -1, _startPeriodMs = 0;
  bool _startHalves = false;
  int _jumps = 0;
  double _jumpErr = 0;
  double _sub = 0, _bass = 0, _bassMs = 0;
  double _onBeat = 0, _halfway = 0, _halfwayMs = 0;
  bool _otherHalf = false;
  double _octaveFor = 0, _octaveBy = 1, _octaveSinceMs = -1;
  double _foldUntilMs = -1; // the start of the show, see [_beginStart]
  double _guessUntilMs = -1; // see [startProofConf]

  /// The clock has a beat worth showing.
  bool locked(double nowMs) => _running && nowMs - _lastReadingMs <= coastMs;

  /// ... and heard it lately, not only runs on.
  bool fresh(double nowMs) => _running && nowMs - _lastHeardMs <= 2500;

  /// Sound is there but no beat yet: colour A stands and breathes.
  bool holding(double nowMs) =>
      !_running &&
      !_startOver &&
      (_soundFromMs < 0 ||
          nowMs - _soundFromMs <
              (!_modelSpoke
                  ? clock.startNoModelHoldMs
                  : _startDoubt
                  ? startDoubtMaxMs
                  : startHoldMaxMs));

  /// The start waits for steady hits: what the model names now is not to be
  /// remembered either, or the tracker pulls the clock back to it later.
  bool get doubts => _doubts;

  /// The show follows this clock; false = the old trackers.
  bool leads(double nowMs) =>
      clock.enabled && (locked(nowMs) || holding(nowMs));

  /// [newShow] false = only a new song: the start of the show is not held a
  /// second time, the old trackers lead until two beats agree again.
  void reset({bool newShow = true}) {
    if (newShow) _startOver = false;
    _soundFromMs = -1;
    _lastReadingMs = -1;
    _lastHeardMs = -1;
    _modelSpoke = false;
    _startDoubt = false;
    _doubts = false;
    _running = false;
    _seenBpm = 0;
    _seenConf = -1;
    _seenBeatMs = -1;
    _startBeatMs = -1;
    _startPeriodMs = 0;
    _startHalves = false;
    _jumps = 0;
    _jumpErr = 0;
    _sub = 0;
    _bass = 0;
    _bassMs = 0;
    _halfwayMs = 0;
    _octaveFor = 0;
    _octaveBy = 1;
    _octaveSinceMs = -1;
    _foldUntilMs = -1;
    _guessUntilMs = -1;
    _onBeat = 0;
    _halfway = 0;
    _otherHalf = false;
    clock.reset();
  }

  /// One audio frame. [trackerBpm] / [trackerBeatAgeMs] are the tracker's view
  /// of the same reading (null while it has none); [fold] puts a raw tempo in
  /// the allowed range; [sureness] is the second witness (1 = not asked).
  void onFrame({
    required double nowMs,
    required double rms,
    required double? modelBpm,
    required double? modelConf,
    required double? modelBeatAgeMs,
    required double? modelDownAgeMs,
    required double? trackerBpm,
    required double trackerBeatAgeMs,
    required bool trackerHalfBeats,
    required double Function(double) fold,
    required int beatsPerBar,
    double minConf = 0.35,
    double sub = 0,
    double bass = 0,
    double sureness = 1,
  }) {
    if (!nowMs.isFinite) return;
    if (_soundFromMs < 0 && rms >= _soundRms) _soundFromMs = nowMs;
    clock.stepTo(nowMs);
    if (_running && !locked(nowMs)) _stop();
    _doubts =
        !_running &&
        !_startOver &&
        clock.startFoldBpm > 0 &&
        sureness < startSure;
    if (_doubts) _startDoubt = true;
    if (!_startOver && !holding(nowMs)) _startOver = true;

    final fresh = _fresh(nowMs, modelBpm, modelConf, modelBeatAgeMs, minConf);
    if (!_running) {
      if (!fresh) return;
      if (_doubts) {
        _startBeatMs = -1; // two new beats, once the hits are steady
        return;
      }
      // Back after a gap: the tempo from before it is left only the way the
      // tracker leaves it, not on two beats.
      if (_startOver &&
          trackerBpm != null &&
          !_sameTempo(modelBpm!, trackerBpm)) {
        return;
      }
      _start(nowMs, modelBpm!, fold(modelBpm), _seenBeatMs, fold);
      return;
    }
    _weighBass(nowMs, sub, bass);
    if (!fresh) return;
    if (trackerBpm != null) _lastHeardMs = nowMs;
    if (modelDownAgeMs != null && modelDownAgeMs >= 0) {
      clock.noteDownbeat(nowMs - modelDownAgeMs - modelLateMs, nowMs, beatsPerBar);
    }
    // The tracker throws unsure readings away; so does the clock.
    if (trackerBpm == null || trackerBpm <= 0) return;
    final bpm = _octave(nowMs, trackerBpm, modelBpm!, modelConf!, fold);
    if (!_sameTempo(modelBpm, bpm)) {
      // A tempo the tracker is still waiting out (3:2, 4:3, ...). Its beats lie
      // elsewhere: the clock runs on by itself, for [coastMs] at most.
      return;
    }
    _take(
      nowMs: nowMs,
      bpm: bpm,
      beatAtMs: trackerHalfBeats
          ? nowMs - trackerBeatAgeMs - modelLateMs
          : _seenBeatMs,
      conf: modelConf,
      halfBeats: !trackerHalfBeats && modelBpm > 1.7 * bpm,
    );
  }

  /// [raw] names [bpm], or its double or half.
  static bool _sameTempo(double raw, double bpm) {
    for (final by in const [1.0, 2.0, 0.5]) {
      if ((raw / (bpm * by) - 1).abs() <= _otherTempo) return true;
    }
    return false;
  }

  /// Where the bass hits fall. In a half-time drop the model can take the gap
  /// between two kicks for the beat: then every bass hit is halfway and none is
  /// on the beat. Over 526 stretches of 8 s where the clock was right, the bass
  /// halfway was at most 1.7 times that on the beat; where the model was on
  /// the wrong side it was 7 times and more.
  void _weighBass(double nowMs, double sub, double bass) {
    if (!sub.isFinite || !bass.isFinite) return;
    final rise = math.max(0.0, sub - _sub) + math.max(0.0, bass - _bass);
    _sub = sub;
    _bass = bass;
    final dt = (nowMs - _bassMs).clamp(0.0, 200.0);
    _bassMs = nowMs;
    final keep = math.exp(-dt / _bassTauMs);
    _onBeat *= keep;
    _halfway *= keep;
    final phase = clock.beatPhaseFrac;
    if (phase < 0.17 || phase > 0.9) _onBeat += rise;
    if (phase > 0.4 && phase < 0.67) _halfway += rise;
    if (_halfway < _bassMin || _halfway < _halfwayRatio * _onBeat) {
      _halfwayMs = nowMs;
      return;
    }
    if (nowMs - _halfwayMs < _halfwayHoldMs) return;
    _halfwayMs = nowMs;
    _onBeat = 0;
    _halfway = 0;
    _otherHalf = !_otherHalf;
    clock.shiftHalfBeat();
  }

  /// The tracker holds on to the octave it started with, which is right for a
  /// moment of doubt but not for a whole song: a 90 BPM waltz ran at 180. When
  /// the model has plainly said the other octave for [_octaveMs], and that one
  /// is in the allowed range, the clock goes there.
  double _octave(double nowMs, double tracker, double raw, double conf,
      double Function(double) fold) {
    if (_octaveFor <= 0 ||
        (tracker / _octaveFor - 1).abs() > _jumpTempo) {
      _octaveFor = tracker;
      // The tracker's next word in the first seconds is as early as its
      // first one.
      final top = clock.startFoldBpm;
      _octaveBy = nowMs < _foldUntilMs &&
              top > 0 &&
              tracker > top &&
              fold(tracker / 2) == tracker / 2
          ? 0.5
          : 1;
      _octaveSinceMs = -1;
    }
    final by = raw > 1.5 * tracker ? 2.0 : (raw < 0.67 * tracker ? 0.5 : 1.0);
    final plain = conf >= 0.5 &&
        (raw / (tracker * by) - 1).abs() <= _jumpTempo &&
        fold(raw) == raw;
    if (by == _octaveBy) {
      if (plain) _octaveSinceMs = -1;
    } else if (!plain) {
      _octaveSinceMs = -1;
    } else if (_octaveSinceMs < 0) {
      _octaveSinceMs = nowMs;
    } else if (nowMs - _octaveSinceMs >= (by > _octaveBy ? _octaveUpMs : _octaveMs)) {
      _octaveBy = by;
      _octaveSinceMs = -1;
    }
    return tracker * _octaveBy;
  }

  /// True once per reading: the frame maps repeat it until the next one.
  /// A reading under [minConf] is none: the tracker does not take it either.
  /// Only in the first seconds of the show less will do ([startMinConf]): the
  /// model warms up through 0.2 while its beats are already right, and two of
  /// them must agree anyway. Waiting for 0.35 cost 1 s on 44 recordings.
  bool _fresh(double nowMs, double? bpm, double? conf, double? age,
      double minConf) {
    if (bpm == null || conf == null || age == null) return false;
    if (!bpm.isFinite || !conf.isFinite || !age.isFinite) return false;
    if (bpm < 45 || bpm > 250 || conf <= 0 || age < 0 || age > 3000) {
      return false;
    }
    _modelSpoke = true;
    final early = !_running &&
        !_startOver &&
        _soundFromMs >= 0 &&
        nowMs - _soundFromMs < startHoldMaxMs;
    final enough = !early
        ? minConf
        : math.min(minConf, _startBeatMs < 0 ? startMinConf : startAgreeConf);
    if (conf < enough) {
      _octaveSinceMs = -1; // doubt: the other octave has to start again
      return false;
    }
    final beatMs = nowMs - age - modelLateMs;
    if (bpm == _seenBpm &&
        conf == _seenConf &&
        (beatMs - _seenBeatMs).abs() < 3) {
      return false;
    }
    _seenBpm = bpm;
    _seenConf = conf;
    _seenBeatMs = beatMs;
    return true;
  }

  /// Two beats agree: the same tempo, and a whole number of beats (at most two)
  /// between them. While the model names every half beat ([raw] is double) half
  /// a beat will do.
  void _start(double nowMs, double raw, double bpm, double beatMs,
      double Function(double) fold) {
    final period = 60000.0 / bpm;
    final halves = raw > 1.7 * bpm;
    final gap = beatMs - _startBeatMs;
    if (_startBeatMs >= 0 && gap.abs() < 60) {
      _startPeriodMs = period; // the same beat, read better
      _startHalves = halves;
      return;
    }
    if (_startBeatMs >= 0 && gap > 0) {
      final unit = halves || _startHalves ? 0.5 : 1.0;
      final steps = gap / _startPeriodMs / unit;
      final n = steps.roundToDouble();
      if (n >= 1 &&
          n * unit <= 2 &&
          (steps - n).abs() <= startTol &&
          (period / _startPeriodMs - 1).abs() <= startTol) {
        _beginStart(nowMs, bpm, beatMs, fold);
        return;
      }
    }
    _startBeatMs = beatMs;
    _startPeriodMs = period;
    _startHalves = halves;
  }

  /// The first beat of the show, in the lower octave when the tempo is high
  /// (see [SingleMasterClock.startFoldBpm]). Only if that half is still a
  /// tempo the range allows.
  void _beginStart(double nowMs, double bpm, double beatMs,
      double Function(double) fold) {
    final top = clock.startFoldBpm;
    if (!_startOver) _foldUntilMs = nowMs + _octaveUpMs;
    if (_startOver || top <= 0 || bpm <= top || fold(bpm / 2) != bpm / 2) {
      _begin(nowMs, bpm, beatMs);
      return;
    }
    _begin(nowMs, bpm / 2, beatMs);
    // The tracker goes on naming the high one: keep halving it until the model
    // has plainly said the high one for [_octaveUpMs].
    _octaveFor = bpm;
    _octaveBy = 0.5;
    _octaveSinceMs = -1;
  }

  /// No reading for [coastMs]: the next start again needs two beats.
  void _stop() {
    _running = false;
    _startBeatMs = -1;
    _octaveFor = 0;
    _onBeat = 0;
    _halfway = 0;
    _otherHalf = false;
  }

  void _begin(double nowMs, double bpm, double beatMs) {
    clock.seed(bpm: bpm, beatAtMs: beatMs, nowMs: nowMs);
    _running = true;
    _lastReadingMs = nowMs;
    _lastHeardMs = nowMs;
    _halfwayMs = nowMs;
    _jumps = 0;
    _guessUntilMs = _seenConf < startProofConf ? nowMs + startHoldMaxMs : -1;
  }

  void _take({
    required double nowMs,
    required double bpm,
    required double beatAtMs,
    required double conf,
    required bool halfBeats,
  }) {
    _lastReadingMs = nowMs;
    final off = (bpm / clock.bpm - 1).abs();
    final proven = nowMs < _guessUntilMs && conf >= startProofConf;
    if (proven) _guessUntilMs = -1;
    if (off > (proven ? _guessTempo : _jumpTempo)) {
      // The tracker has already waited before it named another tempo.
      _otherHalf = false;
      clock.seed(bpm: bpm, beatAtMs: beatAtMs, nowMs: nowMs);
      _jumps = 0;
      return;
    }
    if (_otherHalf) beatAtMs -= 30000.0 / clock.bpm;
    var err = clock.phaseError(beatAtMs, nowMs, halfBeats: halfBeats);
    if (_otherHalf && err.abs() > 0.35) {
      // The model has come over to the right side by itself.
      _otherHalf = false;
      beatAtMs += 30000.0 / clock.bpm;
      err = clock.phaseError(beatAtMs, nowMs, halfBeats: halfBeats);
    }
    if (err.abs() > _jumpBeat) {
      final same = _jumps > 0 && (err - _jumpErr).abs() < 0.12;
      _jumps = same ? _jumps + 1 : 1;
      _jumpErr = err;
      if (_jumps < _jumpRepeats) return;
      clock.seed(bpm: bpm, beatAtMs: beatAtMs, nowMs: nowMs);
      _jumps = 0;
      return;
    }
    _jumps = 0;
    clock.fusePhase(bpm: bpm, error: err, conf: conf, nowMs: nowMs, ageMs: nowMs - beatAtMs);
  }
}
