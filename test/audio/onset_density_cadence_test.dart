// Density-driven colour stride. The numbers played here are the ones measured
// in session cbaf02cf (Für Elise remix, 2026-08-15): the solo-piano intro ran
// 2.9–6.4 gated onsets per beat, the drum sections 0.4–1.6.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/onset_density_cadence.dart';

const _beatMs = 600.0; // 100 BPM, the tempo of the reported session
const _frameMs = 1000.0 / 60.0;

/// Runs [beats] beat intervals feeding [onsetsPerBeat] evenly spaced onsets.
double _play(
  OnsetDensityCadence c, {
  required double from,
  required int beats,
  required double onsetsPerBeat,
}) {
  var t = from;
  final end = from + beats * _beatMs;
  final gap = onsetsPerBeat > 0 ? _beatMs / onsetsPerBeat : double.infinity;
  var nextOnset = from + gap;
  while (t < end) {
    if (t >= nextOnset) {
      c.onOnset();
      nextOnset += gap;
    }
    c.update(nowMs: t, beatMs: _beatMs);
    t += _frameMs;
  }
  return t;
}

void main() {
  group('OnsetDensityCadence', () {
    test('disabled is inert', () {
      final c = OnsetDensityCadence();
      _play(c, from: 0, beats: 60, onsetsPerBeat: 6);
      expect(c.stride, 1);
    });

    test('sparse backbeat keeps colour on every beat', () {
      final c = OnsetDensityCadence()..enabled = true;
      _play(c, from: 0, beats: 80, onsetsPerBeat: 1.2);
      expect(c.stride, 1);
      expect(c.density, closeTo(1.2, 0.3));
    });

    test('piano sixteenths widen the cadence to the bar', () {
      final c = OnsetDensityCadence()..enabled = true;
      _play(c, from: 0, beats: 120, onsetsPerBeat: 5.0);
      expect(c.density, greaterThan(4.5));
      expect(c.stride, 4);
    });

    test('a density sitting exactly on a level stays at the lower stride', () {
      // 4.0 is inside the hysteresis band around the bar level: the cadence
      // only widens on evidence that clears the level, never on a tie.
      final c = OnsetDensityCadence()..enabled = true;
      _play(c, from: 0, beats: 120, onsetsPerBeat: 4.0);
      expect(c.stride, 2);
    });

    test('mid density lands on every other beat, not the bar', () {
      final c = OnsetDensityCadence()..enabled = true;
      _play(c, from: 0, beats: 120, onsetsPerBeat: 2.6);
      expect(c.stride, 2);
    });

    test('walks one level at a time', () {
      final c = OnsetDensityCadence()..enabled = true;
      var t = _play(c, from: 0, beats: 8, onsetsPerBeat: 6);
      expect(c.stride, 2, reason: 'first step is 1 → 2, never straight to 4');
      t = _play(c, from: t, beats: 40, onsetsPerBeat: 6);
      expect(c.stride, 4);
    });

    test('narrows again when the drums come in', () {
      final c = OnsetDensityCadence()..enabled = true;
      var t = _play(c, from: 0, beats: 120, onsetsPerBeat: 4.5);
      expect(c.stride, 4);
      t = _play(c, from: t, beats: 160, onsetsPerBeat: 1.0);
      expect(c.stride, 1);
    });

    test('density sitting on a level does not flap the stride', () {
      final c = OnsetDensityCadence()..enabled = true;
      var t = _play(c, from: 0, beats: 60, onsetsPerBeat: 2.0);
      final settled = c.stride;
      final changes = <int>[];
      for (var i = 0; i < 12; i++) {
        t = _play(c, from: t, beats: 8, onsetsPerBeat: i.isEven ? 1.9 : 2.1);
        changes.add(c.stride);
      }
      expect(changes.every((s) => s == settled), isTrue,
          reason: 'hysteresis band holds the cadence at $settled');
    });

    test('reset clears the measurement', () {
      final c = OnsetDensityCadence()..enabled = true;
      _play(c, from: 0, beats: 120, onsetsPerBeat: 5);
      expect(c.stride, 4);
      c.reset();
      expect(c.stride, 1);
      expect(c.density, 1.0);
    });

    test('remote config clamps', () {
      final c = OnsetDensityCadence()
        ..applyRemoteConfig({
          'se_density_cadence': 1.0,
          'se_density_alpha': 9.0,
          'se_density_hysteresis': -1.0,
          'se_density_dwell_ms': 99999.0,
        });
      expect(c.enabled, isTrue);
      expect(c.alpha, 1.0);
      expect(c.hysteresis, 0.0);
      expect(c.minDwellMs, 20000.0);
    });
  });
}
