// QA break tests for issue-92 (tempo_jump_hold, alt_split, brt_max_step).
// Each test states the property it expects; a failing test is a finding.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/tempo_jump_hold.dart';
import 'package:crowd/core/alt_split.dart';
import 'package:crowd/features/visualizer/brightness_steps.dart';

TempoJumpHold _on({double hold = 4000, double stable = 8000, int scope = 0}) =>
    TempoJumpHold()
      ..applyRemoteConfig({
        'tjh_enabled': 1,
        'tjh_hold_ms': hold,
        'tjh_stable_ms': stable,
        'tjh_scope': scope,
      });

void main() {
  group('TempoJumpHold', () {
    test('OFF is the identity for any sequence (dark-launch parity)', () {
      final h = TempoJumpHold();
      final rng = Random(7);
      for (var t = 0; t < 20000; t += 25) {
        final bpm = rng.nextBool() ? 0.0 : 60 + rng.nextDouble() * 140;
        expect(h.onFrame(nowMs: t.toDouble(), bpm: bpm), bpm);
      }
      expect(h.suppressed + h.adopted, 0);
    });

    test('a steady new alias tempo is adopted within holdMs (+ one frame)', () {
      final h = _on();
      var t = 0.0;
      for (; t < 10000; t += 25) {
        h.onFrame(nowMs: t, bpm: 128);
      }
      final start = t;
      double out = 128;
      for (; t < start + 6000; t += 25) {
        out = h.onFrame(nowMs: t, bpm: 192);
        if (out == 192) break;
      }
      expect(out, 192);
      expect(t - start, lessThanOrEqualTo(4025));
    });

    test('BREAK: new tempo alternating between two alias values is adopted '
        'within 2*holdMs', () {
      // Upstream settles on a new song at 3:2 but its voters flip between the
      // 3:2 (192) and 4:3 (170.7) reading every 3 s (both > 4 % apart).
      final h = _on();
      var t = 0.0;
      for (; t < 10000; t += 25) {
        h.onFrame(nowMs: t, bpm: 128);
      }
      final start = t;
      double out = 128;
      var adoptedAt = -1.0;
      while (t < start + 120000) {
        final bpm = (((t - start) ~/ 3000).isEven) ? 192.0 : 170.7;
        out = h.onFrame(nowMs: t, bpm: bpm);
        if (out != 128 && adoptedAt < 0) adoptedAt = t - start;
        t += 25;
      }
      expect(adoptedAt, inInclusiveRange(0, 8000),
          reason: 'still publishing the OLD tempo 120 s into the new song');
    });

    test('BREAK: one stray frame at the old tempo must not restart the hold '
        'forever', () {
      final h = _on();
      var t = 0.0;
      for (; t < 10000; t += 25) {
        h.onFrame(nowMs: t, bpm: 128);
      }
      final start = t;
      var adoptedAt = -1.0;
      var k = 0;
      while (t < start + 60000) {
        final stray = (k++ % 120) == 0; // one frame in 3 s
        final out = h.onFrame(nowMs: t, bpm: stray ? 128 : 192);
        if (out == 192 && adoptedAt < 0) adoptedAt = t - start;
        t += 25;
      }
      expect(adoptedAt, inInclusiveRange(0, 8000),
          reason: 'a correct new tempo was held for the whole minute');
    });

    test('BREAK: re-enabling (alt_b block 2) must not hold a stale tempo', () {
      final h = _on();
      var t = 0.0;
      for (; t < 10000; t += 25) {
        h.onFrame(nowMs: t, bpm: 128);
      }
      h.applyRemoteConfig({'tjh_enabled': 0}); // A block
      for (var i = 0; i < 12000; i++) {
        h.onFrame(nowMs: t, bpm: 192); // five minutes of a different song
        t += 25;
      }
      h.applyRemoteConfig({'tjh_enabled': 1}); // B block again
      expect(h.onFrame(nowMs: t, bpm: 192), 192,
          reason: 'first B frame published the pre-A tempo (128)');
    });

    test('suppressed flicker: 4 s alias excursion never reaches the output', () {
      final h = _on();
      var t = 0.0;
      for (; t < 10000; t += 25) {
        h.onFrame(nowMs: t, bpm: 128);
      }
      for (var i = 0; i < 100; i++) {
        expect(h.onFrame(nowMs: t, bpm: 170.7), 128);
        t += 25;
      }
      expect(h.onFrame(nowMs: t, bpm: 128), 128);
      // counted once the source has stayed back for 1 s (a stray frame is not a return)
      expect(h.suppressed, 0);
      for (var i = 0; i < 41; i++) {
        t += 25;
        h.onFrame(nowMs: t, bpm: 128);
      }
      expect(h.suppressed, 1);
    });

    test('backwards clock does not wedge the hold', () {
      final h = _on();
      for (var t = 0.0; t < 10000; t += 25) {
        h.onFrame(nowMs: t, bpm: 128);
      }
      // clock restarts at 0 without reset()
      var out = 0.0;
      for (var t = 0.0; t < 9000; t += 25) {
        out = h.onFrame(nowMs: t, bpm: 192);
      }
      expect(out, 192);
    });
  });

  group('AltSplit', () {
    Map<String, dynamic> row() => {
          'alt_period_min': 5,
          'alt_b': {'tjh_enabled': 1},
          'tjh_enabled': 0,
        };

    test('A block leaves the row alone, B block overlays, back to A restores',
        () {
      const p = 5 * 60000;
      final a = row();
      expect(AltSplit.apply(a, 1000).$1, 0);
      expect(a['tjh_enabled'], 0);
      final b = row();
      expect(AltSplit.apply(b, p + 1).$1, 1);
      expect(b['tjh_enabled'], 1);
      final a2 = row();
      expect(AltSplit.apply(a2, 2 * p + 1).$1, 0);
      expect(a2['tjh_enabled'], 0);
      final r = AltSplit.apply(row(), p + 10);
      expect(r.$3, 2 * p - (p + 10));
    });

    test('BREAK: a row key that is JSON null cannot be undone, must refuse',
        () {
      final cfg = <String, dynamic>{
        'alt_period_min': 5,
        'alt_b': {'tjh_enabled': 1},
        'tjh_enabled': null,
      };
      expect(AltSplit.apply(cfg, 0).$2, AltSplit.stateRefused,
          reason: 'row null != number: A block cannot restore the key');
    });

    test('BREAK: row value that is a bool/string cannot be undone either', () {
      final cfg = <String, dynamic>{
        'alt_period_min': 5,
        'alt_b': {'tjh_enabled': 1},
        'tjh_enabled': 'off',
      };
      expect(AltSplit.apply(cfg, 0).$2, AltSplit.stateRefused);
    });

    test('nested alt_b object does not break DspParams-style numeric scans',
        () {
      final cfg = row();
      var n = 0;
      cfg.forEach((k, v) {
        if (v is num) n++;
      });
      expect(n, 2);
    });

    test('negative / huge elapsed, period 1 and 30', () {
      expect(AltSplit.apply(row(), -5).$1, 0);
      final c = row()..['alt_period_min'] = 99;
      expect(AltSplit.apply(c, 30 * 60000 + 1).$1, 1); // clamped to 30
    });
  });

  group('brt_max_step', () {
    test('BREAK: write gate eps >= max step must not freeze the panel', () {
      // Mirrors _writeBrightness: limit -> smooth follows limited -> admit.
      final b = BrightnessSteps()
        ..applyRemoteConfig({'brt_max_step': 0.01, 'brt_write_eps': 0.05});
      var smooth = 0.20;
      var shown = smooth;
      b.admit(smooth);
      for (var i = 0; i < 400; i++) {
        var v = smooth + (0.60 - smooth) * 0.25;
        final lim = b.limit(v);
        if (lim != v) {
          v = lim;
          smooth = lim;
        } else {
          smooth = v;
        }
        if (b.admit(v)) shown = v;
      }
      expect(shown, greaterThan(0.5),
          reason: 'panel stuck at $shown: each limited write is inside eps');
    });
  });
}
