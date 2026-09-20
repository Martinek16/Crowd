// test/features/visualizer/late_edge_acceptance_test.dart
//
// Which phases does the LATE side of the commit window accept?
//
// This is the test that should have existed before G1 shipped. The defect it
// pins is `commitWindowHit(phase, prox, proxLate) => ... || phase <= (proxLate
// ?? prox)`: with `se_phase_guard_prox_late` NULL, a prox DERIVED from the lead
// is used for the late side too, so widening the early side to contain the lead
// silently widened the late side by the same amount. Four field sessions were
// spent discovering that, and an 81-minute session could not settle it because
// the binary was unidentified.
//
// It fails on 107b6b2 and passes on 8ebe55a, and it runs in milliseconds.
//
// MEASURED on 107b6b2, 2026-09-20. The file as a whole does NOT compile there —
// the "effect wires the fixed late side through" group uses `debugProxLate`,
// which 8ebe55a introduced — so the end-to-end group was extracted and run on
// its own. It is red, and with the right content:
//
//   committed at {0.156, 0.157, 0.158, 0.162, 0.163, 0.167, 0.168, 0.187,
//                 0.192, 0.197, 0.201, 0.202, 0.203, 0.206, 0.207, 0.208,
//                 0.212, 0.213, 0.217, 0.218}
//   — the late side followed the lead
//
// Commits run out to 0.218, i.e. to the DERIVED prox of ~0.213, instead of
// stopping at the configured 0.15. That is the defect, measured, not argued.
// The end-to-end group is the red-to-green part; the other three groups
// document the shape and only compile on 8ebe55a and later.
//
// Phases are the ones asked for: 0.05 / 0.12 / 0.15 / 0.18 / 0.23 / 0.30.
// At 128 BPM (469 ms) they are 23 / 56 / 70 / 84 / 108 / 141 ms AFTER the beat.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

/// Sweeps the grid against the chain's schedule and returns every grid phase at
/// which a colour actually COMMITTED.
///
/// Goes through `onAnalyzedAudio` only, so it compiles and runs on both sides
/// of the fix — a test that needs a seam added by the fix cannot fail on the
/// commit before it, it can only fail to build, which is a different signal.
List<double> _committedPhases({
  required bool g1,
  required double offset,
  double prox = 0.15,
}) {
  final eff = SwapEffect()
    ..applyRemoteConfig(<String, dynamic>{
      if (g1) 'se_pg_window_lead': 1.0,
      'se_pg_window_margin_ms': 10.0,
      'se_phase_guard_enabled': 1.0,
      'se_phase_guard_prox': prox,
      'cm_enabled': 0.0,
      'se_rms_gate_enabled': 0.0,
      'se_color_min_gap_enabled': 0.0,
      'se_color_anchor_downbeat': 0.0,
      // The watchdog does not aim at the grid at all, so its commits would be
      // read as guard acceptances. Config can silence it; the silence-wake
      // swap CANNOT be silenced by config and is dropped below instead.
      'se_watchdog_enabled': 0.0,
    });
  final out = <double>[];
  double? pending;
  eff.onSwapPath = (path) {
    // `wk` is the unconditional first-frame swap and lands at an arbitrary
    // phase; it is not a guard decision. Drop it by tag rather than by index.
    if (path == 'wk') return;
    final p = pending;
    if (p != null) out.add(p);
  };
  const frameMs = 1000.0 / 60.0;
  var t = 0.0;
  var prev = 0.0;
  while (t < 24 * kBeatMs) {
    final phase = ((t % kBeatMs) / kBeatMs + offset) % 1.0;
    final onGrid = phase < prev;
    prev = phase;
    pending = phase;
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.6, onset: onGrid ? 0.9 : 0.0,
          bands: const [0.4, 0.3, 0.2, 0.1, 0.1, 0.1],
          rms: 0.08, peak: 0.3, timestamp: t.round(),
        ),
        normalizedEnv: 0.6,
        normalizedOnset: onGrid ? 0.9 : 0.0,
        normalizedRms: 0.5,
        bpm: 128,
        bpmConfidence: 0.85,
        beatPhase: phase,
        isBeat: onGrid,
        spectralCentroid: 0.5,
        energyLevel: 0.6,
        energyProfile: EnergyProfile.intense,
        gainFactor: 1.0,
        gatedOnset: onGrid ? 0.9 : 0.0,
        msToNextBeat: kBeatMs - (t % kBeatMs),
        beatClockState: BeatConfidence.locked,
        clarity: 0.9,
        gridTrust: 0.9,
      ),
      t.round(),
      _settings,
    );
    t += frameMs;
  }
  return out;
}

/// 128 BPM.
const double kBeatMs = 469.0;
const List<double> kPhases = <double>[0.05, 0.12, 0.15, 0.18, 0.23, 0.30];

String _ms(double phase) => '${(phase * kBeatMs).round()} ms late';

void main() {
  group('the late edge accepts only what it was configured to accept', () {
    // The lead-derived early width at 128 BPM with lead 90 + margin 10.
    const double derivedProx = (90.0 + 10.0) / kBeatMs; // ~0.213
    const double fixedProx = 0.15;

    test('derivedProx is genuinely wider than the fixed fraction', () {
      // The premise. Without this the two cases below are the same test.
      expect(derivedProx, greaterThan(fixedProx));
      expect(derivedProx, closeTo(0.213, 0.002));
    });

    test('BROKEN shape — a NULL late side inherits the derived width', () {
      // This is what 107b6b2 did. Phases out to the derived width are accepted
      // as "on the beat", which is how b1 filled up in the field.
      final accepted = <double>[
        for (final p in kPhases)
          if (commitWindowHit(p, derivedProx, null)) p,
      ];
      expect(accepted, <double>[0.05, 0.12, 0.15, 0.18],
          reason: 'a null late side should inherit derivedProx ~0.213');
      // 0.18 is 84 ms after the beat and was being called on-beat.
      expect(commitWindowHit(0.18, derivedProx, null), isTrue,
          reason: _ms(0.18));
    });

    test('FIXED shape — an explicit late side stays at the fixed fraction', () {
      // This is 8ebe55a: the early side follows the lead, the late side does
      // not. 0.18 and beyond must now be rejected.
      final accepted = <double>[
        for (final p in kPhases)
          if (commitWindowHit(p, derivedProx, fixedProx)) p,
      ];
      expect(accepted, <double>[0.05, 0.12, 0.15],
          reason: 'the late side must not follow the lead');
      expect(commitWindowHit(0.18, derivedProx, fixedProx), isFalse,
          reason: '${_ms(0.18)} is past the configured late edge');
      expect(commitWindowHit(0.23, derivedProx, fixedProx), isFalse);
      expect(commitWindowHit(0.30, derivedProx, fixedProx), isFalse);
    });

    test('the early side is unchanged by the fix — only the late side moves',
        () {
      // Guards against "fixing" the late side by narrowing everything.
      for (final earlyPhase in <double>[0.80, 0.82, 0.90, 0.99]) {
        expect(
          commitWindowHit(earlyPhase, derivedProx, fixedProx),
          commitWindowHit(earlyPhase, derivedProx, null),
          reason: 'early phase $earlyPhase changed with the late side',
        );
      }
    });
  });

  group('the effect wires the fixed late side through', () {
    // The pure function above can be right while the effect still passes null.
    // That is exactly the gap that shipped: commitWindowHit was never wrong,
    // the argument was.
    test('G1 off: the late side is whatever the row says (null by default)',
        () {
      expect(SwapEffect().debugProxLate, isNull);
    });

    test('G1 on: the late side is the FIXED fraction, not the derived one', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_pg_window_lead': 1.0,
          'se_phase_guard_prox': 0.15,
          'se_pg_window_margin_ms': 10.0,
        });
      expect(eff.debugProxLate, 0.15);
      // And the acceptance that follows from it, end to end.
      expect(commitWindowHit(0.18, 0.213, eff.debugProxLate), isFalse,
          reason: 'the effect handed the derived width to the late side');
    });

    test('an explicit row value still wins over the fixed fraction', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_pg_window_lead': 1.0,
          'se_phase_guard_prox': 0.15,
          'se_phase_guard_prox_late': 0.05,
        });
      expect(eff.debugProxLate, 0.05);
      expect(commitWindowHit(0.12, 0.213, eff.debugProxLate), isFalse,
          reason: _ms(0.12));
    });
  });

  group('end to end — compiles on both sides of the fix, fails on one', () {
    // The discriminating test. It observes COMMITTED grid phases through
    // onAnalyzedAudio, so it builds on 107b6b2 as well; there the late side
    // inherits the derived width and commits land past 0.15.
    test('with G1 on, nothing commits in the late band beyond 0.15', () {
      final late = <double>[];
      for (var off = 0.0; off < 1.0; off += 0.05) {
        for (final p in _committedPhases(g1: true, offset: off)) {
          if (p > 0.155 && p < 0.5) late.add(p);
        }
      }
      expect(late, isEmpty,
          reason: 'committed at ${late.map((p) => p.toStringAsFixed(3)).toSet()} '
              '— the late side followed the lead');
    });

    test('the BROKEN shape does commit past 0.15 — the test discriminates', () {
      // Emulates 107b6b2 without checking it out: with G1 off and prox set to
      // the value G1 would derive (0.213 at 128 BPM), `proxLate ?? prox` is
      // 0.213 on both sides — exactly the old shape. If this finds nothing,
      // the assertion above is green for the wrong reason.
      final late = <double>[];
      for (var off = 0.0; off < 1.0; off += 0.05) {
        for (final p in _committedPhases(g1: false, offset: off, prox: 0.213)) {
          if (p > 0.155 && p < 0.5) late.add(p);
        }
      }
      expect(late, isNotEmpty,
          reason: 'the broken shape committed nothing past 0.15, so the '
              'discriminating assertion cannot fail on 107b6b2 either');
    });

    test('the sweep does reach that band, so the assertion above can fail', () {
      // Premise guard: if nothing ever lands near the late edge, the test
      // above passes for the wrong reason.
      final near = <double>[];
      for (var off = 0.0; off < 1.0; off += 0.05) {
        for (final p in _committedPhases(g1: true, offset: off)) {
          if (p <= 0.155) near.add(p);
        }
      }
      expect(near, isNotEmpty,
          reason: 'no commit landed in the accepted late band at all');
    });
  });
}
