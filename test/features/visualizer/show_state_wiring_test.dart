// issue-148: the shared show state reaches the effects. Without it (null) they
// behave as before.
import 'dart:math';
import 'dart:ui';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/audio/speech_calm_gate.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

const _hold = ShowState(
  mode: ShowMode.quietBeforeDrop,
  sure: 1,
  level: 0.5,
  sinceMs: 0,
);
const _hit = ShowState(
  mode: ShowMode.normal,
  sure: 1,
  level: 0.6,
  sinceMs: 0,
  hit: true,
);

ShowState _normal(double level) =>
    ShowState(mode: ShowMode.normal, sure: 1, level: level, sinceMs: 0);

MusicalFrame _f(
  int t, {
  int idx = 0,
  double bpm = 128,
  bool beat = false,
  bool drop = false,
  ShowState? show,
}) => MusicalFrame(
  nowMs: t,
  isSilent: false,
  isConfidentPulse: true,
  beatEdge: beat,
  downbeatEdge: false,
  dropEdge: drop,
  bpm: bpm,
  barPhase: 0,
  energy: 0.7,
  subBass: 0.3,
  spectralCentroid: 0.5,
  brightnessEnv: 0.8,
  beatIdx: idx,
  clockBeat: beat,
  clockStrideEdge: beat && idx.isEven,
  clockLeading: true,
  show: show,
);

final _flash = VisualizerSettings(
  palette: ColorPalette.nature,
  style: EffectStyle.flash,
);
final _pulse = VisualizerSettings(
  palette: ColorPalette.nature,
  style: EffectStyle.pulse,
);

/// Runs Pulse clean rings through changing tempos and re-phased beats; returns the smallest gap
/// between neighbouring rings seen on any frame.
(double, int) _rings(ShowState? Function(int beat) show) {
  final fx = PulseEffectV2()
    ..applyRemoteConfig({
      'pe_sharp': 1,
      'pe_clean_rings': 1,
      'pe_cr_smooth': 1,
    });
  var minGap = 1.0;
  var most = 0;
  var t = 10000.0;
  var rng = Random(7);
  var bpm = 120.0;
  for (var i = 0; i < 300; i++) {
    if (i % 12 == 0) bpm = 75 + rng.nextInt(100).toDouble();
    final beatMs = 60000 / bpm;
    for (var at = 0.0; at < beatMs; at += 16) {
      fx.onMusicalFrame(
        // Every 17th beat the clock re-phases: one extra beat soon after.
        _f(
          (t + at).round(),
          idx: i,
          bpm: bpm,
          beat: at == 0 || (i % 17 == 5 && at == 96),
          show: show(i),
        ),
        _pulse,
      );
      final rec = PictureRecorder();
      fx.paint(
        Canvas(rec),
        const Size(400, 800),
        const Color(0xFF000000),
        const Color(0xFFFFFFFF),
        _pulse,
        16,
      );
      rec.endRecording().dispose();
      final e = fx.debugCleanRingEdges; // oldest first
      most = max(most, e.length);
      for (var k = 1; k < e.length; k++) {
        minGap = min(minGap, e[k - 1].$1 - e[k].$2);
      }
    }
    t += beatMs;
  }
  return (minGap, most);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Basic holds before a drop, whatever the path', () {
    final fx = SwapEffect()..showState = _hold;
    for (final path in ['bl', 'wd', 'txm', 'blh', 'uc']) {
      expect(fx.debugCalmBlocks(20000, path), isTrue, reason: path);
    }
    fx.showState = null;
    expect(fx.debugCalmBlocks(20000, 'bl'), isFalse);
  });

  test('Basic rests on the second colour and lands the hit on the first', () {
    final fx = SwapEffect();
    final analyzer = AudioAnalyzer();
    var t = 10000;
    void frame(ShowState show, double rms) {
      t += 500;
      fx.showState = show;
      fx.onAnalyzedAudio(
        analyzer.analyze(
          AudioFeatures.fromMap({
            'type': 'features',
            't': t,
            'rms': rms,
            'bands': [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
          }),
        ),
        t,
        _pulse,
      );
    }

    frame(_normal(0.7), 0.3);
    if (!fx.isShowingA) return fail('expected to start on the first colour');
    frame(_hold, 0.001);
    expect(fx.isShowingA, isFalse);
    frame(_hold, 0.001);
    expect(fx.isShowingA, isFalse);
    frame(_hit, 0.3);
    expect(fx.isShowingA, isTrue);
  });

  // The wait used to start only after calm had already taken over, so nothing
  // put the light out when a song ended.
  // Which colour Basic stopped on depends on where in the bar the song ends.
  for (final bpm in [100, 128, 170]) {
    for (final noise in [0.001, 0.004, 0.012]) {
      test('Basic and Flash end on the low side after the music stops '
          '($bpm BPM, noise $noise)', () {
        const cfg = {'fe_basic_cadence': 1};
        // Eight song ends spread over one bar.
        for (var phase = 0; phase < 8; phase++) {
          final end = 41000 + (phase * 30000 / bpm).round();
          final swap = SwapEffect()..applyRemoteConfig(cfg);
          final flash = FlashEffect()..applyRemoteConfig(cfg);
          final engine = ShowStateEngine()
            ..applyRemoteConfig({'sst_enabled': 1, 'sst_flow_enabled': 1});
          final a1 = AudioAnalyzer(), a2 = AudioAnalyzer();
          final beat = 60000 / bpm;
          final rng = Random(5);
          var litLate = 0, firstLate = 0;
          for (var t = 1000; t < 80000; t += 20) {
            final music = t < end;
            final kick = music && t % beat < 60;
            final rms = music
                ? (kick ? 0.4 : 0.15) + rng.nextDouble() * 0.05
                : noise * (0.5 + rng.nextDouble() * 0.5);
            AnalyzedAudio feed(AudioAnalyzer a) => a.analyze(
              AudioFeatures.fromMap({
                'type': 'features',
                't': t,
                'rms': rms,
                'bands': [kick ? 1.0 : 0.05, kick ? 1.0 : 0.05, 0.2, 0.2, 0.2],
                'onset': kick ? 0.9 : 0.05,
                'nativeOsf': kick ? 0.9 : 0.05,
                'nativeIsBeat': music && t % beat < 20,
                'pllBpm': bpm.toDouble(),
              }),
            );
            final x = feed(a1), y = feed(a2);
            final show = engine.update(
              nowMs: t.toDouble(),
              rms: rms,
              low: kick ? 100 : (music ? 20 : 0.5),
              silent: rms < 0.004,
              breath: false,
              bpm: bpm.toDouble(),
              sureness: music ? 1 : 0,
            );
            swap.showState = show;
            swap.onAnalyzedAudio(x, t, _flash);
            flash.followBasic(y, t, _flash, show);
            if (t > 56000 && flash.torchOn) litLate++;
            if (t > 56000 && swap.isShowingA) firstLate++;
          }
          expect(litLate, 0, reason: 'torch, ends at $end');
          expect(firstLate, 0, reason: 'Basic colour, ends at $end');
        }
      });
    }
  }

  for (final steady in [0, 1]) {
    test('Flash changes with Basic and the first hit after a gap lands on the '
        'primary colour (fe_steady_pace $steady)', () {
      final swap = SwapEffect()
        ..applyRemoteConfig({'fe_basic_cadence': 1, 'fe_steady_pace': steady});
      final flash = FlashEffect()
        ..applyRemoteConfig({'fe_basic_cadence': 1, 'fe_steady_pace': steady});
      final engine = ShowStateEngine()..applyRemoteConfig({'sst_enabled': 1});
      final a1 = AudioAnalyzer(), a2 = AudioAnalyzer();
      final basicAt = <int>[], flashAt = <int>[];
      final leads = <double>[];
      flash.onVisualEvent = (path, lead) => leads.add(lead);
      var col = swap.isShowingA, torch = flash.torchOn;
      final rng = Random(3);
      for (var t = 1000; t < 180000; t += 20) {
        // 120 BPM kicks; every 40 s a 4 s gap; loudness wanders.
        final gap = t % 40000 > 36000;
        final kick = !gap && t % 500 < 60;
        final rms = gap ? 0.02 : (kick ? 0.4 : 0.15) + rng.nextDouble() * 0.05;
        AnalyzedAudio feed(AudioAnalyzer a) => a.analyze(
          AudioFeatures.fromMap({
            'type': 'features',
            't': t,
            'rms': rms,
            'bands': [kick ? 1.0 : 0.1, kick ? 1.0 : 0.1, 0.3, 0.3, 0.3, 0.3],
            'onset': kick ? 0.9 : 0.05,
            'nativeOsf': kick ? 0.9 : 0.05,
            'nativeIsBeat': kick && t % 500 < 20,
            'pllBpm': 120.0,
          }),
        );
        final x = feed(a1), y = feed(a2);
        final show = engine.update(
          nowMs: t.toDouble(),
          rms: rms,
          low: kick ? 100 : (gap ? 1 : 20),
          silent: false,
          breath: false,
          bpm: 120,
        );
        swap.showState = show;
        swap.onAnalyzedAudio(x, t, _flash);
        flash.followBasic(y, t, _flash, show);
        if (swap.isShowingA != col) basicAt.add(t);
        if (flash.torchOn != torch) flashAt.add(t);
        col = swap.isShowingA;
        torch = flash.torchOn;
        // The first hit after each gap.
        if (t > 40000 && t % 40000 == 100) {
          expect(swap.isShowingA, isTrue, reason: 'hit at $t');
        }
        expect(flash.torchOn, swap.isShowingA, reason: 'at $t');
      }
      expect(basicAt.length, greaterThan(100));
      // Basic's very first swap goes to the second colour: the light is already
      // off then.
      expect(flashAt, basicAt.skip(1));
      // The light reports the beat it was fired early for, as Basic does.
      expect(leads.where((l) => l > 0), isNotEmpty);
    });
  }

  test('Pulse: rings never come closer than the fixed gap', () {
    for (final level in [0.0, 0.7, 1.0]) {
      final (gap, most) = _rings((_) => _normal(level));
      expect(most, greaterThan(1), reason: 'level $level');
      expect(
        gap,
        greaterThanOrEqualTo(PulseEffectV2.cleanMinGapFrac - 1e-6),
        reason: 'level $level',
      );
    }
  });

  test(
    'Pulse: without the state nothing keeps that gap (the guard is real)',
    () {
      final (gap, _) = _rings((_) => null);
      expect(gap, lessThan(PulseEffectV2.cleanMinGapFrac));
    },
  );

  test('Pulse: fewer rings before a drop, but never an empty screen', () {
    final (_, usual) = _rings((_) => _normal(0.7));
    final (_, held) = _rings((_) => _hold);
    expect(held, greaterThan(0));
    expect(held, lessThan(usual));
  });

  test('Flash says how long the torch gap held a change, and which were lost',
      () {
    const over = ShowState(
        mode: ShowMode.calm, sure: 1, level: 0.5, sinceMs: 0, over: true);
    // A hit puts the light on at 11000; the music ends 100 ms later, inside
    // the torch gap, until [overUntil].
    (List<int>, List<int>) waits(int overUntil) {
      final flash = FlashEffect();
      final analyzer = AudioAnalyzer();
      final waited = <int>[], lost = <int>[];
      flash
        ..onVisualEvent = ((_, _) => waited.add(flash.lastToggleWaitMs))
        ..onToggleLost = lost.add;
      for (var t = 10000; t < 11500; t += 20) {
        final a = analyzer.analyze(AudioFeatures.fromMap({
          'type': 'features',
          't': t,
          'rms': 0.2,
          'bands': [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
        }));
        flash.followBasic(
            a,
            t,
            _flash,
            t < 11000
                ? _hold
                : t == 11000
                ? _hit
                : t >= 11100 && t < overUntil
                ? over
                : _normal(0.7));
      }
      return (waited, lost);
    }

    final (held, none) = waits(12000);
    expect(held.sublist(held.length - 2), [0, 240]);
    expect(none, isEmpty);
    final (_, lost) = waits(11200);
    expect(lost, [100]);
  });

  group('no pulse: the brightness carries, not the rescue', () {
    /// When the light changed in 60 s of steady sound. [noPulse] by time.
    List<int> changes(bool Function(int t) noPulse,
        {bool torch = false, bool rest = true}) {
      final cfg = {'se_wd_respect_hold': rest ? 1 : 0};
      final swap = SwapEffect()..applyRemoteConfig(cfg);
      final flash = FlashEffect()..applyRemoteConfig(cfg);
      final analyzer = AudioAnalyzer();
      final at = <int>[];
      var last = false;
      for (var t = 10000; t < 70000; t += 20) {
        final show = ShowState(
          mode: ShowMode.normal,
          sure: 1,
          level: 0.7,
          sinceMs: 0,
          noPulse: noPulse(t),
        );
        final a = analyzer.analyze(AudioFeatures.fromMap({
          'type': 'features',
          't': t,
          'rms': 0.1,
          'bands': [0.2, 0.2, 0.2, 0.2, 0.2, 0.2],
        }));
        if (torch) {
          flash.followBasic(a, t, _flash, show);
        } else {
          swap.showState = show;
          swap.onAnalyzedAudio(a, t, _pulse);
        }
        final now = torch ? flash.torchOn : swap.isShowingA;
        if (t > 10000 && now != last) at.add(t);
        last = now;
      }
      return at;
    }

    test('Basic rests, the torch keeps its rescue', () {
      final usual = changes((_) => false);
      expect(usual.length, greaterThan(5));
      expect(changes((_) => true).length, lessThanOrEqualTo(1));
      expect(changes((_) => true, rest: false), usual, reason: 'the way back');
      final torch = changes((_) => false, torch: true);
      expect(torch.length, greaterThan(5));
      expect(changes((_) => true, torch: true), torch);
    });

    test('short doubts do not switch the net off', () {
      // QA 2026-12-25: 0.9 s of weak confidence every 4.5 s stopped every
      // change, and the breath is too short to be seen.
      int longest(List<int> at) => [
            for (var i = 1; i < at.length; i++) at[i] - at[i - 1],
          ].reduce(max);
      final usual = longest(changes((_) => false));
      for (final (doubt, every) in [(200, 4500), (700, 5000), (1700, 6000)]) {
        final at = changes((t) => t % every < doubt);
        expect(longest(at), lessThanOrEqualTo(usual + 3 * doubt),
            reason: '$doubt of $every');
        expect(at.length, greaterThanOrEqualTo(4), reason: '$doubt of $every');
      }
    });

    test('not on the first frame either', () {
      bool changed({required bool noPulse}) {
        final swap = SwapEffect()..applyRemoteConfig({'se_wd_respect_hold': 1});
        final before = swap.isShowingA;
        swap.showState = ShowState(
            mode: ShowMode.normal,
            sure: 1,
            level: 0.7,
            sinceMs: 0,
            noPulse: noPulse);
        final a = AudioAnalyzer().analyze(AudioFeatures.fromMap({
          'type': 'features',
          't': 10000,
          'rms': 0.1,
          'bands': [0.2, 0.2, 0.2, 0.2, 0.2, 0.2],
        }));
        swap.onAnalyzedAudio(a, 10000, _pulse);
        return swap.isShowingA != before;
      }

      expect(changed(noPulse: false), isTrue);
      expect(changed(noPulse: true), isFalse);
    });

    test('the rescue does not fire while the doubt lasts', () {
      final at = changes((t) => t >= 30000 && t < 35000);
      expect(at.where((t) => t >= 30000 && t < 35020), isEmpty);
    });
  });

  group('no beat (scg_enabled): nothing changes without one', () {
    ShowState state(CalmStep pace,
            {bool hit = false, bool guarded = true, bool unproven = false}) =>
        ShowState(
          unproven: unproven,
          mode: ShowMode.normal,
          sure: 1,
          level: 0.5,
          sinceMs: 0,
          hit: hit,
          guarded: guarded,
          pace: pace,
          slowGapMs: pace == CalmStep.none ? 0 : 1750,
        );
    const paths = ['bl', 'blh', 'wd', 'wk', 'tx', 'txm', 'uc'];

    test('locked: no path passes, the safety nets included', () {
      final fx = SwapEffect()
        ..debugLastColorSwapMs = 10000
        ..showState = state(CalmStep.hold);
      for (final p in paths) {
        expect(fx.debugCalmBlocks(90000, p), isTrue, reason: p);
      }
    });

    test('slow: only the grid passes, and not before four beats', () {
      final fx = SwapEffect()
        ..debugLastColorSwapMs = 10000
        ..showState = state(CalmStep.slow);
      expect(fx.debugCalmBlocks(11000, 'bl'), isTrue);
      expect(fx.debugCalmBlocks(12000, 'bl'), isFalse);
      for (final p in paths.skip(1)) {
        expect(fx.debugCalmBlocks(90000, p), isTrue, reason: p);
      }
    });

    test('a calm part with a beat keeps the safety nets', () {
      final fx = SwapEffect()
        ..debugLastColorSwapMs = 10000
        ..showState = const ShowState(
          mode: ShowMode.calm,
          sure: 1,
          level: 0.5,
          sinceMs: 0,
          guarded: true,
          maxGapMs: 2000,
        );
      for (final p in paths) {
        expect(fx.debugCalmBlocks(15000, p), isFalse, reason: p);
      }
    });

    test('open on a hit alone: beats pass, forced changes wait', () {
      final fx = SwapEffect()
        ..debugLastColorSwapMs = 10000
        ..showState = state(CalmStep.none, unproven: true);
      expect(fx.debugCalmBlocks(15000, 'bl'), isFalse);
      for (final p in paths.skip(1)) {
        expect(fx.debugCalmBlocks(15000, p), isTrue, reason: p);
      }
    });

    test('with a beat every net works as before, gate on or off', () {
      final fx = SwapEffect()..debugLastColorSwapMs = 10000;
      for (final guarded in [true, false]) {
        fx.showState = state(CalmStep.none, guarded: guarded);
        for (final p in paths) {
          expect(fx.debugCalmBlocks(15000, p), isFalse, reason: p);
        }
      }
    });

    test('Pulse makes no ring while locked, and starts again after', () {
      final (_, usual) = _rings((_) => state(CalmStep.none));
      expect(usual, greaterThan(1));
      final (_, locked) = _rings((_) => state(CalmStep.hold));
      expect(locked, 0);
    });

    test('talking after music, whole chain: Basic stands, the torch is off, '
        'the first hit brings both back', () {
      const cfg = {
        'fe_basic_cadence': 1,
        'sst_enabled': 1,
        'sst_flow_enabled': 1,
        'sst_quiet_enabled': 1,
        'scg_enabled': 1,
      };
      final swap = SwapEffect()..applyRemoteConfig(cfg);
      final flash = FlashEffect()..applyRemoteConfig(cfg);
      final engine = ShowStateEngine()..applyRemoteConfig(cfg);
      final a1 = AudioAnalyzer(), a2 = AudioAnalyzer();
      final rng = Random(11);
      final swaps = <int>[];
      swap.onSwapPath = (_) => swaps.add(0);
      var talking = 0, lit = 0, back = -1;
      const from = 40000, to = 80000;
      for (var t = 1000; t < 90000; t += 20) {
        final talk = t >= from && t < to;
        final kick = !talk && t % 500 < 60;
        // Syllables: a level that jumps about, with no tempo in it.
        final word = talk && rng.nextDouble() < 0.12;
        final rms = talk
            ? (word ? 0.16 : 0.05) * (0.6 + 0.8 * rng.nextDouble())
            : (kick ? 0.4 : 0.15) + rng.nextDouble() * 0.05;
        AnalyzedAudio feed(AudioAnalyzer a) => a.analyze(
              AudioFeatures.fromMap({
                'type': 'features',
                't': t,
                'rms': rms,
                'bands': [kick ? 1.0 : 0.1, kick ? 1.0 : 0.1, 0.3, 0.3, 0.3, 0.3],
                'onset': kick || word ? 0.9 : 0.05,
                'nativeOsf': kick || word ? 0.9 : 0.05,
                'nativeIsBeat': kick && t % 500 < 20,
                'pllBpm': 120.0,
              }),
            );
        final x = feed(a1), y = feed(a2);
        final show = engine.update(
          nowMs: t.toDouble(),
          rms: rms,
          low: kick ? 100 : (talk ? 6 : 20),
          silent: false,
          breath: false,
          bpm: 120,
          sureness: talk ? 0.1 : 1,
          beatConf: talk ? 0.1 : 1,
        );
        final n = swaps.length;
        swap.showState = show;
        swap.onAnalyzedAudio(x, t, _flash);
        flash.followBasic(y, t, _flash, show);
        // 4 s: what the measures need to be sure there is no beat.
        if (t > from + 4000 && talk) {
          talking += swaps.length - n;
          if (flash.torchOn) lit++;
        }
        if (t >= to && back < 0 && swaps.length > n) back = t - to;
      }
      expect(swaps.length, greaterThan(60), reason: 'music changes');
      expect(talking, 0);
      expect(lit, 0);
      expect(back, inInclusiveRange(0, 1000));
    });

    test('with the shared state a second director changes nothing', () {
      List<int> run(bool ums) {
        final swap = SwapEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
        final a = AudioAnalyzer()
          ..applyRemoteConfig({'ums_enabled': ums ? 1 : 0});
        final at = <int>[];
        var now = 0;
        swap.onSwapPath = (_) => at.add(now);
        for (now = 1000; now < 60000; now += 20) {
          final kick = now % 500 < 60;
          final x = a.analyze(
            AudioFeatures.fromMap({
              'type': 'features',
              't': now,
              'rms': kick ? 0.4 : 0.15,
              'bands': [kick ? 1.0 : 0.1, kick ? 1.0 : 0.1, 0.3, 0.3, 0.3, 0.3],
              'onset': kick ? 0.9 : 0.05,
              'nativeOsf': kick ? 0.9 : 0.05,
              'nativeIsBeat': kick && now % 500 < 20,
              'pllBpm': 120.0,
            }),
          );
          if (now == 30000) expect(x.unifiedState != null, ums);
          swap.showState = state(CalmStep.none);
          swap.onAnalyzedAudio(x, now, _flash);
        }
        return at;
      }

      expect(run(true), run(false));
    });

    test('hostHold suppresses guest Pulse/Flow beats, beatIdx, and ambient rings', () {
      final conductor = MusicalConductor()
        ..applyRemoteConfig({'mc_enabled': 1, 'egb_enabled': 1});
      final pulse = PulseEffectV2()
        ..applyRemoteConfig({
          'pe_sharp': 1,
          'pe_clean_rings': 1,
          'pe_cr_smooth': 1,
          'smc_enabled': 1,
        });
      var rings = 0;
      pulse.onVisualEvent = (_, _) => rings++;
      final analyzer = AudioAnalyzer();
      const heldShow = ShowState(
        mode: ShowMode.calm,
        sure: 1,
        level: 0.5,
        sinceMs: 0,
        pace: CalmStep.hold,
        guarded: true,
      );
      // Run 8 s of strong beats with hostHold=true (including non-shc fallback
      // where hostBeats=false and host sends non-zero bpm/phase).
      for (var t = 1000; t <= 9000; t += 20) {
        final kick = t % 500 < 40;
        final a = analyzer.analyze(
          AudioFeatures.fromMap({
            'type': 'features',
            't': t,
            'rms': kick ? 0.5 : 0.2,
            'bands': [kick ? 1.0 : 0.1, kick ? 1.0 : 0.1, 0.3, 0.3, 0.3, 0.3],
            'onset': kick ? 0.9 : 0.05,
            'nativeOsf': kick ? 0.9 : 0.05,
            'nativeIsBeat': kick && t % 500 < 20,
            'pllBpm': 120.0,
          }),
        );
        conductor.showState = heldShow;
        final f = conductor.update(
          a,
          t,
          tickClock: true,
          hostBeats: false,
          hostHold: true,
          hostBeatIdx: t ~/ 500,
        )!;
        expect(f.clockBeat, isFalse);
        expect(f.beatEdge, isFalse);
        expect(f.dropEdge, isFalse);
        expect(f.beatIdx, -1);
        expect(f.isConfidentPulse, isFalse);
        pulse.onMusicalFrame(f, _pulse);
      }
      expect(rings, 0, reason: 'no beat-driven or ambient rings while host holds');
    });
  });
}
