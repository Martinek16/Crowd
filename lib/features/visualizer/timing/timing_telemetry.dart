/// Telemetry structs for the phase-locked beat scheduler.
///
/// Kept tiny and dependency-free so the timing layer doesn't reach back
/// into BeatClock / detector internals.  All fields are immutable so a
/// snapshot can be safely passed to debug overlays / session reports.
library;

/// A single emitted beat tick from the [BeatScheduler].
///
/// [predicted] = true means the scheduler fired on its predicted phase
/// without a confirming onset in the window (graceful-degradation tick).
/// false means a live onset confirmed within the predicted window.
class BeatTick {
  final int nowMs;
  final double bpm;
  final double confidence;
  final int beatIndex;
  final bool predicted;

  const BeatTick({
    required this.nowMs,
    required this.bpm,
    required this.confidence,
    required this.beatIndex,
    required this.predicted,
  });
}

/// Read-only view of the tempo lock state — exposed for debug overlay
/// and session reports.  All times in milliseconds.
class TempoLockSnapshot {
  final double stickyBpm;
  final double candidateBpm;
  final int candidateHeldMs;
  final bool locked;

  const TempoLockSnapshot({
    required this.stickyBpm,
    required this.candidateBpm,
    required this.candidateHeldMs,
    required this.locked,
  });

  static const empty = TempoLockSnapshot(
    stickyBpm: 0,
    candidateBpm: 0,
    candidateHeldMs: 0,
    locked: false,
  );
}
