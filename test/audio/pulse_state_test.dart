import 'dart:math';

import 'package:crowd/audio/pulse_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// 21 ms frames of 6 bands. [drumAt] says whether a beat attack (kick + hat:
/// four bands jump) falls in the frame; [noteAt] whether a sung/played note
/// (one mid band jumps) does.
class _Feed {
  _Feed(this.s);
  final PulseState s;
  double t = 0;
  final _rng = Random(7);

  void run(double untilMs, {double? bpm, bool drums = false, bool notes = false}) {
    final beat = bpm == null ? 1e9 : 60000 / bpm;
    var nextBeat = (t / beat).ceil() * beat;
    var nextNote = t + 150 + _rng.nextDouble() * 600;
    while (t < untilMs) {
      final b = List<double>.filled(6, 0.1);
      if (drums && t >= nextBeat) {
        b[0] = b[1] = b[4] = b[5] = 0.9;
        nextBeat += beat;
      }
      if (notes && t >= nextNote) {
        b[2 + _rng.nextInt(2)] = 0.8;
        nextNote = t + 150 + _rng.nextDouble() * 900; // irregular, like a melody
      }
      s.onFrame(nowMs: t, bands: b, bpm: bpm ?? 120);
      t += 21;
    }
  }
}

void main() {
  PulseState on() => PulseState()..applyRemoteConfig({'calm_enabled': 1});

  test('off by default: never calm, whatever it hears', () {
    final s = PulseState();
    _Feed(s).run(20000, notes: true);
    expect(s.pulse, isTrue);
    expect(s.calm, isFalse);
  });

  test('a steady beat stays PULSE, even with a melody on top', () {
    final s = on();
    _Feed(s).run(30000, bpm: 124, drums: true, notes: true);
    expect(s.calm, isFalse);
    expect(s.calmEntries, 0);
  });

  test('drums stop, the melody goes on: CALM within window + hold + one measure', () {
    final s = on();
    final f = _Feed(s)..run(20000, bpm: 120, drums: true, notes: true);
    expect(s.calm, isFalse);
    f.run(20000 + 3000 + 500 + 750, notes: true);
    expect(s.calm, isTrue, reason: 'clarity ${s.clarity}');
  });

  test('irregular notes alone never make a PULSE', () {
    final s = on();
    final f = _Feed(s)..run(8000, notes: true);
    expect(s.calm, isTrue);
    f.run(60000, notes: true);
    expect(s.calm, isTrue);
    expect(s.calmExits, 0, reason: 'a melody is not a beat');
  });

  test('the beat comes back: PULSE after four even attacks, not a refilled window', () {
    final s = on();
    final f = _Feed(s)
      ..run(15000, bpm: 120, drums: true)
      ..run(25000, notes: true);
    expect(s.calm, isTrue);
    f.run(25000 + 4 * 500 + 100, bpm: 120, drums: true);
    expect(s.calm, isFalse);
  });

  test('silence is not a pulse', () {
    final s = on();
    final f = _Feed(s)..run(15000, bpm: 128, drums: true);
    f.run(30000);
    expect(s.calm, isTrue);
  });

  test('reset goes back to the start state (calm_start: calm until the beat is heard)', () {
    final s = on();
    _Feed(s).run(10000, bpm: 120, drums: true);
    expect(s.calm, isFalse);
    s.reset();
    expect(s.calm, isTrue);
    final s2 = PulseState()..applyRemoteConfig({'calm_start': 0, 'calm_enabled': 1});
    expect(s2.calm, isFalse, reason: 'calm_start 0 starts in PULSE');
  });

  test('calm_start: a beat from the first second is PULSE within ~4 beats', () {
    final s = on();
    expect(s.calm, isTrue);
    _Feed(s).run(4 * 500 + 100, bpm: 120, drums: true);
    expect(s.calm, isFalse);
  });

  test('config is clamped', () {
    final s = PulseState()
      ..applyRemoteConfig({'calm_enabled': 1, 'calm_lo': -3, 'calm_hi': 9, 'calm_window_ms': 1, 'calm_broad_bands': 40, 'calm_fast_min_ms': 10});
    expect(s.lo, 0.05);
    expect(s.hi, 0.95);
    expect(s.windowMs, 1500);
    expect(s.broadBands, 6);
    expect(s.fastMinMs, 120);
  });

  test('calm_require_bass: acoustic guitar strumming without bass stays in NO PULSE', () {
    final s = PulseState()
      ..applyRemoteConfig({'calm_enabled': 1, 'calm_require_bass': 1, 'calm_broad_bands': 2});

    // Simulate 16th-note steel-string acoustic guitar strumming (bands 2..5 jumping rhythmically)
    double t = 0;
    while (t < 5000) {
      final b = List<double>.filled(6, 0.05);
      // Strum every 172 ms (16th notes at ~87 BPM)
      if ((t % 172) < 21) {
        b[2] = 0.7; // Low Mid
        b[3] = 0.8; // Mid
        b[4] = 0.7; // High Mid
        b[5] = 0.6; // High
        // Notice bands 0 and 1 are 0.05 (no bass/kick!)
      }
      s.onFrame(nowMs: t, bands: b, bpm: 174);
      t += 21;
    }

    // Because there is no low-end (bands 0/1) rise, requireBass prevents pulse declaration
    expect(s.calm, isTrue, reason: 'Acoustic guitar strumming without bass must stay in NO PULSE');
  });
}
