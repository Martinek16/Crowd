// test/audio/tempo_jump_hold_test.dart — tjh_* (issue-92).
import 'package:crowd/audio/tempo_jump_hold.dart';
import 'package:flutter_test/flutter_test.dart';

TempoJumpHold _on([Map<String, dynamic> extra = const {}]) =>
    TempoJumpHold()..applyRemoteConfig({'tjh_enabled': 1, ...extra});

/// Feeds [bpmAt] at 30 Hz from [fromMs] to [toMs]; returns the published series.
List<double> _run(TempoJumpHold h, double Function(double t) bpmAt,
    double fromMs, double toMs) {
  final out = <double>[];
  for (var t = fromMs; t < toMs; t += 33) {
    out.add(h.onFrame(nowMs: t, bpm: bpmAt(t)));
  }
  return out;
}

void main() {
  test('off by default: every value passes', () {
    final h = TempoJumpHold();
    expect(h.onFrame(nowMs: 0, bpm: 120), 120);
    expect(h.onFrame(nowMs: 20000, bpm: 160), 160);
  });

  test('field ping-pong: 120 → 160 (4:3) for 3 s and back is never published', () {
    final h = _on();
    final out = _run(h, (t) => (t >= 20000 && t < 23000) ? 160 : 120, 0, 40000);
    expect(out.every((v) => v == 120), isTrue);
    expect(h.suppressed, 1);
    expect(h.adopted, 0);
    expect(h.lastTo, 160);
  });

  test('a real 3:2 change is adopted after the hold, not before', () {
    final h = _on({'tjh_hold_ms': 4000});
    final out = _run(h, (t) => t >= 20000 ? 180 : 120, 0, 30000);
    final firstNew = out.indexWhere((v) => v == 180) * 33.0;
    expect(firstNew, greaterThanOrEqualTo(24000 - 33));
    expect(firstNew, lessThan(24100));
    expect(out.last, 180);
    expect(h.adopted, 1);
  });

  test('before the published tempo is stable, a jump passes at once', () {
    final h = _on({'tjh_stable_ms': 8000});
    final out = _run(h, (t) => t >= 3000 ? 160 : 120, 0, 4000);
    expect(out.last, 160);
  });

  test('scope 0 leaves octaves and non-alias changes alone', () {
    final h = _on();
    _run(h, (t) => 120, 0, 20000);
    expect(h.onFrame(nowMs: 20000, bpm: 240), 240);
    _run(h, (t) => 240, 20033, 40000);
    expect(h.onFrame(nowMs: 40000, bpm: 300), 300); // 1.25: no alias
  });

  test('scope 1 holds octaves, scope 2 holds any change > 15 %', () {
    final h1 = _on({'tjh_scope': 1});
    _run(h1, (t) => 120, 0, 20000);
    expect(h1.onFrame(nowMs: 20000, bpm: 60), 120);
    final h2 = _on({'tjh_scope': 2});
    _run(h2, (t) => 120, 0, 20000);
    expect(h2.onFrame(nowMs: 20000, bpm: 150), 120);
    expect(h2.onFrame(nowMs: 20033, bpm: 130), 130); // 8 %: passes
  });

  test('slow drift inside ±4 % per frame is tracked, never held', () {
    final h = _on();
    final out = _run(h, (t) => 120 + t / 1000, 0, 30000);
    expect(out.last, closeTo(149.97, 0.1));
  });

  test('a candidate that wanders restarts its hold', () {
    final h = _on({'tjh_hold_ms': 4000});
    _run(h, (t) => 120, 0, 20000);
    // 160 for 3 s, then 180 (another alias of 120) for 3 s: neither held 4 s.
    final out = _run(h, (t) => t < 23000 ? 160 : 180, 20000, 26000);
    expect(out.every((v) => v == 120), isTrue);
  });

  test('reset forgets the published tempo', () {
    final h = _on();
    _run(h, (t) => 120, 0, 20000);
    h.reset();
    expect(h.onFrame(nowMs: 20000, bpm: 160), 160);
  });

  group('octave hold (issue-101)', () {
    // iPhone 96533e53: 88 <-> 174 every 5-10 s. Field row: scope 1, hold 2 s,
    // stable 20 s.
    const field = {'tjh_scope': 1, 'tjh_hold_ms': 2000, 'tjh_stable_ms': 20000};
    double pingPong(double t) =>
        t < 10000 ? 88 : (((t - 10000) ~/ 6000).isEven ? 174 : 88);

    test('field row alone: the ping-pong is published (the defect)', () {
      final out = _run(_on(field), pingPong, 0, 60000);
      expect(out.where((v) => v == 174).length, greaterThan(500));
    });

    test('octave keys: the ping-pong never reaches the grid', () {
      final h = _on({...field, 'tjh_oct_hold_ms': 8000, 'tjh_oct_stable_ms': 3000});
      final out = _run(h, pingPong, 0, 60000);
      expect(out.every((v) => v == 88), isTrue);
      expect(h.suppressed, greaterThanOrEqualTo(3));
      expect(h.adopted, 0);
    });

    test('a real octave change is adopted after the octave hold, not before', () {
      final h = _on({...field, 'tjh_oct_hold_ms': 8000, 'tjh_oct_stable_ms': 3000});
      final out = _run(h, (t) => t >= 10000 ? 176 : 88, 0, 30000);
      final firstNew = out.indexWhere((v) => v == 176) * 33.0;
      expect(firstNew, greaterThanOrEqualTo(18000 - 33));
      expect(firstNew, lessThan(18100));
      expect(out.last, 176);
      expect(h.adopted, 1);
    });

    test('an excursion that flickers is still released by 2 x octave hold', () {
      final h = _on({...field, 'tjh_oct_hold_ms': 4000, 'tjh_oct_stable_ms': 0});
      _run(h, (t) => 88, 0, 5000);
      // 171 / 179 (both within 4 % of x2, 4.7 % apart) alternate every 3 s:
      // each is a new candidate that never holds 4 s and never goes back to 88.
      final out = _run(h, (t) => (t ~/ 3000).isEven ? 171.0 : 179.0, 5000, 20000);
      final firstOff = out.indexWhere((v) => v != 88) * 33.0 + 5000;
      expect(firstOff, greaterThanOrEqualTo(13000 - 33));
      expect(firstOff, lessThanOrEqualTo(13000 + 66));
    });

    test('QA: an alias blip late in an octave excursion still has to hold', () {
      final h = _on({...field, 'tjh_oct_hold_ms': 8000, 'tjh_oct_stable_ms': 0});
      _run(h, (t) => 88, 0, 5000);
      // 5 s at 176 (octave, held), then a single noisy 117 frame (4:3 of 88).
      _run(h, (t) => 176, 5000, 10000);
      expect(h.onFrame(nowMs: 10000, bpm: 117), 88,
          reason: 'a 1-frame 4:3 candidate must not pass on the octave excursion age');
    });

    test('scope 0 ignores the octave keys', () {
      final h = _on({'tjh_oct_hold_ms': 8000, 'tjh_oct_stable_ms': 0});
      _run(h, (t) => 88, 0, 20000);
      expect(h.onFrame(nowMs: 20000, bpm: 176), 176);
    });

    test('3:2 / 4:3 keep the general hold and stability', () {
      final h = _on({...field, 'tjh_oct_hold_ms': 8000, 'tjh_oct_stable_ms': 0});
      // Published 120 for 5 s only: under 20 s, a 4:3 jump passes at once.
      _run(h, (t) => 120, 0, 5000);
      expect(h.onFrame(nowMs: 5000, bpm: 160), 160);
      final h2 = _on({...field, 'tjh_oct_hold_ms': 8000});
      final out = _run(h2, (t) => t >= 20000 ? 180 : 120, 0, 25000);
      final firstNew = out.indexWhere((v) => v == 180) * 33.0;
      expect(firstNew, lessThan(22100)); // 2 s, not 8 s
    });

    test('octave keys are clamped; 0 / negative mean "inherit"', () {
      final h = TempoJumpHold()
        ..applyRemoteConfig({'tjh_oct_hold_ms': 1, 'tjh_oct_stable_ms': 1e9});
      expect(h.octHoldMs, 500);
      expect(h.octStableMs, 60000);
      h.applyRemoteConfig({'tjh_oct_hold_ms': 0, 'tjh_oct_stable_ms': -5});
      expect(h.octHoldMs, 0);
      expect(h.octStableMs, -1);
    });
  });

  test('config is clamped', () {
    final h = TempoJumpHold()
      ..applyRemoteConfig({
        'tjh_hold_ms': 1,
        'tjh_stable_ms': 1e9,
        'tjh_scope': 9,
      });
    expect(h.holdMs, 500);
    expect(h.stableMs, 60000);
    expect(h.scope, 2);
    expect(h.enabled, isFalse);
  });
}
