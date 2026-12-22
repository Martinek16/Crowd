import 'package:crowd/audio/show_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives the engine at 50 Hz and keeps the last state.
class _Run {
  final engine = ShowStateEngine()..applyRemoteConfig({'sst_enabled': 1});
  double now = 0;
  late ShowState s;
  double maxStep = 0; // largest level change between two frames

  void play(
    double seconds, {
    double rms = 0.2,
    bool silent = false,
    bool breath = false,
    bool drop = false,
    bool calm = false,
    double calmSure = 0,
  }) {
    var first = true;
    for (var t = 0.0; t < seconds * 1000; t += 20) {
      final before = now == 0 ? ShowStateEngine.normalLevel : s.level;
      s = engine.update(
        nowMs: now,
        rms: rms,
        silent: silent,
        dropEdge: drop && first,
        breath: breath,
        bpm: 128,
        calm: calm,
        calmSure: calmSure,
      );
      first = false;
      final d = (s.level - before).abs();
      if (d > maxStep) maxStep = d;
      now += 20;
    }
  }
}

void main() {
  test('off by default, on by sst_enabled', () {
    expect(ShowStateEngine().enabled, isFalse);
    expect(_Run().engine.enabled, isTrue);
  });

  test('starts at 70 %, not at full, and stays there on steady music', () {
    final r = _Run()..play(0.02);
    expect(r.s.level, closeTo(0.70, 0.001));
    r.play(30);
    expect(r.s.mode, ShowMode.normal);
    expect(r.s.level, closeTo(0.70, 0.01));
  });

  test('a louder section raises the light slowly, never to full', () {
    final r = _Run()..play(10);
    r.maxStep = 0;
    r.play(8, rms: 0.3);
    expect(r.s.level, inExclusiveRange(0.76, 0.86));
    // 0.12 per second at 50 Hz.
    expect(r.maxStep, lessThanOrEqualTo(0.12 * 0.02 + 1e-9));
  });

  test('breath before a drop sinks the light and holds, then the drop lifts it',
      () {
    final r = _Run()..play(20);
    r.play(3, rms: 0.05, breath: true);
    expect(r.s.mode, ShowMode.quietBeforeDrop);
    expect(r.s.holds, isTrue);
    expect(r.s.level, lessThan(0.60));
    expect(r.s.allowsChange(r.now, r.now - 60000), isFalse);
    r.play(0.6, rms: 0.3, drop: true);
    expect(r.s.mode, ShowMode.drop);
    expect(r.s.holds, isFalse);
    expect(r.s.showsDrop, isTrue);
    expect(r.s.level, greaterThan(0.92));
  });

  test('a drop with no quiet before it is not shown', () {
    final r = _Run()..play(20);
    r.play(2, drop: true);
    expect(r.s.mode, ShowMode.normal);
    expect(r.s.showsDrop, isFalse);
    expect(r.s.level, closeTo(0.70, 0.01));
  });

  test('a detector firing on every beat cannot pump the light', () {
    final r = _Run()..play(20);
    r.maxStep = 0;
    for (var i = 0; i < 60; i++) {
      r.play(0.47, drop: true);
    }
    expect(r.s.level, lessThan(0.82));
    expect(r.maxStep, lessThanOrEqualTo(0.12 * 0.02 + 1e-9));
  });

  test('after a much quieter song, false drops are not believed for long', () {
    final r = _Run()..play(60);
    r.play(60, rms: 0.08); // 40 % of the loudness, no quiet part
    var shown = 0;
    for (var i = 0; i < 15; i++) {
      r.play(0.5, rms: 0.08, drop: true);
      if (r.s.showsDrop) shown++;
      r.play(3.5, rms: 0.08);
    }
    expect(shown, 0);
  });

  test('right after a change to a quieter song, no false drop is shown', () {
    for (final gain in [0.4, 0.3]) {
      final r = _Run()..play(60);
      var shown = 0;
      for (var i = 0; i < 20; i++) {
        r.play(0.5, rms: 0.2 * gain, drop: true);
        if (r.s.showsDrop) shown++;
        r.play(3.5, rms: 0.2 * gain);
      }
      expect(shown, 0, reason: 'gain $gain');
    }
  });

  test('gaps between kicks are not a quiet part', () {
    final r = _Run()..play(20);
    for (var i = 0; i < 20; i++) {
      r.play(0.3, rms: 0.3);
      r.play(0.2, rms: 0.02, drop: true);
    }
    expect(r.s.mode, ShowMode.normal);
  });

  test('a breath that never ends stops holding after 8 s', () {
    final r = _Run()..play(20);
    r.play(9, rms: 0.05, breath: true);
    expect(r.s.holds, isFalse);
  });

  test('a breath without a quieter sound does nothing', () {
    final r = _Run()..play(20);
    r.play(3, breath: true);
    expect(r.s.mode, ShowMode.normal);
    expect(r.s.holds, isFalse);
  });

  test('silence turns calm, dims, and still lets a change through', () {
    final r = _Run()..play(20);
    r.play(20, rms: 0.001, silent: true);
    expect(r.s.mode, ShowMode.calm);
    expect(r.s.level, closeTo(0.40, 0.03));
    expect(r.s.allowsChange(r.now, r.now - 2000), isFalse);
    expect(r.s.allowsChange(r.now, r.now - 8000), isTrue);
  });

  test('a doubtful calm neither holds nor slows', () {
    final r = _Run()..play(10);
    r.play(5, calm: true, calmSure: 0.3);
    expect(r.s.calm, isFalse);
    expect(r.s.allowsChange(r.now, r.now - 100), isTrue);
  });

  test('a refused flash budget leaves only the slow glide', () {
    final r = _Run()..play(20);
    r.engine.chargeFast = (_) => false;
    r.play(3, rms: 0.05, breath: true);
    r.maxStep = 0;
    r.play(1, rms: 0.3, drop: true);
    expect(r.maxStep, lessThanOrEqualTo(0.12 * 0.02 + 1e-9));
  });

  test('fast moves are at least 2 s apart whatever the sound does', () {
    final r = _Run();
    final charged = <int>[];
    r.engine.chargeFast = (t) {
      charged.add(t);
      return true;
    };
    r.play(20);
    for (var i = 0; i < 40; i++) {
      r.play(0.3, rms: i.isEven ? 0.6 : 0.01);
    }
    for (var i = 1; i < charged.length; i++) {
      expect(charged[i] - charged[i - 1], greaterThanOrEqualTo(2000));
    }
  });

  test('bad numbers do not reach the level', () {
    final r = _Run()..play(1);
    r.play(1, rms: double.nan);
    expect(r.s.level.isFinite, isTrue);
    expect(r.s.level, inInclusiveRange(0.0, 1.0));
  });
}
