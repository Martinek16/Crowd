// test/features/visualizer/draw_gate_test.dart
//
// §11.5 — a guard that covers one of several drawing paths is not a guard.
//
// The photosensitivity limiter used to sit in `VisualizerPainter`, where the
// only thing it could see was the palette PAIR. It counted colour swaps and was
// blind to everything `SwapEffect.paint` does to the colour afterwards:
//
//   * the per-beat whitening pulse — `_commitUnifiedPulse` never calls the
//     334 ms absolute floor, only a beat refractory that is active on a LOCKED
//     clock, so on an unlocked clock the pulse path has no rate floor at all;
//   * the group crossfade.
//
// That path is quiet today only because `se_pulse_gain = 0`, and that is a
// REMOTE key: one row in one table revives it. So the guard now runs on
// `SwapEffect.drawGate`, the last common point before pixels, where it sees the
// actual drawn value and every path that produces one.
//
// §14.-1 mutation log, 2026-09-13 — confirmed red, then reverted:
//   * `drawGate` left null - the old painter-level guard, which saw swaps but
//     not pulses. 5 Hz at gain 0.60 then puts 20 flashes on the screen in 4 s
//     instead of 12, i.e. 5 in a sliding second against a budget of 3. Both
//     arms are asserted below, so the mutation is permanent rather than a note.
//   * the first-admit free pass restored in `FlashLimiter.admit` (return
//     without adding to `_flashesMs`) -> 'NO sliding second holds more than
//     three' finds 4 in the first second.
//   * `_fill(..., 'pulse')` changed back to `_fillPaint.color = ...` +
//     `c.drawRect` -> 'the pulse path goes through the gate' failed.
import 'dart:ui' as ui;

import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:crowd/common/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mid-green. Chosen because the pulse actually moves its luminance: base
/// L = 0.1544, whitened at gain 0.30 L = 0.2939 and at the clamp maximum 0.60
/// L = 0.5235. The shipping pinks buy only ~0.076 at gain 0.30, which would
/// make every number below a statement about the palette instead of the guard.
const Color _base = Color(0xFF008000);
const Color _other = Color(0xFF000080);

Canvas _canvas() => Canvas(ui.PictureRecorder());

const Size _size = Size(1080, 2400);

VisualizerSettings _settings() => VisualizerSettings(
      palette: ColorPalette.energy,
      style: EffectStyle.basic,
    );

void main() {
  test('the numbers this file is built on', () {
    // Recomputed here rather than trusted: if the luminance helper ever
    // changes, the premise of every test below changes with it.
    final lo = FlashLimiter.relativeLuminance(_base);
    final mid = FlashLimiter.relativeLuminance(
        Color.lerp(_base, const Color(0xFFFFFFFF), 0.30)!);
    final top = FlashLimiter.relativeLuminance(
        Color.lerp(_base, const Color(0xFFFFFFFF), 0.60)!);
    expect(lo, closeTo(0.1544, 0.002));
    expect(mid, closeTo(0.2939, 0.002));
    expect(top, closeTo(0.5235, 0.002));
    expect(mid - lo, greaterThan(0.10),
        reason: 'one pulse at gain 0.30 is already a general flash');
  });

  test('every fill path goes through the gate, tagged with its source', () {
    final eff = SwapEffect()
      ..applyRemoteConfig(<String, dynamic>{'se_pulse_gain': 0.30});
    final seen = <String>[];
    eff.drawGate = (c, src) {
      seen.add(src);
      return c;
    };

    // Plain fill, no pulse.
    eff.paint(_canvas(), _size, _base, _other, _settings(), 16.7);
    expect(seen, <String>['swap']);

    // Pulse fill.
    seen.clear();
    eff.debugTriggerPulse();
    eff.paint(_canvas(), _size, _base, _other, _settings(), 16.7);
    expect(seen, <String>['pulse'],
        reason: 'the path the old painter-level guard could not see');
  });

  test('the gate decides what is drawn, not the effect', () {
    final eff = SwapEffect();
    // A gate that returns something else must be what lands on the canvas; if
    // the effect drew its own value the guard could not hold a colour back.
    var got = const Color(0x00000000);
    eff.drawGate = (c, src) {
      got = c;
      return const Color(0xFFFF0000);
    };
    eff.paint(_canvas(), _size, _base, _other, _settings(), 16.7);
    expect(got, _base, reason: 'the gate is offered the real value');
    expect(eff.debugFillColour, const Color(0xFFFF0000),
        reason: 'and what it returns is what fills the screen');
  });

  group('a pulse train denser than 3/s is cut', () {
    /// WCAG counts a general flash as a luminance SWING, so this counts swings
    /// of at least [dl] in the drawn series, not frames over a fixed level. A
    /// train too fast for the pulse to decay is a raised PLATEAU, which is not
    /// a flash and must not be counted as one.
    List<int> swingTimes(List<double> ls, List<int> ts, double dl) {
      final out = <int>[];
      if (ls.isEmpty) return out;
      var maxSeen = ls.first;
      var minSeen = ls.first;
      var rising = true;
      for (var i = 0; i < ls.length; i++) {
        final l = ls[i];
        if (rising) {
          if (l > maxSeen) {
            maxSeen = l;
          } else if (maxSeen - l >= dl) {
            out.add(ts[i]);
            rising = false;
            minSeen = l;
          }
        } else {
          if (l < minSeen) {
            minSeen = l;
          } else if (l - minSeen >= dl) {
            rising = true;
            maxSeen = l;
          }
        }
      }
      return out;
    }

    /// The most flashes inside ANY 1000 ms window, which is the quantity WCAG
    /// 2.3.1 actually limits. A 4 s average cannot say this: 13 over 4 s is
    /// 3.25/s, and 3.25 means at least one second held four.
    int worstSlidingSecond(List<int> times) {
      var worst = 0;
      for (final a in times) {
        var n = 0;
        for (final b in times) {
          if (b >= a && b < a + 1000) n++;
        }
        if (n > worst) worst = n;
      }
      return worst;
    }

    /// 4 s of 60 fps paint with a pulse fired every [periodMs]. Returns the
    /// TIME of every WCAG general flash that reached the screen.
    List<int> flashTimes({
      required int periodMs,
      required double pulseGain,
      bool limited = false,
    }) {
      final lim = FlashLimiter()
        ..applyRemoteConfig(<String, dynamic>{
          'fl_enabled': 1,
          'fl_max_per_s': 3,
          'fl_delta_l': 0.10,
        });
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_pulse_gain': pulseGain});
      var now = 0;
      if (limited) eff.drawGate = (colour, _) => lim.admit(colour, now);
      final ls = <double>[];
      final ts = <int>[];
      var nextPulseMs = 0;
      const frameMs = 1000.0 / 60.0;
      for (var t = 0.0; t < 4000; t += frameMs) {
        now = t.round();
        if (now >= nextPulseMs) {
          eff.debugTriggerPulse();
          nextPulseMs += periodMs;
        }
        eff.paint(_canvas(), _size, _base, _other, _settings(), frameMs);
        ls.add(FlashLimiter.relativeLuminance(eff.debugFillColour));
        ts.add(now);
      }
      return swingTimes(ls, ts, 0.10);
    }

    int flashesIn4s({
      required int periodMs,
      required double pulseGain,
      bool limited = false,
    }) =>
        flashTimes(
          periodMs: periodMs,
          pulseGain: pulseGain,
          limited: limited,
        ).length;

    test('at the clamp maximum a 5 Hz train breaches WCAG, ungated', () {
      // se_pulse_gain clamps to [0, 0.6], so 0.6 is the worst a single database
      // row can do. Ungated, the pulse path has no rate floor of its own on an
      // unlocked clock, and this is what that costs.
      final t = flashTimes(periodMs: 200, pulseGain: 0.60);
      expect(t.length, 20);
      expect(worstSlidingSecond(t), 5,
          reason: 'five in a sliding second, against a budget of three');
    });

    test('the gate cuts every rate above the budget', () {
      // Measured on the drawn series, not on what the limiter believes it
      // admitted. Both numbers are here because only the first is the claim
      // and only the second is the experience.
      const cases = <int, List<int>>{
        //  period : [ungated, gated]
        167: [0, 0], // too fast to decay: a plateau, not a flash
        200: [20, 6],
        250: [16, 12],
        300: [13, 7],
        400: [10, 8],
      };
      for (final e in cases.entries) {
        expect(flashesIn4s(periodMs: e.key, pulseGain: 0.60), e.value[0],
            reason: 'ungated, period ${e.key}ms');
        expect(
            flashesIn4s(periodMs: e.key, pulseGain: 0.60, limited: true),
            e.value[1],
            reason: 'gated, period ${e.key}ms');
      }
    });

    test('KNOWN GAP: the sliding-second bound is not yet guaranteed', () {
      // What the limiter bounds is ADMITS per sliding second. What a viewer
      // experiences is SWINGS of the drawn luminance, and with a decaying
      // source the two are not one-to-one: a refused rise still reaches the
      // screen later, as the request decays into range, so the swing count can
      // exceed the admit count.
      //
      // Measured worst sliding second on the DRAWN series, gain 0.60:
      //
      //   167 ms -> 0   200 ms -> 2   250 ms -> 4   300 ms -> 4   400 ms -> 3
      //
      // Two rates still put FOUR general flashes into one second against a
      // budget of three. This test asserts the measurement, not a guarantee,
      // so the gap cannot quietly close or quietly widen. It is recorded as
      // open (§14.-1a: an unobservable or unmet guard is written down, never
      // assumed).
      const worst = <int, int>{167: 0, 200: 2, 250: 4, 300: 4, 400: 3};
      for (final e in worst.entries) {
        expect(
            worstSlidingSecond(
                flashTimes(periodMs: e.key, pulseGain: 0.60, limited: true)),
            e.value,
            reason: 'pulse period ${e.key}ms');
      }
      // The gate never makes it worse, and at 250 ms it does not make the WORST
      // second better either — it only thins the total (16 -> 12). That is the
      // sharpest statement of the gap: a limiter that bounds admits can move
      // flashes around inside a second without removing one.
      for (final period in <int>[200, 250, 300, 400]) {
        final gated = worstSlidingSecond(
            flashTimes(periodMs: period, pulseGain: 0.60, limited: true));
        final free =
            worstSlidingSecond(flashTimes(periodMs: period, pulseGain: 0.60));
        expect(gated, lessThanOrEqualTo(free), reason: 'period ${period}ms');
      }
      expect(
          worstSlidingSecond(
              flashTimes(periodMs: 250, pulseGain: 0.60, limited: true)),
          worstSlidingSecond(flashTimes(periodMs: 250, pulseGain: 0.60)),
          reason: '250 ms: the worst second is unchanged by the gate');
    });

    test('below the budget the gate barely touches it', () {
      // 2.5 Hz. Charging BOTH directions (see FlashLimiter.admit) means 3
      // transitions per second, i.e. 1.5 up-down pairs, so even a 2.5 Hz train
      // is trimmed a little. That is the stricter of the two defensible
      // readings of WCAG 2.3.1 and the one this product already shipped.
      expect(flashesIn4s(periodMs: 400, pulseGain: 0.60), 10);
      expect(flashesIn4s(periodMs: 400, pulseGain: 0.60, limited: true), 8);
    });

    test('at gain 0.30 the VSM already bounds it, and that is a FINDING '
        'rather than the guarantee', () {
      // Measured, not assumed: at gain 0.30 the whitening never produces more
      // than 2.5 flashes/s at ANY trigger rate, because the VSM (hold 150 ms,
      // decayK 5.5) cannot fall far enough between pulses. Above 3.3 Hz the
      // screen sits on a raised plateau, which is not a flash at all.
      //
      // Written down because it is exactly the kind of fact that turns into a
      // false guarantee: it holds for THIS gain, THIS decay and THIS colour,
      // and `se_pulse_gain`, `se_pulse_saturate` and the palette are all
      // remote. The bound that survives all three is the gate.
      expect(flashesIn4s(periodMs: 167, pulseGain: 0.30), 0);
      expect(flashesIn4s(periodMs: 200, pulseGain: 0.30), 0);
      expect(flashesIn4s(periodMs: 250, pulseGain: 0.30), 0);
      expect(flashesIn4s(periodMs: 300, pulseGain: 0.30), 0);
      expect(flashesIn4s(periodMs: 400, pulseGain: 0.30), 10,
          reason: '2.5 per second, legal, and left alone');
    });

    test('se_pulse_gain = 0 leaves nothing for the guard to do', () {
      // The state the fleet is in today. Recorded so the tests above cannot be
      // read as "the pulse is dangerous now" - it is dangerous one row away.
      expect(flashesIn4s(periodMs: 200, pulseGain: 0.0), 0);
    });
  });
}

