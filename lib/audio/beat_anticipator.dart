/// Shared beat anticipation for the effects that are NOT the unified chain.
///
/// Motivation: `SwapEffect` fires its beat through `UnifiedBeatChain`, which
/// shifts the emit `fireLeadMs` ahead of the predicted beat to compensate the
/// ~70–100 ms mic→pixel pipeline (and biases toward audio-lead, which human
/// AV-synchrony perception tolerates far better than vision-lag). The other
/// effects call the stateless `beatTrigger()`, which fires REACTIVELY on
/// `isBeat` — i.e. a full pipeline latency late, every beat, forever.
///
/// That is the one thing all four effects genuinely share: *when* a beat
/// should be shown. Everything else about them differs by design — Pulse
/// spawns waves with its own intensity envelope, Flash runs a strobe stride
/// behind a trust gate, Flow free-runs a colour tide off the bar grid. This
/// module therefore supplies ONLY the timing edge; each effect keeps its own
/// gating, intensity mapping and look, and simply ANDs this edge in place of
/// the raw reactive one.
///
/// Each effect owns its own instance (the fire/echo state is per-effect —
/// Pulse and Flash must not consume each other's beats).
///
/// Behaviour:
///  * disabled, unlocked, or no forward estimate → returns [reactiveEdge]
///    unchanged, so flag-off is bit-exact with today;
///  * enabled + locked → fires once when the grid says the beat is
///    [_leadMs] away, then swallows the reactive echo that arrives when the
///    beat actually lands, so a beat is never shown twice.
///
/// Dark-launched: `ant_enabled`.
library;

class BeatAnticipator {
  bool _enabled = false;

  /// How far ahead of the predicted beat to fire (ms). Default matches the
  /// validated total-early target the adaptive chain converges on.
  double _leadMs = 75.0;

  /// Hard anti-double-fire floor between two emitted edges.
  double _minGapMs = 120.0;

  /// After an anticipated fire, reactive edges are swallowed until the real
  /// beat has passed. Scaled from the lead plus a margin for grid jitter.
  double _echoMarginMs = 45.0;

  double _lastFireMs = -1.0;
  double _echoUntilMs = -1.0;

  bool get enabled => _enabled;
  double get leadMs => _leadMs;

  /// True when the last edge [step] returned was fired ahead of the beat (by
  /// [leadMs]); false when it was a reactive edge at the beat itself.
  /// Telemetry only: lets an event be placed on the beat it was meant for.
  bool get lastFireAnticipated => _lastFireAnticipated;
  bool _lastFireAnticipated = false;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['ant_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    _leadMs = ((cfg['ant_lead_ms'] as num?)?.toDouble() ?? _leadMs)
        .clamp(0.0, 150.0);
    _minGapMs = ((cfg['ant_min_gap_ms'] as num?)?.toDouble() ?? _minGapMs)
        .clamp(60.0, 400.0);
    _echoMarginMs =
        ((cfg['ant_echo_margin_ms'] as num?)?.toDouble() ?? _echoMarginMs)
            .clamp(0.0, 200.0);
  }

  /// One decision per analyzed frame.
  ///
  /// [msToNextBeat] is BeatClock's authoritative forward estimate (<= 0 means
  /// unknown). [reactiveEdge] is what the effect would have used today —
  /// normally `beatTrigger(a)`. [locked] gates anticipation on a trusted grid;
  /// without one the forward estimate is meaningless and we stay reactive.
  bool step({
    required double msToNextBeat,
    required double nowMs,
    required bool locked,
    required bool reactiveEdge,
  }) {
    if (!_enabled) {
      if (reactiveEdge) _lastFireAnticipated = false;
      return reactiveEdge;
    }

    // No trusted grid → the forward estimate cannot be trusted either.
    // Fall back to reactive firing (still better than nothing).
    if (!locked || msToNextBeat <= 0) {
      if (reactiveEdge && _gapOk(nowMs)) {
        _lastFireMs = nowMs;
        _lastFireAnticipated = false;
        return true;
      }
      return false;
    }

    // The real beat that follows an anticipated fire arrives ~lead ms later
    // and would raise reactiveEdge again — swallow it.
    if (nowMs < _echoUntilMs) return false;

    if (msToNextBeat <= _leadMs && _gapOk(nowMs)) {
      _lastFireMs = nowMs;
      _echoUntilMs = nowMs + _leadMs + _echoMarginMs;
      _lastFireAnticipated = true;
      return true;
    }

    // Anticipation missed (frame straddled the window, or the lead is 0):
    // still honour the reactive edge so a beat is never dropped entirely.
    // EVERY-BEAT mandate — late beats the visual, a skipped one does not.
    if (reactiveEdge && _gapOk(nowMs)) {
      _lastFireMs = nowMs;
      _echoUntilMs = -1.0;
      _lastFireAnticipated = false;
      return true;
    }
    return false;
  }

  bool _gapOk(double nowMs) =>
      _lastFireMs < 0 || (nowMs - _lastFireMs) >= _minGapMs;

  void reset() {
    _lastFireMs = -1.0;
    _echoUntilMs = -1.0;
    _lastFireAnticipated = false;
  }
}
