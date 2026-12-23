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
  /// starts in talking changed twice before the 2 s were over. On the phone
  /// the model is late or unsure for some seconds over clear music, and this
  /// stood there (audit 190): `scg_first_hold_ms` waits longer.
  static const double _holdFirstMs = 300;

  /// The model alone, this long at `scg_open_conf` or surer, ends a hold: the
  /// tempo measure can stay middling for a minute while the model hears the
  /// beat (audit 190, November Rain).
  static const double _openConfMs = 1000;
  static const double _holdOutMs = 1000;

  static const double _slowUnder = 0.60;
  static const double _slowUntil = 0.75;
  static const double _slowInMs = 1500;
  static const double _slowOutMs = 1500;

  /// From here up a hold ends in the usual pace at once; between
  /// [_holdUntil] and this it ends in the slow one (a sung word, a jingle).
  static const double _surely = 0.90;
  static const double _surelyMs = 600;

  /// Chroma entropy above this is no harmony: consonants, clapping, noise.
  static const double noisyChroma = 0.88;
  static const double speechLikely = 0.60;

  /// A model that names no tempo says "no beat"; after this long without one
  /// (also: no model on this phone) the tempo measure decides alone.
  static const double _modelGoneMs = 10000;

  /// After a first hit the measures need this long to hear the new beat.
  static const double _afterHitMs = 4000;

  /// The place for a speech classifier: 0..1, null = no answer. Asked once per
  /// frame, so it must return its last result and never compute here.
  double? Function(double nowMs)? speechScore;

  bool _enabled = false;
  bool get enabled => _enabled;

  double _firstHoldMs = _holdFirstMs;
  double _openConf = 0; // 0 = only the mean of both measures opens
  double _confMs = 0;
  double _score = -1;
  double _lastMs = -1;
  double _holdMs = 0;
  double _slowMs = 0;
  double _okMs = 0;
  double _sureMs = 0;
  double _openUntilMs = -1;
  double _proofUntilMs = -1;
  double _modelMs = -1;
  bool _proven = false; // a beat has been sure once
  CalmStep _step = CalmStep.none;

  CalmStep get step => _step;

  /// The smoothed evidence for a beat, 0..1 (telemetry).
  double get score => _score < 0 ? 1 : _score;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = cfgBool(cfg, 'scg_enabled') ?? _enabled;
    if (on != _enabled) reset();
    _enabled = on;
    _firstHoldMs =
        cfgDouble(cfg, 'scg_first_hold_ms')?.clamp(300.0, 20000.0) ??
            _firstHoldMs;
    final open = cfgDouble(cfg, 'scg_open_conf');
    if (open != null) _openConf = open <= 0 ? 0 : open.clamp(0.5, 0.99);
  }

  void reset() {
    _score = -1;
    _lastMs = -1;
    _holdMs = 0;
    _slowMs = 0;
    _okMs = 0;
    _sureMs = 0;
    _confMs = 0;
    _openUntilMs = -1;
    _proofUntilMs = -1;
    _modelMs = -1;
    _proven = false;
    _step = CalmStep.none;
  }

  /// The music's own first hit came back: open at once, before the measures
  /// (they look back some seconds) agree.
  void openForHit(double nowMs) {
    _go(CalmStep.none);
    _openUntilMs = nowMs + _afterHitMs;
    _proofUntilMs = _openUntilMs + _holdInMs;
  }

  /// Open on a hit's word alone: no beat is heard yet. Ends when one is, or
  /// when the measures have had their time.
  bool awaitsProof(double nowMs) =>
      nowMs < _proofUntilMs && score < _slowUntil;

  /// The low end did not stay after the hit: it was a loud word, close again.
  void hitWasNone() {
    if (_openUntilMs < 0) return;
    _openUntilMs = -1;
    if (_score < _holdUnder) _holdMs = _holdInMs;
  }

  /// [beatConf] is null while the model names no tempo (the phones send 0 for
  /// both then: the caller makes it null); [chromaEntropy] is
  /// null or 0 where the platform sends none.
  CalmStep update({
    required double nowMs,
    required double sureness,
    double? beatConf,
    double? chromaEntropy,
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
    _confMs = _openConf > 0 && beatConf != null && beatConf >= _openConf
        ? math.min(_confMs + dt, _openConfMs)
        : 0;
    if (nowMs < _openUntilMs) return _step;
    if (_confMs >= _openConfMs) {
      _proven = true;
      _go(CalmStep.none);
      return _step;
    }

    final speech = speechScore?.call(nowMs);
    final noisy =
        (chromaEntropy != null && chromaEntropy > noisyChroma) ||
        (speech != null && speech >= speechLikely);
    _holdMs = _count(
      _holdMs,
      _score < (noisy ? _holdUnderNoisy : _holdUnder),
      dt,
      _proven ? _holdInMs : math.max(_holdInMs, _firstHoldMs),
    );
    _slowMs = _count(_slowMs, _score < _slowUnder, dt, _holdInMs);
    // The tempo measure starts at 1 before it has heard anything.
    if (beatConf != null && beatConf >= 0.5 && _score >= _holdUntil) {
      // What piled up while waiting for this must not close it now.
      if (!_proven && _holdMs >= _holdInMs) _holdMs = 0;
      _proven = true;
    }
    final inMs = _proven ? _holdInMs : _firstHoldMs;
    if (_holdMs >= inMs && _step != CalmStep.hold) {
      _go(CalmStep.hold);
    } else if (_step == CalmStep.none && _slowMs >= _slowInMs) {
      _go(CalmStep.slow);
    }
    if (_step == CalmStep.none) return _step;
    final hold = _step == CalmStep.hold;
    _okMs = _score >= (hold ? _holdUntil : _slowUntil) ? _okMs + dt : 0;
    _sureMs = _score >= _surely ? _sureMs + dt : 0;
    if (_sureMs >= _surelyMs || (!hold && _okMs >= _slowOutMs)) {
      _go(CalmStep.none);
    } else if (hold && _okMs >= _holdOutMs) {
      _go(CalmStep.slow);
    }
    return _step;
  }

  void _go(CalmStep to) {
    if (_step == CalmStep.hold || to == CalmStep.none) _holdMs = 0;
    if (to == CalmStep.none) _slowMs = 0;
    _okMs = 0;
    _sureMs = 0;
    _step = to;
  }

  /// Counts up while [low], down twice as fast: one clear word or note does
  /// not start the wait again.
  static double _count(double ms, bool low, double dt, double cap) =>
      low ? math.min(ms + dt, cap) : math.max(0, ms - 2 * dt);

  static double _unit(double v, double bad) =>
      v.isFinite ? v.clamp(0.0, 1.0) : bad;
}
