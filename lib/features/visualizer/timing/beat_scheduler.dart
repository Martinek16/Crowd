import 'beat_phase_predictor.dart';
import 'tempo_lock.dart';
import 'timing_telemetry.dart';

/// Phase-locked beat scheduler.
///
/// Orchestrates [TempoLock] + [BeatPhasePredictor] into a single API the
/// visualizer can drive each frame.  This is the predict-correct layer
/// the engineering analysis recommended:
///
///   1. BeatClock supplies the *live* BPM estimate and onset events.
///   2. [TempoLock] gates the BPM into a sticky value with hysteresis.
///   3. [BeatPhasePredictor] computes the predicted next-beat instant.
///   4. The scheduler emits a [BeatTick] when **either** the predictor
///      is due **or** a live onset confirms within the window — never
///      both, never a duplicate inside one beat interval.
///
/// Net effect: visuals fire on *equal-distance* phases (sched.tick from
/// the predictor) even when individual onsets are missed; a confirming
/// onset gently pulls the phase via [BeatPhasePredictor.correctWithOnset].
///
/// The scheduler does not know about effects, swap cadence, or the visual
/// state machine — those plug in by calling [poll] each paint frame and
/// reacting to the returned tick.
class BeatScheduler {
  final TempoLock _tempo;
  final BeatPhasePredictor _phase;

  /// Minimum time (ms) between emitted ticks.  Defensive — should never
  /// trigger in practice because the predictor advances by a full beat
  /// interval per tick.  Acts as a WCAG 2.3.1 safety floor.
  final int minTickGapMs;

  /// Grace period (ms) after a beat becomes due during which the
  /// scheduler waits for a live-onset confirmation before falling back
  /// to a predicted tick.  Onset detection has frame-rate latency, so
  /// firing instantly on `isBeatDue` would emit predicted ticks just
  /// before late-but-valid onsets arrive.  Should be ≪ half the phase
  /// window so it can never delay past the *next* beat's window.
  final int graceWaitMs;

  int _lastTickMs = 0;
  int _lastConfidence0to100 = 0;

  BeatScheduler({
    TempoLock? tempo,
    BeatPhasePredictor? phase,
    this.minTickGapMs = 200,
    this.graceWaitMs = 40,
  })  : _tempo = tempo ?? TempoLock(),
        _phase = phase ?? BeatPhasePredictor();

  /// Current sticky BPM (0 if not yet locked).
  double get bpm => _tempo.bpm;
  bool get isLocked => _tempo.isLocked;

  TempoLockSnapshot tempoSnapshot(int nowMs) => _tempo.snapshot(nowMs);

  /// Feed the live BPM estimate from BeatClock.  Should be called as
  /// frequently as BeatClock updates (every analyzed audio frame).
  void onBpmEstimate({
    required double bpm,
    required double confidence,
    required int nowMs,
  }) {
    _lastConfidence0to100 = (confidence * 100).round();
    final switched = _tempo.update(
      bpm: bpm,
      confidence: confidence,
      nowMs: nowMs,
    );
    if (switched) {
      _phase.anchor(nowMs: nowMs, bpm: _tempo.bpm);
    } else if (_phase.hasAnchor) {
      _phase.updateBpm(_tempo.bpm);
    }
  }

  /// Feed a live onset event from the detector.  Returns true when the
  /// onset confirmed the predicted phase (i.e. it was inside the window).
  bool onLiveOnset(int onsetMs) {
    if (!_phase.hasAnchor) return false;
    final err = _phase.phaseError(onsetMs);
    if (!err.isFinite) return false;
    _phase.correctWithOnset(onsetMs);
    return true;
  }

  /// Called every paint frame.  Returns a [BeatTick] when the predictor's
  /// next-beat instant has passed (and the min-gap has elapsed), else null.
  ///
  /// [confirmingOnsetMs] — pass an onset timestamp from the same frame if
  /// the detector fired; the scheduler treats the tick as live-confirmed
  /// (predicted=false) when the onset is inside the window.
  BeatTick? poll({required int nowMs, int? confirmingOnsetMs}) {
    if (!_phase.hasAnchor) return null;

    // Apply onset to phase BEFORE the due check.  An onset arriving a
    // few ms early (negative phase error) would otherwise be discarded
    // because we'd return null on "not due yet" — but that onset is
    // exactly the live confirmation we want to use to *make* the next
    // tick due.  Letting it pull the anchor first realigns prediction
    // with reality, then the due check sees an accurate next-beat time.
    var confirmed = false;
    if (confirmingOnsetMs != null) {
      confirmed = onLiveOnset(confirmingOnsetMs);
    }

    if (!_phase.isBeatDue(nowMs)) return null;
    if (nowMs - _lastTickMs < minTickGapMs) return null;

    // Grace window: if we don't have a live confirmation yet, wait a
    // few ms in case the onset is in flight but not yet delivered to
    // this frame.  Confirmed ticks bypass the wait — they're already
    // anchored to a real event.
    if (!confirmed) {
      final dueSinceMs = nowMs - _phase.nextBeatAtMs();
      if (dueSinceMs < graceWaitMs) return null;
    }

    _lastTickMs = nowMs;
    final tick = BeatTick(
      nowMs: nowMs,
      bpm: _tempo.bpm,
      confidence: _lastConfidence0to100 / 100.0,
      beatIndex: _phase.beatIndex,
      predicted: !confirmed,
    );
    // Advance past the just-emitted boundary plus any boundaries that
    // were missed while the paint loop was stalled — keeps the next
    // prediction relevant rather than emitting a long backlog.
    _phase.advanceIndex();
    _phase.advancePastNow(nowMs);
    return tick;
  }

  /// Reset all state — called when BeatClock loses lock or a new session
  /// starts.  Cheap (three field clears).
  void reset() {
    _tempo.reset();
    _phase.reset();
    _lastTickMs = 0;
    _lastConfidence0to100 = 0;
  }
}
