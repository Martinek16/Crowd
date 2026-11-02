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
      expect(s.takeTrackerSwitched(), isTrue,
          reason: 'tracker to tracker triggers phase-only snap flag');
      expect(s.takeTrackerSwitched(), isFalse, reason: 'one-shot');
    });

    test('bassDemoteBeats keeps bass leadership through brief 4-beat dropout', () {
      final s = PhaseSourceSelector()..bassDemoteBeats = 6.0;
      // Establish bass as leader
      run(s, beats: 2, conf: (_) => {'bass': 4.0, 'osf': 3.5});
      expect(s.source, 'bass');
      s.takeEntered();

      // Bass confidence drops below confMin - 0.5 for 4 beats (e.g. 1-bar pause in hip-hop)
      // osf remains confident (3.5)
      final r = run(s, beats: 4, startMs: 1000,
          conf: (_) => {'bass': 1.0, 'osf': 3.5});
      expect(r.last, 'bass',
          reason: 'bass retains leadership through 4 beats because bassDemoteBeats = 6.0');

      // Now continue past 6 beats under floor: it should finally demote to osf
      final r2 = run(s, beats: 3, startMs: 3000,
          conf: (_) => {'bass': 1.0, 'osf': 3.5});
      expect(r2.last, 'osf',
          reason: 'after >6 beats of quiet bass, demotes to best confident tracker');
    });

    test('demoteBeats configurable on non-kick tracker (nb)', () {
      final s = PhaseSourceSelector()..demoteBeats = 4.0;
      run(s, beats: 2, conf: (_) => {'nb': 4.0});
      expect(s.source, 'nb');

      // Drop under floor for 3 beats (with default 2 it would demote; with 4 it holds)
      final r = run(s, beats: 3, startMs: 1000, conf: (_) => {'nb': 1.0});
      expect(r.last, 'nb', reason: 'holds on because demoteBeats = 4.0');

      // After 5 beats total under floor, demotes
      final r2 = run(s, beats: 2, startMs: 2500, conf: (_) => {'nb': 1.0});
      expect(r2.last, PhaseSourceSelector.none);
    });

    test('challengeBeats configurable allows faster takeover (1 beat)', () {
      final s = PhaseSourceSelector()..challengeBeats = 1.0;
      run(s, beats: 2, conf: (_) => {'nb': 4.0});
      expect(s.source, 'nb');

      // Bass challenger enters: with challengeBeats = 1.0, takes over after 1 beat
      final r = run(s, beats: 1.5, startMs: 1000,
          conf: (_) => {'nb': 4.0, 'bass': 5.0});
      expect(r.last, 'bass', reason: 'takes over after 1 beat');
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
      final sMax = PhaseSourceSelector()
        ..applyRemoteConfig({
          'bl_phase_live': 1,
          'bl_pl_conf_min': 50,
          'bl_pl_pll_conf': 9,
          'bl_pl_pll_tol': 9,
          'bl_pl_demote_beats': 99,
          'bl_pl_bass_demote_beats': 99,
          'bl_pl_challenge_beats': 99,
          'bl_pl_tracker_snap': 1,
          'bl_pl_bias_nb_ms': 999,
          'bl_pl_bias_bass_ms': -999,
        });
      expect(sMax.enabled, isTrue);
      expect(sMax.confMin, 8.0);
      expect(sMax.pllConfMin, 1.0);
      expect(sMax.pllTol, 0.2);
      expect(sMax.demoteBeats, 16.0);
      expect(sMax.bassDemoteBeats, 16.0);
      expect(sMax.challengeBeats, 8.0);
      expect(sMax.trackerSnapEnabled, isTrue);
      expect(sMax.biasMs['nb'], 150);
      expect(sMax.biasMs['bass'], -150);

      final sMin = PhaseSourceSelector()
        ..applyRemoteConfig({
          'bl_phase_live': 0,
          'bl_pl_conf_min': -10,
          'bl_pl_pll_conf': -1,
          'bl_pl_pll_tol': -1,
          'bl_pl_demote_beats': -5,
          'bl_pl_bass_demote_beats': -5,
          'bl_pl_challenge_beats': -5,
          'bl_pl_tracker_snap': 0,
          'bl_pl_bias_nb_ms': -999,
          'bl_pl_bias_bass_ms': 999,
        });
      expect(sMin.enabled, isFalse);
      expect(sMin.confMin, 1.5);
      expect(sMin.pllConfMin, 0.0);
      expect(sMin.pllTol, 0.01);
      expect(sMin.demoteBeats, 2.0);
      expect(sMin.bassDemoteBeats, 2.0);
      expect(sMin.challengeBeats, 1.0);
      expect(sMin.trackerSnapEnabled, isFalse);
      expect(sMin.biasMs['nb'], -150);
      expect(sMin.biasMs['bass'], 150);
    });

    test('off by default', () {
      expect(PhaseSourceSelector().enabled, isFalse);
    });
  });
}
