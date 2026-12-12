// test/audio/tempo_range_fold_test.dart — trf_enabled (issue-111).
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/tempo_range_fold.dart';
import 'package:flutter_test/flutter_test.dart';

TempoRangeFold _on() => TempoRangeFold()..applyRemoteConfig({'trf_enabled': 1});

double _f(TempoRangeFold t, double bpm, [double lo = 80, double hi = 192]) =>
    t.fold(bpm, minBpm: lo, maxBpm: hi);

void main() {
  test('off by default: out-of-range tempo passes untouched', () {
    final t = TempoRangeFold();
    expect(_f(t, 44), 44);
    expect(_f(t, 211.3), 211.3);
    expect(t.folds, 0);
  });

  test('field values from session 25996a56 fold onto a beat of the music', () {
    final t = _on();
    expect(_f(t, 44.0), 88.0); // 25:13-28:00, published 44 from bex
    expect(_f(t, 211.3), closeTo(105.65, 1e-9)); // 26:50
    expect(_f(t, 48.0), 96.0);
    expect(t.folds, 3);
  });

  test('in range is bit-exact and not counted, rails included', () {
    final t = _on();
    for (final v in [80.0, 80.0000001, 123.456, 191.99, 192.0]) {
      expect(_f(t, v), v);
    }
    expect(t.folds, 0);
  });

  test('no tempo (0, negative, NaN, infinity) passes through', () {
    final t = _on();
    expect(_f(t, 0), 0);
    expect(_f(t, -5), -5);
    expect(_f(t, double.nan).isNaN, isTrue);
    expect(_f(t, double.infinity), double.infinity);
    expect(t.folds, 0);
  });

  test('extreme values land inside after several octaves', () {
    final t = _on();
    expect(_f(t, 10), 80); // 10 * 8
    expect(_f(t, 1600), 100); // 1600 / 16
    expect(_f(t, 1e-6), inInclusiveRange(80, 192));
    expect(_f(t, 1e9), inInclusiveRange(80, 192));
  });

  test('rails narrower than an octave: never published outside them', () {
    final t = _on();
    // 80..100: e.g. 70 doubles to 140, over the band; the nearer rail wins.
    for (var v = 20.0; v < 400; v += 0.7) {
      expect(_f(t, v, 80, 100), inInclusiveRange(80, 100), reason: 'bpm $v');
    }
  });

  test('broken rails (inverted, zero) never change the tempo', () {
    final t = _on();
    expect(_f(t, 44, 120, 100), 44);
    expect(_f(t, 44, 0, 192), 44);
    expect(_f(t, 44, 80, double.nan), 44);
  });

  test('config: >= 0.5 is on, below is off, absent keeps the value', () {
    final t = TempoRangeFold();
    t.applyRemoteConfig({'trf_enabled': 0.5});
    expect(t.enabled, isTrue);
    t.applyRemoteConfig({});
    expect(t.enabled, isTrue);
    t.applyRemoteConfig({'trf_enabled': 0.49});
    expect(t.enabled, isFalse);
  });

  test('reset keeps the session counter', () {
    final t = _on();
    _f(t, 44);
    t.reset();
    expect(t.folds, 1);
    expect(_f(t, 44), 88);
  });

  test('AudioAnalyzer fans trf_enabled out', () {
    final a = AudioAnalyzer();
    expect(a.rangeFold.enabled, isFalse);
    a.applyRemoteConfig({'trf_enabled': 1, 'bpm_range_min': 90, 'bpm_range_max': 180});
    expect(a.rangeFold.enabled, isTrue);
    a.applyRemoteConfig({'trf_enabled': 0});
    expect(a.rangeFold.enabled, isFalse);
  });

  test('wobble on the lower rail (79.9 <-> 80.1) does not flap 2x', () {
    final t = _on();
    final out = [for (var i = 0; i < 200; i++) _f(t, i.isEven ? 79.9 : 80.1)];
    for (var i = 1; i < out.length; i++) {
      expect(out[i] / out[i - 1], inInclusiveRange(0.98, 1.02), reason: 'frame $i');
    }
    expect(out.first, closeTo(159.8, 1e-9));
  });

  test('wobble on the upper rail (191.8 <-> 192.3) does not flap 2x', () {
    final t = _on();
    final out = [for (var i = 0; i < 200; i++) _f(t, i.isEven ? 192.3 : 191.8)];
    for (var i = 1; i < out.length; i++) {
      expect(out[i] / out[i - 1], inInclusiveRange(0.98, 1.02), reason: 'frame $i');
    }
  });

  test('field case 44 -> 88: once the source itself is right, it is published as is', () {
    final t = _on();
    expect(_f(t, 44), 88);
    expect(_f(t, 88), 88); // not 176: 88 is far from the rail, memory drops
    expect(_f(t, 211.3), closeTo(105.65, 1e-9));
    expect(_f(t, 105), 105); // not 52.5
  });

  test('octave memory is released past the hysteresis band', () {
    final t = _on();
    expect(_f(t, 79), 158);
    expect(_f(t, 82), 164); // inside 80..82.4: kept
    expect(_f(t, 83), 83); // past it: released
    expect(_f(t, 81), 81); // no memory any more
  });

  test('no octave memory when the band is narrower than an octave', () {
    final t = _on();
    expect(_f(t, 70, 80, 120), inInclusiveRange(80, 120));
    expect(_f(t, 81, 80, 120), 81);
  });

  test('reset and flag toggle clear the octave memory', () {
    final t = _on();
    _f(t, 79);
    t.reset();
    expect(_f(t, 81), 81);
    _f(t, 79);
    t.applyRemoteConfig({'trf_enabled': 0});
    t.applyRemoteConfig({'trf_enabled': 1});
    expect(_f(t, 81), 81);
  });

  test('a no-tempo frame (song gap) clears the octave memory', () {
    final t = _on();
    expect(_f(t, 70), 140); // song A
    _f(t, 0); // gap
    expect(_f(t, 81), 81); // song B in the hysteresis window, not 162
    expect(_f(t, 200), 100);
    _f(t, -1);
    expect(_f(t, 190), 190);
  });

  test('memory never publishes outside the rails (factor 4 / 0.25)', () {
    final t = _on();
    expect(_f(t, 30), 120); // factor 4
    final v = _f(t, 81); // 81 * 4 = 324 would leave the rails
    expect(v, inInclusiveRange(80, 192));
    expect(_f(t, 700), 175); // factor 0.25
    expect(_f(t, 190), inInclusiveRange(80, 192)); // 47.5 would leave them
  });
}
