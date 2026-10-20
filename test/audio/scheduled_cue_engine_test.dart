import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/clock_sync.dart';
import 'package:crowd/audio/scheduled_cue_engine.dart';

void main() {
  group('ScheduledCue wire serialization', () {
    test('roundtrips all fields across 22-byte binary representation', () {
      const cue = ScheduledCue(
        masterTimestampMs: 1700000000100,
        targetCueMs: 1700000000350,
        bpm: 128.5,
        effectId: 3,
        paletteId: 7,
        epoch: 42,
      );

      final bytes = cue.toBytes();
      expect(bytes.length, ScheduledCue.wireLength);

      final restored = ScheduledCue.fromBytes(bytes);
      expect(restored, isNotNull);
      expect(restored!.masterTimestampMs, 1700000000100);
      expect(restored.targetCueMs, 1700000000350);
      expect(restored.bpm, 128.5);
      expect(restored.effectId, 3);
      expect(restored.paletteId, 7);
      expect(restored.epoch, 42);
    });
  });

  group('ScheduledCueEngine execution & jitter elimination', () {
    test('fires exactly at target local instant regardless of packet arrival jitter', () {
      final clockSync = ClockSync();
      final engine = ScheduledCueEngine(clockSync: clockSync);

      // Scenario:
      // Master is at 100,000 ms.
      // Client local time is 100,050 ms (offset = +50 ms).
      // Cue is sent at Master 100,000 ms, targeting Master 100,300 ms.
      // Expected local trigger instant = 100,300 + 50 = 100,350 ms.

      // Packet arrives at client local 100,055 ms (5 ms transmission delay)
      final cue = const ScheduledCue(
        masterTimestampMs: 100000,
        targetCueMs: 100300,
        bpm: 120.0,
        effectId: 1,
        paletteId: 2,
        epoch: 1,
      );
      engine.onCueReceived(cue, 100055);

      expect(clockSync.ready, isTrue);
      // Measured offset = 100055 - 100000 = 55 ms
      // Expected local target = 100300 + 55 = 100355 ms

      // Render frames before target: should NOT fire
      expect(engine.poll(100100).shouldFire, isFalse);
      expect(engine.poll(100200).shouldFire, isFalse);
      expect(engine.poll(100350).shouldFire, isFalse);

      // Target instant reached: MUST fire
      final fireResult = engine.poll(100355);
      expect(fireResult.shouldFire, isTrue);
      expect(fireResult.effectId, 1);
      expect(fireResult.paletteId, 2);

      // Next render frame: MUST NOT fire again for the same cue
      expect(engine.poll(100370).shouldFire, isFalse);
    });

    test('coasts smoothly on beat if packets drop in dense crowds', () {
      final clockSync = ClockSync();
      final engine = ScheduledCueEngine(clockSync: clockSync);

      // 120 BPM = 500 ms per beat
      const cue = ScheduledCue(
        masterTimestampMs: 1000,
        targetCueMs: 1200,
        bpm: 120.0,
        effectId: 2,
        paletteId: 5,
        epoch: 1,
      );

      // Client time matches master (offset = 0)
      engine.onCueReceived(cue, 1000);

      // Fire scheduled cue at 1200
      expect(engine.poll(1200).shouldFire, isTrue);

      // No new packets arrive (network blackout/jamming)...
      // At 1700 ms (+500 ms = exactly 1 beat later), coasting should fire
      expect(engine.poll(1500).shouldFire, isFalse);
      final coast1 = engine.poll(1700);
      expect(coast1.shouldFire, isTrue);
      expect(coast1.effectId, 2);

      // At 2200 ms (+1000 ms = 2 beats later), next coasting fires
      expect(engine.poll(2000).shouldFire, isFalse);
      final coast2 = engine.poll(2200);
      expect(coast2.shouldFire, isTrue);

      // Beyond kMaxCoastMs (4000 ms since last packet at 1000 ms -> 5000+ ms)
      // Coasting MUST timeout and cease firing
      expect(engine.poll(5500).shouldFire, isFalse);
      expect(engine.poll(6000).shouldFire, isFalse);
    });

    test('late-arriving cue after coasting fallback does not trigger duplicate transition', () {
      final clockSync = ClockSync();
      final engine = ScheduledCueEngine(clockSync: clockSync);

      // Cue 1 at 1000 ms, target 1000 ms (120 BPM = 500 ms)
      const cue1 = ScheduledCue(
        masterTimestampMs: 1000,
        targetCueMs: 1000,
        bpm: 120.0,
        effectId: 1,
        paletteId: 1,
        epoch: 1,
      );
      engine.onCueReceived(cue1, 1000);
      expect(engine.poll(1000).shouldFire, isTrue);

      // Cue 2 for 1500 ms is delayed in the network.
      // At 1500 ms, coasting takes over and fires the beat:
      final coastBeat = engine.poll(1500);
      expect(coastBeat.shouldFire, isTrue);

      // Cue 2 arrives 15 ms late at 1515 ms
      const cue2 = ScheduledCue(
        masterTimestampMs: 1515,
        targetCueMs: 1500,
        bpm: 120.0,
        effectId: 2,
        paletteId: 2,
        epoch: 1,
      );
      engine.onCueReceived(cue2, 1515);

      // Next render frame at 1516 ms MUST NOT fire a duplicate transition!
      expect(engine.poll(1516).shouldFire, isFalse);
    });

    test('msUntilCue returns null for elapsed cues', () {
      final clockSync = ClockSync();
      final engine = ScheduledCueEngine(clockSync: clockSync);

      const cue = ScheduledCue(
        masterTimestampMs: 1000,
        targetCueMs: 1200,
        bpm: 120.0,
        effectId: 1,
        paletteId: 1,
        epoch: 1,
      );
      engine.onCueReceived(cue, 1000);

      expect(engine.msUntilCue(1100), closeTo(100.0, 1.0));
      // Once target has passed, msUntilCue returns null
      expect(engine.msUntilCue(1250), isNull);
    });

    test('ScheduledCue.toBytes handles NaN and non-finite BPM gracefully', () {
      const cue = ScheduledCue(
        masterTimestampMs: 1000,
        targetCueMs: 1200,
        bpm: double.nan,
        effectId: 1,
        paletteId: 1,
        epoch: 1,
      );

      final bytes = cue.toBytes();
      expect(bytes.length, ScheduledCue.wireLength);
      final restored = ScheduledCue.fromBytes(bytes);
      expect(restored!.bpm, 120.0); // defaults safely to 120 BPM
    });
    test('abortCue immediately halts pending cue and clears coasting', () {
      final clockSync = ClockSync();
      final engine = ScheduledCueEngine(clockSync: clockSync);

      const cue = ScheduledCue(
        masterTimestampMs: 1000,
        targetCueMs: 1200,
        bpm: 128.0,
        effectId: 3,
        paletteId: 2,
        epoch: 1,
      );
      engine.onCueReceived(cue, 1000);
      expect(engine.msUntilCue(1050), isNotNull);

      // DJ cuts sound (breakdown/silence) -> abortCue() is triggered
      engine.abortCue();

      // Cue is discarded immediately
      expect(engine.msUntilCue(1050), isNull);
      expect(engine.currentCue, isNull);

      // At target time (1200 ms), NO transition fires
      expect(engine.poll(1200).shouldFire, isFalse);
      // Coasting also does not fire
      expect(engine.poll(1500).shouldFire, isFalse);
    });
  });
}
