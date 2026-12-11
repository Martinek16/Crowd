/// A published tempo that has stood for a while does not give way to a jump
/// until the jump has stood too (`tjh_*`, issue-92, 2026-12-09). Dark: off.
///
/// FIELD. 1.0.0+151, iPhone 12, 7 sessions / 7.3 h: 461 `bpm_jump` events
/// (published tempo moved > 15 % in one step). 223 of 454 consecutive pairs
/// went straight BACK to the tempo before the jump (within ±4 %), median 6.0 s
/// later (deciles 2.6 … 34.8 s). Ratio classes: 4:3 94, 3:2 44, octave 97,
/// other 145. 75 % of the 3-beat colour strides sat in a window with a jump.
/// The tempo is not wrong for long — it flickers between two metrical readings
/// of the same music, and every flicker re-times the grid.
///
/// THEORY. A DBN beat tracker prices a tempo change per beat
/// (madmom `transition_lambda` = 100: "higher values prefer a constant tempo
/// from one beat to the next"), so an alias that holds for one or two beats
/// never wins. The chain above this module has dwell guards for octaves
/// (`tempo_dwell`, `bank_veto_down`, `bex_oct_release`), but `tc_consensus`
/// writes the published tempo last, and nothing at the end prices a jump.
///
/// RULE. [stableMs] after the published tempo settled (±4 %), a jump in scope
/// is a CANDIDATE: the old value stays published until the candidate has held
/// (±4 %) for [holdMs], then it is adopted. A candidate that goes back to the
/// published value (and stays there 1 s) is counted as [suppressed]. Out of
/// scope, or before the published value is stable, every change passes at
/// once. A whole excursion — however its candidates wander or flicker — is
/// held at most 2 × [holdMs], then the current value is adopted: the module
/// can delay a right tempo, never keep a wrong one.
///
/// Scope (`tjh_scope`): 0 = 3:2, 2:3, 4:3, 3:4 only (the non-octave aliases no
/// other guard prices); 1 = those + ×2 / ½; 2 = every change > 15 %.
///
/// OCTAVES (`tjh_oct_hold_ms`, `tjh_oct_stable_ms`, issue-102, dark: 0 / -1 =
/// same as the general values). iPhone session 96533e53: 18 of 20 jumps in
/// 3.5 min were 88 <-> 174 BPM every 5-10 s. With the field setting (hold 2 s,
/// stable 20 s) neither side ever stands 20 s, so the ping-pong is never even a
/// candidate, and a 2 s hold could not outlast a 5-10 s half-cycle anyway.
/// Octave candidates (scope >= 1) therefore get their own, shorter stability
/// requirement and their own, longer hold. Same 2 × hold ceiling: a real
/// octave change is late by at most 2 × `tjh_oct_hold_ms`, never lost.
///
/// Pure Dart, injected time.
library;

class TempoJumpHold {
  bool enabled = false;
  double holdMs = 4000;
  double stableMs = 8000;
  int scope = 0;

  /// Hold for octave candidates; 0 = [holdMs].
  double octHoldMs = 0;

  /// Stability an octave candidate needs; < 0 = [stableMs].
  double octStableMs = -1;

  static const double _tol = 0.04;
  static const List<double> _aliases = [1.5, 2 / 3, 4 / 3, 0.75];
  static const List<double> _octaves = [2, 0.5];

  double _pub = 0;
  double _pubSinceMs = 0;
  double _cand = 0;
  double _candSinceMs = 0;

  /// Start of the current excursion away from [_pub]; -1 = none.
  double _excSinceMs = -1;

  /// Longest hold any candidate of the current excursion asked for: the
  /// 2 x hold ceiling is one per excursion, so an alias blip late in an
  /// octave excursion still has to hold (issue-102 review).
  double _excHoldMs = 0;

  /// Since when the source has been back near [_pub] inside an excursion.
  double _nearSinceMs = -1;

  /// Candidates dropped because the source went back to the published tempo.
  int suppressed = 0;

  /// Candidates adopted after holding for [holdMs].
  int adopted = 0;

  /// Candidate the last [suppressed] / [adopted] count was about, for logging.
  double lastFrom = 0;
  double lastTo = 0;
  double lastHeldMs = 0;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['tjh_enabled'] as num?)?.toDouble();
    if (en != null) {
      final on = en >= 0.5;
      // A tempo remembered from before the flag was off is not "stable".
      if (on != enabled) reset();
      enabled = on;
    }
    final h = (cfg['tjh_hold_ms'] as num?)?.toDouble();
    if (h != null) holdMs = h.clamp(500.0, 20000.0);
    final s = (cfg['tjh_stable_ms'] as num?)?.toDouble();
    if (s != null) stableMs = s.clamp(0.0, 60000.0);
    final sc = (cfg['tjh_scope'] as num?)?.round();
    if (sc != null) scope = sc.clamp(0, 2);
    final oh = (cfg['tjh_oct_hold_ms'] as num?)?.toDouble();
    if (oh != null) octHoldMs = oh <= 0 ? 0 : oh.clamp(500.0, 20000.0);
    final os = (cfg['tjh_oct_stable_ms'] as num?)?.toDouble();
    if (os != null) octStableMs = os < 0 ? -1 : os.clamp(0.0, 60000.0);
  }

  void reset() {
    _pub = 0;
    _cand = 0;
    _excSinceMs = -1;
    _nearSinceMs = -1;
  }

  bool _near(double r, List<double> ms) =>
      ms.any((m) => (r / m - 1).abs() <= _tol);

  bool _isOctave(double r) => scope >= 1 && _near(r, _octaves);

  double _holdFor(double r) =>
      _isOctave(r) && octHoldMs > 0 ? octHoldMs : holdMs;

  double _stableFor(double r) =>
      _isOctave(r) && octStableMs >= 0 ? octStableMs : stableMs;

  bool _inScope(double r) {
    if (_near(r, _aliases)) return true;
    if (scope >= 1 && _near(r, _octaves)) return true;
    return scope >= 2 && (r - 1).abs() > 0.15;
  }

  /// The tempo to publish this frame for the chain's [bpm].
  double onFrame({required double nowMs, required double bpm}) {
    if (!enabled || bpm <= 0) return bpm;
    if (_pub <= 0) {
      _pub = bpm;
      _pubSinceMs = nowMs;
      return bpm;
    }
    final r = bpm / _pub;
    if ((r - 1).abs() <= _tol) {
      _pub = bpm;
      if (_excSinceMs >= 0) {
        if (_nearSinceMs < 0) _nearSinceMs = nowMs;
        if (nowMs - _nearSinceMs >= 1000) {
          suppressed++;
          lastFrom = _pub;
          lastTo = _cand;
          lastHeldMs = _nearSinceMs - _excSinceMs;
          _cand = 0;
          _excSinceMs = -1;
          _nearSinceMs = -1;
        }
      }
      return bpm;
    }
    _nearSinceMs = -1;
    if (_inScope(r) &&
        (_excSinceMs >= 0 || nowMs - _pubSinceMs >= _stableFor(r))) {
      final hold = _holdFor(r);
      if (_excSinceMs < 0) {
        _excSinceMs = nowMs;
        _excHoldMs = hold;
      } else if (hold > _excHoldMs) {
        _excHoldMs = hold;
      }
      if (_cand <= 0 || (bpm / _cand - 1).abs() > _tol) _candSinceMs = nowMs;
      _cand = bpm;
      if (nowMs - _candSinceMs < hold && nowMs - _excSinceMs < 2 * _excHoldMs) {
        return _pub;
      }
      adopted++;
      lastFrom = _pub;
      lastTo = bpm;
      lastHeldMs = nowMs - _excSinceMs;
    }
    _excSinceMs = -1;
    _pub = bpm;
    _pubSinceMs = nowMs;
    _cand = 0;
    return bpm;
  }
}
