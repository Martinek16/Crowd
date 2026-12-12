/// A published tempo may not jump to a value only one detector reports while
/// the current value has more detectors behind it (`tsg_enabled`, issue-115,
/// 2026-12-12). Dark: off.
///
/// FIELD. 1.0.0+154, iPhone 12, 13 sessions of 10+ min on 2026-12-11/12
/// (594 `bpm_jump` rows, voters [bank, ioi, bex, period] logged per row since
/// issue-92): 356 jumps (60 %) went to a value at most ONE voter reported, 160
/// of them to the Dart IOI alone (parked for minutes at 175.3 / 166.6 / 183.2
/// in abf2ce9a, 7756fed7, 25996a56). 6e239d2e @ 21:32: bank 124 + period 125
/// agreed, the IOI said 92.7 and was published; the consensus put 124.5 back
/// 8 s later, and 4 s after that the IOI took it away again. The tempo the
/// owner sees "jumping 85 <-> 170" is mostly these short trips to a 2/3 or 4/3
/// reading that one detector holds and nobody else confirms.
///
/// OFFLINE. The six phone field traces (tools/results/*.golden.jsonl: test
/// day runs 1, 2, A2 and field 2def / 63f / c32, 197 min of real songs through
/// a phone mic) replayed through the real pipeline with the live row: 1.34
/// published jumps (>15 %) per minute, 56 % of them to a lone detector — the
/// same picture as the iPhone fleet. See work/issue-115.md for the arms.
///
/// RULE. Every frame the independent detectors vote: native tempo, native
/// bank, Dart IOI (not while railed), BEX (live), and the OSF periodicity
/// (only at clarity >= its consensus floor). Support of a tempo = how many of
/// them are within [tol] of it. A change of more than [jumpTol] to a candidate
/// with support <= 1 is held back — the last published tempo stays — while the
/// last tempo has MORE support than the candidate. Once it has not had more
/// for [graceMs], or the hold reaches [maxHoldMs], the candidate is adopted.
/// A candidate that two detectors confirm passes at once, as does every
/// change smaller than [jumpTol] (DJ pitch bends, ramps).
///
/// What it cannot do, named: when two detectors agree on a WRONG tempo the
/// gate keeps it, exactly as the consensus already would. It only stops lone
/// detectors from moving the tempo; it never invents one.
///
/// Pure Dart, injected time.
library;

class TempoSupportGate {
  /// `tsg_enabled`.
  bool enabled = false;

  /// `tsg_jump`: smallest ratio change the gate looks at.
  double jumpTol = 0.12;

  /// `tsg_tol`: a detector supports a tempo within this ratio.
  double tol = 0.04;

  /// `tsg_grace_ms`: how long a held tempo may go without more support than
  /// the candidate before the candidate is adopted.
  double graceMs = 2500;

  /// `tsg_max_hold_ms`: no hold (one excursion) lasts longer than this.
  double maxHoldMs = 30000;

  /// Holds that ended with the candidate gone back near the held tempo, or
  /// confirmed by a second detector (telemetry).
  int suppressed = 0;

  /// Holds that ended by adopting the lone candidate (telemetry).
  int adopted = 0;

  /// The last tempo published by this gate (0 = none yet).
  double _out = 0;

  /// The published tempo has had two detectors behind it at least once since
  /// it was adopted. Only an earned tempo is protected: the first readings of
  /// a song (synth_song_11: 118 held against the right 103 in its first 4 s,
  /// eval −5) and a lone detector's value never are.
  bool _earned = false;
  double _holdStartMs = -1;
  double _lastBackedMs = -1;

  /// While holding: when the candidate came back near the held tempo (-1 =
  /// it is away). A hold ends as suppressed only once the candidate has stayed
  /// near for [nearMs]: a one-frame flicker back must not restart the grace
  /// and max-hold clocks of the same excursion (QA probe: a wrong 124 kept for
  /// 64 s by a one-frame flicker every 2 s).
  double _nearSinceMs = -1;

  /// Debounce for ending a hold on the candidate's return.
  static const double nearMs = 500;

  /// Last finished hold, for the telemetry row.
  double lastFrom = 0;
  double lastTo = 0;
  double lastHeldMs = 0;

  bool get holding => _holdStartMs >= 0;

  int _support(double bpm, List<double> voters) {
    var n = 0;
    for (final v in voters) {
      if (v > 0 && v.isFinite && (bpm / v - 1).abs() <= tol) n++;
    }
    return n;
  }

  void _endHold(double nowMs, double to, {required bool adopt}) {
    lastFrom = _out;
    lastTo = to;
    lastHeldMs = nowMs - _holdStartMs;
    if (adopt) {
      adopted++;
    } else {
      suppressed++;
    }
    _holdStartMs = -1;
    _lastBackedMs = -1;
    _nearSinceMs = -1;
  }

  /// Feed every frame with the tempo the chain wants to publish and the
  /// independent detectors' current values (0 = no value). Returns the tempo
  /// to publish. Bit-exact pass-through when disabled.
  double onFrame({
    required double nowMs,
    required double bpm,
    required List<double> voters,
  }) {
    if (!enabled) return bpm;
    if (!(bpm > 0) || !bpm.isFinite) {
      // No tempo: nothing to protect, and no stale hold may outlive it.
      if (holding) {
        _holdStartMs = -1;
        _lastBackedMs = -1;
        _nearSinceMs = -1;
      }
      _out = 0;
      _earned = false;
      return bpm;
    }
    if (_out <= 0) {
      _adopt(bpm, voters);
      return bpm;
    }
    if ((bpm / _out - 1).abs() <= jumpTol) {
      if (holding) {
        if (_nearSinceMs < 0) _nearSinceMs = nowMs;
        if (nowMs - _nearSinceMs >= nearMs) _endHold(nowMs, bpm, adopt: false);
      }
      _out = bpm;
      if (!_earned && _support(bpm, voters) >= 2) _earned = true;
      return bpm;
    }
    final sc = _support(bpm, voters);
    if (sc >= 2 || (!_earned && !holding)) {
      if (holding) _endHold(nowMs, bpm, adopt: false);
      _adopt(bpm, voters);
      return bpm;
    }
    if (!holding) {
      _holdStartMs = nowMs;
      _lastBackedMs = nowMs;
    }
    _nearSinceMs = -1;
    if (_support(_out, voters) > sc) _lastBackedMs = nowMs;
    // The held tempo follows the detectors that back it, so a hold cannot
    // freeze a slightly-off reading (real_guitar_strum_heart_on_redial: 96.5
    // held for 12 s while its backers sat at 91-94, truth 91; eval −5.5).
    var sum = 0.0;
    var n = 0;
    for (final v in voters) {
      if (v > 0 && v.isFinite && (_out / v - 1).abs() <= tol) {
        sum += v;
        n++;
      }
    }
    if (n > 0) _out = sum / n;
    final unbacked = nowMs - _lastBackedMs >= graceMs;
    final tooLong = nowMs - _holdStartMs >= maxHoldMs;
    if (unbacked || tooLong) {
      _endHold(nowMs, bpm, adopt: true);
      _adopt(bpm, voters);
      return bpm;
    }
    return _out;
  }

  /// A new published value: it has to earn protection on its own.
  void _adopt(double bpm, List<double> voters) {
    _out = bpm;
    _earned = _support(bpm, voters) >= 2;
  }

  /// Forgets the published tempo and any hold. Counters are session totals.
  void reset() {
    _out = 0;
    _earned = false;
    _holdStartMs = -1;
    _lastBackedMs = -1;
    _nearSinceMs = -1;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['tsg_enabled'] as num?)?.toDouble();
    if (en != null) {
      final on = en >= 0.5;
      if (on != enabled) reset();
      enabled = on;
    }
    final j = (cfg['tsg_jump'] as num?)?.toDouble();
    if (j != null && j.isFinite) jumpTol = j.clamp(0.05, 0.5);
    final t = (cfg['tsg_tol'] as num?)?.toDouble();
    if (t != null && t.isFinite) tol = t.clamp(0.01, 0.1);
    final g = (cfg['tsg_grace_ms'] as num?)?.toDouble();
    if (g != null && g.isFinite) graceMs = g.clamp(500.0, 20000.0);
    final m = (cfg['tsg_max_hold_ms'] as num?)?.toDouble();
    if (m != null && m.isFinite) maxHoldMs = m.clamp(1000.0, 120000.0);
  }
}
