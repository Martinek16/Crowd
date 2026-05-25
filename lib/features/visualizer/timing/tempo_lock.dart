import 'timing_telemetry.dart';

/// Sticky tempo with Schmitt-trigger hysteresis.
///
/// BeatClock emits a *current* BPM estimate every frame.  In well-behaved
/// music that estimate is stable; in noisy / transitional passages it
/// jumps wildly (124 → 96 → 140 → 124) and the visual rate jitters with it.
///
/// [TempoLock] is a one-pole filter with two-state hysteresis:
///   • A `stickyBpm` is the value visuals actually use.
///   • A `candidate` is the latest BeatClock reading.
///   • The candidate only *replaces* the sticky value when:
///         |candidate − sticky| / sticky  >  switchMargin   (default 0.15)
///       AND
///         the candidate has been held that far for ≥ holdMs (default 2000 ms).
///
/// This matches the behaviour described by Stark (BTrack) and Böck (madmom):
/// once a tempo locks, keep it through brief disturbances, only release on
/// sustained evidence of a real tempo change.
class TempoLock {
  /// Relative gap that a new candidate must clear to displace the sticky.
  /// 0.15 means a +15 % / −13 % jump is required.
  final double switchMargin;

  /// How long the candidate must persist before we believe it.
  final int holdMs;

  /// Below this confidence we don't even consider switching — the live
  /// BPM estimate is too noisy to act on.
  final double minConfidence;

  double _stickyBpm = 0;
  double _candidateBpm = 0;
  int _candidateSinceMs = 0;
  bool _locked = false;

  TempoLock({
    this.switchMargin = 0.15,
    this.holdMs = 2000,
    this.minConfidence = 0.40,
  });

  double get bpm => _stickyBpm;
  bool get isLocked => _locked;

  TempoLockSnapshot snapshot(int nowMs) => TempoLockSnapshot(
        stickyBpm: _stickyBpm,
        candidateBpm: _candidateBpm,
        candidateHeldMs: _candidateBpm == 0 ? 0 : nowMs - _candidateSinceMs,
        locked: _locked,
      );

  /// Feed a fresh estimate from BeatClock.  Returns true iff [bpm] was
  /// accepted as the new sticky value (a *switch* event — useful for
  /// triggering a phase re-anchor in the scheduler).
  bool update({
    required double bpm,
    required double confidence,
    required int nowMs,
  }) {
    if (bpm <= 0) return false;

    // First lock — accept anything plausible above the confidence floor.
    if (!_locked) {
      if (confidence < minConfidence) return false;
      _stickyBpm = bpm;
      _candidateBpm = bpm;
      _candidateSinceMs = nowMs;
      _locked = true;
      return true;
    }

    // Already locked — gate on confidence and gap.
    if (confidence < minConfidence) {
      // Low confidence: keep sticky, reset candidate timer so a brief
      // bad reading doesn't accumulate toward a switch.
      _candidateBpm = _stickyBpm;
      _candidateSinceMs = nowMs;
      return false;
    }

    final gap = (bpm - _stickyBpm).abs() / _stickyBpm;
    if (gap <= switchMargin) {
      _candidateBpm = _stickyBpm;
      _candidateSinceMs = nowMs;
      return false;
    }

    // Candidate is outside the band — start / continue the hold timer.
    final candidateGap = _candidateBpm == 0
        ? double.infinity
        : (bpm - _candidateBpm).abs() / _candidateBpm;
    if (candidateGap > switchMargin) {
      // Candidate itself shifted — restart timer on the new value.
      _candidateBpm = bpm;
      _candidateSinceMs = nowMs;
      return false;
    }

    // Same candidate sustained — has it been held long enough?
    if (nowMs - _candidateSinceMs >= holdMs) {
      _stickyBpm = bpm;
      _candidateBpm = bpm;
      _candidateSinceMs = nowMs;
      return true;
    }
    return false;
  }

  /// Clear lock — called on BeatClock lock-loss / new session.
  void reset() {
    _stickyBpm = 0;
    _candidateBpm = 0;
    _candidateSinceMs = 0;
    _locked = false;
  }
}
