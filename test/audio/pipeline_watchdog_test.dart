import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/pipeline_watchdog.dart';

void main() {
  // ── Phase 6 watchdog regression coverage ────────────────────────────────
  //
  // The watchdog is a stateless-per-tick rule engine that watches the audio
  // pipeline for "tiho zataji" — silent failures where one component locks
  // up (stale histogram, lying confidence, frozen timestamps) without ever
  // crashing. It must:
  //   • leave a healthy stream alone
  //   • fire a soft-reset when audio is clearly present but no beats arrive
  //   • not retrigger constantly (cooldown after a reset)
  //   • flag plugin freeze without forcing a reset

  WatchdogInput baseHealthy(int t) => WatchdogInput(
        nowMs: t,
        frameTimestampMs: t,
        rms: 0.5,
        noiseGate: 0.05,
        bpmConfidence: 0.75,
        msSinceLastPulse: 250,
        medianPulseIntervalMs: 500,
        beatClockLocked: true,
      );

  test('healthy stream stays in ok state', () {
    final wd = PipelineWatchdog();
    var t = 0;
    for (var i = 0; i < 200; i++) {
      final v = wd.tick(baseHealthy(t));
      expect(v.softResetRequested, isFalse,
          reason: 'healthy stream must never request a reset');
      expect(v.state, WatchdogState.ok);
      t += 33;
    }
  });

  test('stuck flywheel under audio triggers soft-reset', () {
    final wd = PipelineWatchdog();
    // First a few healthy ticks so the watchdog has context.
    var t = 0;
    for (var i = 0; i < 10; i++) {
      wd.tick(baseHealthy(t));
      t += 33;
    }
    // Now: audio is loud, but pulses stopped arriving 5+ seconds ago.
    final v = wd.tick(WatchdogInput(
      nowMs: t,
      frameTimestampMs: t,
      rms: 0.5,
      noiseGate: 0.05,
      bpmConfidence: 0.85,
      msSinceLastPulse: 5200,
      medianPulseIntervalMs: 500,
      beatClockLocked: true,
    ));
    expect(v.softResetRequested, isTrue,
        reason: 'long silent gap with claimed lock must request reset');
    expect(v.state, WatchdogState.recoveringSoftReset);
  });

  test('quiet audio (below noise gate) does NOT trigger reset', () {
    final wd = PipelineWatchdog();
    final v = wd.tick(const WatchdogInput(
      nowMs: 1000,
      frameTimestampMs: 1000,
      rms: 0.01, // below gate — venue is silent
      noiseGate: 0.05,
      bpmConfidence: 0.85,
      msSinceLastPulse: 8000,
      medianPulseIntervalMs: 500,
      beatClockLocked: true,
    ));
    expect(v.softResetRequested, isFalse,
        reason: 'silence is not a fault — never reset');
  });

  test('cooldown prevents back-to-back resets', () {
    final wd = PipelineWatchdog();
    // Trigger a reset.
    final v1 = wd.tick(const WatchdogInput(
      nowMs: 1000,
      frameTimestampMs: 1000,
      rms: 0.5,
      noiseGate: 0.05,
      bpmConfidence: 0.85,
      msSinceLastPulse: 6000,
      medianPulseIntervalMs: 500,
      beatClockLocked: true,
    ));
    expect(v1.softResetRequested, isTrue);

    // Same fault 1s later — cooldown should swallow it so the analyzer can
    // actually settle on the new search.
    final v2 = wd.tick(const WatchdogInput(
      nowMs: 2000,
      frameTimestampMs: 2000,
      rms: 0.5,
      noiseGate: 0.05,
      bpmConfidence: 0.85,
      msSinceLastPulse: 7000,
      medianPulseIntervalMs: 500,
      beatClockLocked: true,
    ));
    expect(v2.softResetRequested, isFalse,
        reason: 'must respect cooldown window after a reset');
  });

  test('frozen frame timestamp flags plugin freeze without resetting', () {
    final wd = PipelineWatchdog();
    var nowWall = 0;
    const frozenTs = 5000;
    for (var i = 0; i < 50; i++) {
      // wall clock advances, but frame timestamp is stuck — native plugin
      // stopped delivering frames.
      final v = wd.tick(WatchdogInput(
        nowMs: nowWall,
        frameTimestampMs: frozenTs,
        rms: 0.5,
        noiseGate: 0.05,
        bpmConfidence: 0.7,
        msSinceLastPulse: 200,
        medianPulseIntervalMs: 500,
        beatClockLocked: true,
      ));
      if (i > 35) {
        // After ~1s of frozen timestamps the watchdog must flag it.
        expect(v.pluginFrozen, isTrue,
            reason: 'persistent frame freeze must surface to caller');
        expect(v.softResetRequested, isFalse,
            reason: 'plugin freeze is the caller’s problem, not a soft-reset');
      }
      nowWall += 33;
    }
  });

  test('reset+recovery path: real beats stop the watchdog re-firing', () {
    final wd = PipelineWatchdog();
    // Trigger.
    final v1 = wd.tick(const WatchdogInput(
      nowMs: 1000,
      frameTimestampMs: 1000,
      rms: 0.5,
      noiseGate: 0.05,
      bpmConfidence: 0.85,
      msSinceLastPulse: 6000,
      medianPulseIntervalMs: 500,
      beatClockLocked: true,
    ));
    expect(v1.softResetRequested, isTrue);

    // 6 seconds later (well past cooldown) but the analyzer has recovered:
    // pulses are arriving normally again. No further reset.
    final v2 = wd.tick(const WatchdogInput(
      nowMs: 7000,
      frameTimestampMs: 7000,
      rms: 0.5,
      noiseGate: 0.05,
      bpmConfidence: 0.8,
      msSinceLastPulse: 200,
      medianPulseIntervalMs: 500,
      beatClockLocked: true,
    ));
    expect(v2.softResetRequested, isFalse);
    expect(v2.state, WatchdogState.ok);
  });
}
