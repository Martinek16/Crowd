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

  /// `tc_agree_ms`: how long two voters must agree.
  double agreeMs = 4000;

  /// A pair may drop out this long without restarting the count — the bank
  /// steps and BEX's stable flag flickers between decisions.
  static const double _graceMs = 500;
  static const List<double> _aliases = [2, 0.5, 1.5, 2 / 3, 4 / 3, 0.75];

  double _cand = 0;
  double _sinceMs = -1;
  double _lastSeenMs = -1;
  double _bexStableMs = -1;
  double _bexLast = 0;

  /// BEX's stable flag flickers between its 250 ms decisions; the alias
  /// guard remembers a stable value this long (run 2 Believer: one unstable
  /// decision let bank + IOI's ¾ alias through, and the dwell kept it 3 s).
  static const double _bexMemoryMs = 2000;

  /// Frames the published tempo was replaced (telemetry).
  int overrides = 0;

  /// The current consensus (0 = none yet, or not held for [agreeMs]).
  double consensusAt(double nowMs) =>
      _cand > 0 && _sinceMs >= 0 && nowMs - _sinceMs >= agreeMs ? _cand : 0;

  bool _near(double a, double b) =>
      a > 0 && b > 0 && (a / b - 1).abs() <= tol;

  bool _alias(double a, double b) =>
      a > 0 && b > 0 && _aliases.any((m) => (a / b / m - 1).abs() <= tol);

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
    } else if (_cand > 0 && nowMs - _lastSeenMs > _graceMs) {
      _cand = 0;
      _sinceMs = -1;
    }
    final c = consensusAt(nowMs);
    if (c <= 0 || _near(published, c)) return null;
    if (bexRecent && _alias(c, _bexLast)) return null;
    overrides++;
    return c;
  }

  void reset() {
    _cand = 0;
    _sinceMs = -1;
    _lastSeenMs = -1;
    _bexStableMs = -1;
    _bexLast = 0;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['tc_consensus'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final t = (cfg['tc_tol'] as num?)?.toDouble();
    if (t != null) tol = t.clamp(0.01, 0.1);
    final a = (cfg['tc_agree_ms'] as num?)?.toDouble();
    if (a != null) agreeMs = a.clamp(1000.0, 20000.0);
  }
}
