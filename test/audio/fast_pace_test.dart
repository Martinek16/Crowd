import 'package:crowd/audio/fast_pace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FastPace on() => FastPace()..applyRemoteConfig({'fe_fast_pace': 1});

  /// Feeds [secs] seconds at 50 Hz from [from] ms; returns the end time.
  double feed(FastPace f, double from, double secs,
      {double rms = 0.3,
      double bpm = 140,
      double conf = 0.9,
      bool gappy = false,
      List<bool>? log}) {
    var t = from;
    for (var i = 0; i < secs * 50; i++) {
      t += 20;
      f.update(
          nowMs: t,
          rms: gappy && i % 3 != 0 ? 0 : rms,
          bpm: bpm,
          confidence: conf);
      log?.add(f.active);
    }
    return t;
  }

  test('fe_fast_double: a model that keeps naming double time speeds it up', () {
    for (final key in [0, 1]) {
      final f = on()..applyRemoteConfig({'fe_fast_double': key});
      var t = 0.0;
      for (var i = 0; i < 30 * 50; i++) {
        t += 20;
        // One reading in eight is something else.
        f.update(
            nowMs: t,
            rms: 0.3,
            bpm: 107,
            confidence: 0.85,
            modelBpm: i % 8 == 0 ? 120 : 214,
            modelConf: 0.6);
      }
      expect(f.active, key == 1);
    }
  });

  test('fe_fast_double: the double needs 8 s only; a short one does nothing',
      () {
    FastPace f() => on()
      ..applyRemoteConfig({'fe_fast_double': 1, 'fe_fast_in_s': 30});
    void play(FastPace p, double secs) {
      var t = 0.0;
      for (var i = 0; i < secs * 50; i++) {
        t += 20;
        p.update(
            nowMs: t,
            rms: 0.3,
            bpm: 90,
            confidence: 0.85,
            modelBpm: 180,
            modelConf: 0.6);
      }
    }

    final short = f();
    play(short, 9); // a calm intro that reads double
    expect(short.active, isFalse);
    final long = f();
    play(long, 16);
    expect(long.active, isTrue);
  });

  test('off by default', () {
    final f = FastPace();
    feed(f, 0, 30);
    expect(f.active, isFalse);
  });

  test('on only after 8 s of loud, fast, sure music', () {
    final f = on();
    var t = feed(f, 0, 7);
    expect(f.active, isFalse);
    feed(f, t, 3);
    expect(f.active, isTrue);
  });

  test('slow, unsure or too fast music never switches on', () {
    for (final (bpm, conf) in [(110.0, 0.9), (140.0, 0.7), (175.0, 0.9)]) {
      final f = on();
      feed(f, 0, 30, bpm: bpm, conf: conf);
      expect(f.active, isFalse, reason: '$bpm $conf');
    }
  });

  test('twice a slow tempo just heard is not fast music', () {
    final f = on();
    final t = feed(f, 0, 5, bpm: 76);
    feed(f, t, 20, bpm: 152);
    expect(f.active, isFalse);
  });

  group('the model names another tempo now and then', () {
    /// 140 BPM shown, loud and sure, for [secs]; for the half second from
    /// second [at] on the model names [model].
    FastPace play(double secs, double at, double model,
        {double conf = 0.9, double shown = 140}) {
      final f = on();
      for (var t = 0.0; t < secs * 1000; t += 20) {
        final odd = t >= at * 1000 && t < at * 1000 + 500;
        f.update(
            nowMs: t,
            rms: 0.3,
            bpm: shown,
            confidence: 0.9,
            modelBpm: odd ? model : shown,
            modelConf: odd ? conf : 0.9);
      }
      return f;
    }

    test('half of the shown one: never fast, and fast stops at once', () {
      expect(play(30, 5, 70).active, isFalse);
      expect(play(20.5, 20, 70).active, isFalse);
    });

    test('forgotten after a minute', () {
      expect(play(60, 5, 70).active, isFalse);
      expect(play(80, 5, 70).active, isTrue);
    });

    test('unsure, another tempo or a half out of range changes nothing', () {
      expect(play(30, 5, 70, conf: 0.7).active, isTrue);
      expect(play(20.5, 20, 93).active, isTrue);
      expect(play(30, 5, 0).active, isTrue);
      expect(play(20.5, 20, 59, shown: 126).active, isTrue);
    });
  });

  test('a short dip does not switch off; a long quiet part does', () {
    final f = on();
    var t = feed(f, 0, 20);
    t = feed(f, t, 4, rms: 0.05);
    expect(f.active, isTrue);
    t = feed(f, t, 4);
    t = feed(f, t, 12, rms: 0.05);
    expect(f.active, isFalse);
  });

  test('silence switches off within a second', () {
    final f = on();
    final t = feed(f, 0, 20);
    feed(f, t, 1, rms: 0);
    expect(f.active, isFalse);
  });

  test('empty frames between kicks are not silence', () {
    final f = on();
    feed(f, 0, 30, gappy: true);
    expect(f.active, isTrue);
  });

  test('wobbling loudness around the limit does not flip back and forth', () {
    final f = on();
    final log = <bool>[];
    var t = feed(f, 0, 20, log: log);
    for (var i = 0; i < 60; i++) {
      t = feed(f, t, 1, rms: i.isEven ? 0.3 : 0.18, log: log);
    }
    var flips = 0;
    for (var i = 1; i < log.length; i++) {
      if (log[i] != log[i - 1]) flips++;
    }
    expect(flips, 1);
  });
}
