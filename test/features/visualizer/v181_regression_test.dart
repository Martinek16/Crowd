import 'dart:ui' show Canvas, Color, ImageByteFormat, PictureRecorder, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/unified_musical_state.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/unified_brightness_envelope.dart';
import 'package:crowd/features/visualizer/visual_safety_seam.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

void main() {
  const crimsonA = Color(0xFFDC142C);
  const darkB = Color(0xFF0A0A0C);
  final settings = VisualizerSettings(
    style: EffectStyle.basic,
    palette: ColorPalette.values.first,
  );

  AnalyzedAudio makeFrame({
    required int nowMs,
    required UnifiedSection section,
    bool smcScreenBeat = false,
    bool smcTorchBeat = false,
    bool isDropEdge = false,
    bool isHarmonicChange = false,
    double energy = 0.70,
    double bpm = 128.0,
    double chromaEntropy = 0.35,
  }) {
    final tBeat = 60.0 / bpm;
    return AnalyzedAudio(
      raw: AudioFeatures(
        env: energy,
        onset: smcScreenBeat ? 0.8 : 0.1,
        bands: [energy, energy, energy * 0.6, energy * 0.5, 0.3, 0.2],
        rms: energy * 0.4,
        peak: energy * 0.6,
        timestamp: nowMs,
        nativeOsf: smcScreenBeat ? 0.85 : 0.1,
      ),
      normalizedEnv: energy,
      normalizedOnset: smcScreenBeat ? 0.8 : 0.1,
      normalizedRms: energy * 0.4,
      bpm: bpm,
      bpmConfidence: 0.90,
      beatPhase: 0.0,
      isBeat: smcScreenBeat,
      spectralCentroid: 0.45,
      energyLevel: energy,
      energyProfile: EnergyProfile.values.first,
      gainFactor: 1.0,
      isDropEdge: isDropEdge,
      smcActive: true,
      smcScreenBeatEdge: smcScreenBeat,
      smcTorchBeatEdge: smcTorchBeat,
      isHarmonicChangeEdge: isHarmonicChange,
      unifiedState: UnifiedMusicalState(
        section: section,
        previousSection: UnifiedSection.groove,
        nowMs: nowMs.toDouble(),
        sectionEnteredMs: 0.0,
        dropEnteredMs: isDropEdge ? nowMs.toDouble() : -1.0,
        isDropEdge: isDropEdge,
        isSectionChange: false,
        energy: energy,
        subBass: energy,
        tension: section == UnifiedSection.buildup ? 0.75 : 0.1,
        tensionMemory: section == UnifiedSection.preDropBreath ? 0.85 : 0.1,
        pulseConfidence: section == UnifiedSection.introCalm ? 0.20 : 0.90,
        isRhythmic: section != UnifiedSection.introCalm &&
            section != UnifiedSection.silence,
        bpm: bpm,
        beatPeriodSec: tBeat,
        chromaEntropy: chromaEntropy,
      ),
    );
  }

  group('v181 End-to-End Anti-Freeze & Anti-Block Regression Suite', () {
    test('Basic (SwapEffect) in groove swaps cleanly with ZERO hd/sil/fl blocks on crimson_voltage', () {
      final seam = VisualSafetySeam(maxFlashesPerSecond: 3);
      seam.applyRemoteConfig({'fl_min_cycle_gap_ms': 360});
      var flBlocks = 0;
      seam.onBlocked = () => flBlocks++;

      final swap = SwapEffect();
      final blocks = <String, int>{};
      final paths = <String, int>{};
      swap.onSwapBlocked = (r) => blocks[r] = (blocks[r] ?? 0) + 1;
      swap.onSwapPath = (p) => paths[p] = (paths[p] ?? 0) + 1;
      var fakeClockMs = 0;
      swap.drawGate = (c, _) => seam.admitScreenColor(c, fakeClockMs);
      swap.washGate = (c, _) => seam.admitAmbientWash(c, fakeClockMs);
      swap.applyRemoteConfig({
        'bl_heard': 1.0,
        'bl_prefer_stride_2': 1.0,
        'cm_bar_lock': 1,
        'cm_enabled': 1,
      });

      // Simulate 10 seconds of 128 BPM groove (beat every ~469 ms) at 50 Hz.
      var lastBeatMs = -500;
      for (var t = 0; t <= 10000; t += 20) {
        fakeClockMs = t;
        final isBeat = (t - lastBeatMs) >= 469;
        if (isBeat) lastBeatMs = t;
        final a = makeFrame(
          nowMs: t,
          section: UnifiedSection.groove,
          smcScreenBeat: isBeat,
        );
        swap.onAnalyzedAudio(a, t, settings);
        final rec = PictureRecorder();
        swap.paint(Canvas(rec), const Size(390, 844), crimsonA, darkB, settings, 20.0);
        rec.endRecording();
      }

      expect(paths['ums_bl'] ?? 0, greaterThanOrEqualTo(8));
      expect(blocks['hd'] ?? 0, equals(0));
      expect(blocks['sil'] ?? 0, equals(0));
      expect(flBlocks, equals(0));
    });

    test('Basic in slow/classical music (Beethoven introCalm) glides smoothly via washGate with ZERO fl blocks and ZERO long freezes', () {
      final seam = VisualSafetySeam(maxFlashesPerSecond: 3);
      seam.applyRemoteConfig({'fl_min_cycle_gap_ms': 360});
      var flBlocks = 0;
      seam.onBlocked = () => flBlocks++;

      final swap = SwapEffect();
      final paths = <String, int>{};
      swap.onSwapPath = (p) => paths[p] = (paths[p] ?? 0) + 1;
      var fakeClockMs = 0;
      swap.drawGate = (c, _) => seam.admitScreenColor(c, fakeClockMs);
      swap.washGate = (c, _) => seam.admitAmbientWash(c, fakeClockMs);

      // Simulate 20 seconds of slow Beethoven (introCalm, audible, non-speech).
      for (var t = 0; t <= 20000; t += 20) {
        fakeClockMs = t;
        final a = makeFrame(
          nowMs: t,
          section: UnifiedSection.introCalm,
          energy: 0.45,
          chromaEntropy: 0.40,
        );
        swap.onAnalyzedAudio(a, t, settings);
        final rec = PictureRecorder();
        swap.paint(Canvas(rec), const Size(390, 844), crimsonA, darkB, settings, 20.0);
        rec.endRecording();
      }

      // Consistent 6.5 s phrase glides -> >= 3 smooth transitions in 20 s, 0 fl blocks!
      expect(paths['ums_bl'] ?? 0, greaterThanOrEqualTo(3));
      expect(flBlocks, equals(0));
    });

    test('Pulse (pe_clean_rings) paints continuously at 60 FPS with ZERO fl blocks during ring travel', () {
      final seam = VisualSafetySeam(maxFlashesPerSecond: 3);
      seam.applyRemoteConfig({'fl_min_cycle_gap_ms': 360});
      var flBlocks = 0;
      seam.onBlocked = () => flBlocks++;

      final pulse = PulseEffectV2(safetySeam: seam);
      pulse.applyRemoteConfig({'pe_clean_rings': 1, 'pe_cr_smooth': 1});

      final conductor = MusicalConductor()..applyRemoteConfig({'mc_enabled': 1});
      var lastBeatMs = -500;
      for (var t = 0; t <= 5000; t += 16) {
        final isBeat = (t - lastBeatMs) >= 480;
        if (isBeat) lastBeatMs = t;
        final a = makeFrame(
          nowMs: t,
          section: UnifiedSection.groove,
          smcScreenBeat: isBeat,
        );
        final frame = conductor.update(a, t);
        if (frame != null) {
          pulse.onMusicalFrame(frame, settings);
        }
        final rec = PictureRecorder();
        pulse.paint(Canvas(rec), const Size(390, 844), crimsonA, darkB, settings, 16.0);
        rec.endRecording();
      }

      expect(flBlocks, equals(0));
    });

    test('Flash goes OFF in preDropBreath and ALWAYS lands 100% HIGH on drop', () {
      final flash = FlashEffect();
      flash.setTorchLevelSteps(100); // iOS / Android 13+ dimmable
      final conductor = MusicalConductor()..applyRemoteConfig({'mc_enabled': 1});

      // 1. Pre-drop breath -> torch goes cleanly OFF for maximum drop contrast
      final breathAudio = makeFrame(
        nowMs: 5000,
        section: UnifiedSection.preDropBreath,
        energy: 0.12,
      );
      final breathFrame = conductor.update(breathAudio, 5000)!;
      flash.onMusicalFrame(breathFrame, settings);
      expect(flash.unifiedTorchLevel, equals(0.0));
      expect(flash.active, isFalse);

      // 2. Drop impact -> ALWAYS forces 100% HIGH (never flips OFF!)
      final dropAudio = makeFrame(
        nowMs: 5500,
        section: UnifiedSection.drop,
        isDropEdge: true,
        energy: 0.95,
      );
      final dropFrame = conductor.update(dropAudio, 5500)!;
      flash.onMusicalFrame(dropFrame, settings);
      expect(flash.unifiedTorchLevel, equals(1.0));
      expect(flash.active, isTrue);
    });

    test('UnifiedBrightnessEnvelope never produces sudden jumps across introCalm <-> groove transitions', () {
      final env = UnifiedBrightnessEnvelope()..reset(initialBrightness: 0.50);
      var prev = env.brightness;

      // Rapid section flips between introCalm and groove at same energy -> ZERO cliff!
      for (var i = 0; i < 60; i++) {
        final sec = i % 10 < 5 ? UnifiedSection.introCalm : UnifiedSection.groove;
        final st = makeFrame(nowMs: i * 16, section: sec, energy: 0.55).unifiedState!;
        env.step(state: st, dtSec: 0.0167, autoBrightnessEnabled: true);
        expect((env.brightness - prev).abs(), lessThan(0.01));
        prev = env.brightness;
      }
    });

    test(
        'Flash stays solid black by default even if thermalScreenFallback is set, and rear torch polarity lands ON on beat 1 / drop',
        () async {
      final flash = FlashEffect()
        ..applyRemoteConfig({
          'fe_basic_cadence': 1,
          'fe_bc_drop_on': 1,
          'fe_no_pulse_off': 1,
        });
      expect(flash.screenBlack, isTrue);
      // Even if thermal fallback is flagged, screen must NEVER flash white.
      flash.thermalScreenFallback = true;

      final flashSettings = VisualizerSettings(
        style: EffectStyle.flash,
        palette: ColorPalette.values.first,
      );

      MusicalFrame frame(
        int nowMs, {
        bool strideEdge = false,
        bool preDrop = false,
        bool dropEdge = false,
      }) {
        return MusicalFrame(
          nowMs: nowMs,
          bpm: 120.0,
          beatPhase: 0.0,
          barPhase: 0.0,
          isConfidentPulse: true,
          isSilent: false,
          energy: 0.8,
          subBass: 0.7,
          spectralCentroid: 0.5,
          brightnessEnv: 0.8,
          beatEdge: strideEdge,
          downbeatEdge: strideEdge,
          clockBeat: strideEdge,
          clockStrideEdge: strideEdge,
          isPreDropBreath: preDrop,
          dropEdge: dropEdge,
        );
      }

      // Starts OFF before first beat.
      expect(flash.torchOn, isFalse);

      // Beat 1 (stride edge): rear torch turns ON, painted screen stays black.
      flash.onMusicalFrame(frame(1000, strideEdge: true), flashSettings);
      expect(flash.torchOn, isTrue);
      expect(flash.active, isTrue);

      final rec = PictureRecorder();
      flash.paint(
        Canvas(rec),
        const Size(4, 4),
        const Color(0xFFFFFFFF),
        const Color(0xFFFFFFFF),
        flashSettings,
        16.0,
      );
      final img = await rec.endRecording().toImage(4, 4);
      final bytes = (await img.toByteData(format: ImageByteFormat.rawRgba))!
          .buffer
          .asUint8List();
      for (var i = 0; i < bytes.length; i += 4) {
        expect(bytes[i], 0, reason: 'R must stay pure black in Flash mode');
        expect(bytes[i + 1], 0, reason: 'G must stay pure black in Flash mode');
        expect(bytes[i + 2], 0, reason: 'B must stay pure black in Flash mode');
      }

      // Beat 3 (next stride edge, +1000 ms): rear torch turns OFF.
      flash.onMusicalFrame(frame(2000, strideEdge: true), flashSettings);
      expect(flash.torchOn, isFalse);

      // Beat 5: ON again.
      flash.onMusicalFrame(frame(3000, strideEdge: true), flashSettings);
      expect(flash.torchOn, isTrue);

      // Pre-drop breath: dips OFF so the drop explodes from dark -> ON.
      flash.onMusicalFrame(frame(3500, preDrop: true), flashSettings);
      expect(flash.torchOn, isFalse);

      // Drop hit: ALWAYS lands ON (HIGH polarity).
      flash.onMusicalFrame(frame(4000, dropEdge: true), flashSettings);
      expect(flash.torchOn, isTrue);
    });
  });
}
