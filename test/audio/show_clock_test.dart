import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:flutter_test/flutter_test.dart';

/// One frame of a steady grid at [bpm]; [phaseOff] shifts the published
/// phase (beats), [kickOff] where the kick is heard (beats).
AnalyzedAudio frame(
  int t, {
  double bpm = 120,
  double phaseOff = 0,
  double kickOff = 0,
  BeatConfidence state = BeatConfidence.locked,
  double conf = 0.9,
  double rms = 0.05,
}) {
  // Bad tempi still need a finite schedule for the helper itself.
  final beatMs = bpm.isFinite && bpm > 0 ? 60000.0 / bpm : 500.0;
  final ph = ((t / beatMs) + phaseOff) % 1.0;
  final kp = ((t / beatMs) - kickOff) % 1.0;
  final kick = kp < 0.08;
  final bi = t / beatMs + phaseOff;
  final beatIdx = bi.isFinite ? bi.floor() : 0;
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: 0.5,
      onset: kick ? 1.0 : 0.05,
      bands: [kick ? 0.9 : 0.1, kick ? 0.8 : 0.1, 0.2, 0.2, 0.1, 0.05],
      rms: rms,
      peak: rms * 2,
      timestamp: t,
      nativeIsBeat: kick,
      nativeBassRaw: kick ? 120.0 : 10.0,
      nativePllBpm: bpm,
      nativeTempoConf: conf,
      nativeBeatPhase: ph,
    ),
    normalizedEnv: 0.5,
    normalizedOnset: kick ? 1.0 : 0.0,
    normalizedRms: 0.5,
    bpm: bpm,
    bpmConfidence: conf,
    beatPhase: ph,
    flywheelPhase: ph,
    isBeat: kick,
    gatedOnset: kick ? 1.0 : 0.0,
    gatedOsf: kick ? 0.9 : 0.05,
    msToNextBeat: (1.0 - ph) * beatMs,
    spectralCentroid: 0.5,
    energyLevel: 0.6,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: state,
    beatInBar: beatIdx % 4,
    beatsPerBar: 4,
  );
}

const live = <String, dynamic>{
  'bl_coast_ms': 8000,
  'bl_phase_live': 1,
  'bl_op_warm': 1,
  'bc_antiphase': 1,
};

bool basic(ShowClock c, int t, AnalyzedAudio a, {bool inScope = true}) =>
    c.tickBasic(
        a: a, nowMs: t, inScope: inScope, pllOk: true, leadMs: 70, calm: false);

void main() {
  group('ShowClock — Basic driver', () {
    test('steady grid: in scope, beats one period apart', () {
      final c = ShowClock()..applyRemoteConfig(live);
      for (var t = 0; t < 10000; t += 21) {
        basic(c, t, frame(t));
      }
      expect(c.mode, ShowClockMode.inScope);
      expect(c.activeMs, greaterThan(9900));
      expect(c.barCadence.anchorBpm, closeTo(120, 1));
      expect(c.barCadence.beats, greaterThan(15));
    });

    test('out of scope after a lock coasts, then searching resets', () {
      final c = ShowClock()..applyRemoteConfig(live);
      var t = 0;
      for (; t < 6000; t += 21) {
        basic(c, t, frame(t));
      }
      basic(c, t, frame(t, state: BeatConfidence.searching), inScope: false);
      expect(c.mode, ShowClockMode.coast);
      expect(c.coastStarted, isTrue);
      t += 21;
      basic(c, t, frame(t, state: BeatConfidence.searching), inScope: false);
      expect(c.coastStarted, isFalse, reason: 'coast_start once');
      for (; t < 6000 + 8100; t += 21) {
        basic(c, t, frame(t, state: BeatConfidence.searching), inScope: false);
      }
      expect(c.mode, ShowClockMode.none);
      expect(c.barCadence.running, isFalse, reason: 'searching resets');
    });

    test('NaN, infinite and negative inputs never fire or throw', () {
      final c = ShowClock()..applyRemoteConfig(live);
      final beatsBefore = c.barCadence.beats;
      for (var t = 0; t < 3000; t += 21) {
        for (final bpm in [double.nan, double.infinity, -120.0, 0.0]) {
          expect(basic(c, t, frame(t, bpm: bpm)), isFalse);
        }
        // A NaN phase at a good tempo.
        expect(basic(c, t, frame(t, phaseOff: double.nan)), isFalse);
      }
      expect(c.barCadence.beats, beatsBefore);
      expect(c.barCadence.running, isFalse);
    });

    test('time jumping back more than a second starts over', () {
      final c = ShowClock()..applyRemoteConfig(live);
      for (var t = 100000; t < 106000; t += 21) {
        basic(c, t, frame(t));
      }
      expect(c.barCadence.running, isTrue);
      // A clock switch: wall time -> audio time, 100 s back. Without the
      // reset the schedule sits 100 s in the future: no beat until then.
      final beats = c.barCadence.beats;
      for (var t = 0; t < 4000; t += 21) {
        basic(c, t, frame(t));
      }
      expect(c.barCadence.beats - beats, greaterThan(4),
          reason: 'beats resume within seconds, not after 100 s');
      expect(c.activeMs, lessThan(4000));
    });

    test('a small step back (frame reorder) does not reset', () {
      final c = ShowClock()..applyRemoteConfig(live);
      for (var t = 0; t < 6000; t += 21) {
        basic(c, t, frame(t));
      }
      final seeds = c.barCadence.seeds;
      basic(c, 5500, frame(5500));
      expect(c.barCadence.seeds, seeds);
      expect(c.barCadence.running, isTrue);
    });
  });

  group('ShowClock — config', () {
    test('missing and null keys keep state; values are clamped', () {
      final c = ShowClock()
        ..applyRemoteConfig({'bl_op_warm': 1, 'bl_slow_bpm': 1000});
      expect(c.opWarm, isTrue);
      expect(c.barCadence.slowBpm, 200, reason: 'clamped');
      c.applyRemoteConfig({'bl_op_warm': null});
      expect(c.opWarm, isTrue);
      c.applyRemoteConfig(const {});
      expect(c.opWarm, isTrue);
      expect(c.barCadence.slowBpm, 200);
      c.applyRemoteConfig({'bl_slow_bpm': -5});
      expect(c.barCadence.slowBpm, 60);
    });

    test('shc_enabled: dark by default, >= 0.5 on, missing key keeps it', () {
      final c = ShowClock();
      expect(c.enabled, isFalse);
      c.applyRemoteConfig({'shc_enabled': 0.49});
      expect(c.enabled, isFalse);
      c.applyRemoteConfig({'shc_enabled': 0.5});
      expect(c.enabled, isTrue);
      c.applyRemoteConfig(const {});
      expect(c.enabled, isTrue);
      c.applyRemoteConfig({'shc_enabled': null});
      expect(c.enabled, isTrue);
      c.applyRemoteConfig({'shc_enabled': 'x'});
      expect(c.enabled, isTrue);
      c.applyRemoteConfig({'shc_enabled': 0});
      expect(c.enabled, isFalse);
    });

    test('symmetry guard and stride cap fall back ON as in SwapEffect', () {
      final c = ShowClock()
        ..applyRemoteConfig({'bl_symmetry_guard': 0, 'bl_stride_cap': 0});
      expect(c.barCadence.symmetryGuard, isFalse);
      expect(c.barCadence.strideCap, isFalse);
      c.applyRemoteConfig(const {});
      expect(c.barCadence.symmetryGuard, isTrue);
      expect(c.barCadence.strideCap, isTrue);
    });

    test('reset clears evidence, keeps config', () {
      final c = ShowClock()..applyRemoteConfig(live);
      for (var t = 0; t < 6000; t += 21) {
        basic(c, t, frame(t));
      }
      c.reset();
      expect(c.activeMs, -1);
      expect(c.mode, ShowClockMode.none);
      expect(c.lossMs, -1);
      expect(c.barCadence.running, isFalse);
      expect(c.barCadence.coastMs, 8000, reason: 'config survives');
      expect(c.opWarm, isTrue);
    });
  });
}
