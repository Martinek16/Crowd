import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/onset_peak_goff.dart';

/// Feeds one attack envelope frame by frame and returns every sample the
/// module emitted, plus what the legacy rising-edge rule would have reported.
///
/// [envelope] is sampled at [dtMs]; the first frame sits [startToNextMs] before
/// the next grid beat and the grid distance shrinks with time, wrapping at the
/// beat as the real analyser does.
({List<double> peak, double? edge}) _run(
  OnsetPeakGoff m,
  List<double> envelope, {
  double dtMs = 10,
  double beatMs = 500,
  double startToNextMs = 200,
}) {
  final peak = <double>[];
  double? edge;
  var prev = 0.0;
  var toNext = startToNextMs;
  var now = 1000.0;
  for (final v in envelope) {
    if (v >= 0.5 && prev < 0.5) edge ??= toNext;
    prev = v;
    final out = m.onFrame(
      onset: v,
      msToNextBeat: toNext,
      nowMs: now,
      beatMs: beatMs,
    );
    if (out != null) peak.add(out);
    now += dtMs;
    toNext -= dtMs;
    if (toNext <= 0) toNext += beatMs;
  }
  return (peak: peak, edge: edge);
}

void main() {
  group('OnsetPeakGoff', () {
    test('is inert while disabled', () {
      final m = OnsetPeakGoff();
      final r = _run(m, [0.1, 0.6, 0.9, 1.0, 0.6, 0.1]);
      expect(r.peak, isEmpty);
    });

    test('reports the grid distance at the envelope maximum', () {
      final m = OnsetPeakGoff()..enabled = true;
      // Frames: 0.6 @190, 0.9 @180, 1.0 @170 (max), 0.6 @160.
      final r = _run(m, [0.1, 0.6, 0.9, 1.0, 0.6, 0.1]);
      expect(r.peak, hasLength(1));
      // Asymmetric neighbours (0.9 vs 0.6) put the true vertex slightly before
      // the sampled maximum, i.e. a touch further from the beat.
      expect(r.peak.single, closeTo(173, 1));
      // The legacy edge fires two frames earlier — 20 ms of pure threshold.
      expect(r.edge, 190);
    });

    test('the peak does not move when the detector gain does', () {
      // The same physical attack seen through a lower gain: every frame is
      // scaled, so the 0.5 crossing lands one frame later while the maximum
      // stays on the same frame. This is the artefact the module exists for.
      const shape = [0.2, 0.55, 0.85, 1.0, 0.6, 0.2];
      final loud = shape;
      final quiet = shape.map((v) => v * 0.75).toList();

      final a = _run(OnsetPeakGoff()..enabled = true, loud);
      final b = _run(OnsetPeakGoff()..enabled = true, quiet);

      expect(a.edge, isNot(equals(b.edge)),
          reason: 'legacy sampling must move with the gain');
      expect(a.peak, hasLength(1));
      expect(b.peak, hasLength(1));
      expect(a.peak.single, closeTo(b.peak.single, 1.0));
    });

    test('a clipped attack does not move with the gain', () {
      // The onset handed to this module is clamped to 1.0, so at a loud venue
      // the attack sits on the ceiling for several frames. Reporting the first
      // ceiling frame is just a 1.0-crossing and moves with the gain like the
      // 0.5 one; the centre of the flat top does not. Session 1ae184b3
      // (2026-08-15) is what this costs live: corr(goff, avg_thresh) went from
      // -0.497 to -0.662 with opg on, i.e. the wrong way.
      const shape = [0.2, 0.45, 0.9, 1.1, 1.3, 0.9, 0.3];
      List<double> clip(double g) =>
          shape.map((v) => (v * g).clamp(0.0, 1.0)).toList();

      final a = _run(OnsetPeakGoff()..enabled = true, clip(1.0));
      final b = _run(OnsetPeakGoff()..enabled = true, clip(1.6));

      expect(a.edge, isNot(equals(b.edge)),
          reason: 'legacy sampling must move with the gain');
      expect(a.peak, hasLength(1));
      expect(b.peak, hasLength(1));
      expect(a.peak.single, closeTo(b.peak.single, 6.0));
    });

    test('sub-frame vertex leans toward the taller neighbour', () {
      // Maximum at index 2 with a much taller frame after it than before.
      final m = OnsetPeakGoff()..enabled = true;
      final r = _run(m, [0.6, 0.7, 1.0, 0.99, 0.3]);
      // Peak frame sampled at 180 ms; the true vertex is later in time, so the
      // corrected distance is SMALLER than 180 but never by more than half a
      // frame (5 ms).
      expect(r.peak.single, lessThan(180));
      expect(r.peak.single, greaterThanOrEqualTo(175));
    });

    test('emits exactly once per onset event and rearms after the drop', () {
      final m = OnsetPeakGoff()..enabled = true;
      final r = _run(m, [
        0.1, 0.8, 1.0, 0.7, // first attack
        0.1, 0.1, //           gap
        0.6, 0.9, 0.5, //      second attack
      ]);
      expect(r.peak, hasLength(2));
    });

    test('a plateau still yields a sample once the deadline passes', () {
      final m = OnsetPeakGoff()
        ..enabled = true
        ..maxLagFrac = 0.1; // 50 ms at beatMs 500
      // Monotonically rising, never peaks: without the deadline the lead loop
      // would be starved for the whole event.
      final r = _run(m, [0.6, 0.7, 0.8, 0.85, 0.9, 0.95, 1.0]);
      expect(r.peak, hasLength(1));
    });

    test('an unusable frame spacing disables the interpolation, not the sample',
        () {
      final m = OnsetPeakGoff()..enabled = true;
      // 120 ms between frames: a stalled isolate, not a real envelope.
      final r = _run(m, [0.6, 1.0, 0.6], dtMs: 120, startToNextMs: 400);
      expect(r.peak, hasLength(1));
      // No sub-frame correction applied, so the raw sample survives.
      expect(r.peak.single, 280);
    });

    test('never reports outside the beat and survives a junk grid', () {
      final m = OnsetPeakGoff()..enabled = true;
      final r = _run(m, [0.6, 1.0, 0.6], beatMs: 100, startToNextMs: 20);
      for (final v in r.peak) {
        expect(v, inInclusiveRange(0, 100));
      }
      expect(
        m.onFrame(onset: 1.0, msToNextBeat: 10, nowMs: 0, beatMs: 0),
        isNull,
      );
      expect(
        m.onFrame(onset: double.nan, msToNextBeat: 10, nowMs: 0, beatMs: 500),
        isNull,
      );
    });

    test('applyRemoteConfig clamps and toggles', () {
      final m = OnsetPeakGoff();
      m.applyRemoteConfig({'opg_enabled': 1.0, 'opg_max_lag_frac': 9.0});
      expect(m.enabled, isTrue);
      expect(m.maxLagFrac, 0.5);
      m.applyRemoteConfig({'opg_enabled': 0.0, 'opg_max_lag_frac': 0.0});
      expect(m.enabled, isFalse);
      expect(m.maxLagFrac, 0.02);
    });
  });
}
