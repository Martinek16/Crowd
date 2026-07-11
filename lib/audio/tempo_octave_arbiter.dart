/// Tempo octave arbiter — folds octave-family BPM candidates back onto the
/// established tempo unless the challenger octave persists long enough.
///
/// Motivation (session b0c8eff3, v1.2.4, 45.9 min): 454 of 1377 telemetry
/// windows showed a >15 BPM change, 452 of them at bpm_conf >= 0.5 — the
/// existing confidence gates cannot stop octave flapping because hi-hat /
/// double-time evidence is genuinely strong for a few seconds at a time.
/// Transition kinds measured: x2/половина (150), x1.5//1.5 (112) and mixed
/// averages ("other", mostly involving 192 = 2x96 = 1.5x128). The detector's
/// histogram stickiness only covers the 2x family and compares single-frame
/// bin scores — one strong frame can flip it. This module adds the missing
/// 1.5x/3x families and, more importantly, TIME hysteresis:
///
///  * A candidate within ±tol of k x current BPM (k in {1/2, 2, 2/3, 3/2,
///    1/3, 3}) is folded to candidate/k — the detector then sees a value in
///    its smooth band and simply reinforces the current tempo.
///  * The fold is released (candidate passes through unfolded) only after the
///    same family has been dominating continuously for [holdMs] — a genuine
///    tempo change (DJ doubles time) still wins, just ~8 s later.
///  * After a released switch, switching back requires 2x holdMs for
///    [refractoryMs] — kills A→B→A ping-pong.
///
/// Dark-launched: disabled by default, `toa_enabled=1` in remote config /
/// dsp overrides turns it on (same pattern as se_unified_chain_enabled).
class TempoOctaveArbiter {
  bool _enabled = false;

  /// Relative tolerance for matching a candidate to k x anchor.
  double _tol = 0.06;

  /// Continuous dominance a challenger family needs before it may switch.
  double _holdMs = 8000.0;

  /// After an accepted switch, a reverse switch needs 2x hold for this long.
  double _refractoryMs = 30000.0;

  /// Candidates below this confidence neither fold-switch nor accumulate.
  double _minConf = 0.30;

  /// Max silence between family sightings before evidence restarts.
  double _gapMs = 2500.0;

  static const List<double> _factors = [0.5, 2.0, 2 / 3, 1.5, 1 / 3, 3.0];

  // Challenger evidence: which fold factor is accumulating, since when.
  double _chalFactor = 0.0;
  double _chalStartMs = -1.0;
  double _chalLastMs = -1.0;
  double _chalNeedMs = 0.0;
  double _lastSwitchMs = -1.0e12;

  bool get enabled => _enabled;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['toa_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    _tol = ((cfg['toa_tol'] as num?)?.toDouble() ?? _tol).clamp(0.02, 0.12);
    _holdMs = ((cfg['toa_hold_ms'] as num?)?.toDouble() ?? _holdMs)
        .clamp(2000.0, 30000.0);
    _refractoryMs =
        ((cfg['toa_refractory_ms'] as num?)?.toDouble() ?? _refractoryMs)
            .clamp(0.0, 120000.0);
    _minConf =
        ((cfg['toa_min_conf'] as num?)?.toDouble() ?? _minConf).clamp(0.0, 1.0);
    _gapMs =
        ((cfg['toa_gap_ms'] as num?)?.toDouble() ?? _gapMs).clamp(500.0, 10000.0);
  }

  void reset() {
    _clearChallenger();
    _lastSwitchMs = -1.0e12;
  }

  /// Arbitrates one histogram BPM candidate against the detector's committed
  /// tempo [currentBpm]. Returns the BPM the detector should proceed with:
  /// either the candidate unchanged, or the candidate folded into the current
  /// octave (candidate/k). Stateless with respect to the anchor — the
  /// detector's own `_bpm` stays the single source of truth.
  double process(double candidateBpm, double confidence, int nowMs,
      double currentBpm) {
    if (!_enabled || candidateBpm <= 0 || currentBpm <= 0) return candidateBpm;

    final now = nowMs.toDouble();

    // Same tempo — nothing to arbitrate; challenger evidence dies.
    if ((candidateBpm / currentBpm - 1.0).abs() <= _tol) {
      _clearChallenger();
      return candidateBpm;
    }

    // Octave-family candidate?
    var k = 0.0;
    for (final f in _factors) {
      if ((candidateBpm / (currentBpm * f) - 1.0).abs() <= _tol) {
        k = f;
        break;
      }
    }
    if (k == 0.0) {
      // Genuine non-family tempo change — the detector's own snap debounce
      // is the right judge. Family evidence no longer applies.
      _clearChallenger();
      return candidateBpm;
    }

    // Weak family evidence folds but does not accumulate.
    if (confidence < _minConf) return candidateBpm / k;

    // Accumulate continuous dominance for this family.
    final sameRun = _chalFactor > 0 &&
        (k / _chalFactor - 1.0).abs() < 0.01 &&
        now - _chalLastMs <= _gapMs;
    if (!sameRun) {
      _chalFactor = k;
      _chalStartMs = now;
      // Refractory decided once per run — a released run must not re-check
      // it against its own switch timestamp.
      _chalNeedMs =
          now - _lastSwitchMs < _refractoryMs ? _holdMs * 2.0 : _holdMs;
    }
    _chalLastMs = now;

    if (now - _chalStartMs >= _chalNeedMs) {
      // Challenger sustained long enough — release the fold. The run stays
      // alive so every subsequent frame also passes through, giving the
      // detector's snap debounce the consecutive windows it needs to commit
      // the new octave; once committed, candidates become same-tempo and the
      // run ends there.
      _lastSwitchMs = now;
      return candidateBpm;
    }

    return candidateBpm / k;
  }

  void _clearChallenger() {
    _chalFactor = 0.0;
    _chalStartMs = -1.0;
    _chalLastMs = -1.0;
    _chalNeedMs = 0.0;
  }
}
