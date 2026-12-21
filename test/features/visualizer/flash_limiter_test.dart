import 'dart:ui' show Color;

import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:flutter_test/flutter_test.dart';

// Test vectors, not a copy of the shipping table. `rush` and `barca` are
// shipping pairs; `mono` and `volt` are the pairs that USED to ship and were
// corrected on 2026-09-13 (dL 1.000 -> 0.266 and 0.630 -> 0.274). They are kept
// here on purpose: the limiter has to behave correctly on a worst-case
// luminance step whether or not any palette currently produces one, and a
// custom palette still can.
const mono = (a: Color(0xFF000000), b: Color(0xFFFFFFFF)); // ΔL 1.000
const rush = (a: Color(0xFFFF1060), b: Color(0xFF00EAB0)); // ΔL 0.395
const barca = (a: Color(0xFF004D98), b: Color(0xFFA50044)); // ΔL 0.008
const volt = (a: Color(0xFFCCFF00), b: Color(0xFF9B59FF)); // ΔL 0.630

FlashLimiter live({int maxPerS = 3, double dL = 0.10}) =>
    FlashLimiter(maxFlashesPerSecond: maxPerS, deltaLThreshold: dL)
      ..applyRemoteConfig(<String, dynamic>{'fl_enabled': 1});

void main() {
  group('relativeLuminance', () {
    test('matches the WCAG sRGB reference values', () {
      expect(FlashLimiter.relativeLuminance(const Color(0xFF000000)),
          closeTo(0.0, 1e-9));
      expect(FlashLimiter.relativeLuminance(const Color(0xFFFFFFFF)),
          closeTo(1.0, 1e-9));
      expect(FlashLimiter.relativeLuminance(const Color(0xFFCCFF00)),
          closeTo(0.844, 0.002));
      expect(FlashLimiter.relativeLuminance(rush.a), closeTo(0.225, 0.002));
      expect(FlashLimiter.relativeLuminance(rush.b), closeTo(0.620, 0.002));
    });

    test('alpha is ignored — only the RGB channels carry luminance', () {
      expect(
        FlashLimiter.relativeLuminance(const Color(0x00FFFFFF)),
        closeTo(FlashLimiter.relativeLuminance(const Color(0xFFFFFFFF)), 1e-9),
      );
    });
  });

  group('isSaturatedRed (WCAG 2.2 linear RGB)', () {
    test('pure red and Crimson Red are linear saturated red; Neon Club magenta & cyan are not', () {
      expect(FlashLimiter.isSaturatedRed(const Color(0xFFFF0000)), isTrue);
      expect(FlashLimiter.isSaturatedRed(const Color(0xFFDC142C)), isTrue);
      expect(FlashLimiter.isSaturatedRed(const Color(0xFFF0209A)), isFalse);
      expect(FlashLimiter.isSaturatedRed(const Color(0xFF10DCEB)), isFalse);
      expect(FlashLimiter.isSaturatedRed(const Color(0xFF000000)), isFalse);
    });

    test('WCAG 2.2 red flash: Crimson Voltage is admitted un-mutated and capped at <= 3/s', () {
      const crimson = Color(0xFFDC142C);
      const arctic = Color(0xFFA8D4FF);
      final fl = live();
      expect(fl.admit(crimson, 0), crimson); // un-mutated!
      expect(fl.admit(arctic, 100), arctic);
      expect(fl.admit(crimson, 200), crimson);
      expect(fl.admit(arctic, 300), arctic);
      // 4th flash in 400 ms → held on arctic
      expect(fl.admit(crimson, 400), arctic);
    });

    test('iso-luminant WCAG 2.2 red flash (ΔL < 0.10, Δu\'v\' > 0.20) still consumes <= 3/s budget', () {
      // Crimson Red Y ≈ 0.165; Steel Blue #2070B8 Y ≈ 0.157 → ΔL < 0.01, Δu'v' > 0.30!
      const red = Color(0xFFDC142C);
      const isoBlue = Color(0xFF2070B8);
      expect(
        (FlashLimiter.relativeLuminance(red) -
                FlashLimiter.relativeLuminance(isoBlue))
            .abs(),
        lessThan(0.05),
      );
      expect(FlashLimiter.isRedFlashBetween(red, isoBlue), isTrue);

      final fl = live();
      expect(fl.admit(red, 0), red);
      expect(fl.admit(isoBlue, 100), isoBlue);
      expect(fl.admit(red, 200), red);
      expect(fl.admit(isoBlue, 300), isoBlue);
      // 4th iso-luminant red flash inside 400 ms must be blocked!
      expect(fl.admit(red, 400), isoBlue);
    });

    test('adversarial bypass: non-red A -> close sat-red B -> iso-luminant blue C <-> B is blocked <= 3/s', () {
      // A = non-saturated warm rose (#C25550: linear red ratio < 0.80, close in u'v' to B)
      // B = linear saturated red (#DC142C: linear red ratio ~0.96, ΔL < 0.05 vs A & C)
      // C = iso-luminant blue (#2070B8: Δu'v'(B, C) > 0.30, ΔL < 0.05)
      const nonRedA = Color(0xFFC25550);
      const satRedB = Color(0xFFDC142C);
      const isoBlueC = Color(0xFF2070B8);
      expect(FlashLimiter.isSaturatedRed(nonRedA), isFalse);
      expect(FlashLimiter.isSaturatedRed(satRedB), isTrue);
      expect(FlashLimiter.isRedFlashBetween(nonRedA, satRedB), isFalse);
      expect(FlashLimiter.isRedFlashBetween(satRedB, isoBlueC), isTrue);

      final fl = live();
      expect(fl.admit(nonRedA, 0), nonRedA); // seed non-red
      expect(fl.admit(satRedB, 50), satRedB); // uncounted entry -> MUST latch sat-red!
      expect(fl.admit(isoBlueC, 100), isoBlueC); // flash #1
      expect(fl.admit(satRedB, 200), satRedB); // flash #2
      expect(fl.admit(isoBlueC, 300), isoBlueC); // flash #3
      expect(fl.admit(satRedB, 400), isoBlueC); // 4th flash in 400 ms -> BLOCKED!
    });
  });

  group('un-bypassable safety and clamping', () {
    test('armed with no config at all (§12.6)', () {
      expect(FlashLimiter().enabled, isTrue);
    });

    test('fl_enabled = 0 cannot disable it and still blocks the 4th flash', () {
      final notices = <String>[];
      final fl = FlashLimiter()
        ..onSafetyNotice = notices.add
        ..applyRemoteConfig(<String, dynamic>{'fl_enabled': 0});
      expect(fl.enabled, isTrue);
      expect(notices, isNotEmpty);

      expect(fl.admit(mono.a, 0), mono.a);
      expect(fl.admit(mono.b, 100), mono.b);
      expect(fl.admit(mono.a, 200), mono.a);
      expect(fl.admit(mono.b, 300), mono.b);
      expect(fl.admit(mono.a, 400), mono.b,
          reason: '4th flash in 1000 ms must still be blocked');
    });

    test('applyRemoteConfig clamps bounds tightly and ignores absent keys', () {
      final notices = <String>[];
      final fl = FlashLimiter()
        ..onSafetyNotice = notices.add
        ..applyRemoteConfig(<String, dynamic>{
          'fl_enabled': 0,
          'fl_max_per_s': 99,
          'fl_delta_l': 0.90,
        });
      expect(fl.enabled, isTrue);
      expect(fl.maxFlashesPerSecond, 3); // never > 3
      expect(fl.deltaLThreshold, closeTo(0.10, 1e-9)); // never > 0.10
      expect(notices.length, 3);

      fl.applyRemoteConfig(<String, dynamic>{'fl_delta_l': 0.001});
      expect(fl.deltaLThreshold, closeTo(0.02, 1e-9)); // lower clamp still works

      fl.applyRemoteConfig(<String, dynamic>{});
      expect(fl.enabled, isTrue); // absent key keeps the current value
      expect(fl.maxFlashesPerSecond, 3);
      expect(fl.deltaLThreshold, closeTo(0.02, 1e-9));
    });

    test('constructor clamps unsafe maxFlashesPerSecond and deltaLThreshold',
        () {
      final fl = FlashLimiter(maxFlashesPerSecond: 10, deltaLThreshold: 0.90);
      expect(fl.maxFlashesPerSecond, 3);
      expect(fl.deltaLThreshold, closeTo(0.10, 1e-9));
    });

    test('clampSafeRed lifts linear G/B on saturated red and preserves safe colours',
        () {
      final pureRedOut = FlashLimiter.clampSafeRed(const Color(0xFFFF0000));
      expect(FlashLimiter.isSaturatedRed(pureRedOut), isFalse);

      final thresholdRedOut =
          FlashLimiter.clampSafeRed(const Color(0x80C81919));
      expect(FlashLimiter.isSaturatedRed(thresholdRedOut), isFalse);
      expect(thresholdRedOut.a, closeTo(const Color(0x80C81919).a, 1e-6));

      expect(FlashLimiter.clampSafeRed(const Color(0xFF10DCEB)),
          const Color(0xFF10DCEB));
      expect(FlashLimiter.clampSafeRed(const Color(0xFF000000)),
          const Color(0xFF000000));
    });
  });

  group('sliding window', () {
    test('4 Mono swaps inside 800 ms: the 4th is held', () {
      final fl = live();
      expect(fl.admit(mono.a, 0), mono.a); // seed, no transition
      expect(fl.admit(mono.b, 100), mono.b);
      expect(fl.admit(mono.a, 300), mono.a);
      expect(fl.admit(mono.b, 500), mono.b);
      expect(fl.admit(mono.a, 700), mono.b); // 4th in 700 ms → held
    });

    test('3 flashes in 999 ms pass; the window then slides and admits again',
        () {
      final fl = live();
      fl.admit(mono.a, 0);
      expect(fl.admit(mono.b, 1), mono.b);
      expect(fl.admit(mono.a, 500), mono.a);
      expect(fl.admit(mono.b, 999), mono.b);
      // At 1001 the first flash (t=1) has aged out of the 1000 ms window.
      expect(fl.admit(mono.a, 1001), mono.a);
    });

    test('low-ΔL non-red pair (ΔL < 0.02) is not a flash — 50 ms apart is fine', () {
      const teal = Color(0xFF2080A0);
      const sage = Color(0xFF408860);
      final fl = live();
      fl.admit(teal, 0);
      for (var t = 50; t <= 1000; t += 50) {
        final wanted = (t ~/ 50).isOdd ? sage : teal;
        expect(fl.admit(wanted, t), wanted, reason: 't=$t');
      }
    });

    test('Volt (ΔL 0.630) is a flash even though one side is bright', () {
      final fl = live();
      fl.admit(volt.a, 0);
      expect(fl.admit(volt.b, 100), volt.b);
      expect(fl.admit(volt.a, 200), volt.a);
      expect(fl.admit(volt.b, 300), volt.b);
      expect(fl.admit(volt.a, 400), volt.b); // held
    });

    test('two already-bright colours are exempt: darker side >= 0.80', () {
      // White ↔ #CCFF00 (0.844): ΔL 0.156 is over the threshold, but the darker
      // of the two is above 0.80, so WCAG does not count it as a general flash.
      const bright = Color(0xFFCCFF00);
      final fl = live();
      fl.admit(const Color(0xFFFFFFFF), 0);
      for (var t = 50; t <= 400; t += 50) {
        final wanted = (t ~/ 50).isOdd ? bright : const Color(0xFFFFFFFF);
        expect(fl.admit(wanted, t), wanted, reason: 't=$t');
      }
    });
  });

  group('behaviour on rejection', () {
    test('holds the previous colour, never black', () {
      final fl = live();
      fl.admit(rush.a, 0);
      fl.admit(rush.b, 100);
      fl.admit(rush.a, 200);
      fl.admit(rush.b, 300);
      for (var t = 400; t < 1000; t += 50) {
        final out = fl.admit(rush.a, t);
        expect(out, rush.b);
        expect(out, isNot(const Color(0xFF000000)));
      }
    });

    test('no catch-up: a held swap is dropped, not queued', () {
      final fl = live();
      fl.admit(mono.a, 0);
      fl.admit(mono.b, 10);
      fl.admit(mono.a, 20);
      fl.admit(mono.b, 30);
      expect(fl.admit(mono.a, 40), mono.b); // refused
      // Window clear at 1040; asking once returns exactly one transition, and
      // the refused one is simply gone.
      expect(fl.admit(mono.a, 1040), mono.a);
      expect(fl.current, mono.a);
    });

    test('fires onBlocked once per rejection (the fl_blocked metric)', () {
      var blocked = 0;
      final fl = live()..onBlocked = () => blocked++;
      fl.admit(mono.a, 0);
      fl.admit(mono.b, 100);
      fl.admit(mono.a, 200);
      fl.admit(mono.b, 300);
      expect(blocked, 0);
      fl.admit(mono.a, 400);
      fl.admit(mono.a, 450);
      expect(blocked, 2);
    });

    test('re-asking for the colour already shown is not a transition', () {
      var blocked = 0;
      final fl = live()..onBlocked = () => blocked++;
      fl.admit(mono.a, 0);
      for (var t = 10; t < 5000; t += 10) {
        expect(fl.admit(mono.a, t), mono.a);
      }
      expect(blocked, 0);
    });
  });

  group('wouldBlock', () {
    test('agrees with admit and leaves no trace', () {
      final fl = live();
      fl.admit(mono.a, 0);
      fl.admit(mono.b, 100);
      fl.admit(mono.a, 200);
      fl.admit(mono.b, 300);

      expect(fl.wouldBlock(mono.a, 400), isTrue);
      // Asking 50 times must not consume or add budget.
      for (var i = 0; i < 50; i++) {
        fl.wouldBlock(mono.a, 400);
      }
      expect(fl.admit(mono.a, 400), mono.b);
      expect(fl.wouldBlock(mono.a, 1400), isFalse);
    });

    test('allows sub-threshold changes even inside full budget', () {
      final fl = FlashLimiter();
      fl.admit(barca.a, 0);
      expect(fl.wouldBlock(barca.b, 1), isFalse);
    });
  });

  test('field regression: 4 Rush swaps in 879 ms (1.4.9 burst) is capped', () {
    // Reproduces the measured violation from session telemetry: palette Rush,
    // ΔL 0.395, four full-screen swaps inside 879 ms, 8 occurrences on 1.4.9.
    final fl = live();
    final t = <int>[0, 220, 440, 660, 879];
    final out = <Color>[];
    for (var i = 0; i < t.length; i++) {
      out.add(fl.admit(i.isEven ? rush.a : rush.b, t[i]));
    }
    // Three admitted transitions after the seed, the fourth held.
    expect(out[0], rush.a);
    expect(out[1], rush.b);
    expect(out[2], rush.a);
    expect(out[3], rush.b);
    expect(out[4], rush.b, reason: '4th swap inside 1 s must be held');
  });

  test('reset clears the window and the remembered colour', () {
    final fl = live();
    fl.admit(mono.a, 0);
    fl.admit(mono.b, 100);
    fl.admit(mono.a, 200);
    fl.admit(mono.b, 300);
    expect(fl.wouldBlock(mono.a, 400), isTrue);

    fl.reset();
    expect(fl.current, isNull);
    expect(fl.admit(mono.a, 400), mono.a);
    expect(fl.enabled, isTrue, reason: 'reset must not undo remote config');
  });

  group('careful mode', () {
    test('only ever tightens: never looser than the plain limiter', () {
      final plain = live();
      final careful = live()..carefulMode = true;
      expect(careful.maxFlashesPerSecond,
          lessThanOrEqualTo(plain.maxFlashesPerSecond));
      expect(careful.deltaLThreshold, lessThanOrEqualTo(plain.deltaLThreshold));
      expect(careful.minOppositeCycleGapMs,
          greaterThanOrEqualTo(plain.minOppositeCycleGapMs));
      expect(careful.maxFlashesPerSecond, FlashLimiter.carefulMaxFlashesPerSecond);
    });

    test('an already stricter limiter is not loosened by it', () {
      final l = live(maxPerS: 1, dL: 0.03)..carefulMode = true;
      expect(l.maxFlashesPerSecond, 1);
      expect(l.deltaLThreshold, 0.03);
    });

    test('remote config cannot loosen it while it is on', () {
      final l = live()..carefulMode = true;
      l.applyRemoteConfig(<String, dynamic>{
        'fl_max_per_s': 3,
        'fl_delta_l': 0.10,
        'fl_min_cycle_gap_ms': 0,
      });
      expect(l.maxFlashesPerSecond, 2);
      expect(l.deltaLThreshold, 0.05);
      expect(l.minOppositeCycleGapMs, 500);
    });

    test('turning it off gives the plain limits back', () {
      final l = live()..carefulMode = true;
      l.carefulMode = false;
      expect(l.maxFlashesPerSecond, 3);
      expect(l.deltaLThreshold, 0.10);
      expect(l.minOppositeCycleGapMs, 0);
    });

    test('a hard flash train gets through less often than the plain one', () {
      int admitted(bool careful) {
        final l = live()..carefulMode = careful;
        var n = 0;
        var wantedColor = mono.b;
        l.admit(mono.a, 0);
        for (var t = 50; t <= 4000; t += 50) {
          final out = l.admit(wantedColor, t);
          if (out == wantedColor) {
            n++;
            wantedColor = wantedColor == mono.b ? mono.a : mono.b;
          }
        }
        return n;
      }

      final plain = admitted(false);
      final calm = admitted(true);
      expect(calm, lessThan(plain));
      // Never more than 2 per second: 4 s window, small edge allowance.
      expect(calm, lessThanOrEqualTo(2 * 4 + 1));
    });
  });
}
