import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/grid_descriptor.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/pulse_v2_engine.dart';
import 'package:crowd/audio/section_level.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final settings = VisualizerSettings(
    palette: ColorPalette.values.first,
    style: EffectStyle.pulse,
  );
  const colorA = Color(0xFF101828);
  const colorB = Color(0xFFC4472F);

  void paintOnce(PulseEffectV2 eff, {double dtMs = 16.0}) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    eff.paint(
      canvas,
      const Size(390, 844),
      colorA,
      colorB,
      settings,
      dtMs,
    );
    recorder.endRecording().dispose();
  }

  group('PulseEffectV2 + pe_v2 integration', () {
    test('pe_v2 = 0 keeps pe_sharp and pe_adapt behaviour completely untouched', () {
      final eff = PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_adapt': 1, 'pe_v2': 0});
      expect(eff.v2Active, isFalse);
      expect(eff.debugSharp, isTrue);
      expect(eff.adaptActive, isTrue);

      final events = <String>[];
      eff.onVisualEvent = (path, _) => events.add(path);

      eff.onMusicalFrame(
        const MusicalFrame(
          nowMs: 1000,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: true,
          downbeatEdge: true,
          dropEdge: false,
          bpm: 120,
          barPhase: 0,
          energy: 0.6,
          subBass: 0.5,
          spectralCentroid: 0.4,
          brightnessEnv: 0.8,
        ),
        settings,
      );
      expect(events, ['pu']);
      expect(eff.debugWaveCount, 1);
      paintOnce(eff);
    });

    test('pe_v2 = 1 emits pu on confident beat, zero pu in NO PULSE and silence, paints cleanly', () {
      final eff = PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_v2': 1, 'pe_v2_bg': 0});
      expect(eff.v2Active, isTrue);

      final events = <String>[];
      eff.onVisualEvent = (path, _) => events.add(path);

      // Silence: 0 pu events, core + resting ring painted cleanly.
      eff.onMusicalFrame(
        const MusicalFrame(
          nowMs: 0,
          isSilent: true,
          isConfidentPulse: false,
          beatEdge: false,
          downbeatEdge: false,
          dropEdge: false,
          bpm: 120,
          barPhase: 0,
          energy: 0.0,
          subBass: 0.0,
          spectralCentroid: 0.0,
          brightnessEnv: 0.18,
          bpmConfidence: 0.0,
          section: DynRate.quiet,
        ),
        settings,
      );
      expect(events, isEmpty);
      expect(eff.debugV2Engine.mode, PulseV2Mode.silence);
      paintOnce(eff);

      // NO PULSE: 0 pu events.
      eff.onMusicalFrame(
        const MusicalFrame(
          nowMs: 1000,
          isSilent: false,
          isConfidentPulse: false,
          beatEdge: true,
          downbeatEdge: true,
          dropEdge: false,
          bpm: 120,
          barPhase: 0,
          energy: 0.5,
          subBass: 0.3,
          spectralCentroid: 0.4,
          brightnessEnv: 0.65,
          bpmConfidence: 0.2,
          section: DynRate.normal,
        ),
        settings,
      );
      expect(events, isEmpty);
      paintOnce(eff);

      // Confident pulse: emits pu.
      eff.onMusicalFrame(
        const MusicalFrame(
          nowMs: 2000,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: true,
          downbeatEdge: true,
          dropEdge: false,
          bpm: 120,
          barPhase: 0,
          energy: 0.55,
          subBass: 0.6,
          spectralCentroid: 0.4,
          brightnessEnv: 0.85,
          leadMs: 45,
          beatIdx: 0,
          beatPhase: 0.0,
          bpmConfidence: 0.9,
          section: DynRate.normal,
          isAccentBeat: true,
        ),
        settings,
      );
      expect(events, ['pu']);
      // 1 breathing ring from t=1000 (not evicted) + 1 beat ring at t=2000.
      expect(eff.debugV2Engine.activeRingCount, 2);
      expect(eff.lastRingLifeMs, greaterThanOrEqualTo(700));
      paintOnce(eff);
    });

    test('ShowClock fire-aligned beatPhaseAt wraps to 0 at fire instant with non-zero leadMs', () {
      final clock = ShowClock()
        ..applyRemoteConfig({
          'shc_enabled': 1,
          'bl_steady_gain': 1,
          'se_fire_lead_ms': 60,
        });
      final conductor = MusicalConductor()
        ..showClock = clock
        ..applyRemoteConfig({'mc_enabled': 1});

      double? phaseRightAfterBeat;
      double? phaseLaterInBeat;
      int? lastBeatAt;

      for (var t = 0; t < 5000; t += 20) {
        final beatPhase = ((t % 500) / 500.0);
        final beatInBar = (t ~/ 500) % 4;
        final a = AnalyzedAudio(
          raw: AudioFeatures(
            rms: 0.25,
            peak: 0.6,
            env: 0.6,
            onset: beatPhase < 0.05 ? 0.9 : 0.05,
            bands: const [0.6, 0.5, 0.3, 0.2, 0.1, 0.1, 0.05, 0.05],
            timestamp: t,
          ),
          normalizedEnv: 0.6,
          normalizedOnset: beatPhase < 0.05 ? 0.9 : 0.05,
          normalizedRms: 0.6,
          bpm: 120.0,
          bpmConfidence: 0.85,
          beatPhase: beatPhase,
          isBeat: beatPhase < 0.04,
          isDownbeat: beatPhase < 0.04 && beatInBar == 0,
          beatInBar: beatInBar,
          beatsPerBar: 4,
          beatClockState: BeatConfidence.locked,
          msToNextBeat: (1.0 - beatPhase) * 500.0,
          flywheelPhase: beatPhase,
          energyLevel: 0.55,
          energyProfile: EnergyProfile.values.first,
          gainFactor: 1.0,
          spectralCentroid: 0.4,
          gatedOnset: beatPhase < 0.05 ? 0.9 : 0.05,
        );
        final frame = conductor.update(a, t, tickClock: true);
        expect(frame, isNotNull);
        if (lastBeatAt == null && t > 2000 && frame!.beatEdge) {
          lastBeatAt = t;
        } else if (lastBeatAt != null && t == lastBeatAt + 20) {
          phaseRightAfterBeat = frame!.beatPhase;
        } else if (lastBeatAt != null && t == lastBeatAt + 80) {
          phaseLaterInBeat = frame!.beatPhase;
        }
      }

      // 20 ms after fire edge, phase must be near 0.04 (NOT ~0.92!) and must
      // advance forward (never wrap backward 60 ms later).
      expect(phaseRightAfterBeat, isNotNull);
      expect(phaseLaterInBeat, isNotNull);
      expect(phaseRightAfterBeat!, lessThan(0.20));
      expect(phaseLaterInBeat!, greaterThan(phaseRightAfterBeat));
    });

    test('SwapEffect.reset() does not wipe an injected shared SectionLevel', () {
      final shared = SectionLevel();
      // Feed 2 bars so _bars > 0.
      for (var t = 0; t < 4500; t += 20) {
        shared.onFrame(
          nowMs: t.toDouble(),
          rawRms: 0.25,
          bassEnergy: 0.6,
          onset: (t % 500) < 20 ? 0.8 : 0.0,
          beatInBar: (t ~/ 500) % 4,
          beatsPerBar: 4,
          bpm: 120.0,
        );
      }
      final intensityBefore = shared.intensity;
      final swap = SwapEffect(sectionLevel: shared);
      swap.reset();
      expect(shared.intensity, intensityBefore);
      // Basic dynRate stays normal when sl_dyn=0.
      expect(shared.dynRate, DynRate.normal);
    });

    test('SectionLevel byte 99 bits 4..5 round-trip without disturbing bits 0..3', () {
      for (final rate in DynRate.values) {
        const swapWire = 0x0B; // size=large(3), hard=0, enabled=1
        final combined = (swapWire & 0x0F) | SectionLevel.encodeDynRateBits(rate);
        expect(SectionLevel.decodeDynRateBits(combined), rate);
        final decodedJump = SectionLevel.fromWire(combined);
        expect(decodedJump, isNotNull);
        expect(decodedJump!.size, JumpSize.large);
        expect(decodedJump.enabled, isTrue);
      }
      expect(SectionLevel.decodeDynRateBits(0x0B), isNull);
    });

    test('We Will Rock You: shared AccentSelector accents pos 2 (CLAP) in both Flash and Pulse v2', () {
      final conductor = MusicalConductor()
        ..applyRemoteConfig({'mc_enabled': 1, 'fe_accent_thresh': 1.30});
      final flash = FlashEffect()
        ..applyRemoteConfig({'fe_punch': 1, 'fe_accent_thresh': 1.30});
      final pulse = PulseEffectV2()
        ..applyRemoteConfig({'pe_v2': 1});

      final flashSettings = VisualizerSettings(
        palette: ColorPalette.values.first,
        style: EffectStyle.flash,
      );

      final flashHitPositions = <int>[];
      final pulseAccentPositions = <int>[];
      double? clapRingW0;
      double? kickRingW0;

      // 8 bars of 4 beats at 120 BPM (500 ms/beat):
      // pos 0: bum (low=0.80, high=0.10)
      // pos 1: bum (low=0.80, high=0.10)
      // pos 2: CLAP (low=0.10, high=0.95)
      // pos 3: rest (low=0.05, high=0.05)
      for (var beat = 0; beat < 32; beat++) {
        final pos = beat % 4;
        final t = beat * 500;
        final (lo, hi) = switch (pos) {
          0 || 1 => (0.80, 0.10),
          2 => (0.10, 0.95),
          _ => (0.05, 0.05),
        };
        final a = AnalyzedAudio(
          raw: AudioFeatures(
            rms: 0.30,
            peak: 0.70,
            env: 0.65,
            onset: pos == 3 ? 0.05 : 0.90,
            bands: [lo, lo, 0.10, hi, hi, hi, 0.05, 0.05],
            timestamp: t,
          ),
          normalizedEnv: 0.65,
          normalizedOnset: pos == 3 ? 0.05 : 0.90,
          normalizedRms: 0.65,
          bpm: 120.0,
          bpmConfidence: 0.90,
          beatPhase: 0.0,
          isBeat: true,
          isDownbeat: pos == 0,
          barIndex: beat ~/ 4,
          beatInBar: pos,
          beatsPerBar: 4,
          beatClockState: BeatConfidence.locked,
          msToNextBeat: 500.0,
          flywheelPhase: 0.0,
          energyLevel: 0.50,
          energyProfile: EnergyProfile.values.first,
          gainFactor: 1.0,
          spectralCentroid: 0.4,
          gatedOnset: pos == 3 ? 0.05 : 0.90,
        );

        final frame = conductor.update(a, t, tickClock: true)!;
        flash.onMusicalFrame(frame, flashSettings);
        pulse.onMusicalFrame(frame, settings);

        // After settling (bars 4..7, beats 16..31):
        if (beat >= 16) {
          if (flash.takePendingTorchLevel() != null && flash.active) {
            flashHitPositions.add(pos);
          }
          if (frame.isAccentBeat) {
            pulseAccentPositions.add(pos);
          }
          if (pulse.debugV2Engine.rings.isNotEmpty) {
            final lastRing = pulse.debugV2Engine.rings.last;
            if (pos == 2 && lastRing.emitMs == t.toDouble()) {
              clapRingW0 = lastRing.w0;
            } else if (pos == 0 && lastRing.emitMs == t.toDouble()) {
              kickRingW0 = lastRing.w0;
            }
          }
        }
      }

      // Shared AccentSelector learned CLAP (pos 2 = 0b0100).
      expect(conductor.accentSelector.mask, 0x04);
      expect(flash.syncAccentMask, 0x04);
      // Both Flash and Pulse accent ONLY pos 2 (CLAP).
      expect(flashHitPositions, isNotEmpty);
      expect(flashHitPositions.every((p) => p == 2), isTrue);
      expect(pulseAccentPositions, isNotEmpty);
      expect(pulseAccentPositions.every((p) => p == 2), isTrue);
      expect(clapRingW0, isNotNull);
      expect(kickRingW0, isNotNull);
      expect(clapRingW0!, greaterThan(kickRingW0! * 1.25));
    });

    test('syncTick with fe_punch=1 and pe_v2=1 simultaneously has zero bit overlap and preserves legacy clients', () {
      const kShowClockAccentFlag = 0x20;
      const payloadSize = 102;
      final buf = Uint8List(payloadSize);

      // Byte 74: downbeat=1, drop=1, clockState=locked(1), ShowClockBeat, ShowClockAccent.
      var flags = 0x01 | 0x02 | encodeClockStateBits(BeatConfidence.locked);
      flags = writeShowClockBeat(
        buf,
        phase: 0.25,
        msToNext: 375.0,
        isBeat: true,
        downbeat: true,
        flags: flags,
      );
      flags |= kShowClockAccentFlag;
      buf[74] = flags;

      // Byte 75: Basic showingA=true + Flash torchOn=true, valid=true, accentMask=0b0100.
      buf[75] = encodeSyncTickByte75(
        showingA: true,
        torchOn: true,
        torchStateValid: true,
        flashAccentMask: 0x04,
      );

      // Byte 99: Swap sl_jump (bits 0..3 = 0x0B) + Pulse v2 rawDynRate=drop (bits 4..5).
      const secIdx = GridDescriptor.syncTickOffset + GridDescriptor.byteLengthV2;
      expect(secIdx, 99);
      const swapWire = 0x0B; // large(3), hard=0, enabled=1
      buf[secIdx] = (swapWire & 0x0F) | SectionLevel.encodeDynRateBits(DynRate.drop);

      // Bytes 100..102: u16 LE ShowClock.pos = 1234.
      const hostPos = 1234;
      buf[secIdx + 1] = hostPos & 0xFF;
      buf[secIdx + 2] = (hostPos >> 8) & 0xFF;

      // New client reads every field cleanly with zero cross-talk.
      expect((buf[74] & 0x01) != 0, isTrue); // downbeat
      expect((buf[74] & 0x02) != 0, isTrue); // drop
      expect(decodeClockStateBits(buf[74]), BeatConfidence.locked);
      expect((buf[74] & kShowClockBeatFlag) != 0, isTrue);
      expect((buf[74] & kShowClockAccentFlag) != 0, isTrue);

      final b75 = decodeSyncTickByte75(buf[75]);
      expect(b75.showingA, isTrue);
      expect(b75.torchOn, isTrue);
      expect(b75.torchStateValid, isTrue);
      expect(b75.flashAccentMask, 0x04);

      expect(SectionLevel.decodeDynRateBits(buf[secIdx]), DynRate.drop);
      final jump = SectionLevel.fromWire(buf[secIdx])!;
      expect(jump.size, JumpSize.large);
      expect(jump.hard, isFalse);
      expect(jump.enabled, isTrue);

      final decodedPos = buf[secIdx + 1] | (buf[secIdx + 2] << 8);
      expect(decodedPos, hostPos);

      // Legacy 100-byte client (truncates tail, masks only legacy bits):
      final legacyView = Uint8List.sublistView(buf, 0, 100);
      expect((legacyView[74] & 0x01) != 0, isTrue);
      expect(decodeClockStateBits(legacyView[74]), BeatConfidence.locked);
      expect((legacyView[75] & kSyncByte75ShowingAMask) != 0, isTrue);
      expect((legacyView[75] & kSyncByte75TorchOnMask) != 0, isTrue);
      expect((legacyView[75] & kSyncByte75TorchValidMask) != 0, isTrue);
      expect(SectionLevel.fromWire(legacyView[99])!.size, JumpSize.large);
    });

    test('Flash Group Mode host/client parity recovers after dropped packet via ShowClock.pos [100..102)', () {
      // Mask 0b1010 = snare on pos 1 & 3; half-crowd bar-split enabled.
      const mask = 0x0A; // bits 1 and 3
      final host = FlashEffect()
        ..applyRemoteConfig({'fe_punch': 1})
        ..groupHalfSplit = true
        ..groupHalfInverted = false;
      final client = FlashEffect()
        ..applyRemoteConfig({'fe_punch': 1});

      final flashSettings = VisualizerSettings(
        palette: ColorPalette.values.first,
        style: EffectStyle.flash,
      );

      // Run 3 bars (12 beats at 120 BPM = 500 ms/beat).
      // Drop the packet on beat 1 (bar 0, pos 1)!
      for (var beatIdx = 0; beatIdx < 12; beatIdx++) {
        final t = beatIdx * 500;
        final pos = beatIdx % 4;
        final frame = MusicalFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: true,
          downbeatEdge: pos == 0,
          dropEdge: false,
          bpm: 120.0,
          barPhase: pos / 4.0,
          energy: 0.6,
          subBass: 0.4,
          spectralCentroid: 0.4,
          brightnessEnv: 0.8,
          beatIdx: beatIdx,
          beatPhase: 0.0,
          bpmConfidence: 0.9,
          section: DynRate.normal,
          accentMask: mask,
          hasSharedAccent: true,
          isAccentBeat: (mask & (1 << pos)) != 0,
        );
        host.onMusicalFrame(frame, flashSettings);

        // Simulate host torch turning off between beats (100 ms before next beat).
        if (beatIdx != 1) {
          client.applyExternalTorchState(
            false,
            t - 50,
            split: true,
            inverted: false,
            downbeat: false,
            bpm: 120.0,
            energy: 0.6,
            accentMask: mask,
            hostBeatIdx: beatIdx,
          );
          final clientFired = client.applyExternalTorchState(
            host.syncTorchBit,
            t,
            split: true,
            inverted: false,
            downbeat: pos == 0,
            bpm: 120.0,
            energy: 0.6,
            accentMask: mask,
            hostBeatIdx: beatIdx,
          );
          // From beat 2 onward (after dropped beat 1), client must match host
          // on every single beat (including bar-split parity and active state).
          if (beatIdx >= 2) {
            expect(client.active, host.active,
                reason: 'Host/client active mismatch at beatIdx=$beatIdx');
            if ((mask & (1 << pos)) != 0 && (beatIdx ~/ 4).isEven) {
              expect(clientFired, isTrue,
                  reason: 'Client failed to fire on accented even bar beatIdx=$beatIdx');
            }
          }
        }
      }
    });
  });

  group('issue-130 render clock (PulseEffectV2)', () {
    MusicalFrame frameAt(int t, {bool edge = false, bool silent = false}) =>
        MusicalFrame(
          nowMs: t,
          isSilent: silent,
          isConfidentPulse: !silent,
          beatEdge: edge,
          downbeatEdge: edge,
          dropEdge: false,
          bpm: 100,
          barPhase: 0,
          energy: 0.5,
          subBass: 0.0,
          spectralCentroid: 0.0,
          brightnessEnv: 0.5,
          bpmConfidence: 0.9,
          section: DynRate.normal,
        );

    /// Audio frames on an epoch-like clock, paints on a separate wall clock;
    /// returns the newest ring radius sampled at every 100 ms of wall time.
    List<double> run(double fps, {int jumpAtMs = -1}) {
      var wall = 0;
      final eff = PulseEffectV2(safetyClockMs: () => wall)
        ..applyRemoteConfig({'pe_v2': 1});
      const audioBase = 1700000000000;
      final out = <double>[];
      var nextPaint = 0.0;
      var audioJump = 0;
      for (wall = 0; wall <= 6000; wall++) {
        if (wall == jumpAtMs) audioJump = -5000;
        if (wall % 23 == 0) {
          final t = audioBase + wall + audioJump;
          eff.onMusicalFrame(frameAt(t, edge: wall % 600 < 23), settings);
        }
        if (wall >= nextPaint) {
          paintOnce(eff, dtMs: 1000 / fps);
          nextPaint += 1000 / fps;
        }
        if (wall % 100 == 0 && wall > 0) {
          paintOnce(eff, dtMs: 0);
          final e = eff.debugV2Engine;
          out.add(e.rings.isEmpty
              ? -1
              : e.rings.last.outerRadius(e.renderNowMs, e.cornerNorm));
        }
      }
      return out;
    }

    test('same wall instant gives the same ring at 30, 60 and 120 fps', () {
      final a = run(30);
      expect(a.where((r) => r > 0), isNotEmpty);
      final b = run(60);
      final c = run(120);
      for (var i = 0; i < a.length; i++) {
        expect(b[i], closeTo(a[i], 1e-9), reason: 'sample $i');
        expect(c[i], closeTo(a[i], 1e-9), reason: 'sample $i');
      }
    });

    test('a backwards jump of the frame clock restarts rings instead of freezing', () {
      final r = run(60, jumpAtMs: 3000);
      // After the jump rings keep being born and moving.
      final after = r.sublist(35);
      expect(after.where((x) => x > 0).toSet().length, greaterThan(5));
    });
  });
}
