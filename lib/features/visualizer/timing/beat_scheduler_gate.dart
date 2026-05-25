import '../../../audio/audio_analyzer.dart';
import 'beat_scheduler.dart';
import 'timing_telemetry.dart';

/// Adapter between [AnalyzedAudio] (the audio analyzer's per-frame snapshot)
/// and [BeatScheduler] (the predict-correct phase-locked tick emitter).
///
/// The gate's job is twofold:
///
///   1. **Ingest** — feed BPM estimates and onset events into the scheduler.
///      We only treat *rising edges* of `isBeat` / `isOnBeatPulse` as onsets:
///      `isBeat` is already a one-shot crossing in the analyzer, but
///      `isOnBeatPulse` can stay `true` across consecutive frames; without
///      edge detection we'd feed the same event multiple times and tug the
///      predictor's phase repeatedly.
///
///   2. **Emit** — poll the scheduler every frame and expose `tick(nowMs)`
///      so [SwapEffect] can swap colors *only* on phase-locked instants
///      rather than on every heuristic pulse.
///
/// Confidence floor: we don't feed BPM estimates below
/// [minIngestConfidence].  Low-confidence frames are exactly the
/// octave-error pollution we're trying to ignore — the [TempoLock] layer
/// already enforces a 0.40 threshold, but pre-filtering here saves cycles
/// when ambient/silent passages flood the analyzer with junk BPM values.
class BeatSchedulerGate {
  final BeatScheduler scheduler;

  /// Don't ingest BPM estimates below this confidence — they're the noise
  /// the predict-correct layer is designed to ignore in the first place.
  final double minIngestConfidence;

  bool _prevBeatEdge = false;
  bool _prevOnBeatPulse = false;

  BeatSchedulerGate({
    BeatScheduler? scheduler,
    this.minIngestConfidence = 0.30,
  }) : scheduler = scheduler ?? BeatScheduler();

  double get bpm => scheduler.bpm;
  bool get isLocked => scheduler.isLocked;
  TempoLockSnapshot tempoSnapshot(int nowMs) => scheduler.tempoSnapshot(nowMs);

  /// Drive the scheduler from one analyzer frame.  Returns a [BeatTick] when
  /// the scheduler decides a beat should fire on this frame, else null.
  ///
  /// Call once per analyzed-audio frame inside `onAnalyzedAudio`.  Cheap —
  /// at most one `onBpmEstimate` and one `poll` per call.
  BeatTick? onFrame(AnalyzedAudio a, int nowMs) {
    if (a.bpm > 0 && a.bpmConfidence >= minIngestConfidence) {
      scheduler.onBpmEstimate(
        bpm: a.bpm,
        confidence: a.bpmConfidence,
        nowMs: nowMs,
      );
    }

    int? onsetMs;
    // Rising edge of native PLL beat — highest-quality onset signal.
    if (a.isBeat && !_prevBeatEdge) {
      onsetMs = nowMs;
    } else if (a.isOnBeatPulse && !_prevOnBeatPulse) {
      // Fall back to heuristic on-beat pulse only when PLL didn't fire.
      onsetMs = nowMs;
    }
    _prevBeatEdge = a.isBeat;
    _prevOnBeatPulse = a.isOnBeatPulse;

    return scheduler.poll(nowMs: nowMs, confirmingOnsetMs: onsetMs);
  }

  /// Reset internal state.  Wire to BeatClock lock-loss so we don't carry
  /// a stale anchor across songs.
  void reset() {
    scheduler.reset();
    _prevBeatEdge = false;
    _prevOnBeatPulse = false;
  }
}
