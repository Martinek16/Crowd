/// Phase-locked predictor of the next beat time.
///
/// Maintains an *anchor* (the last confirmed beat time) and a *beat
/// interval* (60 000 / BPM).  The next beat-to-emit is always
/// `anchor + (beatIndex + 1) * interval` — i.e. it is identified by an
/// integer index that advances each time the scheduler emits a tick.
///
/// Pure math — no Flutter, no streams, no side effects.  Lives separately
/// from [TempoLock] so the scheduler can mix-and-match (e.g. a future
/// downbeat tracker can reuse this for bar-phase prediction).
class BeatPhasePredictor {
  /// Width of the acceptance window expressed as a fraction of the beat
  /// interval.  0.15 = ±15 % around the predicted instant.  Onsets inside
  /// the window pull the phase; outside, they are treated as off-beat.
  final double windowFraction;

  /// Maximum correction applied per confirming onset, in milliseconds.
  /// Keeps the predictor from snapping to a noisy onset and losing the
  /// long-term phase.  20 ms is roughly one audio frame.
  final int maxCorrectionMs;

  int _anchorMs = 0;
  double _beatIntervalMs = 0;
  int _beatIndex = 0;
  bool _anchored = false;

  BeatPhasePredictor({
    this.windowFraction = 0.15,
    this.maxCorrectionMs = 20,
  });

  bool get hasAnchor => _anchored;

  /// Index of the next beat to emit.  0 immediately after anchoring.
  int get beatIndex => _beatIndex;

  /// Set / re-anchor the phase.  Called when [TempoLock] reports a switch
  /// or when BeatClock provides a fresh confident beat after lock-loss.
  void anchor({required int nowMs, required double bpm}) {
    if (bpm <= 0) return;
    _anchorMs = nowMs;
    _beatIntervalMs = 60000.0 / bpm;
    _beatIndex = 0;
    _anchored = true;
  }

  /// Update the beat interval without resetting phase — used when the
  /// sticky tempo nudges within the lock band.
  void updateBpm(double bpm) {
    if (bpm <= 0 || !hasAnchor) return;
    _beatIntervalMs = 60000.0 / bpm;
  }

  /// Absolute ms of the next beat boundary to be emitted.  Returns 0 if
  /// not anchored.  Note: this does **not** depend on `nowMs` — it is the
  /// scheduled next-emit time tracked by [beatIndex].
  int nextBeatAtMs() {
    if (!hasAnchor) return 0;
    return _anchorMs + ((_beatIndex + 1) * _beatIntervalMs).round();
  }

  /// True when the next-to-emit beat boundary is at or before [nowMs].
  /// The scheduler uses this each frame to decide whether to emit.
  bool isBeatDue(int nowMs) {
    if (!hasAnchor) return false;
    return nowMs >= nextBeatAtMs();
  }

  /// Phase error (ms) of an onset relative to the next-to-emit beat.
  /// Positive = onset arrived after the prediction; negative = before.
  /// Returns [double.infinity] when the onset is outside the window.
  double phaseError(int onsetMs) {
    if (!hasAnchor) return double.infinity;
    final predicted = nextBeatAtMs();
    final err = (onsetMs - predicted).toDouble();
    final window = _beatIntervalMs * windowFraction;
    if (err.abs() > window) return double.infinity;
    return err;
  }

  /// Apply a confirming onset — gently pulls the phase toward the onset
  /// while clamping the per-call correction so a noisy hit can't snap
  /// the entire predictor.  Returns the applied correction in ms.
  double correctWithOnset(int onsetMs) {
    final err = phaseError(onsetMs);
    if (!err.isFinite) return 0;
    final clamped =
        err.clamp(-maxCorrectionMs.toDouble(), maxCorrectionMs.toDouble());
    _anchorMs = (_anchorMs + clamped).round();
    return clamped;
  }

  /// Advance the beat counter by one — called by the scheduler after
  /// emitting a tick.  After this call, [nextBeatAtMs] points one beat
  /// further into the future.
  void advanceIndex() => _beatIndex++;

  /// Catch-up advance: if multiple beat boundaries have passed without
  /// being emitted (paint loop stalled, app backgrounded briefly), jump
  /// the index forward so the next prediction is the upcoming boundary
  /// rather than a stale one.
  void advancePastNow(int nowMs) {
    if (!hasAnchor) return;
    while (isBeatDue(nowMs)) {
      _beatIndex++;
    }
  }

  void reset() {
    _anchorMs = 0;
    _beatIntervalMs = 0;
    _beatIndex = 0;
    _anchored = false;
  }
}
