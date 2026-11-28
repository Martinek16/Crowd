// Pure-Dart unit tests for MS-07 effect alignment:
//   - PulseEffectV2 audio-clock unification (`se_audio_clock=1`) & NO PULSE calm ring
//   - BarsEffect (`Flow`) 4 balanced A/B/A/B ribbons over tinted deep base + reset() fix
//   - FlashEffect `fe_no_pulse_off=1` & backward-compatible syncTick byte 75 torch sync

import 'dart:ui' as ui;

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/grid_descriptor.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visual_safety_seam.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Canvas _canvas() => Canvas(ui.PictureRecorder());
const Size _size = Size(390, 844);

AnalyzedAudio _audio({
  required int nowMs,
  double rms = 0.08,
  BeatConfidence state = BeatConfidence.locked,
  double bpmConf = 0.85,
  bool isBeat = false,
  bool isDownbeat = false,
}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.6,
        onset: isBeat ? 0.8 : 0.1,
        bands: const [0.5, 0.4, 0.3, 0.2, 0.1, 0.1],
        rms: rms,
        peak: rms * 2.0,
        timestamp: nowMs,
      ),
      normalizedEnv: 0.65,
      normalizedOnset: isBeat ? 0.8 : 0.1,
      normalizedRms: 0.65,
      bpm: 120.0,
      bpmConfidence: bpmConf,
      beatPhase: 0.0,
      isBeat: isBeat,
      beatIntensity: 0.85,
      isDownbeat: isDownbeat,
      spectralCentroid: 0.4,
      energyLevel: 0.70,
      energyProfile: EnergyProfile.moderate,
      gainFactor: 1.0,
      beatClockState: state,
      beatInBar: 0,
      beatsPerBar: 4,
      clarity: 0.8,
    );

MusicalFrame _mFrame({
  required int nowMs,
  bool isSilent = false,
  bool isConfidentPulse = true,
  bool beatEdge = false,
  bool downbeatEdge = false,
  bool dropEdge = false,
}) =>
    MusicalFrame(
      nowMs: nowMs,
      isSilent: isSilent,
      isConfidentPulse: isConfidentPulse,
      beatEdge: beatEdge,
      downbeatEdge: downbeatEdge,
      dropEdge: dropEdge,
      bpm: 124.0,
      barPhase: ((nowMs % 2000) / 2000.0),
      energy: 0.75,
      subBass: 0.60,
      spectralCentroid: 0.40,
      brightnessEnv: 0.80,
    );

void main() {
  group('MS-07 PulseEffectV2 clock unification & NO PULSE ambient ring', () {
    test(
        'wave lifetime tracks painted deltaTimeMs cleanly even when audio clock differs wildly from DateTime.now()',
        () {
      var clockNow = 1000;
      final pulse = PulseEffectV2(safetyClockMs: () => clockNow);
      final settings = VisualizerSettings(
        palette: ColorPalette.energy,
        style: EffectStyle.pulse,
      );

      // Audio frame carries synthetic audio timestamp 123456 (unrelated to
      // wall-clock epoch milliseconds).
      pulse.onAnalyzedAudio(
        _audio(nowMs: 123456, isBeat: true, isDownbeat: true),
        123456,
        settings,
      );
      expect(pulse.debugWaveCount, 1);

      // Paint 30 frames of 20 ms -> wave age advances monotonically to 600 ms.
      for (var i = 0; i < 30; i++) {
        clockNow += 20;
        pulse.paint(
          _canvas(),
          _size,
          const Color(0xFF102030),
          const Color(0xFFFF1060),
          settings,
          20.0,
        );
      }
      expect(pulse.debugWaveCount, 1);
      expect(pulse.debugOldestWaveAgeMs, closeTo(600.0, 1e-6));

      // Another 30 frames of 20 ms (total 1200 ms > 800 ms lifetime) expires it.
      for (var i = 0; i < 30; i++) {
        clockNow += 20;
        pulse.paint(
          _canvas(),
          _size,
          const Color(0xFF102030),
          const Color(0xFFFF1060),
          settings,
          20.0,
        );
      }
      expect(pulse.debugWaveCount, 0);
    });

    test(
        'NO PULSE spawns slow dim ambient breathing rings only and ignores steady rms=0.008 noise',
        () {
      final conductor = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{'mc_enabled': 1});
      var seamClock = 0;
      final pulse = PulseEffectV2(safetyClockMs: () => seamClock);
      final settings = VisualizerSettings(
        palette: ColorPalette.energy,
        style: EffectStyle.pulse,
      );

      // Steady noise rms=0.008 -> conductor keeps isSilent=true -> 0 spawns.
      for (var t = 0; t < 2000; t += 50) {
        final mf = conductor.update(_audio(nowMs: t, rms: 0.008, isBeat: true), t)!;
        pulse.onMusicalFrame(mf, settings);
      }
      expect(pulse.debugWaveCount, 0);

      // NO PULSE audible breakdown -> emits slow ambient breathing ring (~4.8 s)
      // with zero impact bloom, never frozen.
      var spawned = 0;
      var hadWave = false;
      for (var t = 0; t <= 10000; t += 100) {
        seamClock = t;
        final mf = _mFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: false,
          beatEdge: false,
        );
        pulse.onMusicalFrame(mf, settings);
        pulse.paint(
          _canvas(),
          _size,
          const Color(0xFF0A2040),
          const Color(0xFF00BFFF),
          settings,
          100.0,
        );
        final hasWave = pulse.debugWaveCount > 0;
        if (hasWave && !hadWave) spawned++;
        hadWave = hasWave;
      }
      expect(spawned, inInclusiveRange(1, 3));
      expect(pulse.debugImpactFlash, closeTo(0.0, 1e-6));
    });
  });

  group('MS-07 BarsEffect (Flow) visual alignment & reset() fix', () {
    test('paints 4 balanced A/B/A/B ribbons over tinted deep base without white flash',
        () {
      final flow = BarsEffect(safetyClockMs: () => 100);
      final settings = VisualizerSettings(
        palette: ColorPalette.energy,
        style: EffectStyle.flow,
      );
      final pair = paletteColors[ColorPalette.energy]!;

      flow.onMusicalFrame(_mFrame(nowMs: 100, dropEdge: true), settings);
      flow.paint(_canvas(), _size, pair[0], pair[1], settings, 16.7);

      expect(flow.debugRibbonCount, 4);
      expect(flow.debugBaseColor, isNot(const Color(0xFF000000)));
      expect(flow.debugAmbientColor, isNot(Colors.white));
      expect(flow.debugLastBandHighlight, isNotNull);
      expect(flow.debugLastBandHighlight, isNot(Colors.white));
    });

    test('preserves fe_speed across reset() and runs calm 12s tide in NO PULSE',
        () {
      final flow = BarsEffect(safetyClockMs: () => 500)
        ..applyRemoteConfig(<String, dynamic>{'fe_speed': 2.25});
      expect(flow.debugSpeed, closeTo(2.25, 1e-6));

      flow.reset();
      expect(flow.debugSpeed, closeTo(2.25, 1e-6));

      final settings = VisualizerSettings(
        palette: ColorPalette.sunset,
        style: EffectStyle.flow,
      );
      flow.onMusicalFrame(
        _mFrame(nowMs: 1000, isConfidentPulse: false),
        settings,
      );
      expect(flow.debugBpm, 0.0);
      expect(flow.debugDropPunch, 0.0);
    });
  });

  group('MS-07 FlashEffect fe_no_pulse_off & syncTick byte 75 torch sync', () {
    test('fe_no_pulse_off=1 keeps torch cleanly OFF across NO PULSE / speech',
        () {
      final flash = FlashEffect()
        ..applyRemoteConfig(<String, dynamic>{'fe_no_pulse_off': 1});
      final settings = VisualizerSettings(
        palette: ColorPalette.monochrome,
        style: EffectStyle.flash,
      );

      // Start lit during CONFIDENT PULSE (2 beats at 500 ms stride 2, >= 700 ms).
      flash.onMusicalFrame(
          _mFrame(nowMs: 500, isConfidentPulse: true, beatEdge: true), settings);
      flash.onMusicalFrame(
          _mFrame(nowMs: 1000, isConfidentPulse: true, beatEdge: true), settings);
      expect(flash.active, isTrue);

      // Entering NO PULSE turns it cleanly OFF and keeps it OFF for 10 s.
      var togglesInCalm = 0;
      var prev = false;
      for (var t = 1100; t <= 11100; t += 200) {
        flash.onMusicalFrame(
          _mFrame(nowMs: t, isConfidentPulse: false),
          settings,
        );
        if (t == 1100) {
          expect(flash.active, isFalse, reason: 'must turn off on NO PULSE');
        }
        if (flash.active != prev) togglesInCalm++;
        prev = flash.active;
      }
      expect(togglesInCalm, 0);
      expect(flash.active, isFalse);
    });

    test('syncTick byte 75 encodes/decodes bits 0..2 cleanly & preserves legacy bit 0',
        () {
      for (final showingA in [false, true]) {
        for (final valid in [false, true]) {
          for (final torchOn in [false, true]) {
            final b = encodeSyncTickByte75(
              showingA: showingA,
              torchOn: torchOn,
              torchStateValid: valid,
            );
            // Legacy clients mask bit 0 only.
            expect((b & 0x01) != 0, showingA);
            final decoded = decodeSyncTickByte75(b);
            expect(decoded.showingA, showingA);
            expect(decoded.torchStateValid, valid);
            expect(decoded.torchOn, valid && torchOn);
          }
        }
      }

      // Legacy hosts send 0 or 1 -> torchStateValid must decode false.
      expect(decodeSyncTickByte75(0).torchStateValid, isFalse);
      expect(decodeSyncTickByte75(1).showingA, isTrue);
      expect(decodeSyncTickByte75(1).torchStateValid, isFalse);
    });

    test('host and client FlashEffect stay phase-locked via byte 75 within >= 334 ms floor',
        () {
      final host = FlashEffect()
        ..applyRemoteConfig(<String, dynamic>{'fe_no_pulse_off': 1});
      final client = FlashEffect(
        safetySeam: VisualSafetySeam(minTorchGapMs: 700),
      );
      final settings = VisualizerSettings(
        palette: ColorPalette.monochrome,
        style: EffectStyle.flash,
      );

      for (var i = 1; i <= 20; i++) {
        final now = i * 500; // 120 BPM
        host.onMusicalFrame(
          _mFrame(
            nowMs: now,
            isConfidentPulse: i <= 14, // beat phase then NO PULSE pause
            beatEdge: true,
          ),
          settings,
        );
        final wire = encodeSyncTickByte75(
          showingA: true,
          torchOn: host.active,
          torchStateValid: true,
        );
        final decoded = decodeSyncTickByte75(wire);
        if (decoded.torchStateValid) {
          client.applyExternalTorchState(decoded.torchOn, now);
        }
        expect(client.active, host.active, reason: 'mismatch at step $i');
      }
    });
  });
}
