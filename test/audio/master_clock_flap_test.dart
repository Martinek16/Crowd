import 'package:crowd/audio/beat_this_live_tracker.dart';
import 'package:crowd/audio/master_clock_feed.dart';
import 'package:crowd/audio/single_master_clock.dart';
import 'package:flutter_test/flutter_test.dart';

/// issue-175: the tempo flaps of the owner's build-188 shows (15fa1819,
/// 662ceed1, afea40ae, 88033e02) through the real tracker and the clock.
class _Phone {
  _Phone({bool master = true}) {
    clock.applyRemoteConfig({'smc_enabled': master ? 1 : 0});
    tracker
      ..masterLeads = master
      ..applyRemoteConfig({
        'btl_tempo_src': 1,
        'btl_jump_dwell_ms': 1800,
        'btl_phase_lead_ms': 0,
        'btl_half_fix': 1,
      });
  }

  final clock = SingleMasterClock();
  final tracker = BeatThisLiveTracker();
  late final feed = MasterClockFeed(clock);
  double t = 0;
  double _readAt = -1e9;
  double? _bpm, _beatMs;
  double _conf = 0;

  /// The song runs at [song] from [beat0]; the model names [says] and puts its
  /// beats on that grid. [conf] 0 = the model hears no beat.
  void run(double until,
      {required double song,
      double Function(int n)? says,
      double conf = 0.9,
      double beat0 = 0,
      void Function()? each}) {
    var n = 0;
    for (; t < until; t += 20) {
      if (t - _readAt >= 240) {
        _readAt = t;
        final bpm = says?.call(n++) ?? song;
        final p = 60000 / bpm;
        final heard = t - 200;
        if (heard > beat0) {
          _bpm = bpm;
          _beatMs = beat0 + ((heard - beat0) / p).floor() * p;
          _conf = conf;
        }
      }
      final on = _bpm != null && _conf > 0;
      final age = on ? t - _beatMs! - MasterClockFeed.modelLateMs : null;
      tracker.onFrame(
          nowMs: t,
          btlBpm: on ? _bpm : null,
          btlConf: on ? _conf : null,
          btlBeatAgeMs: age);
      feed.onFrame(
        nowMs: t,
        rms: 0.05,
        modelBpm: on ? _bpm : null,
        modelConf: on ? _conf : null,
        modelBeatAgeMs: age,
        modelDownAgeMs: null,
        trackerBpm: tracker.active ? tracker.bpm : null,
        trackerBeatAgeMs:
            tracker.bpm > 0 ? tracker.phase * 60000 / tracker.bpm : 0,
        trackerHalfBeats: tracker.halfBeats(t),
        fold: tracker.foldToRange,
        beatsPerBar: 4,
        minConf: tracker.minConf,
      );
      each?.call();
    }
  }

  double off(double song, {double beat0 = 0}) {
    final p = 60000 / song;
    var d = (t - 20 - beat0) / p - clock.beatPhaseFrac;
    d -= d.roundToDouble();
    return (d * p).abs();
  }
}

void main() {
  const flaps = [(105.0, 143.0), (115.0, 158.0), (127.0, 180.0), (94.0, 188.0)];

  for (final (song, wrong) in flaps) {
    final name = '${song.round()}/${wrong.round()}';

    test('$name: 3.5 s of a wrong tempo move neither tempo nor beat', () {
      final p = _Phone()..run(15000, song: song);
      p.run(18500, song: song, says: (_) => wrong, each: () {
        expect(p.clock.bpm, closeTo(song, song * 0.04), reason: '${p.t}');
      });
      expect(p.feed.leads(p.t), isTrue);
      expect(p.off(song), lessThan(40));
      p.run(21000, song: song);
      expect(p.clock.bpm, closeTo(song, 1.5));
      expect(p.off(song), lessThan(20));
    });

    test('$name: one wrong reading after a silent model changes nothing', () {
      final p = _Phone()..run(15000, song: song);
      p.run(19500, song: song, conf: 0);
      p.run(20500, song: song, says: (_) => wrong);
      expect(p.clock.bpm, closeTo(song, song * 0.04));
      p.run(23000, song: song);
      expect(p.clock.bpm, closeTo(song, 1.5));
    });

    test('$name: back and forth every 2 s stays on the song', () {
      final p = _Phone()..run(15000, song: song);
      for (var end = 17000.0; end < 60000; end += 4000) {
        p.run(end, song: song, says: (_) => wrong);
        p.run(end + 2000, song: song);
        expect(p.clock.bpm, closeTo(song, song * 0.04), reason: '$end');
      }
    });
  }

  test('a real change of tempo is followed within 6 s', () {
    for (final (from, to) in [(105.0, 143.0), (128.0, 96.0)]) {
      final p = _Phone()..run(30000, song: from);
      double? at;
      p.run(38000, song: to, beat0: 30000, each: () {
        if (at == null && (p.clock.bpm / to - 1).abs() < 0.03) at = p.t;
      });
      expect(at, isNotNull);
      expect(at! - 30000, lessThan(6000));
      expect(p.off(to, beat0: 30000), lessThan(30));
    }
  });

  test('a new tempo with moments of doubt is followed too', () {
    final p = _Phone()..run(30000, song: 120);
    for (var t = 30000.0; t < 45000; t += 5000) {
      p.run(t + 3800, song: 150, beat0: 30000);
      p.run(t + 5000, song: 150, beat0: 30000, conf: 0.2);
    }
    expect(p.tracker.bpm, closeTo(150, 2));
    expect(p.clock.bpm, closeTo(150, 2));
  });

  test('after a silence unsure readings do not start the clock', () {
    final p = _Phone()..run(15000, song: 120);
    p.feed.reset(newShow: false);
    p.tracker.reset();
    p.run(18000, song: 174, beat0: 15000, conf: 0.11);
    expect(p.feed.leads(p.t), isFalse);
  });

  test('a wrong first tempo is left even when the model doubles every other '
      'reading', () {
    final p = _Phone()..run(1500, song: 92, says: (_) => 150);
    p.run(6000, song: 92, says: (n) => n.isEven ? 92 : 184);
    expect(p.tracker.bpm, closeTo(92, 3));
    expect(p.clock.bpm, closeTo(92, 3));
  });

  test('after a pause the start is not held again', () {
    final p = _Phone()..run(15000, song: 120);
    p.feed.reset(newShow: false);
    p.tracker.reset();
    expect(p.feed.holding(p.t), isFalse);
    expect(p.feed.leads(p.t), isFalse, reason: 'the old trackers lead');
    p.run(19000, song: 100, beat0: 15000);
    expect(p.feed.leads(p.t), isTrue);
    expect(p.clock.bpm, closeTo(100, 1.5));
  });

  test('readings the tracker throws away never lead mid-show', () {
    final p = _Phone()..run(6000, song: 120, conf: 0);
    p.run(12000, song: 120, conf: 0.2);
    expect(p.feed.leads(p.t), isFalse);
  });

  test('without the master clock the tracker is as before', () {
    final p = _Phone(master: false)..run(15000, song: 105);
    p.run(17500, song: 105, says: (_) => 143);
    expect(p.tracker.bpm, closeTo(143, 1), reason: '1.8 s, no long wait');
  });
}
