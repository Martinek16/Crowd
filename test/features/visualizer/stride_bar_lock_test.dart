// test/features/visualizer/stride_bar_lock_test.dart — issue-126: fe_stride_bar_lock & pe_stride_bar_lock.
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/flash_stride.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

MusicalFrame _frame(
  int nowMs, {
  required double bpm,
  bool beat = true,
  bool downbeat = false,
  bool drop = false,
}) =>
    MusicalFrame(
      nowMs: nowMs,
      isSilent: false,
      isConfidentPulse: true,
      beatEdge: beat,
      downbeatEdge: downbeat,
      dropEdge: drop,
      bpm: bpm,
      barPhase: 0,
      energy: 0.75,
      subBass: 0.4,
      spectralCentroid: 0.5,
      brightnessEnv: 0.8,
    );

void main() {
  group('FlashStride fe_stride_bar_lock', () {
    test('off by default: bit-identical to legacy stride', () {
      final a = FlashStride()..applyRemoteConfig({'fe_tempo_stride': 1});
      final b = FlashStride()
        ..applyRemoteConfig({'fe_tempo_stride': 1, 'fe_stride_bar_lock': 0});
      final bpms = [128.0, 128.0, 168.0, 128.0, 151.0, 149.0, 128.0, 128.0];
      for (var i = 0; i < bpms.length; i++) {
        final down = i % 4 == 0;
        expect(
          a.onBeat(bpm: bpms[i], downbeat: down, drop: false, nowMs: i * 450),
          b.onBeat(bpm: bpms[i], downbeat: down, drop: false, nowMs: i * 450),
        );
      }
      expect(a.barLock, isFalse);
    });

    test('bar-locked stride prevents 3- and 5-beat gaps on mid-bar tempo jumps',
        () {
      final legacy = FlashStride()..applyRemoteConfig({'fe_tempo_stride': 1});
      final locked = FlashStride()
        ..applyRemoteConfig({
          'fe_tempo_stride': 1,
          'fe_stride_bar_lock': 1,
          'fe_stride_hold_ms': 4000,
        });

      // 32 beats at 128 BPM with brief 1-2 beat jumps to 168 BPM mid-bar.
      final legacyToggleBeats = <int>[];
      final lockedToggleBeats = <int>[];
      bool? prevL;
      bool? prevK;
      for (var i = 0; i < 32; i++) {
        final jump = (i == 6 || i == 7 || i == 18 || i == 19);
        final bpm = jump ? 168.0 : 128.0;
        final down = i % 4 == 0;
        final l = legacy.onBeat(
            bpm: bpm, downbeat: down, drop: false, nowMs: i * 468);
        final k = locked.onBeat(
            bpm: bpm, downbeat: down, drop: false, nowMs: i * 468);
        if (prevL != null && l != prevL) legacyToggleBeats.add(i);
        if (prevK != null && k != prevK) lockedToggleBeats.add(i);
        prevL = l;
        prevK = k;
      }

      // Legacy produces odd/uneven beat gaps (e.g. 3 beats); bar-locked keeps
      // exact 2-beat gaps starting at beat 2 (downbeats 0, 4, 8... stay ON).
      expect(lockedToggleBeats.first, 2);
      final lockedGaps = [
        for (var j = 1; j < lockedToggleBeats.length; j++)
          lockedToggleBeats[j] - lockedToggleBeats[j - 1],
      ];
      expect(lockedGaps, everyElement(equals(2)));
      final legacyGaps = [
        for (var j = 1; j < legacyToggleBeats.length; j++)
          legacyToggleBeats[j] - legacyToggleBeats[j - 1],
      ];
      expect(legacyGaps.any((g) => g != 2), isTrue);
    });

    test('150 BPM wobble stays locked via 4% hysteresis', () {
      final s = FlashStride()
        ..applyRemoteConfig({
          'fe_tempo_stride': 1,
          'fe_stride_bar_lock': 1,
          'fe_stride_hold_ms': 1000,
        });
      for (var i = 0; i < 24; i++) {
        final bpm = i.isEven ? 149.0 : 151.0;
        s.onBeat(bpm: bpm, downbeat: i % 4 == 0, drop: false, nowMs: i * 400);
      }
      expect(s.activeStride, 2);
    });

    test('real tempo change to 170 BPM switches only at downbeat after hold',
        () {
      final s = FlashStride()
        ..applyRemoteConfig({
          'fe_tempo_stride': 1,
          'fe_stride_bar_lock': 1,
          'fe_stride_hold_ms': 2000,
        });
      // Bar 0-1 at 128 BPM -> stride 2.
      for (var i = 0; i < 8; i++) {
        s.onBeat(bpm: 128, downbeat: i % 4 == 0, drop: false, nowMs: i * 468);
      }
      expect(s.activeStride, 2);
      // Tempo jumps to 170 BPM mid-bar (i=8..15, ~353 ms/beat -> 2000 ms at i=14, next downbeat i=16).
      for (var i = 8; i < 16; i++) {
        s.onBeat(bpm: 170, downbeat: i % 4 == 0, drop: false, nowMs: 3744 + (i - 8) * 353);
      }
      expect(s.activeStride, 2); // still 2 until downbeat after hold
      s.onBeat(bpm: 170, downbeat: true, drop: false, nowMs: 3744 + 8 * 353);
      expect(s.activeStride, 4);
    });

    test('reset and NaN/clamps behave safely', () {
      final s = FlashStride()
        ..applyRemoteConfig({
          'fe_tempo_stride': 1,
          'fe_stride_bar_lock': 1,
          'fe_stride_hold_ms': 999999,
        });
      expect(s.holdMs, 20000);
      s.applyRemoteConfig({'fe_stride_bar_lock': double.nan, 'fe_stride_hold_ms': -50});
      expect(s.barLock, isTrue);
      expect(s.holdMs, 0);
      s.onBeat(bpm: 128, downbeat: true, drop: false, nowMs: 1000);
      expect(s.activeStride, 2);
      s.reset();
      expect(s.activeStride, 0);
    });

    test('4->2 downbeat step-down toggles cleanly without 5+ beat hold', () {
      final s = FlashStride()
        ..applyRemoteConfig({
          'fe_tempo_stride': 1,
          'fe_stride_bar_lock': 1,
          'fe_stride_hold_ms': 1000,
        });
      // Bar 0 at 170 BPM -> stride 4, beats 0..3 all ON.
      final states = <bool>[];
      for (var i = 0; i < 4; i++) {
        states.add(
          s.onBeat(bpm: 170, downbeat: i == 0, drop: false, nowMs: i * 353),
        );
      }
      expect(states, [true, true, true, true]);
      expect(s.activeStride, 4);

      // Bar 1 (beats 4..7) drops to 128 BPM (4 beats = 1872 ms > 1000 ms hold).
      // Bar 1 stays at stride 4 (all OFF); bar 2 downbeat (beat 8) switches to stride 2.
      for (var i = 4; i < 8; i++) {
        states.add(
          s.onBeat(
              bpm: 128, downbeat: i == 4, drop: false, nowMs: 1412 + (i - 4) * 468),
        );
      }
      expect(states.sublist(4, 8), [false, false, false, false]);
      expect(s.activeStride, 4);

      // Bar 2 (beats 8..11): downbeat switches to stride 2 -> ON, ON, OFF, OFF.
      for (var i = 8; i < 12; i++) {
        states.add(
          s.onBeat(
              bpm: 128, downbeat: i == 8, drop: false, nowMs: 3284 + (i - 8) * 468),
        );
      }
      expect(s.activeStride, 2);
      expect(states.sublist(8, 12), [true, true, false, false]);

      // Immediate 4->2 switch on beat 4 downbeat transitions to OFF (no 6-beat ON).
      final s2 = FlashStride()
        ..applyRemoteConfig({
          'fe_tempo_stride': 1,
          'fe_stride_bar_lock': 1,
          'fe_stride_hold_ms': 0,
        });
      final states2 = <bool>[];
      for (var i = 0; i < 4; i++) {
        states2.add(
          s2.onBeat(bpm: 170, downbeat: i == 0, drop: false, nowMs: i * 353),
        );
      }
      expect(states2, [true, true, true, true]);
      for (var i = 4; i < 8; i++) {
        states2.add(
          s2.onBeat(
              bpm: 128, downbeat: i == 4, drop: false, nowMs: 1412 + (i - 4) * 468),
        );
      }
      expect(s2.activeStride, 2);
      expect(states2.sublist(4, 8), [false, false, true, true]);
    });
  });

  group('PulseEffectV2 pe_stride_bar_lock', () {
    test('140 BPM wobble stays at stride 1 and switches only at downbeat after hold',
        () {
      final pulse = PulseEffectV2()
        ..applyRemoteConfig({
          'pe_sharp': 1,
          'pe_stride_bar_lock': 1,
          'pe_stride_hold_ms': 2000,
        });
      final settings = VisualizerSettings(
        palette: ColorPalette.nature,
        style: EffectStyle.pulse,
      );
      var events = 0;
      pulse.onVisualEvent = (_, _) => events++;

      // Bar 0 at 139 BPM -> stride 1 (4 events).
      for (var i = 0; i < 4; i++) {
        pulse.onMusicalFrame(
          _frame(1000 + i * 430, bpm: i.isEven ? 139.0 : 141.0, downbeat: i == 0),
          settings,
        );
      }
      expect(events, 4);

      // Jump to 148 BPM (>145.6 hysteresis threshold, 405 ms > 400 ms min gap)
      // for 4 beats (1620 ms < 2000 ms hold) -> stays stride 1.
      for (var i = 0; i < 4; i++) {
        pulse.onMusicalFrame(
          _frame(2720 + i * 405, bpm: 148.0, downbeat: i == 0),
          settings,
        );
      }
      expect(events, 8);

      // After hold expires (>2000 ms since 2720) and on next downbeat -> switches to stride 2.
      final before = events;
      for (var i = 0; i < 4; i++) {
        pulse.onMusicalFrame(
          _frame(4800 + i * 405, bpm: 148.0, downbeat: i == 0),
          settings,
        );
      }
      expect(events - before, 2);
    });

    test('off by default: bit-identical to legacy sharp stride', () {
      final a = PulseEffectV2()..applyRemoteConfig({'pe_sharp': 1});
      final b = PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_stride_bar_lock': 0});
      final settings = VisualizerSettings(
        palette: ColorPalette.nature,
        style: EffectStyle.pulse,
      );
      var evA = 0;
      var evB = 0;
      a.onVisualEvent = (_, _) => evA++;
      b.onVisualEvent = (_, _) => evB++;
      for (var i = 0; i < 12; i++) {
        final f = _frame(1000 + i * 430,
            bpm: i.isEven ? 138.0 : 145.0, downbeat: i % 4 == 0);
        a.onMusicalFrame(f, settings);
        b.onMusicalFrame(f, settings);
      }
      expect(evA, evB);
      expect(evA, greaterThan(0));
    });

    test('NaN/negative clamps, reset(), drop burst, and 400 ms floor preserved',
        () {
      final pulse = PulseEffectV2()
        ..applyRemoteConfig({
          'pe_sharp': 1,
          'pe_stride_bar_lock': double.nan,
          'pe_stride_hold_ms': -500,
        });
      final settings = VisualizerSettings(
        palette: ColorPalette.nature,
        style: EffectStyle.pulse,
      );
      pulse.applyRemoteConfig({
        'pe_sharp': 1,
        'pe_stride_bar_lock': 1,
        'pe_stride_hold_ms': 999999,
      });

      var events = 0;
      pulse.onVisualEvent = (_, _) => events++;

      // Lock into stride 2 at 160 BPM (410 ms spacing > 400 ms floor).
      for (var i = 0; i < 4; i++) {
        pulse.onMusicalFrame(
          _frame(1000 + i * 410, bpm: 160.0, downbeat: i == 0),
          settings,
        );
      }
      expect(events, 2);

      // Photosensitivity floor: two beats 200 ms apart (< 400 ms) must not both spawn.
      final beforeFloor = events;
      pulse.onMusicalFrame(
        _frame(4000, bpm: 120.0, downbeat: true),
        settings,
      );
      pulse.onMusicalFrame(
        _frame(4200, bpm: 120.0, downbeat: false),
        settings,
      );
      expect(events - beforeFloor, 1);

      // reset() clears locked stride 2 so 120 BPM immediately starts at stride 1.
      pulse.reset();
      events = 0;
      for (var i = 0; i < 4; i++) {
        pulse.onMusicalFrame(
          _frame(10000 + i * 500, bpm: 120.0, downbeat: i == 0),
          settings,
        );
      }
      expect(events, 4);

      // Drop burst overrides stride 2 so even at 160 BPM a drop fires immediately.
      pulse.reset();
      events = 0;
      pulse.onMusicalFrame(
        _frame(20000, bpm: 160.0, downbeat: true),
        settings,
      );
      pulse.onMusicalFrame(
        _frame(20450, bpm: 160.0, downbeat: false, drop: true),
        settings,
      );
      expect(events, 2);
    });
  });
}
