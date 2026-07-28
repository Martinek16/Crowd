import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/beat_detector.dart';
import 'package:crowd/audio/degradation_index.dart';
import 'package:crowd/audio/unified_beat_chain.dart';

const _dt = 33.0;

DegradationIndex _on({Map<String, dynamic> extra = const {}}) =>
    DegradationIndex()..applyRemoteConfig({'dgi_enabled': 1, ...extra});

/// Drives [d] for [frames] frames. Spiky OSF = close/sharp distribution
/// (tall rare peaks over a near-zero floor); smeared = reverb-flattened
/// (all values in a narrow mid band).
void _feed(
  DegradationIndex d, {
  required int frames,
  required double snr,
  required double clarity,
  bool spiky = true,
  bool silent = false,
}) {
  for (var i = 0; i < frames; i++) {
    final osf = spiky ? (i % 15 == 0 ? 0.9 : 0.03) : (i.isEven ? 0.28 : 0.34);
    d.update(snr: snr, osf: osf, clarity: clarity, dtMs: _dt, isSilent: silent);
  }
}

void main() {
  group('DegradationIndex — dark launch + cold start', () {
    test('disabled by default: index pinned at 0 under fully degraded input',
        () {
      final d = DegradationIndex();
      _feed(d, frames: 600, snr: 1.0, clarity: 0.0, spiky: false);
      expect(d.enabled, isFalse);
      expect(d.index, 0.0);
    });

    test('cold start: below min window samples the index does not move', () {
      final d = _on();
      _feed(d, frames: 20, snr: 1.0, clarity: 0.0, spiky: false);
      expect(d.index, 0.0);
    });

    test('good conditions (close mic): index stays exactly 0', () {
      final d = _on();
      _feed(d, frames: 600, snr: 4.0, clarity: 0.6, spiky: true);
      expect(d.index, 0.0);
    });
  });

  group('DegradationIndex — convergence + guards', () {
    test('distance transition: rises smoothly to high, never lurches', () {
      final d = _on();
      // ~15 s close.
      _feed(d, frames: 450, snr: 4.0, clarity: 0.6, spiky: true);
      expect(d.index, 0.0);
      // ~13 s far: low SNR, smeared onsets, collapsed clarity.
      var prev = d.index;
      var maxStepSeen = 0.0;
      for (var i = 0; i < 400; i++) {
        final osf = i.isEven ? 0.28 : 0.34;
        d.update(
            snr: 1.0, osf: osf, clarity: 0.05, dtMs: _dt, isSilent: false);
        maxStepSeen =
            (d.index - prev).abs() > maxStepSeen ? (d.index - prev).abs() : maxStepSeen;
        prev = d.index;
      }
      expect(d.index, greaterThan(0.8));
      expect(d.index, lessThanOrEqualTo(1.0));
      // Rate limit: 0.25/s default → ≤ 0.25·dt/1000 per frame.
      expect(maxStepSeen, lessThanOrEqualTo(0.25 * _dt / 1000.0 + 1e-9));
    });

    test('flapping input cannot exceed the per-frame step bound', () {
      final d = _on();
      _feed(d, frames: 100, snr: 1.0, clarity: 0.0, spiky: false); // warm + rise
      var prev = d.index;
      for (var i = 0; i < 400; i++) {
        // Adversarial: alternate pristine and destroyed conditions per frame.
        final good = i.isEven;
        d.update(
          snr: good ? 5.0 : 0.5,
          osf: good ? (i % 14 == 0 ? 0.9 : 0.03) : 0.31,
          clarity: good ? 0.8 : 0.0,
          dtMs: _dt,
          isSilent: false,
        );
        expect((d.index - prev).abs(),
            lessThanOrEqualTo(0.25 * _dt / 1000.0 + 1e-9),
            reason: 'frame $i lurched');
        prev = d.index;
      }
    });

    test('silence freezes the index (a break is not distance evidence)', () {
      final d = _on();
      _feed(d, frames: 300, snr: 1.0, clarity: 0.05, spiky: false);
      final before = d.index;
      expect(before, greaterThan(0.3));
      _feed(d, frames: 300, snr: 0.1, clarity: 0.0, spiky: false, silent: true);
      expect(d.index, before);
    });

    test('dgi_max_step_per_s is clamped and honoured', () {
      final d = _on(extra: {'dgi_max_step_per_s': 99.0}); // clamp → 1.0/s
      _feed(d, frames: 40, snr: 1.0, clarity: 0.0, spiky: false);
      // Movement starts on the 32nd call (min-sample hold) → 9 moving frames
      // at ≤ 1.0/s · 33 ms = 0.297 max. Unclamped 99/s would already be 1.0.
      expect(d.index, lessThanOrEqualTo(0.30));
      expect(d.index, greaterThan(0.0));
    });

    test('weights: zeroing a component removes its influence', () {
      // Only SNR counts — degraded SNR alone drives the index up.
      final snrOnly =
          _on(extra: {'dgi_w_snr': 1.0, 'dgi_w_sharp': 0.0, 'dgi_w_clar': 0.0});
      _feed(snrOnly, frames: 400, snr: 1.0, clarity: 0.8, spiky: true);
      expect(snrOnly.index, greaterThan(0.8));

      // SNR weight zero — the same degraded SNR moves nothing (sharp + clar
      // are healthy).
      final noSnr =
          _on(extra: {'dgi_w_snr': 0.0, 'dgi_w_sharp': 1.0, 'dgi_w_clar': 1.0});
      _feed(noSnr, frames: 400, snr: 1.0, clarity: 0.8, spiky: true);
      expect(noSnr.index, 0.0);
    });

    test('reset clears index and re-arms the cold-start hold', () {
      final d = _on();
      _feed(d, frames: 300, snr: 1.0, clarity: 0.0, spiky: false);
      expect(d.index, greaterThan(0.3));
      d.reset();
      expect(d.index, 0.0);
      _feed(d, frames: 20, snr: 1.0, clarity: 0.0, spiky: false);
      expect(d.index, 0.0, reason: 'min-sample hold must re-arm after reset');
    });
  });

  group('Consumers — index 0 must be bit-exact legacy', () {
    test('confidenceTier: default fireClarity == explicit kChainFireClarity',
        () {
      for (final clarity in [0.0, 0.30, 0.4499, 0.45, 0.46, 0.9]) {
        final a = confidenceTier(
            clarity: clarity, gridTrust: 0.3, bpmConf: 0.5, isSilent: false);
        final b = confidenceTier(
            clarity: clarity,
            gridTrust: 0.3,
            bpmConf: 0.5,
            isSilent: false,
            fireClarity: kChainFireClarity);
        expect(b, a);
      }
    });

    test('relieved fireClarity turns a grid-forced fire into a confident one',
        () {
      BeatChainResult fire(double fireClarity) {
        final chain = UnifiedBeatChain();
        // Seed the schedule, then land on the due beat.
        chain.step(
          nowMs: 0,
          bpm: 120,
          bpmConf: 0.5,
          msToNextBeat: 400,
          locked: true,
          clarity: 0.35,
          gridTrust: 0.3,
          isSilent: false,
          fireClarity: fireClarity,
        );
        return chain.step(
          nowMs: 400,
          bpm: 120,
          bpmConf: 0.5,
          msToNextBeat: 1,
          locked: true,
          clarity: 0.35,
          gridTrust: 0.3,
          isSilent: false,
          fireClarity: fireClarity,
        );
      }

      // Legacy floor: clarity 0.35 < 0.45 → the due beat fires only because
      // the grid forces it (forced = 'ucm').
      final legacy = fire(kChainFireClarity);
      expect(legacy.decision, BeatChainDecision.fire);
      expect(legacy.forced, isTrue);
      // Relief at index 1, dgi_fire_relief 0.3 → floor 0.315 ≤ 0.35 → the
      // same evidence now counts as a confident FIRE. This is exactly the
      // ucm→uc shift the A/B watches.
      final relieved = fire(kChainFireClarity * (1.0 - 0.3));
      expect(relieved.decision, BeatChainDecision.fire);
      expect(relieved.forced, isFalse);
    });

    test('BeatDetector: mult 1.0 is bit-identical to untouched', () {
      final a = BeatDetector();
      final b = BeatDetector()..degradationThreshMult = 1.0;
      var t = 1000;
      for (var i = 0; i < 200; i++) {
        final onset = i % 13 == 0 ? 0.7 : (i % 5 == 0 ? 0.35 : 0.05);
        a.process(onset, 0.1, t);
        b.process(onset, 0.1, t);
        expect(b.adaptiveOnsetThreshold, a.adaptiveOnsetThreshold,
            reason: 'frame $i threshold diverged');
        expect(b.onsetBufferCount, a.onsetBufferCount,
            reason: 'frame $i onset count diverged');
        expect(b.bpm, a.bpm, reason: 'frame $i bpm diverged');
        t += 33;
      }
    });

    test('BeatDetector: relief admits a borderline onset legacy rejects', () {
      final legacy = BeatDetector();
      final relieved = BeatDetector()..degradationThreshMult = 0.85;
      // 0.29 < 0.30 (legacy threshold) but ≥ 0.255 (relieved).
      legacy.process(0.29, 0.1, 1000);
      relieved.process(0.29, 0.1, 1000);
      expect(legacy.onsetBufferCount, 0);
      expect(relieved.onsetBufferCount, 1);
    });

    test('BeatDetector: mult clamped at 0.5 — cannot gut the threshold', () {
      final d = BeatDetector()..degradationThreshMult = 0.1; // clamps to 0.5
      d.process(0.10, 0.05, 1000); // 0.10 < 0.3·0.5 = 0.15 → must NOT fire
      expect(d.onsetBufferCount, 0);
      d.process(0.16, 0.05, 2000); // 0.16 ≥ 0.15 → fires at the clamped floor
      expect(d.onsetBufferCount, 1);
    });
  });
}
