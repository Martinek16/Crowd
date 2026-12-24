// Pure-Dart unit tests for MS-07 MusicalConductor (adaptive silence,
// NO PULSE composure, bar phase, brt_env smoothness, and dark-launch gating).

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:flutter_test/flutter_test.dart';

AnalyzedAudio _frame({
  required int nowMs,
  double rms = 0.08,
  List<double> bands = const [0.4, 0.3, 0.2, 0.2, 0.1, 0.1],
  double bpm = 124.0,
  double bpmConf = 0.80,
  BeatConfidence clock = BeatConfidence.locked,
  bool isBeat = false,
  bool isDownbeat = false,
  bool isDropEdge = false,
  bool isFallback = false,
  int beatInBar = 0,
  double beatPhase = 0.0,
  double energyLevel = 0.70,
}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: energyLevel,
        onset: isBeat ? 0.8 : 0.1,
        bands: bands,
        rms: rms,
        peak: rms * 2.0,
        timestamp: nowMs,
      ),
      normalizedEnv: energyLevel,
      normalizedOnset: isBeat ? 0.8 : 0.1,
      normalizedRms: energyLevel,
      bpm: bpm,
      bpmConfidence: bpmConf,
      beatPhase: beatPhase,
      isBeat: isBeat,
      beatIntensity: isBeat ? 0.85 : 0.0,
      isDownbeat: isDownbeat,
      isDropEdge: isDropEdge,
      isFallbackPulse: isFallback,
      spectralCentroid: 0.4,
      energyLevel: energyLevel,
      energyProfile: EnergyProfile.moderate,
      gainFactor: 1.0,
      beatClockState: clock,
      beatInBar: beatInBar,
      beatsPerBar: 4,
      clarity: 0.8,
    );

void main() {
  group('MusicalConductor', () {
    test('defaults OFF (dark launch mc_enabled=0) and clamps remote config',
        () {
      final mc = MusicalConductor();
      expect(mc.enabled, isFalse);
      expect(mc.update(_frame(nowMs: 100, isBeat: true), 100), isNull);

      mc.applyRemoteConfig(<String, dynamic>{
        'mc_enabled': 1,
        'mc_silence_abs_floor': 0.5,
        'mc_silence_open_k': 20.0,
        'mc_silence_hold_ms': 99999.0,
        'mc_calm_conf_min': 2.0,
      });
      expect(mc.enabled, isTrue);
      expect(mc.noiseGate.absFloor, closeTo(0.02, 1e-9));
      expect(mc.noiseGate.openK, closeTo(5.0, 1e-9));
      expect(mc.noiseGate.holdMs, closeTo(5000.0, 1e-9));
      expect(mc.calmConfMin, closeTo(0.80, 1e-9));
    });

    test('even, quiet music is no noise while the master clock hears a beat',
        () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{'mc_enabled': 1});
      bool silentAt(int t, {double conf = 0.85, double rms = 0.035}) => mc
          .update(
              _frame(nowMs: t, rms: rms, bpmConf: conf)
                  .copyWith(smcLocked: true),
              t)!
          .isSilent;
      for (var t = 0; t <= 5000; t += 25) {
        expect(silentAt(t), isFalse, reason: 't=$t');
      }
      // The clock only runs on, or the sound is gone: the gate decides.
      expect(silentAt(5025, conf: 0.55), isTrue);
      expect(silentAt(5050, rms: 0.002), isTrue);
    });

    test('steady ambient noise stays silent while dynamic music opens gate',
        () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{'mc_enabled': 1});

      // Steady flat noise at rms=0.008 raises noise floor so gate stays shut.
      for (var t = 0; t <= 3000; t += 25) {
        final mf = mc.update(
          _frame(nowMs: t, rms: 0.008, isBeat: true),
          t,
        )!;
        expect(mf.isSilent, isTrue, reason: 'flat noise at t=$t');
        expect(mf.beatEdge, isFalse);
      }

      // Now establish quiet baseline then introduce dynamic beat peaks.
      mc.reset();
      for (var t = 0; t < 300; t += 25) {
        mc.update(_frame(nowMs: t, rms: 0.001, isBeat: false), t);
      }
      final music = mc.update(
        _frame(nowMs: 325, rms: 0.007, isBeat: true, isDownbeat: true),
        325,
      )!;
      expect(music.isSilent, isFalse);
      expect(music.isConfidentPulse, isTrue);
      expect(music.beatEdge, isTrue);
      expect(music.downbeatEdge, isTrue);
    });

    test('NO PULSE composure suppresses beat/drop edges and synthetic fallbacks',
        () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{'mc_enabled': 1});

      // Prime adaptive noise gate cleanly.
      mc.update(_frame(nowMs: 0, rms: 0.001), 0);
      final open = mc.update(
        _frame(
          nowMs: 25,
          rms: 0.05,
          clock: BeatConfidence.searching,
          bpmConf: 0.15,
          isBeat: true,
          isDownbeat: true,
          isDropEdge: true,
        ),
        25,
      )!;
      expect(open.isSilent, isFalse);
      expect(open.isConfidentPulse, isFalse);
      expect(open.beatEdge, isFalse);
      expect(open.downbeatEdge, isFalse);
      expect(open.dropEdge, isFalse);

      // Even with a locked clock, synthetic fallback pulses must NOT fire edges.
      final fb = mc.update(
        _frame(
          nowMs: 50,
          rms: 0.05,
          clock: BeatConfidence.locked,
          bpmConf: 0.85,
          isBeat: true,
          isFallback: true,
        ),
        50,
      )!;
      expect(fb.isConfidentPulse, isTrue);
      expect(fb.beatEdge, isFalse);
    });

    test('computes barPhase and asymmetric brt_env envelope cleanly', () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{'mc_enabled': 1});
      mc.update(_frame(nowMs: 0, rms: 0.001, energyLevel: 0.2), 0);

      // Beat 2 with beatPhase 0.5 out of 4 beats => 2.5 / 4 = 0.625.
      final high = mc.update(
        _frame(
          nowMs: 400,
          rms: 0.12,
          beatInBar: 2,
          beatPhase: 0.5,
          energyLevel: 0.95,
        ),
        400,
      )!;
      expect(high.barPhase, closeTo(0.625, 1e-6));
      final peakBrt = high.brightnessEnv;

      // Silence targets low brightness slowly (~4000 ms release).
      final quiet = mc.update(
        _frame(nowMs: 450, rms: 0.12, energyLevel: 0.2, bpmConf: 0.1),
        450,
      )!;
      expect(quiet.brightnessEnv, lessThan(peakBrt));
      expect(quiet.brightnessEnv, greaterThan(0.5));
    });

    test('reset clears dynamic history while preserving mc_enabled config', () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{
          'mc_enabled': 1,
          'mc_calm_conf_min': 0.55,
        });
      mc.update(_frame(nowMs: 100, rms: 0.05), 100);
      expect(mc.lastFrame, isNotNull);

      mc.reset();
      expect(mc.enabled, isTrue);
      expect(mc.calmConfMin, closeTo(0.55, 1e-9));
      expect(mc.lastFrame, isNull);
    });
  });

  group('MusicalConductor + EffectBeatGrid (issue-117, egb_enabled)', () {
    // 120 BPM published; native ticks (isBeat) arrive at a 2/3-tempo PLL's
    // pace, as on 3d92231d. With egb on the edges follow the steady grid.
    List<int> run(MusicalConductor mc, {bool drop = false}) {
      final edges = <int>[];
      var prevTick = -1;
      for (var t = 0; t < 20000; t += 16) {
        final tick = (t ~/ 750) != prevTick;
        prevTick = t ~/ 750;
        final f = mc.update(
            _frame(
              nowMs: t,
              rms: t % 500 < 100 ? 0.12 : 0.06,
              bpm: 120,
              isBeat: tick,
              isDropEdge: drop && t == 10000,
              beatPhase: (t / 500) % 1.0,
              beatInBar: (t ~/ 500) % 4,
            ),
            t)!;
        if (f.beatEdge) edges.add(t);
        if (f.dropEdge) expect(f.beatEdge, isTrue, reason: 'drop off-grid');
      }
      return edges;
    }

    test('off: edges are the native ticks (legacy, unchanged)', () {
      final mc = MusicalConductor()..applyRemoteConfig(const {'mc_enabled': 1});
      final e = run(mc);
      expect(e.length, greaterThan(20));
      final gaps = [for (var i = 1; i < e.length; i++) e[i] - e[i - 1]];
      expect(gaps.every((g) => (g - 750).abs() <= 16), isTrue);
    });

    test('on: edges at the published tempo, evenly spaced', () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(const {'mc_enabled': 1, 'egb_enabled': 1});
      final e = run(mc).where((t) => t > 4000).toList();
      final gaps = [for (var i = 1; i < e.length; i++) e[i] - e[i - 1]];
      final mean = gaps.reduce((a, b) => a + b) / gaps.length;
      expect(mean, closeTo(500, 25));
      expect(gaps.every((g) => g > 380 && g < 620), isTrue,
          reason: gaps.toString());
    });

    test('on: a drop waits for the next grid beat', () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(const {'mc_enabled': 1, 'egb_enabled': 1});
      run(mc, drop: true);
    });

    test('on: downbeats come every 4th grid beat once anchored', () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(const {'mc_enabled': 1, 'egb_enabled': 1});
      final down = <int>[];
      var n = 0;
      for (var t = 0; t < 20000; t += 16) {
        final f = mc.update(
            _frame(
                nowMs: t,
                rms: t % 500 < 100 ? 0.12 : 0.06,
                bpm: 120,
                isBeat: false,
                beatPhase: (t / 500) % 1.0,
                beatInBar: (t ~/ 500) % 4),
            t)!;
        if (f.beatEdge) {
          if (f.downbeatEdge) down.add(n);
          n++;
        }
      }
      expect(down.length, greaterThan(5));
      for (var i = 1; i < down.length; i++) {
        expect(down[i] - down[i - 1], 4);
      }
    });
  });

  group('MusicalConductor + ShowClock (issue-123, shc_enabled)', () {
    const both = {'mc_enabled': 1, 'egb_enabled': 1};
    // 120 BPM grid, kicks on the beat, native ticks at a 2/3-tempo PLL.
    AnalyzedAudio f(int t, {bool drop = false}) => _frame(
          nowMs: t,
          rms: t % 500 < 100 ? 0.12 : 0.06,
          bands: t % 500 < 60
              ? const [0.9, 0.8, 0.2, 0.2, 0.1, 0.1]
              : const [0.1, 0.1, 0.2, 0.2, 0.1, 0.1],
          bpm: 120,
          isBeat: t % 750 < 16,
          isDropEdge: drop,
          beatPhase: (t / 500) % 1.0,
          beatInBar: (t ~/ 500) % 4,
        );

    (MusicalConductor, ShowClock) make(Map<String, dynamic> cfg) {
      final clock = ShowClock()..applyRemoteConfig(cfg);
      final mc = MusicalConductor()
        ..applyRemoteConfig(cfg)
        ..showClock = clock;
      return (mc, clock);
    }

    test('shc on: while the clock leads, edges come from it, with its lead',
        () {
      final (mc, clock) = make({...both, 'shc_enabled': 1});
      final edges = <int>[];
      for (var t = 0; t < 20000; t += 16) {
        final fr = mc.update(f(t), t, tickClock: true)!;
        if (!clock.leading) {
          expect(fr.leadMs, 0, reason: 'egb carries on at t=$t');
          continue;
        }
        expect(fr.leadMs, clock.leadMs);
        expect(fr.beatEdge, clock.beatThisFrame, reason: 't=$t');
        if (fr.beatEdge) {
          edges.add(t);
          expect(fr.leadMs, clock.staticLeadMs);
          expect(fr.leadMs, greaterThan(0));
          expect(fr.bpm, clock.bpm);
        }
      }
      expect(edges.length, greaterThan(20));
      final late = edges.where((t) => t > 6000).toList();
      final gaps = [for (var i = 1; i < late.length; i++) late[i] - late[i - 1]];
      expect(gaps.every((g) => g > 440 && g < 560), isTrue,
          reason: gaps.toString());
    });

    test('shc off: egb_enabled keeps its edges, lead 0, clock untouched', () {
      final (mc, clock) = make({...both, 'shc_enabled': 0});
      var n = 0;
      for (var t = 0; t < 20000; t += 16) {
        final fr = mc.update(f(t), t, tickClock: true)!;
        expect(fr.leadMs, 0);
        if (fr.beatEdge) n++;
      }
      expect(n, greaterThan(20));
      expect(mc.beatGrid.pos, greaterThanOrEqualTo(0));
      expect(clock.lastTickMs, -1);
    });

    test('Basic on screen (tickClock false): the conductor never ticks it',
        () {
      final (mc, clock) = make({...both, 'shc_enabled': 1});
      for (var t = 0; t < 10000; t += 16) {
        final fr = mc.update(f(t), t)!;
        expect(fr.leadMs, 0, reason: 'the clock did not tick this frame');
      }
      expect(clock.lastTickMs, -1);
      expect(clock.barCadence.beats, 0);
    });

    // conf 0.40: the conductor's own gate (0.30) says confident, Basic's
    // scope (cm_min_conf 0.5) does not, so the clock never leads. The show
    // must not go darker than without the clock: the previous source (egb,
    // else the native tick) keeps the beats coming.
    for (final egb in [1, 0]) {
      for (final shc in [1, 0]) {
        test('outside the clock scope beats keep coming (shc $shc, egb $egb)',
            () {
          final (mc, clock) = make(
              {'mc_enabled': 1, 'egb_enabled': egb, 'shc_enabled': shc});
          var edges = 0;
          for (var t = 0; t < 10000; t += 16) {
            final a = _frame(
                nowMs: t,
                rms: t % 500 < 100 ? 0.12 : 0.06,
                bpm: 120,
                bpmConf: 0.40,
                isBeat: t % 500 < 16,
                beatPhase: (t / 500) % 1.0,
                beatInBar: (t ~/ 500) % 4);
            final fr = mc.update(a, t, tickClock: true)!;
            // After the adaptive noise gate has opened.
            if (t >= 2000) {
              expect(fr.isConfidentPulse, isTrue, reason: 't=$t');
            }
            expect(fr.leadMs, 0);
            if (fr.beatEdge) edges++;
          }
          expect(clock.leading, isFalse);
          expect(edges, greaterThan(10));
        });
      }
    }

    test('a drop waits for the clock beat', () {
      final (mc, _) = make({...both, 'shc_enabled': 1});
      var drops = 0;
      for (var t = 0; t < 20000; t += 16) {
        final fr = mc.update(f(t, drop: t == 10000), t, tickClock: true)!;
        if (fr.dropEdge) {
          drops++;
          expect(fr.beatEdge, isTrue);
          expect(t, greaterThanOrEqualTo(10000));
          expect(t, lessThan(10600));
        }
      }
      expect(drops, 1);
    });

    // issue-123 step 4: group SyncTick — the host sends its ShowClock beat,
    // the client fires on it.
    test('hostBeats: the host isBeat is the edge, no clock tick, egb unfed',
        () {
      final (mc, clock) = make({...both, 'shc_enabled': 1});
      var n = 0;
      for (var t = 0; t < 12000; t += 16) {
        final a = f(t);
        final fr = mc.update(a, t, tickClock: true, hostBeats: true)!;
        expect(fr.leadMs, 0);
        expect(fr.beatEdge, fr.isConfidentPulse && a.isBeat, reason: 't=$t');
        if (fr.beatEdge) n++;
      }
      expect(n, greaterThan(10));
      expect(clock.lastTickMs, -1, reason: 'the client clock stays idle');
      expect(mc.beatGrid.pos, -1, reason: 'EffectBeatGrid not fed');
    });

    test('hostBeats: a drop waits for the host beat, as on the host', () {
      final (mc, _) = make({...both, 'shc_enabled': 1});
      for (var t = 0; t < 4000; t += 16) {
        mc.update(f(t), t, hostBeats: true);
      }
      // f(): host beats where t % 750 < 16. Drop between two beats.
      final dropT = 4000 + 200; // 4500 is the next host beat
      var t = 4000;
      var sawDrop = -1;
      for (; t < 5000; t += 4) {
        final fr = mc.update(f(t, drop: t == dropT), t, hostBeats: true)!;
        if (t == dropT) expect(fr.dropEdge, isFalse, reason: 'not between');
        if (fr.dropEdge) sawDrop = t;
      }
      expect(sawDrop, 4500);
    });

    test('syncFields: next HEARD beat, wall/audio bases, stale and idle', () {
      final (mc, clock) = make({...both, 'shc_enabled': 1});
      expect(
          clock.syncFields(tickAudioMs: 0, tickWallMs: 0, wallNowMs: 0),
          isNull,
          reason: 'never ticked');
      const wall0 = 1765000000000; // wall epoch far from the audio clock's
      var checkedEdge = false;
      for (var t = 0; t < 20000; t += 16) {
        mc.update(f(t), t, tickClock: true);
        if (!clock.leading || clock.lastTickMs != t) continue;
        final w = wall0 + t;
        final sf = clock.syncFields(
            tickAudioMs: t, tickWallMs: w, wallNowMs: w + 12);
        if (sf == null) {
          // In scope before the flywheel has its first seed: nothing to send.
          expect(clock.barCadence.running, isFalse, reason: 't=$t');
          continue;
        }
        final beatMs = 60000 / clock.bpm;
        expect(sf.msToNext, inInclusiveRange(0, beatMs));
        expect(sf.phase, closeTo(1 - sf.msToNext / beatMs, 1e-9));
        if (clock.beatThisFrame && clock.lastBeatMs > t + 12) {
          // Between the fire edge and the beat it names: that beat, not the
          // one after it (nextBeatMs has already moved on).
          expect(sf.msToNext, closeTo(clock.lastBeatMs - t - 12, 1e-6));
          expect(sf.msToNext, lessThan(clock.leadMs + 1));
          checkedEdge = true;
        }
        expect(
            clock.syncFields(
                tickAudioMs: t, tickWallMs: w, wallNowMs: w + 2000),
            isNull,
            reason: 'tick older than a beat');
        expect(
            clock.syncFields(
                tickAudioMs: t - 16, tickWallMs: w, wallNowMs: w),
            isNull,
            reason: 'not the last tick');
      }
      expect(checkedEdge, isTrue);
      clock.reset();
      expect(
          clock.syncFields(tickAudioMs: -1, tickWallMs: 0, wallNowMs: 0),
          isNull);
    });

    test('closed loop: every host beat reaches the client once, loss only',
        () {
      for (final lossPct in [0, 10]) {
        final (host, hostClock) = make({...both, 'shc_enabled': 1});
        final (client, clientClock) = make({...both, 'shc_enabled': 1});
        var seed = 7;
        bool lost() {
          seed = (seed * 1103515245 + 12345) & 0x7fffffff;
          return seed % 100 < lossPct;
        }

        var lastSend = -1000;
        var hostEdges = 0, sentEdges = 0, clientEdges = 0, extra = 0;
        for (var t = 0; t < 30000; t += 16) {
          final a = f(t);
          final hf = host.update(a, t, tickClock: true)!;
          final edge = hostClock.lastTickMs == t && hostClock.beatThisFrame;
          if (edge && hf.isConfidentPulse) hostEdges++;
          // Throttled 33 ms send, forced on a clock beat.
          if (!edge && t - lastSend < 33) continue;
          lastSend = t;
          if (lost()) continue;
          final sf = hostClock.syncFields(
              tickAudioMs: t, tickWallMs: t, wallNowMs: t);
          final pkt = _frame(
            nowMs: t,
            rms: a.raw.rms,
            bands: a.raw.bands,
            bpm: 120,
            isBeat: sf != null && edge,
            isDownbeat: sf != null && edge && hostClock.onDownbeat,
            beatPhase: sf?.phase ?? a.beatPhase,
          );
          final cf = client.update(pkt, t + 8, tickClock: true,
              hostBeats: sf != null)!;
          if (edge && hf.isConfidentPulse && sf != null) sentEdges++;
          if (cf.beatEdge) {
            clientEdges++;
            if (!edge) extra++;
          }
        }
        expect(extra, 0, reason: 'loss $lossPct %');
        expect(hostEdges, greaterThan(40));
        expect(clientEdges, sentEdges, reason: 'loss $lossPct %');
        if (lossPct == 0) expect(clientEdges, hostEdges);
        if (lossPct > 0) {
          expect(clientEdges, lessThan(hostEdges));
          expect(clientEdges / hostEdges, greaterThan(0.8));
        }
        // Packets without the bit (host clock not leading yet) run the
        // client's own path as before; that is all its clock ever saw.
        expect(clientClock.lastTickMs, lessThan(30000));
      }
    });
  });
}
