// test/features/visualizer/pg_window_lead_test.dart
//
// G1 — the commit window follows the LEAD instead of a fixed fraction of the
// beat.
//
// The root cause, measured 2026-09-19: the window is a FRACTION and the lead is
// MILLISECONDS, so they coincide at exactly one tempo (60000 x prox / lead ~=
// 106 BPM today) and diverge everywhere else. At 144 BPM the lead aims at phase
// 0.784 and the window does not open until 0.850 -- 27.5 ms outside the window
// it must pass through -- so the FIRE is parked by construction (75.3 % of
// locked commits are parked) and released by whichever comes first: the phase
// crossing 0.85 (early, b6) or the isBeat edge at phase ~0 (late, b0). Two
// release triggers, two peaks, 52-104 ms apart. That is "sometimes late,
// sometimes early".
//
// These tests try to break the derivation rather than confirm it: the default
// must be byte-identical in BOTH directions, the window must contain the lead
// at every tempo in the live range, the clamp must not bind where it would
// silently reintroduce the divergence, and the lag sample must stop counting
// the guard's own park -- which is circular, since the park raises the lag,
// the lag raises the lead, and the higher lead causes more parks.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/features/visualizer/visualizer_effects.dart';

double _beatMs(double bpm) => 60000.0 / bpm;

void main() {
  group('off — byte-identical to today', () {
    test('disabled returns the fixed fraction at every tempo', () {
      for (var bpm = 80.0; bpm <= 192.0; bpm += 4.0) {
        expect(
          pgWindowProx(
            enabled: false,
            leadMs: 90,
            marginMs: 10,
            beatMs: _beatMs(bpm),
            fallbackProx: 0.15,
          ),
          0.15,
          reason: 'bpm=$bpm moved with the flag off',
        );
      }
    });

    test('no tempo, or a nonsense lead, falls back rather than inventing one',
        () {
      expect(
          pgWindowProx(
              enabled: true,
              leadMs: 90,
              marginMs: 10,
              beatMs: 0,
              fallbackProx: 0.15),
          0.15);
      expect(
          pgWindowProx(
              enabled: true,
              leadMs: double.nan,
              marginMs: 10,
              beatMs: 400,
              fallbackProx: 0.15),
          0.15);
      // A lead driven to its negative floor must not produce a zero-width or
      // inverted window — it falls back instead.
      expect(
          pgWindowProx(
              enabled: true,
              leadMs: -80,
              marginMs: 10,
              beatMs: 400,
              fallbackProx: 0.15),
          0.15);
    });
  });

  group('on — the window contains the lead across the live tempo range', () {
    test('a 90 ms lead is inside the window at every tempo 80-192 BPM', () {
      // This is the whole point: today it is inside only at <= ~106 BPM.
      for (var bpm = 80.0; bpm <= 192.0; bpm += 2.0) {
        final beat = _beatMs(bpm);
        final prox = pgWindowProx(
          enabled: true,
          leadMs: 90,
          marginMs: 10,
          beatMs: beat,
          fallbackProx: 0.15,
        );
        final windowMs = prox * beat;
        expect(windowMs, greaterThanOrEqualTo(90.0),
            reason: 'bpm=$bpm: window ${windowMs.toStringAsFixed(1)} ms does '
                'not contain a 90 ms lead');
      }
    });

    test('today\'s fixed window does NOT — the failure being fixed', () {
      // Guards the premise. If this ever passes, the divergence is gone by
      // some other route and G1 is solving nothing.
      final beat = _beatMs(144);
      expect(0.15 * beat, lessThan(90.0),
          reason: 'the fixed window already contained the lead at 144 BPM');
    });

    test('it tracks the EFFECTIVE lead, not a fixed target', () {
      final beat = _beatMs(144);
      final low = pgWindowProx(
          enabled: true,
          leadMs: 40,
          marginMs: 10,
          beatMs: beat,
          fallbackProx: 0.15);
      final high = pgWindowProx(
          enabled: true,
          leadMs: 110,
          marginMs: 10,
          beatMs: beat,
          fallbackProx: 0.15);
      expect(high, greaterThan(low),
          reason: 'the window did not follow the lead');
      expect(low * beat, greaterThanOrEqualTo(50.0));
      expect(high * beat, greaterThanOrEqualTo(120.0));
    });

    test('the margin is the thing keeping the lead inside, and it is real', () {
      final beat = _beatMs(144);
      final noMargin = pgWindowProx(
          enabled: true,
          leadMs: 90,
          marginMs: 0,
          beatMs: beat,
          fallbackProx: 0.15);
      final withMargin = pgWindowProx(
          enabled: true,
          leadMs: 90,
          marginMs: 20,
          beatMs: beat,
          fallbackProx: 0.15);
      expect(withMargin, greaterThan(noMargin));
      expect((withMargin - noMargin) * beat, closeTo(20.0, 0.5));
    });
  });

  group('the late side never inherits the derived early width', () {
    // The defect, measured on four build-68 sessions (2026-09-19, 606 locked
    // windows): commitWindowHit falls back to `proxLate ?? prox`, so deriving
    // prox from the lead while the late side was null widened BOTH sides. The
    // late peak rose monotonically with how much prox grew — flat where it
    // shrank (<106 BPM), +6.5 pp at 106-140, +17.1 pp at >140. The early side
    // worked in every band; only the inheritance was wrong.
    test('symmetric fallback is what broke it — the premise', () {
      expect(commitWindowHit(0.20, 0.267, null), isTrue,
          reason: 'a null late side no longer inherits prox');
      expect(commitWindowHit(0.20, 0.267, 0.15), isFalse,
          reason: 'an explicit narrow late side must reject phase 0.20');
    });

    test('off: the late side is whatever the row says, including null', () {
      expect(SwapEffect().debugProxLate, isNull);
    });

    test('on: it pins to the FIXED fraction, never the derived one', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_pg_window_lead': 1.0,
          'se_phase_guard_prox': 0.15,
        });
      // At 174 BPM the derived early width is ~0.27; inheriting it is what
      // added +17.1 pp to the late peak. The late side must stay at 0.15.
      expect(eff.debugProxLate, 0.15);
    });

    test('on: an explicit late value still wins', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_pg_window_lead': 1.0,
          'se_phase_guard_prox': 0.15,
          'se_phase_guard_prox_late': 0.05,
        });
      expect(eff.debugProxLate, 0.05);
    });
  });

  group('the fractional clamp is a net, not the operating point', () {
    test('it never binds across the live 80-192 BPM range', () {
      // If the clamp bound inside the live range it would silently restore the
      // divergence at exactly the tempi this change exists for.
      for (var bpm = 80.0; bpm <= 192.0; bpm += 2.0) {
        final prox = pgWindowProx(
          enabled: true,
          leadMs: 90,
          marginMs: 10,
          beatMs: _beatMs(bpm),
          fallbackProx: 0.15,
        );
        expect(prox, greaterThan(0.05));
        expect(prox, lessThan(0.45));
      }
    });

    test('it does bind beyond the live range, and holds', () {
      // 284 BPM is where 100 ms reaches 0.45 of a beat. Outside bpm_range_max,
      // but the clamp must still hold rather than opening the whole beat.
      expect(
          pgWindowProx(
              enabled: true,
              leadMs: 90,
              marginMs: 10,
              beatMs: _beatMs(400),
              fallbackProx: 0.15),
          0.45);
    });
  });

  group('the lag sample stops counting the guard\'s own park', () {
    test('se_pg_lag_skip_parked is off by default', () {
      // Dark launch, and it must never ship alone: on its own it removes ~25 ms
      // of lead that is crudely offsetting a real delay.
      final eff = SwapEffect();
      expect(eff.debugLagSkipParked, isFalse);
    });

    test('the flag arms and reverts', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_pg_lag_skip_parked': 1.0});
      expect(eff.debugLagSkipParked, isTrue);
      eff.applyRemoteConfig(<String, dynamic>{'se_pg_lag_skip_parked': 0.0});
      expect(eff.debugLagSkipParked, isFalse);
    });
  });

  group('the lead floor is configurable and inert by default', () {
    test('default is unchanged at -80, so the build cannot move the show', () {
      // A positive floor is a genuine trade against session ce25d0f3, where a
      // [0..] clamp saturated and left every fire ~160 ms early. The row
      // decides; the build must not.
      final eff = SwapEffect();
      expect(eff.debugMinLeadMs, -80.0);
    });

    test('a row can set it, and it is clamped', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'afl_min_lead_ms': 20.0});
      expect(eff.debugMinLeadMs, 20.0);
      eff.applyRemoteConfig(<String, dynamic>{'afl_min_lead_ms': 999.0});
      expect(eff.debugMinLeadMs, 120.0);
      eff.applyRemoteConfig(<String, dynamic>{'afl_min_lead_ms': -999.0});
      expect(eff.debugMinLeadMs, -80.0);
    });
  });
}
