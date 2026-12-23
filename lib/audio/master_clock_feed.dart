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
/// Pure Dart, injected time.
class MasterClockFeed {
  MasterClockFeed(this.clock);

  final SingleMasterClock clock;

  /// Two beats of the start agree when gap and tempo match within this.
  static const double startTol = 0.15;

  /// The start is held at most this long; then the beat-less path takes over.
  static const double startHoldMaxMs = 5000;

  /// Without any reading of the model for this long the old trackers may feed
  /// the clock (a phone where the model does not run).
  static const double _noModelMs = 5000;

  /// The model dates a beat this much after it is heard: it stamps the end of
  /// its analysis window, not the middle (23 ms), plus its own rounding.
  /// Measured on 44 recordings against the reference beats: median 46 ms.
  static const double modelLateMs = 46;

  /// How long the clock runs on without a reading.
  static const double coastMs = 8000;
  static const double _soundRms = 0.005;
  static const double _jumpTempo = 0.08;
  static const double _jumpBeat = 0.20;
  static const int _jumpRepeats = 3;
  static const double _octaveMs = 6000;

  static const double _bassTauMs = 4000;
  static const double _bassMin = 1.0;
  static const double _halfwayRatio = 3.0;
  static const double _halfwayHoldMs = 3000;

  double _soundFromMs = -1;
  double _lastReadingMs = -1;
  double _lastModelMs = -1;
  bool _running = false;

  double _seenBpm = 0, _seenConf = -1, _seenBeatMs = -1;
  double _startBeatMs = -1, _startPeriodMs = 0;
  int _jumps = 0;
  double _jumpErr = 0;
  double _sub = 0, _bass = 0, _bassMs = 0;
  double _onBeat = 0, _halfway = 0, _halfwayMs = 0;
  bool _otherHalf = false;
  double _octaveFor = 0, _octaveBy = 1, _octaveSinceMs = -1;

  /// The clock has a beat worth showing.
  bool locked(double nowMs) =>
      _running && nowMs - _lastReadingMs <= coastMs;

  /// ... and heard it lately, not only runs on.
  bool fresh(double nowMs) => _running && nowMs - _lastReadingMs <= 2500;

  /// Sound is there but no beat yet: colour A stands and breathes.
  bool holding(double nowMs) =>
      !_running &&
      (_soundFromMs < 0 || nowMs - _soundFromMs < startHoldMaxMs);

  void reset() {
    _soundFromMs = -1;
    _lastReadingMs = -1;
    _lastModelMs = -1;
    _running = false;
    _seenBpm = 0;
    _seenConf = -1;
    _seenBeatMs = -1;
    _startBeatMs = -1;
    _startPeriodMs = 0;
    _jumps = 0;
    _octaveFor = 0;
    _octaveBy = 1;
    _octaveSinceMs = -1;
    _onBeat = 0;
    _halfway = 0;
    _otherHalf = false;
    clock.reset();
  }

  /// One audio frame. [trackerBpm] / [trackerBeatAgeMs] are the tracker's view
  /// of the same reading (null while it has none); [fold] puts a raw tempo in
  /// the allowed range; [oldBpm] / [oldPhase] are the trackers without a model.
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
    double sub = 0,
    double bass = 0,
    double oldBpm = 0,
    double oldPhase = 0,
    double oldConf = 0,
  }) {
    if (!nowMs.isFinite) return;
    if (_soundFromMs < 0 && rms >= _soundRms) _soundFromMs = nowMs;
    clock.stepTo(nowMs);

    final fresh = _fresh(nowMs, modelBpm, modelConf, modelBeatAgeMs);
    if (!_running) {
      if (fresh) {
        _start(nowMs, fold(modelBpm!), _seenBeatMs);
      } else if (_soundFromMs >= 0 &&
          nowMs - _soundFromMs >= _noModelMs &&
          (_lastModelMs < 0 || nowMs - _lastModelMs >= _noModelMs) &&
          oldBpm > 0 &&
          oldConf >= 0.15) {
        _oldReading(nowMs, oldBpm, oldPhase);
      }
      return;
    }
    _weighBass(nowMs, sub, bass);
    if (!fresh) {
      if (oldBpm > 0 &&
          oldConf >= 0.15 &&
          nowMs - _lastModelMs >= _noModelMs &&
          nowMs - _lastReadingMs >= 240) {
        _oldReading(nowMs, oldBpm, oldPhase);
      }
      return;
    }
    if (modelDownAgeMs != null && modelDownAgeMs >= 0) {
      clock.noteDownbeat(nowMs - modelDownAgeMs - modelLateMs, nowMs, beatsPerBar);
    }
    // The tracker throws unsure readings away; so does the clock.
    if (trackerBpm == null || trackerBpm <= 0) return;
    final bpm = _octave(nowMs, trackerBpm, modelBpm!, modelConf!, fold);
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

  /// Where the bass hits fall. In a half-time drop the model can take the gap
  /// between two kicks for the beat: then every bass hit is halfway and none is
  /// on the beat. Over 526 stretches of 8 s where the clock was right, the bass
  /// halfway was at most 1.7 times that on the beat; where the model was on
  /// the wrong side it was 7 times and more.
  void _weighBass(double nowMs, double sub, double bass) {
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
      _octaveBy = 1;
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
    } else if (nowMs - _octaveSinceMs >= _octaveMs) {
      _octaveBy = by;
      _octaveSinceMs = -1;
    }
    return tracker * _octaveBy;
  }

  /// True once per reading: the frame maps repeat it until the next one.
  bool _fresh(double nowMs, double? bpm, double? conf, double? age) {
    if (bpm == null || conf == null || age == null) return false;
    if (!bpm.isFinite || !conf.isFinite || !age.isFinite) return false;
    if (bpm < 45 || bpm > 250 || conf <= 0 || age < 0 || age > 3000) {
      return false;
    }
    _lastModelMs = nowMs;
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

  void _start(double nowMs, double bpm, double beatMs) {
    final period = 60000.0 / bpm;
    final gap = beatMs - _startBeatMs;
    if (_startBeatMs >= 0 && gap.abs() < 60) {
      _startPeriodMs = period; // the same beat, read better
      return;
    }
    if (_startBeatMs >= 0 && gap > 0) {
      final beats = gap / _startPeriodMs;
      final n = beats.roundToDouble();
      if (n >= 1 &&
          n <= 2 &&
          (beats - n).abs() <= startTol &&
          (period / _startPeriodMs - 1).abs() <= startTol) {
        _begin(nowMs, bpm, beatMs);
        return;
      }
    }
    _startBeatMs = beatMs;
    _startPeriodMs = period;
  }

  void _begin(double nowMs, double bpm, double beatMs) {
    clock.seed(bpm: bpm, beatAtMs: beatMs, nowMs: nowMs);
    _running = true;
    _lastReadingMs = nowMs;
    _halfwayMs = nowMs;
    _jumps = 0;
  }

  void _take({
    required double nowMs,
    required double bpm,
    required double beatAtMs,
    required double conf,
    required bool halfBeats,
  }) {
    _lastReadingMs = nowMs;
    if ((bpm / clock.bpm - 1).abs() > _jumpTempo) {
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

  void _oldReading(double nowMs, double bpm, double phase) {
    final beatAt = nowMs - phase.clamp(0.0, 1.0) * 60000.0 / bpm;
    if (!_running) {
      _begin(nowMs, bpm, beatAt);
      return;
    }
    _take(nowMs: nowMs, bpm: bpm, beatAtMs: beatAt, conf: 0.5, halfBeats: false);
  }
}
