/// Which period and phase best EXPLAIN the attacks we heard (§6.5).
///
/// The question the tempo estimate never asks. A resonator bank answers "how
/// strongly does the signal repeat at this rate"; this asks "if the beat were
/// here, how much of what we heard would it account for, and how much of the
/// grid would be filled". The difference matters because of one measured case:
///
/// > A hi-hat on eighths is a real transient, and it does not move where the
/// > beat is. Counted as a beat it doubles the attack rate straight through the
/// > 3/s density guard — measured on the golden click with hats, the engine sat
/// > in HOLD for 98 % of the track and every swap in the piece fell inside the
/// > breakdown, where the hats stop. The show ran exactly when the music was
/// > absent.
///
/// This module does not classify the hi-hat. It does not measure timbre at all.
/// It finds the period and phase that explain the stream best, and the hats are
/// simply **between** the beats it picks. Measured on both golden traces:
///
/// ```
/// trace            picks          precision   per decision (AOT)
/// click kick       120.25 bpm     1.000       75-92 us
/// click kick+hat   120.25 bpm     0.548       137-152 us
/// worst case (64 events in an 8 s window)     251 us
/// ```
///
/// [precision] is the diagnostic: on kick-only material the winning grid
/// explains every attack, on hi-hat material exactly half of them.
///
/// **Condition of use (§6.5-a), and it cannot be simplified away.** The measure
/// does not solve the octave and never will: on hi-hat material 240 BPM scores
/// F = 0.969 against 120 BPM's 0.708, because it explains the hats too. The
/// legal tempo range and the log-normal prior are PARTS of the mechanism. Take
/// them out and you do not get a simpler measure, you get a metronome on
/// eighths.
///
/// Dark: `bex_enabled = 0`. Nothing reads this yet — the first build wires it
/// ALONGSIDE the density guard so both numbers can be measured on the same
/// material before either is removed.
library;

import 'dart:math';

/// What the window says, when it says anything.
class BeatExplanation {
  /// §6.5-a. The prior may break a tie; it may not beat the evidence.
  ///
  /// **And on the hi-hat case it does neither, because the RANGE gets there
  /// first.** 240 BPM is outside 40-220, so it is not a candidate at all:
  /// measured on this module, every sigma from 0.55 to 2.0 picks 120.25 BPM on
  /// kick-and-hi-hat material, with the same score to three decimals. An
  /// earlier analysis said 0.80 was the weakest that worked — it had evaluated
  /// 240 BPM explicitly, outside the candidate grid the mechanism actually
  /// searches. A number measured against something the mechanism cannot do.
  ///
  /// What the prior IS for: octave pairs where both halves are legal — 87/174,
  /// 100/200, 60/120. There it tilts, and a strong prior tilts the wrong way:
  ///
  /// ```
  /// sigma   174 BPM   87 BPM   tilt toward the WRONG half
  /// 0.55    0.796     0.843    5.9 %
  /// 0.80    0.898     0.922    2.7 %
  /// 1.10    0.945     0.958    1.4 %   <-- chosen
  /// ```
  ///
  /// So the weakest useful value, not the most comfortable: nothing measured
  /// needs a stronger one, and a stronger one would read drum'n'bass at half
  /// tempo systematically. A real 174 BPM trace settles whether even 1.4 % is
  /// too much (OPEN, item 5).
  static const double kDefaultSigma = 1.10;

  /// §5.3's tempo range. Part of the mechanism, not a convenience.
  static const double kMinBpm = 40;
  static const double kMaxBpm = 220;

  /// Log-spaced, because a fixed BPM step is coarse at 40 and absurd at 220.
  static const int kCandidates = 128;

  /// §6.5-f. The takeover rule is STABILITY, not a threshold.
  ///
  /// The score separates material — 0.94 a clean kick, 0.64 hi-hats, 0.49 a
  /// held tone, 0.41 applause — but 0.15 between the two that matter is too
  /// narrow a gap to hang a decision on, and tuning inside it is tuning to
  /// synthetic material. Stability is dimensionless: a held tone and applause
  /// cannot produce the SAME period four decisions running, because their
  /// winners thrash; dance music produces it immediately. Same idea as the
  /// evidence rule for minting epochs, which has already earned its keep.
  ///
  /// The score stays as a FLOOR, not as the arbiter — and the floor has to be
  /// 0.55 rather than 0.45, because stability ALONE does not do the job:
  ///
  /// ```
  /// N=4  floor 0.45   held tone takes over on 27 % of decisions   <- fails
  /// N=8  floor 0.45   held tone 14 %, applause 0 %                <- fails
  /// N=4  floor 0.55   held tone 1 % (one stretch at 209 BPM)      <- fails
  /// N=8  floor 0.55   held tone 0 %, applause 0 %                 <- shipped
  /// ```
  ///
  /// Why stability alone is not enough, measured rather than assumed:
  /// consecutive decisions are 250 ms apart inside an 8 s window, so they share
  /// 97 % of their events and are NOT independent. "The same answer four times"
  /// is nearly free, and a Poisson stream at 5.9 attacks/s produces it by
  /// chance. Eight decisions (2 s) plus a floor the noise cannot reach is what
  /// separates them.
  ///
  /// With N=8 and floor 0.55, on 30 s of each material:
  ///
  /// ```
  /// material              first takeover      share of decisions   bpm
  /// click 120 kick        14th (3.5 s)        89 %                 120.0
  /// click 120 kick+hat    11th (2.75 s)       92 %                 120.0
  /// song 97.5 kick        18th (4.5 s)        80 %                  97.5
  /// song 160 kick+hat     14th (3.5 s)        88 %                 160.0
  /// held tone 5.9/s       NEVER                0 %                    -
  /// applause 12/s         NEVER                0 %                    -
  /// ```
  /// §6.5-h — precision weighted by attack strength. ON by default.
  ///
  /// Session 59518c62 held **187.2 BPM for fifteen minutes** while the Dart
  /// detector said ~125. 187.2 / 125 = 1.498 — a 3:2 error, not an octave, so
  /// none of the four octave guards could fold it and the log-normal prior
  /// barely separates 187 from 125.
  ///
  /// A 1.5x grid lives on WEAK events: it explains eighths, syncopations and
  /// transitions, and touches only every third strong beat. Counting events
  /// equally, it wins. Weighting precision by the energy each event carries —
  /// the same principle §6.5-d already applies to the PHASE — takes that away:
  ///
  /// ```
  /// weak events at   unweighted   weighted
  /// 0.33 x kick      187.5        125.0
  /// 0.50 x kick      187.5        125.0
  /// 0.67 x kick      187.5        187.5   <- the boundary, and it is honest
  /// ```
  ///
  /// The last row is not a failure: when the off-beat events carry two thirds
  /// of the kick's energy, the faster grid really does explain most of the
  /// music, and a measure that still said 125 would be asserting something the
  /// signal does not support.
  ///
  /// What it costs elsewhere, measured on the same four materials: the hi-hat
  /// case gets MORE confident (score 0.640 -> 0.741, precision 0.485 -> 0.612,
  /// because hats carry little energy), a clean click is unchanged, and a held
  /// tone goes 0.469 -> 0.490 — still under the 0.55 floor, but the margin
  /// narrows from 0.081 to 0.060 and that is the number to watch.
  static const bool kDefaultWeighted = true;

  static const int kDefaultStableN = 8;
  static const double kDefaultStableTolFrac = 0.02;
  static const double kDefaultScoreFloor = 0.55;

  bool _enabled = false;
  bool _weighted = kDefaultWeighted;
  int _stableN = kDefaultStableN;
  double _stableTol = kDefaultStableTolFrac;
  double _scoreFloor = kDefaultScoreFloor;
  final List<int> _recent = <int>[];
  double _sigma = kDefaultSigma;
  int _windowUs = 8000000;
  int _tolDiv = 12;
  int _minEvents = 4;

  final List<int> _events = <int>[];
  final List<double> _strength = <double>[];
  final List<int> _periodUs = <int>[];
  final List<double> _prior = <double>[];

  BeatExplanation() {
    _buildCandidates();
  }

  bool get enabled => _enabled;

  void _buildCandidates() {
    _periodUs.clear();
    _prior.clear();
    for (var i = 0; i < kCandidates; i++) {
      final f = i / (kCandidates - 1);
      final bpm = kMinBpm * pow(kMaxBpm / kMinBpm, f);
      _periodUs.add((60000000 / bpm).round());
      final z = log(bpm / 120.0) / _sigma;
      _prior.add(exp(-0.5 * z * z));
    }
  }

  /// One attack, at the time it HAPPENED (§4.3 confirms three frames late; the
  /// event carries its original timestamp).
  ///
  /// [strength] is what decides between the two phases of a period when the
  /// event counts tie. On kick-and-hi-hat material the kicks and the hats are
  /// exactly half a period apart and equally numerous, so POSITION alone cannot
  /// say which of them is the beat — measured: the unweighted phase landed
  /// 218 ms off the kick, on the hats. The kicks are louder (OSF 0.833 against
  /// 0.498 at the same detector), and that is the only thing left to break the
  /// tie with. Default 1.0 makes every attack equal, which is the old
  /// behaviour.
  void addAttack(int tUs, {double strength = 1.0}) {
    _events.add(tUs);
    _strength.add(strength <= 0 ? 0.001 : strength);
    while (_events.isNotEmpty && tUs - _events.first > _windowUs) {
      _events.removeAt(0);
      _strength.removeAt(0);
    }
  }

  /// The best explanation of the window, or null when there is not enough of
  /// one to speak about.
  ///
  /// Costs about 90-250 us depending on how full the window is, so the caller
  /// decides when to ask — every 250 ms in the planned wiring, which makes
  /// 250 ms the floor on how fast a cut can be noticed (0.58 of a beat at
  /// 140 BPM, well inside §6.3's two bars).
  BeatExplanationResult? best(int nowUs) {
    if (!_enabled) return null;
    if (_events.isNotEmpty && nowUs - _events.last > _windowUs ~/ 2) {
      while (_events.isNotEmpty && nowUs - _events.first > _windowUs) {
        _events.removeAt(0);
        _strength.removeAt(0);
      }
    }
    if (_events.length < _minEvents) {
      _recent.clear();
      return null;
    }
    final span = _events.last - _events.first;
    if (span <= 0) return null;

    final t0 = _events.first;
    var bestScore = 0.0;
    var bestIdx = -1;
    var bestPhase = 0;
    var bestPrecision = 0.0;

    for (var c = 0; c < _periodUs.length; c++) {
      final p = _periodUs[c];
      final tol = p ~/ _tolDiv;

      // Phase by STRENGTH-WEIGHTED circular mean, not by sweeping: one pass,
      // no search. The weights are what point it at the kicks rather than at
      // the hi-hats — unweighted, the two cancel and the resultant lands
      // anywhere (measured: 218 ms off, i.e. on the hats).
      var sx = 0.0;
      var sy = 0.0;
      for (var i = 0; i < _events.length; i++) {
        final a = 2 * pi * ((_events[i] - t0) % p) / p;
        final w = _strength[i];
        sx += w * cos(a);
        sy += w * sin(a);
      }
      final phase = ((atan2(sy, sx) / (2 * pi)) * p).round();

      // NOT the magnitude of that phasor sum. With as many hi-hats as kicks the
      // two sets sit half a period apart and cancel, so a phasor measure throws
      // the beat away on exactly the material this exists for (§6.5-c). Counting
      // events within a tolerance of the phase has no such property.
      var hit = 0;
      var hitW = 0.0;
      var totalW = 0.0;
      for (var i = 0; i < _events.length; i++) {
        final t = _events[i];
        final w = _strength[i];
        totalW += w;
        var d = ((t - t0 - phase) % p).abs();
        if (d > p - d) d = p - d;
        if (d <= tol) {
          hit++;
          hitW += w;
        }
      }


      final slots = (span / p).floor() + 1;
      // §6.5-h. Unweighted precision counts a weak eighth the same as a kick,
      // and a 1.5x grid lives on exactly those: it explains many SMALL events
      // and only every third strong one. Weighting precision by attack strength
      // is the same principle §6.5-d already applies to the PHASE, applied to
      // the period as well — a grid is judged by how much of the music's ENERGY
      // it accounts for, not by how many timestamps it touches.
      final precision =
          _weighted && totalW > 0 ? hitW / totalW : hit / _events.length;
      final recall = min(1.0, hit / slots);
      final f = (precision + recall) == 0
          ? 0.0
          : 2 * precision * recall / (precision + recall);
      final score = f * _prior[c];
      if (score > bestScore) {
        bestScore = score;
        bestIdx = c;
        bestPhase = phase;
        bestPrecision = precision;
      }
    }

    if (bestIdx < 0) return null;
    final refined = _refine(_periodUs[bestIdx], bestPhase, t0);
    final p = refined.$1;
    // Stability over the last decisions, which IS the takeover rule.
    _recent.add(p);
    while (_recent.length > _stableN) {
      _recent.removeAt(0);
    }
    var stable = _recent.length >= _stableN && bestScore >= _scoreFloor;
    if (stable) {
      for (final q in _recent) {
        if ((q - p).abs() > p * _stableTol) {
          stable = false;
          break;
        }
      }
    }

    return BeatExplanationResult(
      periodUs: p,
      phaseUs: ((refined.$2) % p + p) % p,
      score: bestScore,
      precision: bestPrecision,
      events: _events.length,
      stable: stable,
    );
  }

  /// Fit the period and phase to the events the winner explained.
  ///
  /// **A discrete candidate grid is a STANDING BIAS** (§15.36). 128 log-spaced
  /// periods over 40-220 BPM are 1.35 % apart, so the nearest candidate sits up
  /// to 0.67 % from the truth and STAYS there — measured before this: 120 BPM
  /// read as 120.25, 140 as 139.38. That is the same size of error the
  /// tolerance band was narrowed from 2 % to 0.5 % to remove, arriving through
  /// a different door.
  ///
  /// More candidates is not the fix: cost grows linearly and the error falls
  /// far too slowly. The fix is to stop treating the grid as the answer. Each
  /// explained event is assigned the tick index it belongs to, and a straight
  /// line through (index, time) gives period and phase directly — one pass, no
  /// search, and it is exact for evenly spaced events.
  ///
  /// Guarded: fewer than three explained events, a degenerate fit, or a result
  /// more than half a step away from the candidate means the candidate stands.
  /// A refinement that can move the answer further than the grid it refines is
  /// not a refinement.
  (int, int) _refine(int p, int phase, int t0) {
    final tol = p ~/ _tolDiv;
    var n = 0;
    var sumK = 0.0;
    var sumT = 0.0;
    var sumKK = 0.0;
    var sumKT = 0.0;
    for (final t in _events) {
      final rel = t - t0 - phase;
      final k = (rel / p).round();
      final d = (rel - k * p).abs();
      if (d > tol) continue;
      n++;
      final kd = k.toDouble();
      final td = rel.toDouble();
      sumK += kd;
      sumT += td;
      sumKK += kd * kd;
      sumKT += kd * td;
    }
    if (n < 3) return (p, t0 + phase);
    final denom = n * sumKK - sumK * sumK;
    if (denom.abs() < 1e-9) return (p, t0 + phase);
    final slope = (n * sumKT - sumK * sumT) / denom;
    final intercept = (sumT - slope * sumK) / n;
    final newP = slope.round();
    if (newP <= 0) return (p, t0 + phase);
    // One full candidate step, not half of one. The winner is not always the
    // NEAREST candidate — at 174 BPM it was one step below, and a half-step
    // guard rejected the correct fit and left a 0.70 % bias standing. A step is
    // 1.35 %, so 1.5 % is "one step and the rounding", and it still cannot let
    // the fit wander into another candidate's territory.
    if ((newP - p).abs() > p * 0.015) return (p, t0 + phase);
    final minP = (60000000 / kMaxBpm).round();
    final maxP = (60000000 / kMinBpm).round();
    if (newP < minP || newP > maxP) return (p, t0 + phase);
    return (newP, t0 + phase + intercept.round());
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['bex_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    final w = (cfg['bex_window_ms'] as num?)?.toInt();
    if (w != null) _windowUs = w.clamp(4000, 16000) * 1000;
    final sg = (cfg['bex_sigma'] as num?)?.toDouble();
    if (sg != null) {
      final next = sg.clamp(0.40, 2.0);
      if (next != _sigma) {
        _sigma = next;
        _buildCandidates();
      }
    }
    final td = (cfg['bex_tol_div'] as num?)?.toInt();
    if (td != null) _tolDiv = td.clamp(6, 24);
    final me = (cfg['bex_min_events'] as num?)?.toInt();
    if (me != null) _minEvents = me.clamp(4, 32);
    final wt = (cfg['bex_weighted'] as num?)?.toDouble();
    if (wt != null) _weighted = wt >= 0.5;
    final sn = (cfg['bex_stable_n'] as num?)?.toInt();
    if (sn != null) _stableN = sn.clamp(2, 16);
    final st = (cfg['bex_stable_tol'] as num?)?.toDouble();
    if (st != null) _stableTol = st.clamp(0.005, 0.10);
    final sf = (cfg['bex_score_floor'] as num?)?.toDouble();
    if (sf != null) _scoreFloor = sf.clamp(0.0, 0.90);
  }

  /// Every remote key this module reads.
  static const List<String> configKeys = <String>[
    'bex_enabled',
    'bex_window_ms',
    'bex_sigma',
    'bex_tol_div',
    'bex_min_events',
    'bex_weighted',
    'bex_stable_n',
    'bex_stable_tol',
    'bex_score_floor',
  ];

  void reset() {
    _events.clear();
    _strength.clear();
    _recent.clear();
  }
}

class BeatExplanationResult {
  const BeatExplanationResult({
    required this.periodUs,
    required this.phaseUs,
    required this.score,
    required this.precision,
    required this.events,
    this.stable = false,
  });

  /// Whether this answer may be TAKEN — the same period for `bex_stable_n`
  /// decisions running, with the score above its floor.
  ///
  /// The rule the caller reads, instead of comparing [score] against a
  /// threshold of its own (§6.5-f).
  final bool stable;

  /// The beat period, not the swap interval: stride is a separate decision.
  final int periodUs;

  /// Phase of the explained grid, modulo [periodUs].
  final int phaseUs;

  /// F-measure times the prior, 0..1. Measured on synthetic material:
  /// clean kick 1.000, kick + hat on eighths 0.680, a held tone with 5.9
  /// attacks/s 0.457, applause-like 12/s 0.414. One number that separates
  /// music from noise where a RATE cannot: a hi-hat is 4/s and gridded,
  /// applause is 12/s and is not.
  final double score;

  /// Share of the attacks the winning grid accounts for. 1.000 on kick-only
  /// material, 0.548 with hats on eighths — the other half sit between the
  /// beats, which is what "beat candidates" means in practice.
  final double precision;

  /// How many attacks were in the window.
  final int events;

  double get bpm => periodUs > 0 ? 60000000 / periodUs : 0;
}
