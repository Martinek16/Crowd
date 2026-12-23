import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/effect_beat_grid.dart';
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

/// What SwapEffect does per frame: warm trackers (bl_op_warm) fed earlier in
/// the frame, then the chain.
bool basic(ShowClock c, int t, AnalyzedAudio a, {bool inScope = true}) {
  if (c.opWarm && a.bpm > 0) c.feedTrackers(a, t);
  return c.tickBasic(
      a: a, nowMs: t, inScope: inScope, pllOk: true, leadMs: 70, calm: false);
}

void main() {
  group('ShowClock — start wait for the model (fe_start_wait_s)', () {
    /// Grid changes in [from]..[to] ms; the model answers from [modelAt] ms.
    int changes(Map<String, dynamic> cfg, int modelAt, int from, int to) {
      final c = ShowClock()
        ..applyRemoteConfig({...live, 'fe_steady_pace': 1, ...cfg});
      var n = 0;
      for (var t = 0; t < to; t += 21) {
        final a = frame(t).copyWith(bmlActive: t >= modelAt);
        if (basic(c, t, a) && t >= from) n++;
      }
      return n;
    }

    const on = {'fe_start_wait_s': 45, 'bml_tempo_src': 1};

    test('changes every 4 beats until the model answers, then every 2', () {
      expect(changes(on, 1 << 30, 10000, 30000), closeTo(10, 1));
      expect(changes(on, 8000, 14000, 34000), closeTo(20, 1));
      // A model that answers in time changes nothing.
      expect(changes(on, 4000, 2000, 20000),
          changes(const {}, 4000, 2000, 20000));
    });

    test('off by default, without the model, and after the cap', () {
      expect(changes(const {}, 1 << 30, 10000, 30000), closeTo(20, 1));
      expect(changes(const {'fe_start_wait_s': 45}, 1 << 30, 10000, 30000),
          closeTo(20, 1));
      expect(changes(on, 1 << 30, 50000, 70000), closeTo(20, 1));
    });
  });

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
      }
      expect(c.barCadence.beats, beatsBefore);
      expect(c.barCadence.running, isFalse);
      // A NaN published phase at a good tempo: the onset trackers may still
      // carry the beat, but nothing non-finite reaches the schedule.
      for (var t = 3000; t < 9000; t += 21) {
        basic(c, t, frame(t, phaseOff: double.nan));
        expect(c.barCadence.lastBeatMs.isFinite, isTrue);
        expect(c.nextBeatMs.isFinite, isTrue);
        expect(c.barCadence.anchorBpm.isFinite, isTrue);
      }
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

  group('ShowClock — standalone (Pulse / Flash on screen)', () {
    bool solo(ShowClock c, int t, AnalyzedAudio a,
            {bool silent = false, double lead = 70}) =>
        c.tickStandalone(nowMs: t, a: a, silent: silent, leadMs: lead);

    test('a second tick at the same nowMs is a no-op', () {
      final c = ShowClock()..applyRemoteConfig(live);
      var t = 0;
      for (; t < 8000; t += 21) {
        solo(c, t, frame(t));
      }
      // Find a beat frame, then tick it again.
      while (!solo(c, t, frame(t))) {
        t += 21;
      }
      final beats = c.barCadence.beats;
      final pos = c.pos;
      expect(c.beatThisFrame, isTrue);
      expect(solo(c, t, frame(t)), isFalse, reason: 'second call');
      expect(c.barCadence.beats, beats);
      expect(c.pos, pos);
      expect(c.beatThisFrame, isTrue, reason: 'outputs of the frame stand');
      // Basic ticked this frame first: the standalone tick is a no-op too.
      t += 21;
      basic(c, t, frame(t));
      final seeds = c.barCadence.seeds;
      final active = c.activeMs;
      expect(solo(c, t, frame(t)), isFalse);
      expect(c.barCadence.seeds, seeds);
      expect(c.activeMs, active);
    });

    // QA (issue-123): Basic's fast start drove the flywheel past the publish
    // step, so the first standalone tick after a switch to Pulse reported
    // the fast start's beats as one fresh beat.
    test('fast start publishes: a switch to Pulse sees no stale beat', () {
      final c = ShowClock()..applyRemoteConfig(live);
      var t = 0;
      for (; t < 3003; t += 21) {
        final before = c.barCadence.beats;
        final a = frame(t, state: BeatConfidence.searching, conf: 0.2);
        c.tickFastStart(
            a: a, nowMs: t, phase: a.beatPhase, bpm: 120, leadMs: 70);
        expect(c.beatThisFrame, c.barCadence.beats != before, reason: 't=$t');
        expect(c.leading, isFalse);
      }
      expect(c.barCadence.beats, greaterThan(2), reason: 'fast start ran');
      for (final end = t + 3000; t < end; t += 21) {
        final before = c.barCadence.beats;
        solo(c, t, frame(t));
        expect(c.beatThisFrame, c.barCadence.beats != before, reason: 't=$t');
      }
    });

    test('phase continuity Basic -> standalone -> Basic: same beats', () {
      // The same frames, one clock driven by Basic throughout, one handed to
      // the standalone tick for the middle 10 s (an effect switch and back).
      final a = ShowClock()..applyRemoteConfig(live);
      final b = ShowClock()..applyRemoteConfig(live);
      final beatsA = <double>[];
      final beatsB = <double>[];
      for (var t = 0; t < 30000; t += 21) {
        final f = frame(t, phaseOff: 0.1);
        basic(a, t, f);
        if (a.beatThisFrame) beatsA.add(a.lastBeatMs);
        if (t >= 10000 && t < 20000) {
          solo(b, t, f);
        } else {
          basic(b, t, f);
        }
        if (b.beatThisFrame) beatsB.add(b.lastBeatMs);
      }
      expect(beatsB.length, beatsA.length);
      for (var i = 0; i < beatsA.length; i++) {
        expect(beatsB[i], closeTo(beatsA[i], 1e-6), reason: 'beat $i');
      }
      // And no uneven gap at either switch.
      for (var i = 1; i < beatsB.length; i++) {
        if (beatsB[i] < 4000) continue;
        expect(beatsB[i] - beatsB[i - 1], closeTo(500, 25));
      }
    });

    test('onsets on the "and": ShowClock on the kick, EffectBeatGrid not', () {
      // The PLL (published phase, native ticks) runs half a beat off the
      // kicks — the acdf315c pattern. The heard bass is on the kick.
      AnalyzedAudio onAnd(int t) {
        final f = frame(t, phaseOff: 0.5);
        final ph = f.beatPhase;
        final tick = ph < 0.08;
        return AnalyzedAudio(
          raw: AudioFeatures(
            env: f.raw.env,
            onset: f.raw.onset,
            bands: f.raw.bands,
            rms: f.raw.rms,
            peak: f.raw.peak,
            timestamp: t,
            nativeIsBeat: tick,
            nativeBassRaw: f.raw.nativeBassRaw,
            nativePllBpm: 120,
            nativeTempoConf: 0.9,
            nativeBeatPhase: ph,
          ),
          normalizedEnv: 0.5,
          normalizedOnset: f.normalizedOnset,
          normalizedRms: 0.5,
          bpm: 120,
          bpmConfidence: 0.9,
          beatPhase: ph,
          flywheelPhase: ph,
          isBeat: tick,
          gatedOnset: f.gatedOnset,
          gatedOsf: f.gatedOsf,
          msToNextBeat: (1.0 - ph) * 500,
          spectralCentroid: 0.5,
          energyLevel: 0.6,
          energyProfile: EnergyProfile.intense,
          gainFactor: 1.0,
          beatClockState: BeatConfidence.locked,
          beatInBar: f.beatInBar,
          beatsPerBar: 4,
        );
      }

      double offKick(double ms) {
        final r = ms % 500.0; // kicks at whole multiples of 500 ms
        return r < 250 ? r : r - 500;
      }

      final c = ShowClock()..applyRemoteConfig(live);
      final egb = EffectBeatGrid()..applyRemoteConfig({'egb_enabled': 1});
      final clockOff = <double>[];
      final egbOff = <double>[];
      for (var t = 0; t < 30000; t += 21) {
        final f = onAnd(t);
        solo(c, t, f, lead: 0);
        if (t > 15000 && c.beatThisFrame) clockOff.add(offKick(c.lastBeatMs));
        final e = egb.onFrame(
          nowMs: t.toDouble(),
          trusted: true,
          phase: f.beatPhase,
          bpm: 120,
          bpmConfidence: 0.9,
          leadMs: 0,
          beatInBar: f.beatInBar,
          beatsPerBar: 4,
          nativeBpm: 120,
          tick: f.isBeat,
        );
        if (t > 15000 && e) egbOff.add(offKick(t.toDouble()));
      }
      double med(List<double> v) {
        final s = v.map((x) => x.abs()).toList()..sort();
        return s[s.length ~/ 2];
      }

      expect(clockOff.length, greaterThan(20));
      expect(med(clockOff), lessThan(30), reason: 'ShowClock on the kick');
      expect(med(egbOff), greaterThan(200), reason: 'the copy on the "and"');
    });

    test('lead: the edge comes leadMs before the beat it names', () {
      final c = ShowClock()..applyRemoteConfig(live);
      final early = <double>[];
      for (var t = 0; t < 20000; t += 21) {
        if (solo(c, t, frame(t), lead: 80) && t > 8000) {
          early.add(c.lastBeatMs - t);
        }
      }
      expect(early, isNotEmpty);
      for (final e in early) {
        expect(e, closeTo(80, 21), reason: 'fired a lead early, within a frame');
      }
      expect(c.leadMs, 80);
    });

    test('static lead: fire lead + soft attack + calibration, bounded', () {
      final c = ShowClock();
      expect(c.staticLeadMs, 40, reason: 'Dart default se_fire_lead_ms');
      c.applyRemoteConfig({'se_fire_lead_ms': 70});
      expect(c.staticLeadMs, 70);
      c.applyRemoteConfig({'bl_soft_attack_lead_ms': 20});
      expect(c.staticLeadMs, 90, reason: 'no bass source yet');
      c.calibrationLatencyLeadMs = 50;
      expect(c.staticLeadMs, 120, reason: 'bounded at the loop ceiling');
      c.applyRemoteConfig({'se_lat_cal_enabled': 0});
      expect(c.staticLeadMs, 90);
      c.applyRemoteConfig({'se_fire_lead_ms': 999, 'bl_soft_attack_lead_ms': -3});
      expect(c.staticLeadMs, 120, reason: 'clamped keys');
      c.calibrationLatencyLeadMs = double.nan;
      c.applyRemoteConfig({'se_lat_cal_enabled': 1, 'se_fire_lead_ms': 0});
      expect(c.staticLeadMs, 0, reason: 'NaN calibration reads as 0');
      c.applyRemoteConfig({'afl_min_lead_ms': 30});
      expect(c.staticLeadMs, 30, reason: 'floor');
    });

    test('standalone scope is Basic\'s: cm_min_conf, cm_drifting, silence', () {
      final c = ShowClock()..applyRemoteConfig({...live, 'cm_min_conf': 0.6});
      solo(c, 0, frame(0, conf: 0.55));
      expect(c.mode, ShowClockMode.none, reason: 'below cm_min_conf');
      solo(c, 21, frame(21, state: BeatConfidence.drifting));
      expect(c.mode, ShowClockMode.none, reason: 'drifting needs cm_drifting');
      c.applyRemoteConfig({'cm_drifting': 1});
      solo(c, 42, frame(42, state: BeatConfidence.drifting));
      expect(c.mode, ShowClockMode.inScope);
      // Silence: the frame never reaches the chain (Basic's rms gate).
      final active = c.activeMs;
      expect(solo(c, 63, frame(63), silent: true), isFalse);
      expect(c.activeMs, active);
      expect(c.lastTickMs, 42);
      c.applyRemoteConfig({'cm_min_conf': 7});
      solo(c, 84, frame(84));
      expect(c.mode, isNot(ShowClockMode.inScope), reason: 'clamped to 1.0');
    });

    test('NaN and negative input in standalone never fires or throws', () {
      final c = ShowClock()..applyRemoteConfig(live);
      for (var t = 0; t < 3000; t += 21) {
        for (final bpm in [double.nan, -100.0, 0.0]) {
          expect(solo(c, t, frame(t, bpm: bpm, conf: double.nan)), isFalse);
          t += 1;
        }
        expect(solo(c, t, frame(t), lead: double.nan), isFalse);
      }
      expect(c.barCadence.beats, 0);
      expect(c.leadMs, 0, reason: 'a NaN lead reads as 0');
    });

    test('re-anchor after a gap: bar count restarts on the next downbeat', () {
      final c = ShowClock()..applyRemoteConfig(live);
      var t = 0;
      var downbeats = 0;
      for (; t < 10000; t += 21) {
        solo(c, t, frame(t));
        if (c.beatThisFrame && c.onDownbeat) downbeats++;
      }
      expect(downbeats, greaterThan(1));
      // 2 s of silence.
      for (; t < 12000; t += 21) {
        solo(c, t, frame(t), silent: true);
      }
      // Back: the anti-phase test re-arms ('gap'), and the first beats
      // before the next downbeat are not counted as a bar.
      var first = true;
      var sawAnchor = false;
      for (; t < 16000; t += 21) {
        solo(c, t, frame(t));
        if (first) {
          expect(c.apWhy, 'gap');
          first = false;
        }
        if (c.beatThisFrame && !sawAnchor) {
          if (c.onDownbeat) {
            expect(c.pos, 0);
            sawAnchor = true;
          }
        }
      }
      expect(sawAnchor, isTrue);
    });
  });

  // issue-123 step 4: AdaptiveFireLead lives in the ShowClock.
  group('ShowClock — shared closed-loop lead (shc_lead_auto)', () {
    bool solo(ShowClock c, int t, AnalyzedAudio a) => c.tickStandalone(
        nowMs: t, a: a, silent: false, leadMs: c.standaloneLeadMs);

    test('off (default): static lead, the loop gets no samples', () {
      final c = ShowClock()
        ..applyRemoteConfig({...live, 'se_fire_lead_ms': 70});
      expect(c.leadAuto, isFalse);
      for (var t = 0; t < 20000; t += 21) {
        solo(c, t, frame(t, kickOff: -0.05));
      }
      expect(c.adaptiveLead.sampleCount, 0);
      expect(c.standaloneLeadMs, c.staticLeadMs);
      expect(c.leadMs, 70);
    });

    test('on: onsets 25 ms before the grid pull the lead to target + goff', () {
      final c = ShowClock()
        ..applyRemoteConfig(
            {...live, 'se_fire_lead_ms': 70, 'shc_lead_auto': 1});
      for (var t = 0; t < 30000; t += 21) {
        solo(c, t, frame(t, kickOff: -0.05)); // 120 BPM: 25 ms early
      }
      expect(c.adaptiveLead.sampleCount, greaterThan(40));
      expect(c.adaptiveLead.emaGoff, closeTo(25, 21));
      // 85 (target) + ~25, inside the 12 ms deadband, under the 120 ceiling.
      expect(c.standaloneLeadMs, closeTo(110, 25));
      expect(c.leadMs, c.standaloneLeadMs);
      // Grid late by 60 ms: the lead runs into the 120 ms ceiling.
      final d = ShowClock()..applyRemoteConfig({...live, 'shc_lead_auto': 1});
      for (var t = 0; t < 30000; t += 21) {
        solo(d, t, frame(t, kickOff: -0.12));
      }
      expect(d.standaloneLeadMs, 120);
    });

    test('one loop: what Basic learned is the standalone lead', () {
      final c = ShowClock()
        ..applyRemoteConfig({...live, 'shc_lead_auto': 1});
      // Basic (SwapEffect) feeds the same object.
      for (var i = 0; i < 20; i++) {
        c.adaptiveLead.addSample(-40);
      }
      expect(c.standaloneLeadMs, 45, reason: '85 - 40');
      // reset() (clock jump back) keeps the loop; Basic / the session reset it.
      c.reset();
      expect(c.standaloneLeadMs, 45);
      c.applyRemoteConfig({'se_lead_auto_enabled': 0, 'se_fire_lead_ms': 60});
      expect(c.standaloneLeadMs, 60, reason: 'Basic\'s kill switch applies');
    });

    test('bounded, clamped keys, searching and silence give no sample', () {
      final c = ShowClock()
        ..applyRemoteConfig({
          ...live,
          'shc_lead_auto': 1,
          'afl_min_lead_ms': 500,
          'se_lead_target_early_ms': -9,
          'afl_window_frac': 3,
          'afl_slow_alpha': 1,
          'afl_lag_max_ms': 1e9,
        });
      expect(c.adaptiveLead.minLeadMs, 120);
      expect(c.adaptiveLead.targetTotalEarlyMs, 40);
      expect(c.adaptiveLead.sampleWindowFrac, 0.5);
      expect(c.adaptiveLead.slowAlpha, 0.04);
      expect(c.adaptiveLead.maxLagMs, 120);
      for (var t = 0; t < 5000; t += 21) {
        solo(c, t, frame(t, state: BeatConfidence.searching));
        c.tickStandalone(
            nowMs: t + 1, a: frame(t + 1), silent: true, leadMs: 0);
      }
      expect(c.adaptiveLead.sampleCount, 0);
      c.applyRemoteConfig({'afl_min_lead_ms': -80});
      for (var t = 0; t < 3000; t += 21) {
        solo(c, t + 10000, frame(t + 10000, bpm: double.nan));
      }
      expect(c.standaloneLeadMs.isFinite, isTrue);
    });
  });

  group('ShowClock — stride edge (issue-134, Flash fe_basic_cadence)', () {
    const cfg = <String, dynamic>{
      ...live,
      'bl_prefer_stride_2': 1,
      'bl_very_slow_bpm': 85,
    };

    test('standalone stride edges are Basic\'s swaps, same instants', () {
      final a = ShowClock()..applyRemoteConfig(cfg);
      final b = ShowClock()..applyRemoteConfig(cfg);
      final swapsA = <int>[];
      final edgesB = <int>[];
      for (var t = 0; t < 30000; t += 21) {
        final f = frame(t, bpm: 128);
        if (basic(a, t, f)) swapsA.add(t);
        expect(a.strideEdgeThisFrame, swapsA.isNotEmpty && swapsA.last == t);
        b.tickStandalone(nowMs: t, a: f, silent: false, leadMs: 70);
        if (b.strideEdgeThisFrame) edgesB.add(t);
      }
      expect(swapsA.length, greaterThan(20));
      expect(edgesB, swapsA);
    });

    test('stride edges every 2nd beat, also across 150 BPM', () {
      for (final bpm in [72.0, 128.0, 148.0, 152.0, 175.0]) {
        final c = ShowClock()..applyRemoteConfig(cfg);
        final edges = <int>[];
        for (var t = 0; t < 40000; t += 21) {
          c.tickStandalone(
              nowMs: t, a: frame(t, bpm: bpm), silent: false, leadMs: 70);
          if (c.strideEdgeThisFrame) edges.add(t);
        }
        final beatMs = 60000 / bpm;
        var checked = 0;
        for (var i = 1; i < edges.length; i++) {
          if (edges[i] < 10000) continue;
          expect((edges[i] - edges[i - 1]) / beatMs, closeTo(2, 0.15),
              reason: 'bpm $bpm gap $i');
          checked++;
        }
        expect(checked, greaterThan(5), reason: 'bpm $bpm');
      }
    });

    test('silence, a repeated tick and reset clear the edge', () {
      final c = ShowClock()..applyRemoteConfig(cfg);
      var t = 0;
      while (true) {
        c.tickStandalone(nowMs: t, a: frame(t), silent: false, leadMs: 70);
        if (c.strideEdgeThisFrame && t > 8000) break;
        t += 21;
      }
      // Same nowMs: a no-op, the frame's outputs stand.
      c.tickStandalone(nowMs: t, a: frame(t), silent: false, leadMs: 70);
      expect(c.strideEdgeThisFrame, isTrue);
      t += 21;
      c.tickStandalone(nowMs: t, a: frame(t), silent: true, leadMs: 70);
      expect(c.strideEdgeThisFrame, isFalse);
      c.reset();
      expect(c.strideEdgeThisFrame, isFalse);
    });
  });
}
