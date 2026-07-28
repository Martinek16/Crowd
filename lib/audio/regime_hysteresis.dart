/// Hysteresis on the chain↔textural regime boundary.
///
/// Motivation (v1.3.0 fleet): the swap routing in SwapEffect hands authority
/// to the unified beat chain when `bpmConfidence >= kChainResetBpmConf`
/// (0.15) and to the textural (beat-less) path below it — a single sharp
/// compare. In degraded conditions (distance, small speakers, low SNR —
/// only 51.6 % of fleet beats clear all gates) the confidence hovers exactly
/// at that line, so the regime flaps every few frames. Each flap resets
/// textural segment state and re-seats the chain schedule, which reads as
/// either colour churn or a frozen visual at the worst possible moment.
///
/// This module debounces the boundary with time hysteresis, the same pattern
/// as the BPM source arbiter (`aa_bpm_src_hyst_enabled`) and
/// TempoOctaveArbiter: bpmConf must stay below the threshold continuously
/// for [_hystMs] before the regime drops to textural, and stay above
/// threshold+[_delta] continuously for [_hystMs] before it returns to the
/// chain. A single frame of contrary evidence restarts the streak.
///
/// Dark-launched: disabled by default, `rgm_hyst_enabled=1` turns it on.
/// While disabled the module mirrors the raw compare each frame, so enabling
/// mid-session starts from the regime that is actually active — never a
/// stale side. Flag-off behaviour is bit-identical to the raw compare.
class RegimeHysteresis {
  bool _enabled = false;

  /// Continuous ms of contrary evidence required before a regime switch.
  double _hystMs = 1500.0;

  /// Extra confidence above the threshold required to RETURN to the chain
  /// (Schmitt dead band — leaving and re-entering must not share one line).
  double _delta = 0.05;

  /// Committed side. true = chain, false = textural. Starts textural: at
  /// session start bpmConf is 0 and the textural path is the only authority
  /// that can fire (NEVER-FREEZE) — the chain would just RESET.
  bool _chainSide = false;

  /// When the current streak of contrary evidence started (-1 = no streak).
  double _pendingSinceMs = -1.0;

  bool get enabled => _enabled;
  bool get chainSide => _chainSide;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['rgm_hyst_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    _hystMs = ((cfg['rgm_hyst_ms'] as num?)?.toDouble() ?? _hystMs)
        .clamp(250.0, 8000.0);
    _delta = ((cfg['rgm_hyst_delta'] as num?)?.toDouble() ?? _delta)
        .clamp(0.0, 0.30);
  }

  /// One routing decision per frame. Returns true when the chain side of the
  /// confidence boundary is authoritative. Callers keep their other routing
  /// terms (beatClockState, bpm > 0) outside — this module only debounces the
  /// bpmConf compare. Call every frame so evidence streaks stay continuous.
  bool update({
    required double bpmConf,
    required double threshold,
    required double nowMs,
  }) {
    final raw = bpmConf >= threshold;
    if (!_enabled) {
      _chainSide = raw;
      _pendingSinceMs = -1.0;
      return raw;
    }
    final wantsSwitch =
        _chainSide ? bpmConf < threshold : bpmConf >= threshold + _delta;
    if (!wantsSwitch) {
      _pendingSinceMs = -1.0;
      return _chainSide;
    }
    if (_pendingSinceMs < 0) _pendingSinceMs = nowMs;
    if (nowMs - _pendingSinceMs >= _hystMs) {
      _chainSide = !_chainSide;
      _pendingSinceMs = -1.0;
    }
    return _chainSide;
  }

  void reset() {
    _chainSide = false;
    _pendingSinceMs = -1.0;
  }
}
