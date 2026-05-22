/// Liveness watchdog for the audio analysis pipeline.
///
/// Detects "tihe okvare" — components that silently lock up (poisoned
/// histogram, lying confidence, frozen native plugin) without ever throwing.
/// The watchdog itself is stateless per-tick: it inspects the inputs and
/// returns a verdict. A small amount of internal memory (cooldown timer,
/// frame-freeze counter) is needed across ticks but never accumulates.
///
/// Caller (AudioAnalyzer) is responsible for:
///   • populating [WatchdogInput] each frame
///   • acting on [WatchdogVerdict.softResetRequested] (clear histograms,
///     drop the flywheel back to searching while keeping the BPM hint)
///   • surfacing [WatchdogVerdict.pluginFrozen] to the higher layer that
///     owns the native plugin handle.
///
/// Design rules:
///   • Never reset on silence (rms below noiseGate). Quiet ≠ broken.
///   • Soft-resets are the only side-effect; never touch slow-adapting EMAs.
///   • Cooldown after every soft-reset so the analyzer can actually settle.
///   • Each rule needs sustained evidence (multi-second), never single-frame.
library;

enum WatchdogState {
  /// No anomaly detected.
  ok,

  /// Anomaly noticed but not yet acted on (cooldown active or rule
  /// requires more evidence). Effects can choose to dim slightly.
  suspicious,

  /// Soft-reset has just been requested this frame.
  recoveringSoftReset,
}

/// Snapshot of pipeline signals fed into the watchdog every analyzer tick.
class WatchdogInput {
  /// Wall-clock milliseconds (monotonic) at the time of the tick. Distinct
  /// from [frameTimestampMs] so we can detect when the native plugin stops
  /// delivering frames while the rest of the app keeps ticking.
  final int nowMs;

  /// Timestamp from the audio frame itself. If this stops advancing while
  /// [nowMs] keeps moving, the native plugin is frozen.
  final int frameTimestampMs;

  /// Auto-gain RMS this frame (0–1).
  final double rms;

  /// Effective noise-floor cutoff (0–1). Below this, audio is treated as
  /// silence and the watchdog stays quiet.
  final double noiseGate;

  /// BPM confidence reported by the BeatClock (0–1). Used to detect a
  /// "claimed lock" that doesn't match observed pulses.
  final double bpmConfidence;

  /// Milliseconds since the last confirmed PulseDetector pulse.
  final int msSinceLastPulse;

  /// Current dominant interval in ms. Used to scale the "stuck" threshold so
  /// slow-tempo songs (1 s period) don't trip a 3 s gap detector.
  final double medianPulseIntervalMs;

  /// True if the BeatClock currently reports `locked` or `drifting`. False
  /// means the flywheel is already searching — no need for the watchdog to
  /// shake it.
  final bool beatClockLocked;

  const WatchdogInput({
    required this.nowMs,
    required this.frameTimestampMs,
    required this.rms,
    required this.noiseGate,
    required this.bpmConfidence,
    required this.msSinceLastPulse,
    required this.medianPulseIntervalMs,
    required this.beatClockLocked,
  });
}

class WatchdogVerdict {
  final WatchdogState state;
  final bool softResetRequested;
  final bool pluginFrozen;

  /// Short tag for telemetry / debug overlay. e.g. "stuck_flywheel".
  final String reason;

  const WatchdogVerdict({
    required this.state,
    required this.softResetRequested,
    required this.pluginFrozen,
    required this.reason,
  });

  static const ok =
      WatchdogVerdict(state: WatchdogState.ok, softResetRequested: false, pluginFrozen: false, reason: '');
}

class PipelineWatchdog {
  /// Soft-reset cooldown — after firing, suppress further resets for this
  /// long so the analyzer has time to re-lock onto the music.
  static const int _cooldownMs = 5000;

  /// Plugin-freeze hysteresis — frame timestamps must stop advancing for at
  /// least this long (wall-clock) before we flag the plugin as frozen.
  /// Below this, a brief audio underrun is normal.
  static const int _frozenFrameThresholdMs = 1000;

  /// Hard floor on the "stuck flywheel" pulse-gap threshold. Even at 200 BPM
  /// (300 ms period), a 3.5 s silence with a claimed lock is suspect.
  static const int _stuckGapFloorMs = 3500;

  /// Multiplier applied to medianPulseIntervalMs to derive the gap
  /// threshold. 7× covers most real silent fills (drop intros, ambient
  /// breaks) while still catching genuine freezes.
  static const double _stuckGapMedianMult = 7.0;

  int _resetCooldownUntilMs = 0;
  int _lastFrameTs = -1;
  int _lastFrameTsChangeWallMs = 0;

  WatchdogVerdict tick(WatchdogInput input) {
    // ── Plugin freeze tracking ─────────────────────────────────────────────
    // Wall-clock advances; if the audio frame timestamp does not, the native
    // plugin has stopped delivering. We don't trigger a soft-reset for this:
    // the analyzer's state is fine, the upstream is broken.
    if (input.frameTimestampMs != _lastFrameTs) {
      _lastFrameTs = input.frameTimestampMs;
      _lastFrameTsChangeWallMs = input.nowMs;
    }
    final framesFrozenForMs =
        (input.nowMs - _lastFrameTsChangeWallMs).clamp(0, 1 << 30);
    final pluginFrozen = framesFrozenForMs >= _frozenFrameThresholdMs;

    // ── Silence guard ─────────────────────────────────────────────────────
    final audioPresent = input.rms > input.noiseGate;
    if (!audioPresent) {
      return WatchdogVerdict(
        state: pluginFrozen ? WatchdogState.suspicious : WatchdogState.ok,
        softResetRequested: false,
        pluginFrozen: pluginFrozen,
        reason: pluginFrozen ? 'plugin_frozen' : '',
      );
    }

    // ── Cooldown guard ────────────────────────────────────────────────────
    if (input.nowMs < _resetCooldownUntilMs) {
      return WatchdogVerdict(
        state: WatchdogState.suspicious,
        softResetRequested: false,
        pluginFrozen: pluginFrozen,
        reason: 'cooldown',
      );
    }

    // ── Rule 1: stuck flywheel / lying confidence (folded together) ───────
    // Audio is present, the flywheel claims a lock (or just moderate
    // confidence), but no real pulse has arrived for many beat-periods. The
    // most likely cause is a poisoned dominant-interval histogram or a stale
    // tempo lock from a song that already changed. Soft-reset gives the
    // analyzer a clean shot at re-locking.
    final scaledGap =
        (input.medianPulseIntervalMs * _stuckGapMedianMult).round();
    final gapThresholdMs =
        scaledGap > _stuckGapFloorMs ? scaledGap : _stuckGapFloorMs;
    final claimedLock =
        input.beatClockLocked || input.bpmConfidence > 0.65;

    if (claimedLock && input.msSinceLastPulse > gapThresholdMs) {
      _resetCooldownUntilMs = input.nowMs + _cooldownMs;
      return WatchdogVerdict(
        state: WatchdogState.recoveringSoftReset,
        softResetRequested: true,
        pluginFrozen: pluginFrozen,
        reason: 'stuck_flywheel',
      );
    }

    return WatchdogVerdict(
      state: WatchdogState.ok,
      softResetRequested: false,
      pluginFrozen: pluginFrozen,
      reason: '',
    );
  }

  /// Forget all state. Call when the analyzer itself is hard-reset.
  void reset() {
    _resetCooldownUntilMs = 0;
    _lastFrameTs = -1;
    _lastFrameTsChangeWallMs = 0;
  }
}
