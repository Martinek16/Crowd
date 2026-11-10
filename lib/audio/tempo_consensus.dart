/// Two independent detectors agreeing outvote the one that is published
/// (`tc_consensus`, 2026-09-29). Dark: off.
///
/// Owner, after run A (469b656d, +101): "first find the tempo, then swap on
/// it". The published tempo is BEX's whenever BEX was ever stable
/// (`bex_tempo_src`, 100 % of the time on the test-day replays), and it keeps
/// that value — held — until BEX is stable again. `bp_tempo_hold` then freezes
/// it while BeatPresence is low. Nothing lets two other detectors that agree
/// with each other overrule it. Replays of test day runs 1 and 2 (1 s steps,
/// published within ±4 % of the true BPM): Modjo 78 / 87 %, D.R.E. 87 / 86 %,
/// spliced s2 (speech → drums) 71 % — while the native bank and the Dart IOI
/// sat together on the right tempo.
///
/// RULE. Voters: the native bank, the Dart IOI (not while railed), and BEX
/// only while it is stable — a held BEX is a memory, not a vote. When two
/// voters agree within [tol] for [agreeMs], their mean is the consensus. If
/// the published tempo is not within [tol] of it, the consensus is published
/// instead — unless BEX is stable and the consensus is a metrical alias of it
/// (2, ½, 3:2, 2:3, 4:3, 3:4) — stable within the last 2 s, as its flag
/// flickers: two detectors can agree on an alias too (run 2 Believer: bank +
/// IOI on 94 = ¾ of 125 for 12 s).
///
/// Offline (runs 1 + 2 and 15 goldens, same metric): Modjo 78 → 95 / 87 → 96,
/// D.R.E. 87 → 93 / 86 → 87, s2 71 → 90, x1 39 → 45, nothing lower. Voting
/// BEX while unstable instead cost run 2 Highway 96 → 92 (IOI + an unstable
/// BEX agreeing on ~98 in the outro); a 3 s window instead of 4 cost the same.
///
/// Pure Dart, injected time.
class TempoConsensus {
  /// `tc_consensus`.
  bool enabled = false;

  /// `tc_tol`: agreement tolerance (ratio).
  double tol = 0.04;

  /// `tc_alias_tol`: tolerance for identifying metrical aliases against held/recent BEX.
  double aliasTol = 0.06;

  /// `tc_agree_ms`: how long two voters must agree.
  double agreeMs = 4000;

  /// `tc_period` (2026-09-29): the pulse periodicity of the native OSF votes
  /// too — its best autocorrelation lag over 4 s, folded into 90–180 BPM
  /// ([PulsePeriodicity]), while its clarity is at least [periodMinClarity].
  /// Alone, over 1 s steps, it is right 96–99 % of every golden (x1 / x2 / t2 /
  /// s2 included, where the chain is not) and 63–100 % of the test-day drum
  /// tracks. On Modjo it said 125 while the grid held 112. Its vote counts
  /// from clarity 0.5: at 0.3 bank + a 0.35-clarity periodicity agreed on ¾
  /// of Believer (94) while BEX was between two stable decisions (98 → 97 %).
  bool periodVoter = false;
  double periodMinClarity = 0.5;

  /// `tc_fast_ms` / `tc_fast_clar`: a consensus the periodicity backs at
  /// clarity ≥ [fastClarity] needs only [fastMs] (owner: adapt within ~2 s,
  /// at most 5). Once reached it stays confirmed while the pair lasts, however
  /// the pair is made up. 0.5, not 0.6: run 2 Modjo's four-on-the-floor sat
  /// at 0.48–0.59 for its first 5 s after BEX settled (right tempo 13 → 10 s,
  /// run 2 Highway 15 → 13 s, nothing lower); 0.45 cost run 1 Believer 98 → 89.
  double fastMs = 1000;
  double fastClarity = 0.5;

  /// A pair may drop out this long without restarting the count — the bank
  /// steps and BEX's stable flag flickers between decisions.
  static const double _graceMs = 500;
  static const List<double> _aliases = [2, 0.5, 1.5, 2 / 3, 4 / 3, 0.75];

  double _cand = 0;
  double _sinceMs = -1;
  double _lastSeenMs = -1;
  bool _confirmed = false;
  double _bexStableMs = -1;
  double _bexLast = 0;

  /// BEX's stable flag flickers between its 250 ms decisions; the alias
  /// guard remembers a stable value this long (run 2 Believer: one unstable
  /// decision let bank + IOI's ¾ alias through, and the dwell kept it 3 s).
  static const double _bexMemoryMs = 2000;

  /// Frames the published tempo was replaced (telemetry).
  int overrides = 0;

  /// The current confirmed consensus (0 = none).
  double get consensus => _confirmed ? _cand : 0;

  bool _near(double a, double b) =>
      a > 0 && b > 0 && (a / b - 1).abs() <= tol;

  bool _alias(double a, double b) =>
      a > 0 && b > 0 && _aliases.any((m) => (a / b / m - 1).abs() <= aliasTol);

  /// Feed every frame. Returns the tempo to publish instead of [published],
  /// or null to leave it alone.
  double? onFrame({
    required double nowMs,
    required double published,
    required double bankBpm,
    required double ioiBpm,
    required bool ioiRailed,
    required double bexBpm,
    required bool bexStable,
    double periodBpm = 0,
    double periodClarity = 0,
    double bexHeldBpm = 0,
  }) {
    if (!enabled) return null;
    if (bexStable && bexBpm > 0) {
      _bexStableMs = nowMs;
      _bexLast = bexBpm;
    }
    final bexRecent = _bexStableMs >= 0 && nowMs - _bexStableMs <= _bexMemoryMs;
    final v = <double>[
      if (bankBpm > 0) bankBpm,
      if (ioiBpm > 0 && !ioiRailed) ioiBpm,
      if (bexBpm > 0 && bexStable) bexBpm,
      if (periodVoter && periodBpm > 0 && periodClarity >= periodMinClarity)
        periodBpm,
    ];
    double? pair;
    for (var i = 0; i < v.length && pair == null; i++) {
      for (var j = i + 1; j < v.length; j++) {
        if (_near(v[i], v[j])) {
          pair = (v[i] + v[j]) / 2;
          break;
        }
      }
    }
    if (pair != null && _cand > 0 && _near(pair, _cand)) {
      _cand = pair;
      _lastSeenMs = nowMs;
    } else if (pair != null) {
      _cand = pair;
      _sinceMs = nowMs;
      _lastSeenMs = nowMs;
      _confirmed = false;
    } else if (_cand > 0 && nowMs - _lastSeenMs > _graceMs) {
      _cand = 0;
      _sinceMs = -1;
      _confirmed = false;
    }
    if (_cand > 0 && !_confirmed) {
      final strong = periodVoter &&
          periodClarity >= fastClarity &&
          _near(periodBpm, _cand);
      if (nowMs - _sinceMs >= (strong ? fastMs : agreeMs)) _confirmed = true;
    }
    final c = consensus;
    if (c <= 0 || _near(published, c)) return null;
    if ((bexRecent && _alias(c, _bexLast)) ||
        (bexHeldBpm > 0 && _alias(c, bexHeldBpm))) {
      return null;
    }
    overrides++;
    return c;
  }

  void reset() {
    _cand = 0;
    _sinceMs = -1;
    _lastSeenMs = -1;
    _confirmed = false;
    _bexStableMs = -1;
    _bexLast = 0;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['tc_consensus'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final t = (cfg['tc_tol'] as num?)?.toDouble();
    if (t != null) tol = t.clamp(0.01, 0.1);
    final at = (cfg['tc_alias_tol'] as num?)?.toDouble();
    if (at != null) aliasTol = at.clamp(0.02, 0.1);
    final a = (cfg['tc_agree_ms'] as num?)?.toDouble();
    if (a != null) agreeMs = a.clamp(1000.0, 20000.0);
    final pv = (cfg['tc_period'] as num?)?.toDouble();
    if (pv != null) periodVoter = pv >= 0.5;
    final pm = (cfg['tc_period_min_clar'] as num?)?.toDouble();
    if (pm != null) periodMinClarity = pm.clamp(0.0, 1.0);
    final fm = (cfg['tc_fast_ms'] as num?)?.toDouble();
    if (fm != null) fastMs = fm.clamp(250.0, 20000.0);
    final fc = (cfg['tc_fast_clar'] as num?)?.toDouble();
    if (fc != null) fastClarity = fc.clamp(0.0, 2.0);
  }
}
