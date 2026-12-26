import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:crowd/features/visualizer/visual_safety_seam.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';

/// issue-175: Basic, Pulse, Flow and Flash count the beats of ONE clock.
AnalyzedAudio master(int t, double bpm,
    {bool locked = true, bool hold = false, int barOff = 0, bool sure = true}) {
  final beatMs = 60000.0 / bpm;
  final at = t / beatMs;
  int shown(double lead) => (at + lead / beatMs).floor();
  return AnalyzedAudio(
    raw: AudioFeatures(
        env: 0.5,
        onset: 0.1,
        bands: const [0.1, 0.1, 0.1, 0.1, 0.1, 0.1],
        rms: 0.05,
        peak: 0.1,
        timestamp: t),
    normalizedEnv: 0.5,
    normalizedOnset: 0,
    normalizedRms: 0.5,
    bpm: bpm,
    bpmConfidence: locked ? 0.85 : 0.2,
    beatPhase: at % 1.0,
    flywheelPhase: at % 1.0,
    isBeat: false,
    msToNextBeat: (1 - at % 1.0) * beatMs,
    spectralCentroid: 0.5,
    energyLevel: 0.6,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: locked ? BeatConfidence.locked : BeatConfidence.searching,
    beatInBar: (at.floor() + barOff) % 4,
    beatsPerBar: 4,
    smcActive: true,
    smcLocked: locked,
    smcHold: hold,
    smcBarSure: sure,
    smcScreenBeat: shown(62),
    smcTorchBeat: shown(117),
    smcScreenLeadMs: 62,
    smcTorchLeadMs: 117,
  );
}

List<int> run(double bpm,
    {bool basic = true,
    bool torch = false,
    bool changes = true,
    int until = 20000,
    AnalyzedAudio Function(int t)? at}) {
  final c = ShowClock()..applyRemoteConfig({'shc_enabled': 1});
  c.barCadence.preferStride2 = true;
  c.forTorch = torch;
  final out = <int>[];
  for (var t = 1000; t < until; t += 10) {
    final a = at?.call(t) ?? master(t, bpm);
    c.startFrame(a, t);
    if (basic) {
      final e = c.tickBasic(
          a: a, nowMs: t, inScope: a.smcLocked, pllOk: true, leadMs: 90, calm: false);
      if (changes ? e : c.beatThisFrame) out.add(t);
    } else {
      c.tickStandalone(nowMs: t, a: a, silent: false, leadMs: 90);
      if (changes ? c.strideEdgeThisFrame : c.beatThisFrame) out.add(t);
    }
  }
  return out;
}

void main() {
  test('every effect changes on the same beats, with the one lead', () {
    final basic = run(120);
    expect(run(120, basic: false), basic);
    expect(basic.length, greaterThan(15));
    for (final t in basic) {
      // 62 ms before the heard beat, not 62 + 90.
      expect((t + 62) % 500, lessThan(12));
    }
    // Every second beat; at most one step moves it onto the bar.
    final gaps = [
      for (var i = 1; i < basic.length; i++) basic[i] - basic[i - 1],
    ];
    expect(gaps.where((g) => (g - 1000).abs() > 12).length,
        lessThanOrEqualTo(1));
  });

  test('the torch goes on its own switch-on time earlier, same beats', () {
    final screen = run(120), torch = run(120, torch: true);
    expect((torch.length - screen.length).abs(), lessThanOrEqualTo(1));
    for (final t in torch.skip(1)) {
      expect(screen.any((s) => (s - t - 55).abs() <= 12), isTrue);
    }
  });

  test('changes sit on the first beat of the bar once it is certain', () {
    final e = run(120,
        at: (t) => master(t, 120, barOff: 1, sure: t > 6000), until: 24000);
    final odd = [
      for (var i = 1; i < e.length; i++)
        if ((e[i] - e[i - 1] - 1000).abs() > 15) e[i],
    ];
    expect(odd.length, lessThanOrEqualTo(1));
    // Upcoming beat (1 past the last heard one) + offset is even in the bar.
    expect((((e.last + 62) / 500).round() + 1) % 2, 0);
  });

  test('Basic does not stop in music of one even loudness', () {
    final cfg = {
      ...(jsonDecode(File('assets/dsp_config_default.json').readAsStringSync())
              as Map)
          .cast<String, dynamic>(),
      'bl_heard': 0, // these frames carry no onsets
    };
    final swap = SwapEffect()..applyRemoteConfig(cfg);
    final settings = VisualizerSettings(
        palette: ColorPalette.values.first, style: EffectStyle.basic);
    var now = 0;
    final at = <int>[];
    swap.onSwapPath = (p) {
      if (p == 'bl') at.add(now);
    };
    for (now = 1000; now < 30000; now += 20) {
      swap.onAnalyzedAudio(master(now, 120), now, settings);
    }
    expect(at.length, greaterThan(20));
    for (var i = 1; i < at.length; i++) {
      expect(at[i] - at[i - 1], inInclusiveRange(900, 2100));
    }
  });

  test('fast music never changes on every beat', () {
    final e = run(176, until: 15000);
    for (var i = 1; i < e.length; i++) {
      expect(e[i] - e[i - 1], greaterThan(600));
    }
  });

  test('the host tells its guests the heard beat, not the led one', () {
    for (final torch in [false, true]) {
      final c = ShowClock()..applyRemoteConfig({'shc_enabled': 1});
      c.forTorch = torch;
      for (var t = 1000; t < 9000; t += 10) {
        final a = master(t, 120);
        c.startFrame(a, t);
        c.tickStandalone(nowMs: t, a: a, silent: false, leadMs: 90);
        if (t < 3000) continue;
        final f = c.syncFields(tickAudioMs: t, tickWallMs: 70000 + t, wallNowMs: 70005 + t)!;
        final off = (t + 5 + f.msToNext) % 500;
        expect(off < 12 || off > 488, isTrue, reason: 'torch $torch at $t: $off');
      }
    }
  });

  test('no beat, no change: the hold is the clock\'s', () {
    final c = ShowClock();
    final a = master(1000, 120, locked: false, hold: true);
    c.startFrame(a, 1000);
    expect(c.masterHolding, isTrue);
    expect(c.startHolding, isTrue);
    expect(c.masterHasBeat, isFalse);
    final e = run(120, at: (t) => master(t, 120, locked: false, hold: true));
    expect(e, isEmpty);
  });

  group('at least 360 ms between flashes under the master clock', () {
    test('the config cannot take it away', () {
      final l = FlashLimiter()
        ..applyRemoteConfig({
          'smc_enabled': 1,
          'fl_min_cycle_gap_ms': 0,
          'fl_enabled': 0,
          'fl_max_per_s': 99,
        });
      expect(l.minOppositeCycleGapMs, 360);
      l.applyRemoteConfig({'fl_min_cycle_gap_ms': 500});
      expect(l.minOppositeCycleGapMs, 500);
    });

    test('off: as before', () {
      final l = FlashLimiter()
        ..applyRemoteConfig({'smc_enabled': 0, 'fl_min_cycle_gap_ms': 0});
      expect(l.minOppositeCycleGapMs, 0);
      expect(l.strictGapMs, 0);
    });

    test('a colour asked for every 100 ms', () {
      final s = VisualSafetySeam()..applyRemoteConfig({'smc_enabled': 1});
      const dark = Color(0xFF101010), light = Color(0xFFF0F0F0);
      var last = dark;
      final at = <int>[];
      for (var t = 0; t < 10000; t += 10) {
        final c = s.admitScreenColor((t ~/ 100).isEven ? dark : light, t);
        if (c != last) at.add(t);
        last = c;
      }
      for (var i = 1; i < at.length; i++) {
        expect(at[i] - at[i - 1], greaterThanOrEqualTo(360));
      }
      expect(at.length, greaterThan(10));
    });

    test('audio frames on the wall clock, painting on the session clock: one '
        'gap, and nothing freezes', () {
      const wall = 1766500000000;
      var paint = 0;
      final seam = VisualSafetySeam()..applyRemoteConfig({'smc_enabled': 1});
      final flow = BarsEffect(safetySeam: seam, safetyClockMs: () => paint);
      final settings = VisualizerSettings(
          palette: ColorPalette.nature, style: EffectStyle.flow);
      final at = <int>[];
      for (paint = 0; paint < 10000; paint += 20) {
        final before = seam.lastGlowMs;
        flow.onMusicalFrame(
            MusicalFrame(
              nowMs: wall + paint,
              isSilent: false,
              isConfidentPulse: true,
              beatEdge: paint % 400 == 0,
              downbeatEdge: false,
              dropEdge: paint % 1000 == 500,
              bpm: 150,
              barPhase: 0,
              energy: 0.7,
              subBass: 0.3,
              spectralCentroid: 0.5,
              brightnessEnv: 0.8,
              clockLeading: true,
            ),
            settings);
        if (seam.lastGlowMs != before) at.add(paint);
      }
      expect(at.length, greaterThan(8));
      expect(seam.lastGlowMs, lessThan(10000), reason: 'on the paint clock');
      // The next effect on the same seam still changes.
      const black = Color(0xFF000000), white = Color(0xFFFFFFFF);
      seam.admitScreenColor(black, paint);
      var changes = 0, now = black;
      for (var i = 0; i < 20; i++) {
        paint += 500;
        final want = now == black ? white : black;
        if (seam.admitScreenColor(want, paint) == want) {
          changes++;
          now = want;
        }
      }
      expect(changes, greaterThanOrEqualTo(19));
    });

    test('360 ms between ALL kinds of flash, and off as before', () {
      List<int> flashes(bool master) {
        final s = VisualSafetySeam();
        if (master) s.applyRemoteConfig({'smc_enabled': 1});
        s.admitScreenColor(const Color(0xFF000000), 0);
        s.admitAmbientWash(const Color(0xFF000000), 0);
        final at = <int>[];
        var lit = false;
        for (var t = 1000; t < 9000; t += 20) {
          final before = at.length;
          if (s.admitBeatGlow(t)) at.add(t);
          if (at.length == before &&
              s.admitOverlaySurge(
                  baseColor: const Color(0xFF000000),
                  peakColor: const Color(0xFFFFFFFF),
                  coverageAlpha: 1,
                  nowMs: t)) {
            at.add(t);
          }
          final want =
              lit ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
          if (at.length == before && s.admitAmbientWash(want, t) == want) {
            lit = !lit;
            at.add(t);
          }
          if (at.length == before && s.chargeBrightnessStep(t)) at.add(t);
        }
        return at;
      }

      final on = flashes(true);
      expect(on.length, greaterThan(15));
      for (var i = 1; i < on.length; i++) {
        expect(on[i] - on[i - 1], greaterThanOrEqualTo(360));
      }
      final s = VisualSafetySeam();
      expect([for (var t = 0; t < 200; t += 20) s.admitBeatGlow(t)],
          everyElement(isTrue));
    });

    test('flashes booked on the wall clock before the flag came do not block', () {
      final s = VisualSafetySeam();
      const black = Color(0xFF000000), white = Color(0xFFFFFFFF);
      const wall = 1790000000000;
      s.admitScreenColor(black, 0);
      for (var i = 0; i < 3; i++) {
        s.admitOverlaySurge(
            baseColor: black,
            peakColor: white,
            coverageAlpha: 1,
            nowMs: wall + i * 400);
      }
      s.applyRemoteConfig({'smc_enabled': 1});
      final at = <int>[];
      for (var t = 5000; t < 9000; t += 20) {
        final want = s.currentScreenColor == black ? white : black;
        if (s.admitScreenColor(want, t) == want) at.add(t);
      }
      // Nothing at once (the old ones count as just now), then as usual.
      expect(at.first, inInclusiveRange(5360, 6000));
      expect(at.length, greaterThanOrEqualTo(8));
    });

    test('torch and Flow glow', () {
      final s = VisualSafetySeam()
        ..applyRemoteConfig({'smc_enabled': 1, 'fe_min_toggle_gap_ms': 0});
      expect(s.admitTorchToggle(0, minGapMs: 0), isTrue);
      expect(s.admitTorchToggle(350, minGapMs: 0), isFalse);
      expect(s.admitTorchToggle(360, minGapMs: 0), isTrue);
      // 200 BPM: every second beat glows.
      final glow = [
        for (var t = 0; t < 6000; t += 300)
          if (s.admitBeatGlow(t)) t,
      ];
      expect(glow, [for (var t = 0; t < 6000; t += 600) t]);
    });
  });

  test("the screen's hit rise takes one of the three places in a second", () {
    final s = VisualSafetySeam();
    expect(s.chargeGlide(1000), isTrue);
    var passed = 0;
    for (final t in [1000, 1360, 1720]) {
      if (s.admitOverlaySurge(
          baseColor: const Color(0xFF000000),
          peakColor: const Color(0xFFFFFFFF),
          coverageAlpha: 1,
          nowMs: t)) {
        passed++;
      }
    }
    expect(passed, 2);
    expect(s.chargeGlide(1800), isFalse, reason: 'one place left is not enough');
    expect(s.chargeGlide(2900), isTrue);
  });

  test('show 35552e63 at 51:34: a hit rise among colour changes', () {
    final s = VisualSafetySeam()..applyRemoteConfig({'smc_enabled': 1});
    const a = Color(0xFF14D880), b = Color(0xFFA61C62);
    // The show's colour changes (ms after 51:00) and its two hits.
    const swaps = [
      32302, 32762, 33191, 33609, 34048, 34476, 34905, 35334, 35781, 36222 //
    ];
    const hits = [33170, 34240];
    var want = s.admitScreenColor(a, 30000), shown = want;
    var i = 0, rises = 0;
    final seen = <int>[];
    for (var t = 32000; t < 36800; t += 16) {
      while (i < swaps.length && swaps[i] <= t) {
        want = i.isEven ? b : a;
        i++;
      }
      for (final h in hits) {
        if (t <= h && h < t + 16 && s.chargeGlide(t)) {
          seen.add(t);
          rises++;
        }
      }
      final out = s.admitScreenColor(want, t);
      if (out != shown) {
        shown = out;
        seen.add(t);
        expect(t - swaps[i - 1], lessThan(32), reason: 'colour held at $t');
      }
    }
    for (var j = 3; j < seen.length; j++) {
      expect(seen[j] - seen[j - 3], greaterThanOrEqualTo(1000));
    }
    expect(rises, 0, reason: 'a change on every beat leaves no room');
  });

  test('show 7726a69d at 4:34: three rings and a hit rise are never four', () {
    final s = VisualSafetySeam()..applyRemoteConfig({'smc_enabled': 1});
    // The show's rings (ms after 4:30) and the rise it had between them.
    expect(s.chargeRing(3411), isTrue);
    expect(s.chargeRing(3880), isTrue);
    expect(s.chargeGlide(3950), isFalse, reason: 'no place for the next ring');
    expect(s.chargeRing(4330), isTrue, reason: 'the ring keeps its beat');
    expect(s.chargeRing(4400), isFalse, reason: 'never a fourth');
    expect(s.chargeRing(4782), isTrue);
  });

  test('with slower rings the hit rise still comes and costs no ring', () {
    final s = VisualSafetySeam()..applyRemoteConfig({'smc_enabled': 1});
    var rises = 0;
    for (var t = 0; t < 20000; t += 600) {
      expect(s.chargeRing(t), isTrue, reason: '$t');
      if (s.chargeGlide(t + 450)) rises++;
    }
    expect(rises, greaterThan(10));
  });

  test('without the master clock a ring books nothing', () {
    final s = VisualSafetySeam();
    for (var i = 0; i < 6; i++) {
      expect(s.chargeRing(1000), isTrue);
    }
  });
}
