import 'package:crowd/audio/show_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives the engine at 50 Hz and keeps the last state.
class _Run {
  final engine = ShowStateEngine()..applyRemoteConfig({'sst_enabled': 1});
  double now = 0;
  late ShowState s;
  int hits = 0; // in the last play()
  double maxStep = 0; // largest level change between two frames

  void play(
    double seconds, {
    double rms = 0.2,
    double? low, // raw bass; follows the loudness unless given
    bool silent = false,
    bool breath = false,
    double sureness = 1,
    double? conf, // the beat model
  }) {
    hits = 0;
    for (var t = 0.0; t < seconds * 1000; t += 20) {
      final before = now == 0 ? ShowStateEngine.normalLevel : s.level;
      s = engine.update(
        nowMs: now,
        rms: rms,
        silent: silent,
        low: low ?? rms * 500,
        breath: breath,
        bpm: 128,
        sureness: sureness,
        modelConf: conf,
      );
      if (s.hit) hits++;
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

  test('a much louder section goes to full slowly and stays there', () {
    final r = _Run()..play(10);
    r.maxStep = 0;
    r.play(12, rms: 0.3);
    expect(r.s.level, closeTo(ShowStateEngine.fullLevel, 1e-9));
    expect(r.maxStep, lessThanOrEqualTo(0.15 * 0.02 + 1e-9));
  });

  test('stepping up to loud is a short peak, rare, then plain loud', () {
    final r = _Run()..play(10);
    var peakS = 0.0;
    final starts = <double>[];
    var was = false;
    void watch(double seconds, double rms) {
      for (var i = 0; i < seconds * 10; i++) {
        r.play(0.1, rms: rms);
        final on = r.s.light == ShowLight.peak;
        if (on) peakS += 0.1;
        if (on && !was) starts.add(r.now);
        was = on;
      }
    }

    watch(14, 0.3);
    expect(starts, hasLength(1));
    expect(peakS, closeTo(ShowStateEngine.peakMs / 1000, 0.3));
    expect(r.s.light, ShowLight.full);
    // Up and down as fast as the engine allows: never two peaks close together.
    for (var k = 0; k < 8; k++) {
      watch(12, 0.1);
      watch(12, 0.35);
    }
    expect(starts.length, greaterThan(1));
    for (var i = 1; i < starts.length; i++) {
      expect(starts[i] - starts[i - 1],
          greaterThanOrEqualTo(ShowStateEngine.peakGapMs));
    }
  });

  test('small differences in loudness do not move the light at all', () {
    final r = _Run()..play(20);
    r.maxStep = 0;
    for (var i = 0; i < 40; i++) {
      r.play(1 + (i % 3), rms: 0.2 * (0.85 + 0.075 * (i % 5)));
    }
    expect(r.maxStep, 0);
    expect(r.s.level, ShowStateEngine.normalLevel);
  });

  test('a light follows a punch only with a beat and music above quiet', () {
    ShowState state({bool noPulse = false, ShowLight light = ShowLight.usual}) =>
        ShowState(
            mode: ShowMode.values.first,
            sure: 1,
            level: 1,
            sinceMs: 0,
            punch: true,
            noPulse: noPulse,
            light: light);
    expect(state().litPunch, isTrue);
    expect(state(light: ShowLight.calm).litPunch, isTrue);
    expect(state(noPulse: true).litPunch, isFalse);
    expect(state(light: ShowLight.open).litPunch, isFalse);
  });

  test('a sudden hit is a punch, at most one a second; steady music is not', () {
    final r = _Run();
    var punches = 0;
    var was = false;
    void watch(double seconds, double rms) {
      for (var i = 0; i < seconds * 50; i++) {
        r.play(0.02, rms: rms);
        if (r.s.punch && !was) punches++;
        was = r.s.punch;
      }
    }

    watch(20, 0.2);
    expect(punches, 0);
    watch(0.4, 0.6);
    expect(punches, 1);
    // Four hits inside one second count once.
    watch(8, 0.15);
    punches = 0;
    for (var i = 0; i < 4; i++) {
      watch(0.12, 0.6);
      watch(0.12, 0.1);
    }
    expect(punches, 1);
  });

  test('the punch comes on the very frame of the hit', () {
    final r = _Run()..play(20);
    r.play(0.02, rms: 0.6);
    expect(r.s.punch, isTrue);
  });

  test('a steady slow kick is no punch, whatever its shape', () {
    for (final bpm in [50, 60, 75, 90, 120]) {
      for (final decay in [false, true]) {
        final r = _Run();
        var punches = 0;
        var was = false;
        final beat = 60000 / bpm;
        for (var t = 0.0; t < 40000; t += 20) {
          final in_ = t % beat;
          final rms = decay
              ? 0.05 + 0.5 * (in_ < 400 ? 1 - in_ / 400 : 0)
              : (in_ < 100 ? 0.6 : 0.05);
          r.play(0.02, rms: rms);
          if (t > 10000 && r.s.punch && !was) punches++;
          was = r.s.punch;
        }
        expect(punches, 0, reason: '$bpm $decay');
      }
    }
  });

  test('the beat goes: rest low and wait; the first hit changes at once, '
      'the drop light follows 0.6 s later', () {
    final r = _Run()..play(20);
    r.play(3, rms: 0.05);
    expect(r.s.mode, ShowMode.quietBeforeDrop);
    expect(r.s.holds, isTrue);
    expect(r.s.level, lessThan(0.60));
    expect(r.s.allowsChange(r.now, r.now - 60000), isFalse);
    final before = r.s.level;
    r.play(0.02, rms: 0.3);
    expect(r.hits, 1);
    expect(r.s.holds, isFalse);
    expect(r.s.showsDrop, isFalse, reason: 'not confirmed yet');
    r.play(0.4, rms: 0.3);
    expect(r.s.level, lessThan(before + 0.1));
    r.play(0.8, rms: 0.3);
    expect(r.s.showsDrop, isTrue);
    expect(r.s.level, greaterThan(0.92));
  });

  test('a loud riser without low end is waited out too', () {
    final r = _Run()..play(20);
    r.play(4, rms: 0.25, low: 2);
    expect(r.s.holds, isTrue);
    expect(r.hits, 0);
    r.play(0.02);
    expect(r.hits, 1);
  });

  test('a stray hit costs one change and no drop light', () {
    final r = _Run()..play(20);
    r.play(3, rms: 0.05);
    r.play(0.1, rms: 0.3);
    expect(r.hits, 1);
    r.play(0.7, rms: 0.05);
    expect(r.s.showsDrop, isFalse);
    expect(r.s.level, lessThan(0.70));
  });

  test('a stray hit does not spend the real one', () {
    final r = _Run()..play(20);
    r.play(3, rms: 0.05);
    r.play(0.1, rms: 0.3);
    r.play(1.5, rms: 0.05);
    r.play(0.02, rms: 0.3);
    expect(r.hits, 1);
  });

  test('gaps between kicks are not a wait', () {
    final r = _Run()..play(20);
    var hits = 0;
    for (var i = 0; i < 20; i++) {
      r.play(0.3, rms: 0.3);
      hits += r.hits;
      r.play(0.2, rms: 0.02);
      hits += r.hits;
    }
    expect(hits, 0);
    expect(r.s.mode, ShowMode.normal);
  });

  test('after a change to a quieter song no drop light appears', () {
    for (final gain in [0.4, 0.3]) {
      final r = _Run()..play(60);
      for (var i = 0; i < 200; i++) {
        r.play(0.1, rms: 0.3 * gain);
        r.play(0.4, rms: 0.18 * gain);
        expect(r.s.showsDrop, isFalse, reason: 'gain $gain');
      }
    }
  });

  test(
    'a beat that does not come back ends the wait in calm, not in the dark',
    () {
      final r = _Run()..play(20);
      r.play(10, rms: 0.05);
      expect(r.s.holds, isTrue);
      r.play(8, rms: 0.05);
      expect(r.s.mode, ShowMode.calm);
      expect(r.s.holds, isFalse);
      expect(r.s.level, greaterThan(0.4));
      expect(r.s.allowsChange(r.now, r.now - 8000), isTrue);
    },
  );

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
    expect(r.s.level, closeTo(ShowStateEngine.calmLevel, 0.001));
    expect(r.s.allowsChange(r.now, r.now - 2000), isFalse);
    expect(r.s.allowsChange(r.now, r.now - 8000), isTrue);
  });

  test('an unsure tempo raises the bar, never stops; sure again is free', () {
    final r = _Run()..play(20);
    r.play(20, sureness: 0);
    expect(r.s.mode, ShowMode.normal);
    expect(r.s.level, closeTo(0.50, 0.02));
    expect(r.s.allowsChange(r.now, r.now - 7000), isFalse);
    expect(r.s.allowsChange(r.now, r.now - 8000), isTrue);
    r.play(0.02, sureness: 0.45);
    expect(r.s.allowsChange(r.now, r.now - 4100), isFalse, reason: 'no flip');
    r.play(0.02, sureness: 0.8);
    expect(r.s.allowsChange(r.now, r.now - 100), isTrue);
  });

  test('the wait and the first hit win over an unsure tempo', () {
    final r = _Run()..play(20);
    r.play(3, rms: 0.05, sureness: 0);
    expect(r.s.holds, isTrue);
    r.play(0.02, rms: 0.3, sureness: 0);
    expect(r.hits, 1);
    expect(r.s.allowsChange(r.now, r.now - 100), isTrue);
    r.play(2, rms: 0.3, sureness: 0);
    expect(r.s.allowsChange(r.now, r.now - 100), isTrue, reason: 'just back');
  });

  test('a refused flash budget leaves only the slow glide', () {
    final r = _Run()..play(20);
    r.engine.chargeFast = (_) => false;
    r.play(3, rms: 0.05);
    r.maxStep = 0;
    r.play(1.5, rms: 0.3);
    expect(r.maxStep, lessThanOrEqualTo(0.15 * 0.02 + 1e-9));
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

  group('sst_flow_enabled: no waiting while music plays', () {
    _Run flow([Map<String, dynamic> cfg = const {}]) =>
        _Run()..engine.applyRemoteConfig({'sst_flow_enabled': 1, ...cfg});

    test('off by default: an unsure tempo still raises the bar', () {
      final r = _Run()..play(20);
      r.play(10, sureness: 0);
      expect(r.s.barGapMs, ShowStateEngine.calmGapMs);
    });

    test('loud music with bass keeps its pace through an unsure tempo', () {
      final r = flow()..play(20);
      r.play(12, sureness: 0);
      expect(r.s.barGapMs, 0);
    });

    test('talk (no low end) after music still raises the bar', () {
      final r = flow()..play(20);
      r.play(30, low: 5, sureness: 0);
      expect(r.s.allowsChange(r.now, r.now - 3000), isFalse);
    });

    test('talk that was never a tempo raises the bar', () {
      final r = flow()..play(20, sureness: 0);
      expect(r.s.barGapMs, ShowStateEngine.calmGapMs);
    });

    test('without a sure tempo for 30 s the bar comes back', () {
      final r = flow()..play(20);
      r.play(45, sureness: 0);
      expect(r.s.barGapMs, ShowStateEngine.calmGapMs);
    });

    test('the wait ends at sst_wait_ms; loud music is normal again, and the '
        'returning bass still counts', () {
      final r = flow()..play(20);
      r.play(4, low: 5, sureness: 0.4);
      expect(r.s.holds, isTrue);
      r.play(7, low: 5, sureness: 0.4);
      r.play(0.1, low: 5, sureness: 0.7);
      expect(r.s.holds, isFalse);
      expect(r.s.mode, ShowMode.normal);
      r.play(0.5);
      expect(r.hits, 1);
    });

    test('a clear beat with some low end back ends the wait after 4 s', () {
      final r = flow()..play(20);
      r.play(2, low: 5);
      r.play(4, low: 60);
      expect(r.s.holds, isFalse);
      expect(r.s.mode, ShowMode.normal);
    });

    test('a 15 s riser with a snare roll is waited for until sst_wait_ms', () {
      final r = flow()..play(20);
      r.play(7, low: 5, sureness: 0.9);
      expect(r.s.holds, isTrue);
      r.play(8, low: 5, sureness: 0.9);
      expect(r.s.holds, isFalse);
      r.play(0.5);
      expect(r.hits, 1);
    });

    test('a riser with no clear beat is still waited for', () {
      final r = flow()..play(20);
      r.play(7, low: 5, sureness: 0.3);
      expect(r.s.holds, isTrue);
    });

    test('a quiet wait that runs out is calm, not normal', () {
      final r = flow()..play(20);
      r.play(10, rms: 0.05, sureness: 0);
      expect(r.s.mode, ShowMode.calm);
    });

    test('a shorter sst_sure_memory_ms brings the bar back sooner', () {
      final r = flow({'sst_sure_memory_ms': 8000})..play(20);
      r.play(20, sureness: 0);
      expect(r.s.barGapMs, ShowStateEngine.calmGapMs);
    });

    test('a short clear cut holds nothing and its return hits at once', () {
      final r = flow()..play(20);
      r.play(2.2, low: 5, sureness: 0.3);
      expect(r.s.holds, isFalse);
      r.play(0.5);
      expect(r.hits, 1);
    });

    test('a short shallow dip holds nothing and forces no hit', () {
      final r = flow()..play(20);
      r.play(2.2, low: 18, sureness: 0.3);
      expect(r.s.holds, isFalse);
      r.play(0.5);
      expect(r.hits, 0);
    });

    test('very quiet music with a clear beat does not turn calm', () {
      final r = flow()..play(20, rms: 0.003);
      r.play(10, rms: 0.003, silent: true);
      expect(r.s.mode, isNot(ShowMode.calm));
      r.play(5, rms: 0.0005, silent: true, sureness: 0);
      expect(r.s.mode, ShowMode.calm);
    });

    test('a song gap turns calm and the next song is no drop, though sureness '
        'still reads high', () {
      final r = flow()..play(20);
      r.play(4, rms: 0.001, silent: true);
      expect(r.s.mode, ShowMode.calm);
      r.play(2);
      expect(r.s.mode, isNot(ShowMode.drop));
    });

    test('with sound, changes are never spaced further than 4 s', () {
      final r = flow()..play(20, sureness: 0);
      expect(r.s.barGapMs, ShowStateEngine.calmGapMs);
      expect(r.s.allowsChange(r.now, r.now - 4100), isTrue);
      final off = _Run()..play(20, sureness: 0);
      expect(off.s.allowsChange(off.now, off.now - 4100), isFalse);
    });

    test('sst_wait_ms is clamped', () {
      final r = flow({'sst_wait_ms': 10})..play(20);
      r.play(3.5, low: 5, sureness: 0.3);
      expect(r.s.holds, isTrue);
    });
  });

  group('sst_quiet_enabled: softer music keeps going', () {
    _Run quiet() => _Run()
      ..engine.applyRemoteConfig({
        'sst_flow_enabled': 1,
        'sst_quiet_enabled': 1,
      });

    test('a quieter passage is no wait and not calm, at every moment', () {
      final r = quiet()..play(20);
      for (var i = 0; i < 300; i++) {
        r.play(0.1, rms: 0.05, sureness: 0);
        // The first seconds are still the loud part's loudness.
        if (i > 35) {
          expect(r.s.mode, ShowMode.normal, reason: 'at ${i / 10} s');
          expect(r.s.allowsChange(r.now, r.now - 2000), isTrue);
        }
      }
    });

    test('off, the same passage is calm', () {
      final r = _Run()..engine.applyRemoteConfig({'sst_flow_enabled': 1});
      r.play(20);
      r.play(20, rms: 0.05, sureness: 0);
      expect(r.s.mode, ShowMode.calm);
    });

    test('the loud part after it lands as a hit', () {
      final r = quiet()..play(20);
      r.play(10, rms: 0.05);
      r.play(0.5);
      expect(r.hits, 1);
    });

    test('a loud riser with no low end is still waited for', () {
      final r = quiet()..play(20);
      r.play(5, low: 5, sureness: 0.3);
      expect(r.s.holds, isTrue);
    });

    test('silence is still calm and over', () {
      final r = quiet()..play(20);
      r.play(5, rms: 0.001, silent: true);
      expect(r.s.mode, ShowMode.calm);
      expect(r.s.over, isTrue);
    });

    test('no pulse: the model hears no beat in the sound', () {
      final r = quiet()..play(20, conf: 0.9);
      expect(r.s.noPulse, isFalse);
      r.play(0.6, conf: 0);
      expect(r.s.noPulse, isFalse, reason: 'one weak answer is not enough');
      r.play(1, conf: 0);
      expect(r.s.noPulse, isTrue);
      expect(r.s.allowsChange(r.now, r.now - 2000), isTrue,
          reason: 'a change on a beat still passes');
      r.play(0.02, conf: 0.8);
      expect(r.s.noPulse, isFalse, reason: 'the beat is back at once');
    });

    test('no pulse: the brightness moves, slowly', () {
      final r = quiet()..play(20, conf: 0.9);
      r.maxStep = 0;
      var lo = 1.0, hi = 0.0;
      for (var i = 0; i < 100; i++) {
        r.play(0.2, conf: 0);
        if (r.s.level < lo) lo = r.s.level;
        if (r.s.level > hi) hi = r.s.level;
      }
      r.play(3, conf: 0.9);
      expect(hi - lo, greaterThan(0.10));
      expect(r.maxStep * 5, lessThan(0.02), reason: 'per 100 ms');
    });

    test('no pulse is no word for silence, or for a phone with no model', () {
      final r = quiet()..play(20, conf: 0.9);
      r.play(10, rms: 0.001, silent: true, conf: 0);
      expect(r.s.noPulse, isFalse);
      final none = quiet()..play(30);
      expect(none.s.noPulse, isFalse);
      final off = _Run()..play(30, conf: 0);
      expect(off.s.noPulse, isFalse);
    });

    /// Seconds of [seconds] in which the music counts as over.
    double over(_Run r, double seconds, void Function(int i) play) {
      var n = 0;
      for (var i = 0; i < seconds * 10; i++) {
        play(i);
        if (r.s.over) n++;
      }
      return n / 10;
    }

    test('an outro far under the music, with its low end, is not over', () {
      // 2026-12-24, Flash, 6138 s: 0.035 after full scale, in a silent room.
      final r = quiet()
        ..play(4, rms: 0.0003, silent: true)
        ..play(30, rms: 0.5);
      final s = over(r, 60, (_) => r.play(0.1, rms: 0.035, sureness: 0));
      expect(s, lessThan(3));
      expect(r.s.allowsChange(r.now, r.now - 2000), isTrue);
      r.play(5, rms: 0.0003, silent: true);
      expect(r.s.over, isTrue, reason: 'and then it ends');
    });

    test('talk and applause after the music are still over', () {
      final talk = quiet()
        ..play(4, rms: 0.0003, silent: true)
        ..play(30, rms: 0.5);
      // Words of 0.6 s with pauses, even with as much low end as the music.
      // Later the engine takes any lasting level for the music, as before.
      final t = over(talk, 25, (i) {
        talk.play(0.1, rms: i % 10 < 6 ? 0.05 : 0.002, sureness: 0);
      });
      expect(t, greaterThan(15));
      final claps = quiet()
        ..play(4, rms: 0.0003, silent: true)
        ..play(30, rms: 0.5);
      final c = over(claps, 25, (i) {
        claps.play(0.1, rms: i.isEven ? 0.05 : 0.04, low: 5, sureness: 0);
      });
      expect(c, greaterThan(15));
    });

    test('a microphone that gives zeros says nothing about the room', () {
      final r = quiet()
        ..play(6, rms: 0.01)
        ..play(30, rms: 0.5)
        ..play(3, rms: 0, silent: true);
      final s = over(r, 60, (_) => r.play(0.1, rms: 0.012, sureness: 0));
      expect(s, greaterThan(40));
    });

    test('a humming room is over: it is no louder than its own floor', () {
      final r = quiet()
        ..play(6, rms: 0.01)
        ..play(30, rms: 0.5);
      final s = over(r, 60, (_) => r.play(0.1, rms: 0.012, sureness: 0));
      expect(s, greaterThan(45));
    });

    test('a level near the limit does not flap', () {
      final r = quiet()..play(30);
      r.play(10, rms: 0.08);
      var modes = 0;
      var last = r.s.mode;
      for (var i = 0; i < 100; i++) {
        r.play(0.1, rms: i.isEven ? 0.11 : 0.13);
        if (r.s.mode != last) modes++;
        last = r.s.mode;
      }
      expect(modes, lessThanOrEqualTo(1));
    });
  });

  group('sst_steady_level_enabled: few brightness changes', () {
    _Run steady() => _Run()
      ..engine.applyRemoteConfig({'sst_steady_level_enabled': 1});

    test('a dip of a few seconds does not dim', () {
      final r = steady()..play(20);
      r.play(7, rms: 0.12);
      expect(r.s.level, closeTo(ShowStateEngine.normalLevel, 0.01));
      final off = _Run()..play(20);
      off.play(7, rms: 0.08);
      expect(off.s.level, lessThan(ShowStateEngine.normalLevel - 0.05));
    });

    test('a long, clearly quieter part dims', () {
      final r = steady()..play(20);
      r.play(20, rms: 0.08);
      expect(r.s.level, closeTo(ShowStateEngine.calmLevel, 0.01));
    });

    test('the return after a long break is still a drop', () {
      final r = steady()..play(20);
      r.play(6, rms: 0.05);
      r.play(1.2);
      expect(r.s.mode, ShowMode.drop);
    });

    test('the return after a short dip is no drop', () {
      final r = steady()..play(20);
      r.play(1.5, low: 5);
      r.play(1.2);
      expect(r.s.mode, isNot(ShowMode.drop));
    });
  });

  group('scg_enabled: without a beat only the brightness moves', () {
    _Run run() => _Run()
      ..engine.applyRemoteConfig({
        'sst_flow_enabled': 1,
        'sst_quiet_enabled': 1,
        'sst_steady_level_enabled': 1,
        'scg_enabled': 1,
      });

    test('off, a missing beat locks and slows nothing', () {
      final r = _Run()
        ..play(20)
        ..play(10, rms: 0.1, sureness: 0);
      expect(r.s.locked, isFalse);
      expect(r.s.slow, isFalse);
      expect(r.s.noForced, isFalse);
      expect(r.s.guarded, isFalse);
    });

    test('talking after music: no change is allowed, however long', () {
      final r = run()
        ..play(20)
        ..play(5, rms: 0.1, low: 10, sureness: 0);
      for (var i = 0; i < 60; i++) {
        r.play(1, rms: i.isEven ? 0.12 : 0.05, low: 10, sureness: 0);
        expect(r.s.locked, isTrue, reason: 'second $i');
        expect(r.s.noForced, isTrue);
        expect(r.s.allowsChange(r.now, r.now - 60000), isFalse);
      }
    });

    test('the brightness breathes slowly while locked, with no jump', () {
      final r = run()
        ..play(20)
        ..play(15, rms: 0.1, low: 10, sureness: 0);
      r.maxStep = 0;
      var lo = 1.0, hi = 0.0;
      for (var i = 0; i < 80; i++) {
        r.play(0.2, rms: 0.1, low: 10, sureness: 0);
        if (r.s.level < lo) lo = r.s.level;
        if (r.s.level > hi) hi = r.s.level;
      }
      expect(hi - lo, greaterThan(0.08), reason: 'it must be seen to move');
      expect(r.maxStep * 5, lessThan(0.02), reason: 'per 100 ms');
    });

    test('the returning first hit opens it on the same frame', () {
      final r = run()
        ..play(30)
        ..play(12, rms: 0.05, low: 5, sureness: 0);
      expect(r.s.locked, isTrue);
      r.play(0.04, sureness: 0);
      expect(r.hits, 1);
      expect(r.s.locked, isFalse);
      expect(r.s.allowsChange(r.now, r.now - 1000), isTrue);
    });

    test('talking before any music opens for no loud word', () {
      final r = run()..play(3, rms: 0.05, low: 5, sureness: 0);
      for (var i = 0; i < 20; i++) {
        r.play(1.2, rms: 0.01, low: 1, sureness: 0);
        r.play(0.6, rms: 0.2, low: 60, sureness: 0);
        expect(r.s.locked, isTrue, reason: 'word $i');
      }
    });

    test('a doubtful beat: a change every four beats at most', () {
      final r = run()
        ..play(20)
        ..play(6, sureness: 0.55);
      expect(r.s.slow, isTrue);
      expect(r.s.locked, isFalse);
      const beat = 60000 / 128;
      expect(r.s.allowsChange(r.now, r.now - 2 * beat), isFalse);
      expect(r.s.allowsChange(r.now, r.now - 4 * beat), isTrue);
    });

    test('a doubtful beat with no grid: the brightness still moves', () {
      final r = run()
        ..play(20)
        ..play(4, sureness: 0.55);
      expect(r.s.slow && !r.s.locked, isTrue);
      var lo = 1.0, hi = 0.0;
      for (var i = 0; i < 40; i++) {
        r.play(0.2, sureness: 0.55);
        if (r.s.level < lo) lo = r.s.level;
        if (r.s.level > hi) hi = r.s.level;
      }
      expect(hi - lo, greaterThan(0.08));
    });

    test('a late frame makes no jump of a drop', () {
      final r = run()
        ..play(30)
        ..play(5, rms: 0.05, low: 5)
        ..play(0.66, rms: 0.3);
      final before = r.s.level;
      r.now += 230;
      r.play(0.02, rms: 0.3);
      expect(r.s.showsDrop, isTrue);
      expect(r.s.level - before, lessThanOrEqualTo(0.08));
    });

    test('a drop lifts the light by no more than 0.08 in 100 ms', () {
      final r = run()
        ..play(30)
        ..play(5, rms: 0.05, low: 5);
      r.maxStep = 0;
      r.play(4, rms: 0.3);
      expect(r.s.level, greaterThan(0.9));
      expect(r.maxStep, lessThanOrEqualTo(0.08 / 5 + 1e-9));
    });

    test('a late frame during fast window never plunges brightness > 0.08', () {
      final r = run()
        ..play(30)
        ..play(5, rms: 0.05, low: 5)
        ..play(0.66, rms: 0.3);
      // Reach high brightness inside the 1000 ms _moving window, then drop
      // target via sudden quiet/low loss + 250 ms late frame.
      r.play(0.40, rms: 0.3);
      final before = r.s.level;
      r.now += 250;
      r.play(0.02, rms: 0.01, low: 0, sureness: 0);
      expect((r.s.level - before).abs(), lessThanOrEqualTo(0.08));
    });
  });
}
