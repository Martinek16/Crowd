import 'package:crowd/audio/phase_source_selector.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [s] at 120 BPM (500 ms beats) in 20 ms frames for [beats] beats with
/// the given per-frame confidences. Returns the source after every frame.
List<String> run(
  PhaseSourceSelector s, {
  required double beats,
  double startMs = 0,
  bool pllOk = false,
  required Map<String, double> Function(double beat) conf,
}) {
  final out = <String>[];
  for (var t = startMs; t < startMs + beats * 500; t += 20) {
    out.add(s.select(
      nowMs: t,
      bpm: 120,
      pllOk: pllOk,
      conf: conf((t - startMs) / 500),
    ));
  }
  return out;
}

void main() {
  group('PLL liveness', () {
    final s = PhaseSourceSelector();
    test('frozen (native conf < 0.3) is never live', () {
      // d85b01ad: conf 0.10 all session.
      expect(s.pllLive(nativeConf: 0.1, pllBpm: 126, bpm: 126), isFalse);
    });
    test('confident but at another tempo is not live', () {
      // 158.9 / 107 in 2b6e9cd5; 3 % is the edge.
      expect(s.pllLive(nativeConf: 0.6, pllBpm: 158.9, bpm: 107), isFalse);
      expect(s.pllLive(nativeConf: 0.6, pllBpm: 128 * 1.035, bpm: 128), isFalse);
      expect(s.pllLive(nativeConf: 0.6, pllBpm: 128 * 1.025, bpm: 128), isTrue);
    });
    test('an octave is not the same tempo', () {
      expect(s.pllLive(nativeConf: 0.6, pllBpm: 256, bpm: 128), isFalse);
    });
    test('an unpublished PLL tempo is not evidence against it', () {
      expect(s.pllLive(nativeConf: 0.6, pllBpm: 0, bpm: 128), isTrue);
      expect(s.pllLive(nativeConf: double.nan, pllBpm: 128, bpm: 128), isFalse);
    });
  });

  group('selection', () {
    test('frozen PLL and no confident tracker: nobody drives', () {
      final s = PhaseSourceSelector();
      final r = run(s, beats: 8, conf: (_) => {'nb': 2.0, 'b01': 1.5});
      expect(r.last, PhaseSourceSelector.none);
    });

    test('live PLL and no confident tracker: the PLL', () {
      final s = PhaseSourceSelector();
      final r = run(s, beats: 8, pllOk: true, conf: (_) => {'nb': 2.0});
      expect(r.toSet(), {PhaseSourceSelector.pll});
    });

    test('a confident tracker leads even over a live PLL, entered once', () {
      final s = PhaseSourceSelector();
      run(s, beats: 2, pllOk: true, conf: (_) => {'nb': 1.0});
      expect(s.takeEntered(), isFalse);
      final r = run(s, beats: 2, startMs: 1000, pllOk: true,
          conf: (_) => {'nb': 4.2, 'bass': 1.0});
      expect(r.last, 'nb');
      expect(s.takeEntered(), isTrue);
      expect(s.takeEntered(), isFalse, reason: 'one-shot');
    });

    test('a dip under confMin − 0.5 shorter than 2 beats keeps the tracker', () {
      final s = PhaseSourceSelector();
      final r = run(s, beats: 10, conf: (b) => {
            'nb': (b >= 4 && b < 5.5) ? 1.0 : 4.0,
          });
      expect(r.where((x) => x != 'nb').length, 0);
    });

    test('a dip of 2 beats hands it back — to nobody while the PLL is frozen', () {
      final s = PhaseSourceSelector();
      final r = run(s, beats: 10, conf: (b) => {'nb': b >= 4 ? 1.0 : 4.0});
      expect(r[(3 * 25)], 'nb');
      expect(r.last, PhaseSourceSelector.none);
      // Not before 2 beats under the floor (25 frames per beat).
      expect(r[(5.8 * 25).round()], 'nb');
    });

    test('hovering between confMin − 0.5 and confMin holds on for good', () {
      final s = PhaseSourceSelector();
      final r = run(s, beats: 20, conf: (b) => {'nb': b < 1 ? 4.0 : 2.7});
      expect(r.last, 'nb');
    });

    test('a kick tracker outranks a more confident any-onset tracker', () {
      // t4_128_break: nb sat on the "and" (+208 ms) while bass sat on the
      // beat; the most-confident rule let nb lead (97 % -> 52 % on the beat).
      final s = PhaseSourceSelector();
      final r = run(s, beats: 4, conf: (_) => {'nb': 11.6, 'bass': 9.4});
      expect(r.last, 'bass');
    });

    test('a confident lower-ranked tracker never displaces the leader', () {
      final s = PhaseSourceSelector();
      run(s, beats: 2, conf: (_) => {'bass': 3.2});
      final r = run(s, beats: 20, startMs: 1000,
          conf: (_) => {'bass': 3.2, 'nb': 9.0});
      expect(r.toSet(), {'bass'});
    });

    test('a higher-ranked tracker takes over after 2 beats, without re-entry', () {
      final s = PhaseSourceSelector();
      run(s, beats: 2, conf: (_) => {'nb': 4.0});
      s.takeEntered();
      final r = run(s, beats: 4, startMs: 1000,
          conf: (_) => {'nb': 4.0, 'bass': 5.5});
      expect(r[20], 'nb', reason: 'not after one beat');
      expect(r.last, 'bass');
      expect(s.takeEntered(), isFalse,
          reason: 'tracker to tracker is not an entry: no snap');
    });

    test('a challenger confident only every other beat never takes over', () {
      final s = PhaseSourceSelector();
      run(s, beats: 2, conf: (_) => {'nb': 4.0});
      final r = run(s, beats: 20, startMs: 1000, conf: (b) {
        final odd = b.floor().isOdd;
        return {'nb': 4.0, 'bass': odd ? 5.5 : 1.0};
      });
      expect(r.toSet(), {'nb'});
    });

    test('nb never leads while native isBeat carries PLL-wrap beats', () {
      // t1_128_xfade: native bank at 85 (conf > 0.45), nb swaps +198 ms off.
      final s = PhaseSourceSelector();
      String at(double nc) {
        String r = '';
        for (var t = 0.0; t < 2000; t += 20) {
          r = s.select(nowMs: t, bpm: 120, pllOk: false, nativeConf: nc,
              conf: {'nb': 6.0, 'bass': 2.0});
        }
        return r;
      }
      expect(at(0.6), PhaseSourceSelector.none);
      s.reset();
      expect(at(0.1), 'nb', reason: 'field: conf 0.10, nb is pure onsets');
      s.reset();
      expect(at(double.nan), PhaseSourceSelector.none,
          reason: 'unknown is not clean');
    });

    test('NaN and missing confidences never lead', () {
      final s = PhaseSourceSelector();
      final r = run(s, beats: 4, pllOk: true,
          conf: (_) => {'nb': double.nan, 'b01': double.infinity});
      expect(r.last, anyOf(PhaseSourceSelector.pll, 'b01'));
      expect(r.last, isNot('nb'));
    });

    test('reset forgets the tracker', () {
      final s = PhaseSourceSelector();
      run(s, beats: 2, conf: (_) => {'nb': 4.0});
      s.reset();
      expect(s.source, PhaseSourceSelector.pll);
      expect(s.takeEntered(), isFalse);
    });
  });

  group('agree (bl_pl_agree)', () {
    // 120 BPM, 25 frames per beat. Phases are bias-corrected, 0–1.
    List<String> agreeRun(
      PhaseSourceSelector s, {
      required double beats,
      double startMs = 0,
      required Map<String, double> conf,
      required Map<String, double> Function(double beat) phase,
    }) {
      final out = <String>[];
      for (var t = startMs; t < startMs + beats * 500; t += 20) {
        out.add(s.select(
            nowMs: t,
            bpm: 120,
            pllOk: false,
            conf: conf,
            phase: phase((t - startMs) / 500)));
      }
      return out;
    }

    PhaseSourceSelector on() =>
        PhaseSourceSelector()..applyRemoteConfig({'bl_pl_agree': 1});

    // Phone straight_to_the_light (t28l_pst_base): nb conf ~4 on the "and"
    // (+0.4 beat from bass), bass ~2 on the beat, osf weak.
    const straight = {'nb': 4.0, 'bass': 2.0, 'osf': 1.0};
    Map<String, double> andPhases(double _) =>
        {'nb': 0.42, 'bass': 0.0, 'osf': 0.3};

    test('off: nb leads on the "and" as before', () {
      final r = agreeRun(PhaseSourceSelector(),
          beats: 6, conf: straight, phase: andPhases);
      expect(r.last, 'nb');
    });

    test('on with no phases: nothing changes', () {
      final s = on();
      final r = run(s, beats: 6, conf: (_) => straight);
      expect(r.last, 'nb');
    });

    test('on: bass leads instead of an nb that disagrees with it', () {
      final r = agreeRun(on(), beats: 6, conf: straight, phase: andPhases);
      expect(r.toSet(), {'bass'}, reason: 'from nobody it is a direct entry');
    });

    test('an nb leader hands over to bass after 2 beats, not 1, no snap', () {
      final s = on();
      agreeRun(s,
          beats: 2, conf: straight, phase: (_) => {'nb': 0.0, 'bass': 0.0});
      expect(s.source, 'nb');
      s.takeEntered();
      final r = agreeRun(s,
          beats: 4, startMs: 1000, conf: straight, phase: andPhases);
      expect(r[30], 'nb', reason: 'one beat is not enough');
      expect(r.last, 'bass');
      expect(s.takeEntered(), isFalse,
          reason: 'tracker to tracker is not an entry');
    });

    test('a disagreement shorter than 2 beats never moves the lead', () {
      final s = on();
      final r = agreeRun(s,
          beats: 30,
          conf: straight,
          phase: (b) => b.floor().isOdd
              ? andPhases(b)
              : {'nb': 0.02, 'bass': 0.0, 'osf': 0.3});
      // Starts on an agreeing beat: nb enters, and alternating 1-beat vetoes
      // must not flap it.
      expect(r.toSet(), {'nb'});
    });

    test('nb and bass agreeing (also across the wrap): nb leads', () {
      for (final pn in [0.05, 0.97]) {
        final r = agreeRun(on(),
            beats: 6, conf: straight, phase: (_) => {'nb': pn, 'bass': 0.03});
        expect(r.last, 'nb', reason: 'nb at $pn');
      }
    });

    test('osf backing nb keeps nb (sidechain bass on the "and")', () {
      // collect1 song_15: bass +0.5, osf and nb on the beat.
      final r = agreeRun(on(),
          beats: 6,
          conf: {'nb': 4.3, 'bass': 2.6, 'osf': 1.6},
          phase: (_) => {'nb': 0.0, 'bass': 0.5, 'osf': 0.02});
      expect(r.last, 'nb');
    });

    test('a weak osf or one that agrees with both backs nobody', () {
      final weak = agreeRun(on(),
          beats: 6,
          conf: {'nb': 4.3, 'bass': 2.6, 'osf': 1.4},
          phase: (_) => {'nb': 0.0, 'bass': 0.5, 'osf': 0.02});
      expect(weak.last, 'bass', reason: 'osf under bl_pl_agree_conf');
      final between = agreeRun(on()..agreeTol = 0.2,
          beats: 6,
          conf: {'nb': 4.3, 'bass': 2.6, 'osf': 2.0},
          phase: (_) => {'nb': 0.3, 'bass': 0.0, 'osf': 0.15});
      expect(between.last, 'bass', reason: 'osf near both sides is no vote');
    });

    test('bass under bl_pl_agree_conf vetoes nothing', () {
      final r = agreeRun(on(),
          beats: 6, conf: {'nb': 4.0, 'bass': 1.4}, phase: andPhases);
      expect(r.last, 'nb');
    });

    test('a weak nb promotes nobody: bass never leads on its own at 2', () {
      final r = agreeRun(on(),
          beats: 6, conf: {'nb': 2.0, 'bass': 2.0}, phase: andPhases);
      expect(r.last, PhaseSourceSelector.none);
    });

    test('a confident higher-ranked tracker leads, not a promoted bass', () {
      final r = agreeRun(on(),
          beats: 6,
          conf: {'nb': 6.0, 'bass': 2.0, 'osf': 3.5},
          phase: (_) => {'nb': 0.45, 'bass': 0.0, 'osf': 0.45});
      expect(r.last, 'osf');
    });

    test('native isBeat not clean: nb is out anyway, bass not promoted', () {
      final s = on();
      String r = '';
      for (var t = 0.0; t < 3000; t += 20) {
        r = s.select(
            nowMs: t,
            bpm: 120,
            pllOk: false,
            nativeConf: 0.6,
            conf: straight,
            phase: andPhases(0));
      }
      expect(r, PhaseSourceSelector.none);
    });

    test('non-finite phases veto nothing', () {
      final r = agreeRun(on(),
          beats: 6,
          conf: straight,
          phase: (_) => {'nb': double.nan, 'bass': 0.0});
      expect(r.last, 'nb');
    });

    test('the veto ending hands the lead back to nb after 2 beats', () {
      final s = on();
      agreeRun(s, beats: 4, conf: straight, phase: andPhases);
      expect(s.source, 'bass');
      final r = agreeRun(s,
          beats: 4,
          startMs: 2000,
          conf: straight,
          phase: (_) => {'nb': 0.02, 'bass': 0.0});
      expect(r[30], 'bass', reason: 'not after one beat');
      expect(r.last, 'nb');
    });

    test('keys are clamped, off by default', () {
      expect(PhaseSourceSelector().agree, isFalse);
      final s = PhaseSourceSelector()
        ..applyRemoteConfig({
          'bl_pl_agree': 0.5,
          'bl_pl_agree_conf': 99,
          'bl_pl_agree_tol': 0,
        });
      expect(s.agree, isTrue);
      expect(s.agreeConf, 4.0);
      expect(s.agreeTol, 0.05);
      s.applyRemoteConfig({
        'bl_pl_agree': 0.49,
        'bl_pl_agree_conf': -1,
        'bl_pl_agree_tol': 1,
      });
      expect(s.agree, isFalse);
      expect(s.agreeConf, 1.0);
      expect(s.agreeTol, 0.25);
    });
  });

  group('bias', () {
    test('defaults: bass +13 ms (measured), the rest 0', () {
      final s = PhaseSourceSelector();
      expect(s.biasMs, {'bass': 13, 'b01': 0, 'osf': 0, 'nb': 0});
    });

    test('+ bias delays the phase by that many ms, wrapping', () {
      final s = PhaseSourceSelector()..biasMs['nb'] = 40;
      // 120 BPM: 40 ms = 0.08 beat.
      expect(s.corrected('nb', 0.5, 120), closeTo(0.42, 1e-9));
      expect(s.corrected('nb', 0.02, 120), closeTo(0.94, 1e-9));
      expect(s.corrected('pll', 0.5, 120), 0.5, reason: 'no bias for pll');
    });
  });

  group('remote config', () {
    test('keys are clamped', () {
      final s = PhaseSourceSelector()
        ..applyRemoteConfig({
          'bl_phase_live': 1,
          'bl_pl_conf_min': 50,
          'bl_pl_pll_conf': -1,
          'bl_pl_pll_tol': 9,
          'bl_pl_bias_nb_ms': 999,
          'bl_pl_bias_bass_ms': -999,
        });
      expect(s.enabled, isTrue);
      expect(s.confMin, 8.0);
      expect(s.pllConfMin, 0.0);
      expect(s.pllTol, 0.2);
      expect(s.biasMs['nb'], 150);
      expect(s.biasMs['bass'], -150);
    });

    test('off by default', () {
      expect(PhaseSourceSelector().enabled, isFalse);
    });
  });
}
