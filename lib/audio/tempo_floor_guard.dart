/// Tempo floor-collapse guard — suppresses breakdown-driven collapses of the
/// fused tempo toward the BPM floor.
///
/// Motivation (v1.3.0 fleet, 2026-07-13): 91 of 192 telemetry `bpm_jump`s are
/// drops; 31 of those land at/under 72 BPM and 18 are fast-track → floor
/// collapses (e.g. session 5d879c06: 178→40→157; de6548c5: repeated →65 over a
/// 59-min set). During breakdowns / noisy transitions the IOI histogram loses
/// its clean peak, energy spreads to long intervals, and the peak lands on the
/// minimum-BPM bin (the floor was widened 60→40 for ballads). The existing
/// fused-output tempo-dwell guard treats such a big DROP as a real track switch
/// (not a metrical alias) and holds it only ~2.5 s, so a longer breakdown
/// propagates the wrong slow tempo; when the beat returns the tempo snaps back
/// up. Net: the visual tempo sags and recovers instead of holding steady.
///
/// This guard sits inside the dwell guard's big-change branch and does ONE
/// thing: while the music is in a soft passage (breakdown / falling energy),
/// a large drop toward the floor is held at the committed tempo. It NEVER
/// forces a new tempo — the worst it can do is keep the current tempo, which
/// is exactly the EVERY-BEAT intent (late/stale beats > skipped beats). As
/// soon as energy returns it releases and hands the decision back to the dwell
/// guard, which validates any genuine tempo change over its normal 2.5–6 s.
///
/// Dark-launched: disabled by default; `tfg_enabled=1` in remote config turns
/// it on (same pattern as `toa_enabled`).
class TempoFloorGuard {
  bool _enabled = false;

  /// candidate/committed strictly below this counts as a "big drop".
  double _dropRatio = 0.80;

  /// When true, any large jump (drop < dropRatio OR jump > 1/dropRatio)
  /// during a soft passage is held at the committed tempo.
  bool _holdAllJumps = false;
  bool get holdAllJumps => _holdAllJumps;

  /// Minimum time a hold persists before energy-return can release it. Prevents
  /// frame-to-frame flip when the soft-passage signal flickers.
  double _minHoldMs = 1500.0;

  /// candidate climbing back to >= this fraction of committed releases early —
  /// the real beat has resumed at the original tempo, nothing to protect.
  double _releaseFrac = 0.92;

  /// Absolute cap: never hold longer than this even if the passage stays soft,
  /// so a genuinely long slow section eventually reaches the dwell guard.
  double _maxHoldMs = 20000.0;

  bool _holding = false;
  double _holdStartMs = -1.0;
  int _holds = 0;

  bool get enabled => _enabled;

  /// Number of times a hold has engaged this session (diagnostic).
  int get holds => _holds;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['tfg_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    _dropRatio = ((cfg['tfg_drop_ratio'] as num?)?.toDouble() ?? _dropRatio)
        .clamp(0.50, 0.92);
    _minHoldMs = ((cfg['tfg_min_hold_ms'] as num?)?.toDouble() ?? _minHoldMs)
        .clamp(500.0, 5000.0);
    _releaseFrac =
        ((cfg['tfg_release_frac'] as num?)?.toDouble() ?? _releaseFrac)
            .clamp(0.80, 0.98);
    _maxHoldMs = ((cfg['tfg_max_hold_ms'] as num?)?.toDouble() ?? _maxHoldMs)
        .clamp(5000.0, 60000.0);
    final haj = (cfg['tfg_hold_all_jumps'] as num?)?.toDouble();
    if (haj != null) _holdAllJumps = haj >= 0.5;
  }

  void reset() {
    _holding = false;
    _holdStartMs = -1.0;
    _holds = 0;
  }

  /// Returns `true` when the caller should hold [committedBpm] instead of
  /// letting [candidateBpm] through. Only ever holds — never proposes a tempo.
  ///
  /// [softPassage] is the analyzer's breakdown / falling-energy signal; the
  /// guard engages only while it is true. [nowMs] is the frame timestamp.
  bool shouldHold({
    required double candidateBpm,
    required double committedBpm,
    required bool softPassage,
    required double nowMs,
  }) {
    if (!_enabled || committedBpm <= 0 || candidateBpm <= 0) {
      _holding = false;
      _holdStartMs = -1.0;
      return false;
    }

    final ratio = candidateBpm / committedBpm;

    if (_holding) {
      final held = nowMs - _holdStartMs;
      // Safety cap — a genuinely long slow section must not be held forever.
      if (held >= _maxHoldMs) return _release();
      // Real beat resumed at the committed tempo — transient is over.
      final backToCommitted = _holdAllJumps
          ? (ratio >= _releaseFrac && ratio <= 1.0 / _releaseFrac)
          : (ratio >= _releaseFrac);
      if (backToCommitted) return _release();
      // Energy is back and we've held the minimum — hand off to the dwell
      // guard, which validates any real tempo change over its own window.
      if (!softPassage && held >= _minHoldMs) return _release();
      return true;
    }

    // Engage on a big drop (or jump, if holdAllJumps enabled) while the passage is soft.
    final isDrop = ratio < _dropRatio;
    final isJump = _holdAllJumps && (isDrop || ratio > (1.0 / _dropRatio));
    if ((_holdAllJumps ? isJump : isDrop) && softPassage) {
      _holding = true;
      _holdStartMs = nowMs;
      _holds++;
      return true;
    }
    return false;
  }

  bool _release() {
    _holding = false;
    _holdStartMs = -1.0;
    return false;
  }
}
