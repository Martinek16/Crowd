import 'package:crowd/audio/master_clock_feed.dart';
import 'package:crowd/audio/single_master_clock.dart';
import 'package:flutter_test/flutter_test.dart';

/// issue-175: what the one clock may believe.
///
/// [Rig] plays a song at a real tempo and lets the model report it the way it
/// does on the phone: every 240 ms, and the same reading repeated on every
/// audio frame until the next one.
class Rig {
  Rig() {
    clock.applyRemoteConfig({'smc_enabled': 1});
  }

  final clock = SingleMasterClock();
  late final feed = MasterClockFeed(clock);

  double t = 0;
  double _readAt = -1e9;
  double? _bpm, _beatMs;
  double _said = 0.9;
  double sureness = 1;
  double conf = 0.9; // of the model

  /// Runs to [until]. [bpm] is the real tempo with a beat at [beat0]; [says]
  /// what the model names, [beside] how far (beats) it puts the beat.
  void run(
    double until, {
    required double bpm,
    double beat0 = 0,
    double? says,
    double beside = 0,
    bool model = true,
    double rms = 0.05,
    double kickAt = 0,
    void Function()? each,
  }) {
    final p = 60000.0 / bpm;
    for (; t < until; t += 20) {
      if (model && t - _readAt >= 240) {
        _readAt = t;
        final heard = t - 200;
        if (heard > beat0) {
          _bpm = says ?? bpm;
          _said = conf;
          _beatMs = beat0 + ((heard - beat0) / p).floor() * p + beside * p;
        }
      }
      final bass = ((t - beat0) / p - kickAt) % 1.0 < 0.1 ? 0.9 : 0.05;
      final age = !model || _beatMs == null
          ? null
          : t - _beatMs! - MasterClockFeed.modelLateMs;
      feed.onFrame(
        nowMs: t,
        rms: rms,
        modelBpm: age == null ? null : _bpm,
        modelConf: age == null ? null : _said,
        modelBeatAgeMs: age,
        modelDownAgeMs: null,
        trackerBpm: age == null ? null : _bpm,
        trackerBeatAgeMs: age ?? 0,
        trackerHalfBeats: false,
        fold: (b) => b,
        beatsPerBar: 4,
        bass: bass,
        sureness: sureness,
      );
      each?.call();
    }
  }

  /// Distance (ms) of the clock's beat from the real one.
  double off(double bpm, {double beat0 = 0}) {
    final p = 60000.0 / bpm;
    var d = (t - 20 - beat0) / p - clock.beatPhaseFrac;
    d -= d.roundToDouble();
    return d * p;
  }
}

void main() {
  test('smc_start_fold_bpm: a second high word in the first seconds is halved',
      () {
    final r = Rig()..clock.applyRemoteConfig({'smc_start_fold_bpm': 150});
    r.run(3000, bpm: 156);
    expect(r.clock.bpm, closeTo(78, 1));
    r.run(7000, bpm: 176);
    expect(r.clock.bpm, closeTo(88, 1));
  });

  test('smc_start_fold_bpm: a show that hears double time first starts at half',
      () {
    final r = Rig()..clock.applyRemoteConfig({'smc_start_fold_bpm': 160});
    r.run(3000, bpm: 188);
    expect(r.clock.bpm, closeTo(94, 1));
    // The model comes down by itself: nothing changes.
    r.run(9000, bpm: 94);
    expect(r.clock.bpm, closeTo(94, 1));
  });

  test('smc_start_fold_bpm: a song that is that fast gets there', () {
    final r = Rig()..clock.applyRemoteConfig({'smc_start_fold_bpm': 160});
    r.run(10000, bpm: 176);
    expect(r.clock.bpm, closeTo(88, 1));
    r.run(20000, bpm: 176);
    expect(r.clock.bpm, closeTo(176, 2));
  });

  test('a sure model alone does not start the show: the hits must be steady',
      () {
    final r = Rig()..clock.applyRemoteConfig({'smc_start_fold_bpm': 150});
    r.sureness = 0.4;
    r.run(8000, bpm: 176);
    expect(r.feed.locked(r.t), isFalse);
    expect(r.feed.holding(r.t), isTrue);
    expect(r.feed.doubts, isTrue);
    r.sureness = 0.8;
    r.run(9500, bpm: 130);
    expect(r.feed.locked(r.t), isTrue);
    expect(r.feed.doubts, isFalse);
    expect(r.clock.bpm, closeTo(130, 1));
    // Once it runs, the second witness is not asked again.
    r.sureness = 0.2;
    r.run(14000, bpm: 130);
    expect(r.feed.locked(r.t), isTrue);
  });

  test('the wait for steady hits ends', () {
    final r = Rig()..clock.applyRemoteConfig({'smc_start_fold_bpm': 150});
    r.sureness = 0.4;
    r.run(MasterClockFeed.startDoubtMaxMs + 500, bpm: 130);
    expect(r.feed.holding(r.t), isFalse);
    r.run(12500, bpm: 130);
    expect(r.feed.locked(r.t), isTrue);
  });

  test('smc_start_fold_bpm off: the second witness is not asked', () {
    final r = Rig()..sureness = 0.2;
    r.run(3000, bpm: 130);
    expect(r.feed.locked(r.t), isTrue);
  });

  test('smc_start_fold_bpm off (default): starts where the model says', () {
    final r = Rig()..run(3000, bpm: 188);
    expect(r.clock.bpm, closeTo(188, 2));
  });

  test('smc_no_model_hold_ms: waits longer for the model\'s first word', () {
    final r = Rig()..clock.applyRemoteConfig({'smc_no_model_hold_ms': 5000});
    r.run(4000, bpm: 120, model: false);
    expect(r.feed.holding(r.t), isTrue);
    r.run(5500, bpm: 120, model: false);
    expect(r.feed.holding(r.t), isFalse);
  });

  test('starts on two beats that agree, under 2 s, and not on one', () {
    final r = Rig();
    double? at;
    r.run(3000, bpm: 120, each: () {
      if (at == null && r.feed.locked(r.t)) at = r.t;
      if (at == null) expect(r.feed.holding(r.t), isTrue);
    });
    expect(at, isNotNull);
    expect(at, greaterThan(500));
    expect(at, lessThan(2000));
    expect(r.feed.holding(r.t), isFalse);
    expect(r.clock.bpm, closeTo(120, 1));
    expect(r.off(120).abs(), lessThan(15));
  });

  test('a start on weak readings is a guess: the first sure tempo replaces it',
      () {
    // halftime_140: 158 and 154 at confidence 0.24, then 143 at 1.0.
    Rig started(double conf) {
      final r = Rig()..conf = conf;
      while (!r.feed.locked(r.t) && r.t < 5000) {
        r.run(r.t + 20, bpm: 143, says: 154);
      }
      expect(r.feed.locked(r.t), isTrue);
      expect(r.clock.bpm, closeTo(154, 1));
      r.conf = 0.9;
      r.run(r.t + 260, bpm: 143);
      return r;
    }

    final guess = started(0.24);
    expect(guess.clock.bpm, closeTo(143, 0.5));
    guess.run(guess.t + 1000, bpm: 143);
    expect(guess.off(143).abs(), lessThan(25), reason: 'the lights glide');
    expect(started(0.9).clock.bpm, greaterThan(144.5),
        reason: 'a sure start is corrected slowly, as before');
  });

  test('only the start is a guess: later 7 % away is blended in', () {
    final r = Rig()..conf = 0.24;
    r.run(9000, bpm: 120); // no sure reading at all in the first seconds
    r.conf = 0.9;
    expect(r.clock.bpm, closeTo(120, 1));
    r.run(9260, bpm: 120, says: 128.5);
    expect(r.clock.bpm, lessThan(127));
  });

  test('beats that do not agree do not start it, and the hold ends', () {
    final r = Rig();
    // The named tempo keeps changing by far more than 15 %.
    var i = 0;
    for (var end = 240.0; end <= 4800; end += 240) {
      r.run(end, bpm: 120, says: i++ % 2 == 0 ? 90 : 170);
      expect(r.feed.locked(r.t), isFalse);
    }
    expect(r.feed.holding(r.t), isTrue);
    r.run(5400, bpm: 120, model: false);
    expect(r.feed.holding(r.t), isFalse,
        reason: 'never longer than ${MasterClockFeed.startHoldMaxMs} ms');
  });

  test('a reading repeated on every frame counts once', () {
    final r = Rig();
    r.run(6000, bpm: 124);
    final before = r.clock.fusionCount;
    r.run(8400, bpm: 124);
    // 120 frames, 10 readings, but only five beats at 124 BPM.
    expect(r.clock.fusionCount - before, inInclusiveRange(4, 6));
  });

  test('one reading beside the beat does not move it; a lasting one does', () {
    final r = Rig();
    r.run(8000, bpm: 120);
    r.run(8240, bpm: 120, beside: 0.4);
    expect(r.off(120).abs(), lessThan(25));
    r.run(12000, bpm: 120);
    expect(r.off(120).abs(), lessThan(15));
    // The next song: the beat is 200 ms later for good.
    r.run(17000, bpm: 120, beat0: 12200);
    expect(r.off(120, beat0: 12200).abs(), lessThan(20));
  });

  test('a new tempo is taken over without a beat out of turn', () {
    final r = Rig();
    r.run(8000, bpm: 120);
    final beats = <double>[];
    var last = r.clock.screenBeat;
    r.run(16000, bpm: 140, beat0: 8000, each: () {
      final b = r.clock.screenBeat;
      expect(b, greaterThanOrEqualTo(last), reason: 'beats never go back');
      if (b > last) beats.add(r.t);
      last = b;
    });
    expect(r.clock.bpm, closeTo(140, 1.5));
    expect(r.off(140, beat0: 8000).abs(), lessThan(20));
    for (var i = 1; i < beats.length; i++) {
      final gap = beats[i] - beats[i - 1];
      expect(gap, inInclusiveRange(320, 640), reason: 'at ${beats[i]} ms');
    }
  });

  test('a hole in the sound: the beat runs on, then gives up', () {
    final r = Rig();
    r.run(8000, bpm: 120);
    r.run(12000, bpm: 120, model: false);
    expect(r.feed.locked(r.t), isTrue);
    expect(r.off(120).abs(), lessThan(40));
    r.run(29000, bpm: 120, model: false);
    expect(r.feed.locked(r.t), isFalse);
  });

  test('every kick halfway: the clock goes to the kicks', () {
    final r = Rig();
    r.run(4000, bpm: 100);
    r.run(20000, bpm: 100, kickAt: 0.5);
    expect((r.off(100).abs() - 300).abs(), lessThan(40),
        reason: 'half a beat is 300 ms');
  });

  test('without a model the old trackers lead after 2.5 s', () {
    final r = Rig();
    r.run(2400, bpm: 120, model: false);
    expect(r.feed.leads(r.t), isTrue, reason: 'the start is still held');
    r.run(2600, bpm: 120, model: false);
    expect(r.feed.leads(r.t), isFalse);
    // The model was only late: two beats and it leads.
    r.run(4600, bpm: 120);
    expect(r.feed.leads(r.t), isTrue);
    expect(r.feed.locked(r.t), isTrue);
  });

  test('a beat lost for 20 s hands over; the next start needs two beats', () {
    final r = Rig();
    r.run(8000, bpm: 120);
    r.run(29000, bpm: 120, model: false);
    expect(r.feed.leads(r.t), isFalse);
    expect(r.feed.holding(r.t), isFalse, reason: 'only a show start is held');
    double? at;
    r.run(32000, bpm: 90, beat0: 29000, each: () {
      if (at == null && r.feed.leads(r.t)) at = r.t;
    });
    expect(at! - 29000, inInclusiveRange(800, 2300));
    expect(r.clock.bpm, closeTo(90, 1));
  });

  test('eighths: beats half a beat apart agree too', () {
    final r = Rig();
    // The model names 210, the show runs on 105.
    for (var t = 0.0; t < 3000; t += 20) {
      final heard = t - 200;
      final beat = heard > 0 ? (heard / 285.7).floor() * 285.7 : -1.0;
      r.feed.onFrame(
        nowMs: t,
        rms: 0.05,
        modelBpm: beat < 0 ? null : 210,
        modelConf: beat < 0 ? null : 1,
        modelBeatAgeMs: beat < 0 ? null : t - beat - MasterClockFeed.modelLateMs,
        modelDownAgeMs: null,
        trackerBpm: beat < 0 ? null : 105,
        trackerBeatAgeMs: 0,
        trackerHalfBeats: false,
        fold: (b) => b > 160 ? b / 2 : b,
        beatsPerBar: 4,
      );
    }
    expect(r.feed.locked(2980), isTrue);
    expect(r.clock.bpm, closeTo(105, 2));
  });

  test('torch: late reports of a busy phone do not move the lead', () {
    final clock = SingleMasterClock();
    for (var i = 0; i < 60; i++) {
      clock.updateTorchLatency(i % 3 == 0 ? 400 : 70);
    }
    expect(clock.torchHalLatencySec * 1000, closeTo(70, 3));
  });
}
