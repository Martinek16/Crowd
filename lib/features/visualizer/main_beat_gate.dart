// Main-beat-first swap gate.
//
// Philosophy: this gate is a HARD FLOOR, not a half-time enforcer.  It
// guarantees that two colour swaps can never land closer than
// `sideGapBeats` × the current beat interval — so at the default of 1.0
// beats it is simply a "one swap per beat" ceiling that rejects
// subdivision spikes (snares, hi-hats) while allowing every real PLL
// beat to fire on time.
//
// Why 1.0 instead of 1.5 (half-time):
//
// Earlier versions used 1.5 to force a "beat-1 + beat-3" pattern.  That
// was rejected in real-device testing because it felt like the visual
// was lagging: users heard four clear beats per bar but only saw two
// flashes, and any missed downbeat pushed the next flash onto beat 3,
// which reads as a one-beat delay.  The policy of "when do we skip
// beats" was moved to SwapCadenceRegulator (reactive, density-based),
// which only downshifts when the music is actually busy.  This gate
// just keeps us from firing faster than one swap per beat.
//
// Composition with other gates:
//
//   • AcousticEvidence    — rejects swaps in silence
//   • PhaseProximity      — rejects off-beat subdivisions
//   • MainBeatGate (this) — rejects sub-beat retriggers
//   • SwapCadenceRegulator — reactive half-time / bar-only when dense
//
// Exempt paths (still need to fire even if the gate would say no):
//   • Drop edges — rare, musically unmissable
//   • Force-swap strong beats
//   • Freeze-escape (after 3 s of frozen visual while music plays)
//   • Flywheel fallback for a missed PLL beat — letting the gate reject
//     this would leave the screen frozen for an entire beat period.
//
// Cost per frame: one integer subtract, one compare, one multiply.
library;

class MainBeatGate {
  /// Required multiples of the current beat interval between a side-beat
  /// swap and the previous swap.  Set to 0.8: a side-beat swap is rejected
  /// only if it lands within 0.8 of a beat of the previous swap, giving a
  /// 20 % jitter margin so every on-grid side beat (gap ≈ 1.0 beat) passes,
  /// while two swaps can never sustain closer than 0.8 beat apart.
  ///
  /// v1.1.2 finding: the old default of 1.0 assumed `gap = beatInterval`
  /// would *exactly* satisfy `gap >= 1.0 × beatInterval`, but wall-clock
  /// gap jitters just below the nominal interval on ~half of consecutive
  /// beats, so the gate silently dropped roughly every other on-grid side
  /// beat.  This was dormant before v1.1.2 (effects saw low native
  /// confidence, so `_isMainBeat` treated every beat as a "main" and this
  /// side-gap never applied).  Once v1.1.2 unified confidence made the
  /// locked regime engage reliably, beats 2/3/4 became "sides" and this
  /// gate started eating clear beats at every tempo — the user-reported
  /// "drops a ton of clear beats".
  ///
  /// 0.5 was tried first but was too loose: at >120 BPM half a beat is
  /// below the 250 ms absolute floor, so busy sections could sustain swaps
  /// right at the 4 Hz floor and trip the ≥5-swaps-per-second burst
  /// detector.  0.8 keeps swaps at most ~1.25 per beat (≤3.75 Hz even at
  /// the 180 BPM N=1 ceiling), eliminating that burst pathway while still
  /// clearing on-grid beats.  The 250 ms absolute floor (enforced in
  /// SwapEffect) remains the hard anti-flicker guard; SwapCadenceRegulator
  /// still handles reactive downshifting when the content is actually busy.
  double _sideGapBeats = 0.8;

  /// Absolute minimum gap for main swaps, in ms.  Stops rapid re-fires if
  /// the BeatClock briefly oscillates.  Kept small because the visual
  /// state machine and photosensitivity floor already enforce their own
  /// minima elsewhere.
  int _mainMinGapMs = 200;

  /// Fallback gap in ms used when the BPM is unknown (e.g., the first
  /// second of a new session).  Lives above the photosensitivity floor
  /// so it never strobes, but below one second so it does not cripple
  /// slow music during warmup.
  int _unknownBpmFallbackMs = 400;

  int _lastSwapMs = 0;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _sideGapBeats          = (cfg['mbg_side_gap_beats']   as num?)?.toDouble() ?? _sideGapBeats;
    _mainMinGapMs          = (cfg['mbg_main_min_gap_ms']  as num?)?.toInt()    ?? _mainMinGapMs;
    _unknownBpmFallbackMs  = (cfg['mbg_unknown_fallback'] as num?)?.toInt()    ?? _unknownBpmFallbackMs;
    // Guardrails: never let side gap collapse below a quarter beat —
    // that would effectively disable the gate.  Likewise never let it
    // exceed two full bars (8 beats); above that the cadence regulator
    // should be used instead.
    if (_sideGapBeats < 0.25) _sideGapBeats = 0.25;
    if (_sideGapBeats > 8.0)  _sideGapBeats = 8.0;
    if (_mainMinGapMs < 80)  _mainMinGapMs = 80;
    if (_mainMinGapMs > 500) _mainMinGapMs = 500;
  }

  /// True when a candidate swap is allowed by the gate.
  ///
  /// [isMain] — whether the candidate is a main-beat position (downbeat,
  ///   drop edge, or we lack bar info).
  /// [bpm]    — current estimated BPM; <=0 means unknown, falls back to
  ///   [_unknownBpmFallbackMs].
  /// [nowMs]  — current wall-clock timestamp.
  bool allow({
    required bool isMain,
    required double bpm,
    required int nowMs,
  }) {
    final gap = nowMs - _lastSwapMs;
    if (isMain) return gap >= _mainMinGapMs;
    if (bpm <= 0) return gap >= _unknownBpmFallbackMs;
    final beatMs = 60000.0 / bpm;
    return gap >= beatMs * _sideGapBeats;
  }

  /// Must be called after every swap that actually fires, regardless of
  /// which path produced it.  This is what makes the gate track "time
  /// since last swap of any kind" instead of only main-vs-main intervals.
  void record(int nowMs) {
    _lastSwapMs = nowMs;
  }

  void reset() {
    _lastSwapMs = 0;
  }
}
