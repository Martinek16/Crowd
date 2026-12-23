import 'dart:math' as math;

import '../core/dsp_params.dart';

/// How far the show has stepped down from the usual pace.
enum CalmStep {
  /// A beat is there: the usual pace.
  none,

  /// The beat is doubtful: a change every four beats, on the grid.
  slow,

  /// No beat: talking, a crowd, an open sound. Nothing changes.
  hold,
}

/// Is there a beat to light at all? (issue-177, `scg_enabled`, dark.)
///
/// Owner 2026-12-23: without a reliable beat, colours and the torch stand and
/// only the brightness breathes slowly. The gate does not recognise words: it
/// asks two measures the engine already has, the beat model's confidence and
/// the steady-tempo measure (`TempoSureness`), and steps down when both fall.
/// Either alone is not enough: the model is unsure in a waltz, and the tempo
/// measure stays high in soft piano.
///
/// A separate speech classifier can be plugged in later through [speechScore];
/// like a noisy harmony it only makes the gate quicker to close, so a wrong
/// answer from it can never stop music with a clear beat.
///
/// Levels fitted on the 78 bench tracks (work/issue-177.md). Pure Dart,
/// injected time.
class SpeechCalmGate {
  /// The evidence falls slowly and comes back fast: the beat's return is what
  /// must not be missed.
  static const double _fallMs = 1000;
  static const double _riseMs = 300;

  static const double _holdUnder = 0.50;
  static const double _holdUnderNoisy = 0.60;
  static const double _holdUntil = 0.70;
  static const double _holdInMs = 2000;

  /// Before any beat was sure there is nothing to be patient for: a show that
  /// starts in talking changed twice before the 2 s were over.
  static const double _holdFirstMs = 300;
  static const double _holdOutMs = 1000;

  /// The slow pace also asks for drums: how much the lowest band moves (its
  /// spread over 2 s, 0..0.3) counts [_drumWeight] times as much as the
  /// evidence. A guitar alone has a clear tempo and is still a calm part
  /// (SPEC R1: "breakdown without drums").
  static const double _drumTauMs = 2000;
  static const double _drumMost = 0.30;
  static const double _drumWeight = 2.7;
  static const double _drumUnknown = 0.26;
  static const double _slowUnder = 1.30;
  static const double _slowUntil = 1.40;
  static const double _slowInMs = 1500;
  static const double _slowOutMs = 1500;

  /// From here up a hold ends at once; between [_holdUntil] and this it takes
  /// [_holdOutMs] (a sung word, a jingle).
  static const double _surely = 0.90;
  static const double _surelyMs = 600;

  /// Chroma entropy above this is no harmony: consonants, clapping, noise.
  static const double noisyChroma = 0.88;
  static const double speechLikely = 0.60;

  /// A model that names no tempo says "no beat"; one that is silent for longer
  /// than this is not running, and the tempo measure decides alone.
  static const double _modelGoneMs = 10000;

  /// After a first hit the measures need this long to hear the new beat.
  static const double _afterHitMs = 4000;

  /// The place for a speech classifier: 0..1, null = no answer. Asked once per
  /// frame, so it must return its last result and never compute here.
  double? Function(double nowMs)? speechScore;

  bool _enabled = false;
  bool get enabled => _enabled;

  double _score = -1;
  double _lastMs = -1;
  double _holdMs = 0;
  double _slowMs = 0;
  double _okMs = 0;
  double _sureMs = 0;
  double _openUntilMs = -1;
  double _modelMs = -1;
  double _lowMean = -1;
  double _lowSq = 0;
  bool _proven = false; // a beat has been sure once
  CalmStep _step = CalmStep.none;

  CalmStep get step => _step;

  /// The smoothed evidence for a beat, 0..1 (telemetry).
  double get score => _score < 0 ? 1 : _score;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = cfgBool(cfg, 'scg_enabled') ?? _enabled;
    if (on != _enabled) reset();
    _enabled = on;
  }

  void reset() {
    _score = -1;
    _lastMs = -1;
    _holdMs = 0;
    _slowMs = 0;
    _okMs = 0;
    _sureMs = 0;
    _openUntilMs = -1;
    _modelMs = -1;
    _lowMean = -1;
    _lowSq = 0;
    _proven = false;
    _step = CalmStep.none;
  }

  /// The music's own first hit came back: open at once, before the measures
  /// (they look back some seconds) agree.
  void openForHit(double nowMs) {
    _go(CalmStep.none);
    _openUntilMs = nowMs + _afterHitMs;
  }

  /// The low end did not stay after the hit: it was a loud word, close again.
  void hitWasNone() {
    if (_openUntilMs < 0) return;
    _openUntilMs = -1;
    if (_score < _holdUnder) _holdMs = _holdInMs;
  }

  /// [beatConf] is null while the model names no tempo; [chromaEntropy] is
  /// null or 0 where the platform sends none. [lowBand] is the lowest band as
  /// the platform levels it, 0..1.
  CalmStep update({
    required double nowMs,
    required double sureness,
    double? beatConf,
    double? chromaEntropy,
    double? lowBand,
  }) {
    if (!_enabled) return CalmStep.none;
    final dt = _lastMs < 0 ? 0.0 : (nowMs - _lastMs).clamp(0.0, 250.0);
    _lastMs = nowMs;
    final sure = _unit(sureness, 1);
    if (beatConf != null) _modelMs = nowMs;
    final model = _modelMs >= 0 && nowMs - _modelMs <= _modelGoneMs;
    final raw = model ? (sure + _unit(beatConf ?? 0, 0)) / 2 : sure;
    _score = _score < 0
        ? raw
        : _score + (raw - _score) * (1 - math.exp(-dt / (raw > _score ? _riseMs : _fallMs)));
    final pace = _score + _drumWeight * _drums(lowBand, dt);
    if (nowMs < _openUntilMs) return _step;

    final speech = speechScore?.call(nowMs);
    final noisy =
        (chromaEntropy != null && chromaEntropy > noisyChroma) ||
        (speech != null && speech >= speechLikely);
    _holdMs = _count(_holdMs, _score < (noisy ? _holdUnderNoisy : _holdUnder), dt);
    _slowMs = _count(_slowMs, pace < _slowUnder, dt);
    // The tempo measure starts at 1 before it has heard anything.
    if (beatConf != null && beatConf >= 0.5 && _score >= _holdUntil) {
      _proven = true;
    }
    final inMs = _proven ? _holdInMs : _holdFirstMs;
    if (_holdMs >= inMs && _step != CalmStep.hold) {
      _go(CalmStep.hold);
    } else if (_step == CalmStep.none && _slowMs >= _slowInMs) {
      _go(CalmStep.slow);
    }
    if (_step == CalmStep.none) return _step;
    final hold = _step == CalmStep.hold;
    _sureMs = _score >= _surely ? _sureMs + dt : 0;
    if (hold) {
      _okMs = _score >= _holdUntil ? _okMs + dt : 0;
      if (_sureMs >= _surelyMs || _okMs >= _holdOutMs) {
        _go(pace >= _slowUntil ? CalmStep.none : CalmStep.slow);
      }
    } else {
      _okMs = pace >= _slowUntil ? _okMs + dt : 0;
      if (_okMs >= _slowOutMs) _go(CalmStep.none);
    }
    return _step;
  }

  double _drums(double? low, double dt) {
    if (low == null || !low.isFinite) return _drumUnknown;
    if (_lowMean < 0) {
      _lowMean = low;
      _lowSq = low * low;
      // Nothing heard yet is no sign of a part without drums.
      _lowSq += _drumMost * _drumMost;
    }
    final k = 1 - math.exp(-dt / _drumTauMs);
    _lowMean += (low - _lowMean) * k;
    _lowSq += (low * low - _lowSq) * k;
    final spread = math.sqrt(math.max(0, _lowSq - _lowMean * _lowMean));
    return math.min(spread, _drumMost);
  }

  void _go(CalmStep to) {
    if (to != CalmStep.hold) _holdMs = 0;
    if (to == CalmStep.none) _slowMs = 0;
    _okMs = 0;
    _sureMs = 0;
    _step = to;
  }

  /// Counts up while [low], down twice as fast: one clear word or note does
  /// not start the wait again.
  static double _count(double ms, bool low, double dt) =>
      low ? math.min(ms + dt, _holdInMs) : math.max(0, ms - 2 * dt);

  static double _unit(double v, double bad) =>
      v.isFinite ? v.clamp(0.0, 1.0) : bad;
}
