import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/clock_sync.dart';
import 'package:crowd/audio/time_sync.dart';

TimeSync _enabled({Map<String, dynamic> extra = const {}}) {
  final ts = TimeSync();
  ts.applyRemoteConfig({'ts2_enabled': 1, ...extra});
  return ts;
}

/// Simulates one full ping/pong round trip against a host whose clock reads
/// `local − trueOffset` (trueOffset = client − host, the module's convention).
/// Returns the client receive time (t3) so callers can advance local time.
int _roundTrip(
  TimeSync ts, {
  required int localTxMs,
  required double trueOffsetMs,
  required double upMs,
  required double downMs,
  double hostProcMs = 0,
}) {
  final t0 = localTxMs;
  final t1 = (t0 - trueOffsetMs + upMs).round();
  final t2 = (t1 + hostProcMs).round();
  final t3 = (t2 + trueOffsetMs + downMs).round();
  ts.addPongSample(
      clientTxMs: t0, hostRxMs: t1, hostTxMs: t2, localRecvMs: t3);
  return t3;
}

void main() {
  group('wire format', () {
    test('ping round-trips u64 timestamps', () {
      final ms = 1767222000123;
      expect(TimeSync.parsePing(TimeSync.buildPing(ms)), ms);
    });

    test('pong round-trips all three stamps', () {
      final p = TimeSync.buildPong(
          clientTxMs: 111, hostRxMs: 1767222000123, hostTxMs: 1767222000125);
      final d = TimeSync.parsePong(p)!;
      expect(d.clientTxMs, 111);
      expect(d.hostRxMs, 1767222000123);
      expect(d.hostTxMs, 1767222000125);
    });

    test('truncated payloads are rejected, not crashed on', () {
      expect(TimeSync.parsePing(TimeSync.buildPing(1).sublist(0, 7)), isNull);
      expect(
          TimeSync.parsePong(
              TimeSync.buildPong(clientTxMs: 1, hostRxMs: 2, hostTxMs: 3)
                  .sublist(0, 23)),
          isNull);
    });
  });

  group('dark launch & config', () {
    test('disabled by default — samples are refused, never ready', () {
      final ts = TimeSync();
      final ok = ts.addPongSample(
          clientTxMs: 1000, hostRxMs: 1005, hostTxMs: 1006, localRecvMs: 1010);
      expect(ok, isFalse);
      expect(ts.ready, isFalse);
    });

    test('config values are clamped to safe ranges', () {
      final ts = _enabled(extra: {
        'ts2_burst_count': 999,
        'ts2_burst_spacing_ms': 1,
        'ts2_interval_ms': 999999,
      });
      expect(ts.burstCount, 20);
      expect(ts.burstSpacingMs, 20);
      expect(ts.intervalMs, 10000);
    });

    test('non-numeric config values are ignored', () {
      final ts = _enabled(extra: {'ts2_interval_ms': 'garbage'});
      expect(ts.intervalMs, 1000);
      expect(ts.enabled, isTrue);
    });
  });

  group('offset estimation', () {
    test('symmetric delay recovers the exact offset', () {
      final ts = _enabled();
      _roundTrip(ts,
          localTxMs: 1000000, trueOffsetMs: 500, upMs: 10, downMs: 10);
      expect(ts.ready, isTrue);
      expect(ts.offsetMs, closeTo(500, 0.01));
      expect(ts.rttMs, closeTo(20, 0.01));
    });

    test('host processing time is cancelled out of rtt and offset', () {
      final ts = _enabled();
      _roundTrip(ts,
          localTxMs: 1000000,
          trueOffsetMs: -300,
          upMs: 5,
          downMs: 5,
          hostProcMs: 40); // slow host handler must not skew anything
      expect(ts.offsetMs, closeTo(-300, 0.01));
      expect(ts.rttMs, closeTo(10, 0.01));
    });

    test('asymmetric path errs by exactly half the asymmetry', () {
      final ts = _enabled();
      // 2 ms up, 12 ms down: asymmetry 10 ms → error 5 ms. This is the
      // theoretical bound — the one-way estimator would be off by 2–12 ms.
      _roundTrip(ts,
          localTxMs: 1000000, trueOffsetMs: 100, upMs: 2, downMs: 12);
      expect(ts.offsetMs, closeTo(105, 0.51)); // ±rounding of stamps
    });

    test('min-RTT sample wins over jittery ones', () {
      final ts = _enabled();
      var t = 1000000;
      // Queued/jittery samples with wild asymmetric delays…
      for (var i = 0; i < 5; i++) {
        t = _roundTrip(ts,
            localTxMs: t + 200, trueOffsetMs: 50, upMs: 80, downMs: 5);
      }
      // …then one clean symmetric round trip.
      t = _roundTrip(ts, localTxMs: t + 200, trueOffsetMs: 50, upMs: 2, downMs: 2);
      expect(ts.rttMs, closeTo(4, 0.01));
      // Target is now the clean sample; exposed offset slews toward it but the
      // remaining error is already ≤ jitter/2 — assert the target is honest by
      // feeding enough follow-ups for the slew to converge.
      for (var i = 0; i < 200; i++) {
        t = _roundTrip(ts,
            localTxMs: t + 1000, trueOffsetMs: 50, upMs: 2, downMs: 2);
      }
      expect(ts.offsetMs, closeTo(50, 1.0));
    });

    test('corrupt stamps are rejected: negative rtt, huge rtt, t2<t1', () {
      final ts = _enabled();
      // negative rtt (host claims more processing than the whole round trip)
      expect(
          ts.addPongSample(
              clientTxMs: 1000, hostRxMs: 500, hostTxMs: 1600, localRecvMs: 1010),
          isFalse);
      // rtt above ts2_max_rtt_ms
      expect(
          ts.addPongSample(
              clientTxMs: 1000, hostRxMs: 1005, hostTxMs: 1006, localRecvMs: 9000),
          isFalse);
      // host stamps reversed
      expect(
          ts.addPongSample(
              clientTxMs: 1000, hostRxMs: 1006, hostTxMs: 1005, localRecvMs: 1010),
          isFalse);
      expect(ts.ready, isFalse);
    });

    test('stale low-RTT sample expires out of the window', () {
      final ts = _enabled(extra: {'ts2_window_ms': 2000});
      // Clean sample with WRONG offset context (e.g. before an OS clock step).
      var t = _roundTrip(ts,
          localTxMs: 1000000, trueOffsetMs: 0, upMs: 1, downMs: 1);
      // After the step the true offset is 15 ms; samples are slightly worse
      // (rtt 6) so the old sample keeps winning until it ages out.
      for (var i = 0; i < 10; i++) {
        t = _roundTrip(ts,
            localTxMs: t + 500, trueOffsetMs: 15, upMs: 3, downMs: 3);
      }
      // 10×500 ms > 2000 ms window — old sample must be gone.
      expect(ts.rttMs, closeTo(6, 0.01));
      for (var i = 0; i < 100; i++) {
        t = _roundTrip(ts,
            localTxMs: t + 500, trueOffsetMs: 15, upMs: 3, downMs: 3);
      }
      expect(ts.offsetMs, closeTo(15, 1.0));
    });
  });

  group('slew limiting', () {
    test('small target changes move at most slew*dt per step', () {
      final ts = _enabled(extra: {'ts2_slew_ms_per_s': 2.0});
      var t = _roundTrip(ts,
          localTxMs: 1000000, trueOffsetMs: 0, upMs: 5, downMs: 5);
      final before = ts.offsetMs;
      // New truth 10 ms away (< jump threshold 25) — 1 s later, max step 2 ms.
      t = _roundTrip(ts,
          localTxMs: t + 1000, trueOffsetMs: 10, upMs: 1, downMs: 1);
      expect((ts.offsetMs - before).abs(), lessThanOrEqualTo(2.0 + 0.01));
      // Converges eventually without ever exceeding the rate.
      var prev = ts.offsetMs;
      for (var i = 0; i < 60; i++) {
        t = _roundTrip(ts,
            localTxMs: t + 1000, trueOffsetMs: 10, upMs: 1, downMs: 1);
        expect((ts.offsetMs - prev).abs(), lessThanOrEqualTo(2.0 + 0.01));
        prev = ts.offsetMs;
      }
      expect(ts.offsetMs, closeTo(10, 1.5));
    });

    test('large error (OS clock step) snaps immediately', () {
      final ts = _enabled(extra: {'ts2_window_ms': 2000});
      var t = _roundTrip(ts,
          localTxMs: 1000000, trueOffsetMs: 0, upMs: 2, downMs: 2);
      // Client clock steps +500 ms. Old window ages out, new target is far
      // beyond ts2_jump_ms → offset must snap, not crawl for minutes.
      t += 3000; // old samples expire
      _roundTrip(ts, localTxMs: t, trueOffsetMs: 500, upMs: 2, downMs: 2);
      expect(ts.offsetMs, closeTo(500, 1.0));
    });
  });

  group('reset', () {
    test('clears evidence and readiness', () {
      final ts = _enabled();
      _roundTrip(ts, localTxMs: 1000000, trueOffsetMs: 77, upMs: 3, downMs: 3);
      expect(ts.ready, isTrue);
      ts.reset();
      expect(ts.ready, isFalse);
      expect(ts.offsetMs, 0.0);
      expect(ts.rttMs, 0.0);
      // Still enabled — accepts new samples after reset.
      _roundTrip(ts, localTxMs: 2000000, trueOffsetMs: -5, upMs: 3, downMs: 3);
      expect(ts.ready, isTrue);
      expect(ts.offsetMs, closeTo(-5, 0.51));
    });
  });

  group('closed-loop simulations', () {
    test('join burst converges within 1 s under realistic jitter', () {
      final ts = _enabled();
      final rng = Random(42);
      const trueOffset = 1234.0;
      var t = 5000000;
      // 8-ping burst, 60 ms apart, Wi-Fi-ish delays: 2 ms base + 0–20 ms jitter.
      for (var i = 0; i < 8; i++) {
        t = _roundTrip(ts,
            localTxMs: t + 60,
            trueOffsetMs: trueOffset,
            upMs: 2 + rng.nextDouble() * 20,
            downMs: 2 + rng.nextDouble() * 20);
      }
      expect(ts.ready, isTrue);
      // Best sample's asymmetry bound keeps error within a few ms.
      expect(ts.offsetMs, closeTo(trueOffset, 5.0));
    });

    test('two-way beats one-way: NAN vs broadcast client spread', () {
      // The metric that motivated this module. Client A rides the NAN data
      // path (min delay ~1 ms), client B the AP broadcast path (~10 ms).
      // One-way offsets absorb those minima → spread ≈ 9 ms. Two-way cancels
      // the symmetric part → spread ≤ ~2 ms.
      final rng = Random(7);
      const trueOffsetA = 200.0, trueOffsetB = -350.0;

      final oneWayA = ClockSync(), oneWayB = ClockSync();
      final twoWayA = _enabled(), twoWayB = _enabled();

      var t = 9000000;
      for (var i = 0; i < 120; i++) {
        t += 33; // 30 Hz tick stream
        final hostSend = t;
        final delayA = 1 + rng.nextDouble() * 4; // NAN
        final delayB = 10 + rng.nextDouble() * 15; // broadcast
        oneWayA.addOneWaySample(
            hostSend, (hostSend + trueOffsetA + delayA).round());
        oneWayB.addOneWaySample(
            hostSend, (hostSend + trueOffsetB + delayB).round());
        if (i % 30 == 0) {
          _roundTrip(twoWayA,
              localTxMs: (t + trueOffsetA).round(),
              trueOffsetMs: trueOffsetA,
              upMs: 1 + rng.nextDouble() * 4,
              downMs: 1 + rng.nextDouble() * 4);
          _roundTrip(twoWayB,
              localTxMs: (t + trueOffsetB).round(),
              trueOffsetMs: trueOffsetB,
              upMs: 10 + rng.nextDouble() * 15,
              downMs: 10 + rng.nextDouble() * 15);
        }
      }

      // Per-device error vs its true offset (what desynchronizes the room).
      final oneWayErrA = oneWayA.offsetMs - trueOffsetA;
      final oneWayErrB = oneWayB.offsetMs - trueOffsetB;
      final twoWayErrA = twoWayA.offsetMs - trueOffsetA;
      final twoWayErrB = twoWayB.offsetMs - trueOffsetB;

      final oneWaySpread = (oneWayErrA - oneWayErrB).abs();
      final twoWaySpread = (twoWayErrA - twoWayErrB).abs();

      // One-way spread ≈ difference of min delays (~9 ms here).
      expect(oneWaySpread, greaterThan(5.0));
      // Two-way spread bounded by asymmetry/2 of the best round trips.
      expect(twoWaySpread, lessThan(3.0));
      expect(twoWaySpread, lessThan(oneWaySpread));
    });

    test('slow drift between clocks is tracked, not fought', () {
      // Real crystal drift is < 50 ppm (0.05 ms/s). The tracker structurally
      // lags by (age of the min-RTT sample × drift rate) ≤ window × drift
      // ≈ 0.5 ms — negligible. This test uses 10× that (0.5 ms/s) to prove
      // the mechanism still follows without the slew cap fighting it.
      final ts = _enabled();
      final rng = Random(3);
      var trueOffset = 0.0;
      var t = 1000000;
      _roundTrip(ts,
          localTxMs: t, trueOffsetMs: trueOffset, upMs: 3, downMs: 3);
      for (var i = 0; i < 240; i++) {
        t += 1000;
        trueOffset += 0.5;
        _roundTrip(ts,
            localTxMs: t,
            trueOffsetMs: trueOffset,
            upMs: 2 + rng.nextDouble() * 6,
            downMs: 2 + rng.nextDouble() * 6);
      }
      // Bound: window (10 s) × drift (0.5 ms/s) + jitter asymmetry ≈ ≤ 8 ms.
      expect(ts.offsetMs, closeTo(trueOffset, 8.0));
    });
  });
}
