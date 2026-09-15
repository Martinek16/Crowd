import 'dart:math';

/// The tempo dwell guard, lifted out of `AudioAnalyzer` so it can be run
/// offline against a candidate stream (CLAUDE.md rule 8).
///
/// **What it is for.** Fleet analysis v1.2.4 (15 sessions, 746 bpm_jumps over
/// 608 min): only 8 % of tempo jumps are octave flips; 68 % are 3:2 / 4:3
/// metrical aliases, and 77-87 % happen while the native PLL is the source at
/// raw confidence ~0.13, below the Kotlin re-blend gate, so an aliased native
/// tempo is never re-validated at the source. Per-source guards cannot see
/// these. This guard sits on the FUSED output.
///
/// **What it did in session `ecdfe899` (15. 9. 2026), measured.** The show ran
/// at 180.8 BPM for 200 seconds while the measure said 130.0 with the best
/// scores of the whole session (0.79-0.87), was the tempo source 100 % of the
/// time, and the fused candidate `dbpm` read 129.7. `dwl_hold` was 500-501
/// frames per 10 s window — a 100 % hold — and `dwl_commit` never fired until
/// t = 130 s. The session's own median tempo was 128.0, so 130 was right from
/// the tenth second.
///
/// Three independent faults produced that, and each has its own switch here so
/// the ablation can say which one moved what. None of them is on by default.
///
/// **A — the alias bands overlapped (`tdw_alias_tol`).** The targets sorted are
/// 0.5, 2/3, 0.75, 4/3, 1.5, 2.0. Two adjacent targets `a < b` have
/// non-overlapping relative bands only while `tol < (b - a) / (b + a)`; for
/// 2/3 and 0.75 that bound is 5.88 %, and the shipped tolerance was 8 %. The
/// bands around 2/3 and 0.75 therefore overlapped on [0.690, 0.720] and a ratio
/// in there was two aliases at once. This is a geometric defect of the target
/// list, provable without any session, and [kAliasSeparationBound] plus its
/// test is where it is nailed down. Same family as the 2 % -> 0.5 % tolerance
/// band: a tolerance wider than half the spacing of what it discriminates
/// cannot discriminate.
///
/// **B — the guard protected its own earlier mistake (`tdw_earned_only`).**
/// With nothing committed the first candidate is written straight in, whatever
/// produced it: in `ecdfe899` that was the native tracker's 181.0 at t = 0,
/// while the measure was already answering 130-132. From the next frame on, the
/// true tempo was the CHALLENGER and had to earn a 6 s alias dwell against a
/// value that had earned nothing at all. Whoever writes first gets the
/// protection. The guard judges the candidate against its OWN OUTPUT rather
/// than against the material — §15.38.
///
/// **C — the evidence reset instead of accumulating (`tdw_accumulate`).** The
/// old rule needed the candidate to stay within 8 % of one pending value for an
/// unbroken 6 s. The measure's answer wobbled — 130.0, 110.6, 126.1, 130.0,
/// 110.2, 119.2 — so the timer restarted again and again and the window never
/// closed once in 200 seconds. Shortening the window does not help: a window
/// that never elapses does not elapse faster. The evidence has to ACCUMULATE
/// over the window and be read as a median, which is the same correction the
/// grid's minting rule needed on noisy material (§3.1.0-b).
class TempoDwell {
  /// Relative tolerance at which the bands of the two closest alias targets
  /// (2/3 and 3/4) begin to overlap: `(b - a) / (b + a)`.
  ///
  /// Derived, not chosen. A test recomputes it from [aliasTargets] so that
  /// adding a target which narrows the spacing fails the build rather than
  /// silently re-creating the overlap.
  static const double kAliasSeparationBound = 0.0588;

  /// The metrical ratios worth a longer dwell. EXACT ratios: a real 4:3 alias
  /// sits on 1.3333, not 8 % away from it, so a tight band loses nothing that
  /// the band exists to catch. What the band absorbs is estimator noise.
  static const List<double> aliasTargets = <double>[
    0.5,
    2 / 3,
    0.75,
    4 / 3,
    1.5,
    2.0,
  ];

  static const double kDefaultAliasTol = 0.08;
  static const int kAliasDwellMs = 6000;
  static const int kPlainDwellMs = 2500;

  /// A change smaller than this tracks freely, so DJ pitch-bends stay live.
  static const double kFreeTrackRel = 0.25;

  bool enabled = true;
  double bypassConf = 0.45;

  /// Leg A. Default is the shipped 8 %, which violates
  /// [kAliasSeparationBound]; the fix sets it below that bound.
  double aliasTol = kDefaultAliasTol;

  /// Leg B. When true, the long alias dwell is granted only to a committed
  /// value that itself went through a dwell.
  bool earnedOnly = false;

  /// Leg C. When true, the dwell is decided on the MEDIAN of the candidates
  /// collected over the window instead of an unbroken run of agreeing frames.
  bool accumulate = false;

  double _committedBpm = 0.0;
  bool _committedEarned = false;
  double _pendingBpm = 0.0;
  int _pendingSinceMs = -1;
  double _confEma = 0.0;

  /// Leg C's window: `(nowMs, bpm)` for every candidate that reached the dwell.
  final List<(int, double)> _window = <(int, double)>[];

  int _holdFrames = 0;
  int _commits = 0;
  int _bypasses = 0;

  double get committedBpm => _committedBpm;
  double get confEma => _confEma;
  int get holdFrames => _holdFrames;
  int get commits => _commits;
  int get bypasses => _bypasses;

  /// Which alias target [ratio] belongs to, or null.
  ///
  /// The NEAREST target in relative terms, never "the first one that matches":
  /// with overlapping bands the old any-match made a ratio two aliases at once,
  /// and which one it got depended on the order of the list.
  double? aliasFor(double ratio) {
    double? best;
    var bestRel = double.infinity;
    for (final g in aliasTargets) {
      final rel = (ratio - g).abs() / g;
      if (rel < bestRel) {
        bestRel = rel;
        best = g;
      }
    }
    return bestRel < aliasTol ? best : null;
  }

  /// The tempo to use this frame: the candidate, or the committed value when
  /// the guard is holding.
  double decide({
    required double candidateBpm,
    required double conf,
    required int nowMs,
    required bool floorGuardHolds,
  }) {
    if (!enabled || candidateBpm <= 0) return candidateBpm;
    _confEma += (conf - _confEma) * 0.05;

    if (_committedBpm <= 0) {
      _committedBpm = candidateBpm;
      // Leg B: written in because there was nothing there, not because it was
      // shown to be right. It does not get the alias protection.
      _committedEarned = false;
      return candidateBpm;
    }

    final rel = (candidateBpm - _committedBpm).abs() / _committedBpm;
    if (rel < kFreeTrackRel) {
      _committedBpm = candidateBpm;
      _resetPending();
      return candidateBpm;
    }
    if (_confEma >= bypassConf) {
      _bypasses++;
      _committedBpm = candidateBpm;
      _committedEarned = true;
      _resetPending();
      return candidateBpm;
    }
    if (floorGuardHolds) {
      _holdFrames++;
      _resetPending();
      return _committedBpm;
    }

    // Leg B: a committed value that never earned its place cannot claim the
    // long dwell against a challenger.
    final protectedCommit = !earnedOnly || _committedEarned;
    return accumulate
        ? _decideAccumulating(candidateBpm, nowMs, protectedCommit)
        : _decideUnbroken(candidateBpm, nowMs,
            _dwellFor(candidateBpm, protectedCommit));
  }

  int _dwellFor(double bpm, bool protectedCommit) =>
      (aliasFor(bpm / _committedBpm) != null && protectedCommit)
          ? kAliasDwellMs
          : kPlainDwellMs;

  /// The shipped rule: an unbroken run inside +/-8 % of one pending value.
  double _decideUnbroken(double candidateBpm, int nowMs, int dwellMs) {
    final matchesPending = _pendingSinceMs >= 0 &&
        (candidateBpm - _pendingBpm).abs() / _pendingBpm < 0.08;
    if (!matchesPending) {
      _pendingBpm = candidateBpm;
      _pendingSinceMs = nowMs;
      _holdFrames++;
      return _committedBpm;
    }
    if (nowMs - _pendingSinceMs >= dwellMs) {
      _commit(candidateBpm);
      return candidateBpm;
    }
    _holdFrames++;
    return _committedBpm;
  }

  /// Leg C: keep every candidate of the last [dwellMs] and read the MEDIAN.
  ///
  /// An outlier costs one sample instead of the whole window, which is the
  /// difference between a rule that finishes on real material and one that
  /// cannot finish at all. The value committed is the median rather than the
  /// newest sample: the newest sample is exactly the jittery thing the window
  /// exists to see past.
  double _decideAccumulating(
      double candidateBpm, int nowMs, bool protectedCommit) {
    _window.add((nowMs, candidateBpm));
    // Pruned with the LONGEST window the rule can ask for, because which window
    // applies is not known until the median is read — and the median is what
    // the alias test must judge. Deciding the window length from the
    // instantaneous candidate instead let a single wobbling frame shorten it,
    // so material that wobbled MORE committed SOONER. That is backwards, and it
    // was in the first version of this method.
    while (_window.length > 1 && nowMs - _window[1].$1 > kAliasDwellMs) {
      _window.removeAt(0);
    }
    if (_window.length < 3) {
      _holdFrames++;
      return _committedBpm;
    }
    final bpms = <double>[for (final s in _window) s.$2]..sort();
    final med = bpms[bpms.length ~/ 2];
    final dwellMs = _dwellFor(med, protectedCommit);
    final span = nowMs - _window.first.$1;
    if (span < dwellMs) {
      _holdFrames++;
      return _committedBpm;
    }
    // A majority of the window has to stand behind the median, or the window is
    // two tempi rather than one noisy one.
    final agree =
        bpms.where((b) => (b - med).abs() / med < 0.08).length / bpms.length;
    if (agree < 0.6) {
      _holdFrames++;
      return _committedBpm;
    }
    _commit(med);
    _window.clear();
    return med;
  }

  void _commit(double bpm) {
    _commits++;
    _committedBpm = bpm;
    _committedEarned = true;
    _resetPending();
  }

  void _resetPending() {
    _pendingSinceMs = -1;
    _pendingBpm = 0.0;
    _window.clear();
  }

  void reset() {
    _committedBpm = 0.0;
    _committedEarned = false;
    _confEma = 0.0;
    _holdFrames = 0;
    _commits = 0;
    _bypasses = 0;
    _resetPending();
  }

  static const List<String> configKeys = <String>[
    'aa_tempo_dwell_enabled',
    'aa_dwell_bypass_conf',
    'tdw_alias_tol',
    'tdw_earned_only',
    'tdw_accumulate',
  ];

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['aa_tempo_dwell_enabled'] as num?)?.toDouble();
    if (en != null) enabled = en >= 0.5;
    final bp = (cfg['aa_dwell_bypass_conf'] as num?)?.toDouble();
    if (bp != null) bypassConf = bp.clamp(0.0, 1.0);
    final tol = (cfg['tdw_alias_tol'] as num?)?.toDouble();
    // Clamped to the SHIPPED value at the top, so the revert is reachable from
    // the database (§12.6). The clamp is not where the fix lives: the fix is the
    // value that gets configured, and a test holds it below the bound.
    if (tol != null) aliasTol = tol.clamp(0.0, kDefaultAliasTol);
    final earned = (cfg['tdw_earned_only'] as num?)?.toDouble();
    if (earned != null) earnedOnly = earned >= 0.5;
    final acc = (cfg['tdw_accumulate'] as num?)?.toDouble();
    if (acc != null) accumulate = acc >= 0.5;
  }

  /// The smallest relative separation between adjacent alias targets, from the
  /// list itself. Used by the test that holds [kAliasSeparationBound] honest.
  static double separationBound() {
    final t = List<double>.from(aliasTargets)..sort();
    var m = double.infinity;
    for (var i = 1; i < t.length; i++) {
      m = min(m, (t[i] - t[i - 1]) / (t[i] + t[i - 1]));
    }
    return m;
  }
}
