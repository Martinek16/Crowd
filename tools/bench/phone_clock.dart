// Show logs of real phones through the tracker and the master clock
// (issue-175): how often does the published tempo jump, before and after?
//
//   dart run tools/bench/phone_clock.dart log.jsonl [log2.jsonl ...]
//
// The log has the model's tempo and confidence as they arrived (`br`, `bc`,
// 10 Hz) but not when its last beat was: the beats are put on a grid that runs
// at the tempo it names. So this judges TEMPO only, never on-beat. While the
// clock does not lead, the tempo is the one the phone published.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crowd/audio/beat_this_live_tracker.dart';
import 'package:crowd/audio/master_clock_feed.dart';
import 'package:crowd/audio/single_master_clock.dart';

String _kind(double from, double to) {
  final r = math.max(from, to) / math.min(from, to);
  for (final (name, x) in [('2:1', 2.0), ('3:2', 1.5), ('4:3', 4 / 3)]) {
    if ((r / x - 1).abs() <= 0.05) return name;
  }
  return 'other';
}

/// Jumps of more than 8 % in [rows] (time, tempo), and those of them that go
/// back to where they came from within 20 s.
Map<String, Object> _jumps(List<(double, double)> rows) {
  final kinds = <String, int>{};
  final at = <(double, double, double)>[];
  var held = 0.0;
  for (final (t, bpm) in rows) {
    if (bpm <= 0) continue;
    if (held > 0 && (bpm / held - 1).abs() > 0.08) {
      at.add((t, held, bpm));
      kinds.update(_kind(held, bpm), (n) => n + 1, ifAbsent: () => 1);
    }
    held = bpm;
  }
  var back = 0;
  for (var i = 0; i < at.length; i++) {
    for (var j = i + 1; j < at.length && at[j].$1 - at[i].$1 < 20000; j++) {
      if ((at[j].$3 / at[i].$2 - 1).abs() <= 0.06) {
        back++;
        break;
      }
    }
  }
  return {
    'jumps': at.length,
    'back': back,
    ...kinds,
    'at': [
      for (final (t, a, b) in at)
        '${(t / 1000).round()}:${a.round()}>${b.round()}',
    ].join(' '),
  };
}

void main(List<String> args) {
  final cfg = jsonDecode(
      File('assets/dsp_config_default.json').readAsStringSync()) as Map;
  for (final path in args) {
    final ticks = [
      for (final l in File(path).readAsLinesSync())
        if (l.contains('"tick"')) jsonDecode(l) as Map<String, dynamic>,
    ];
    BeatThisLiveTracker tracker(bool master) => BeatThisLiveTracker()
      ..applyRemoteConfig(cfg.cast())
      ..masterLeads = master;
    final before = tracker(false), after = tracker(true);
    final clock = SingleMasterClock()
      ..applyRemoteConfig({...cfg.cast<String, dynamic>(), 'smc_enabled': 1});
    final feed = MasterClockFeed(clock);
    final phone = <(double, double)>[];
    final old = <(double, double)>[];
    final now = <(double, double)>[];
    double? br, bc;
    var beat = -1.0, silentFrom = -1.0;
    var ledMs = 0.0, musicMs = 0.0, same = 0, compared = 0;
    var i = 0;
    for (var t = 0.0; t < (ticks.last['t'] as num); t += 20) {
      var tick = false;
      while (i + 1 < ticks.length && (ticks[i + 1]['t'] as num) <= t) {
        i++;
        tick = true;
      }
      final r = ticks[i];
      final rms = (r['rms'] as num?)?.toDouble() ?? 0;
      final bpm = (r['bpm'] as num?)?.toDouble() ?? 0;
      final model = (r['br'] as num?)?.toDouble();
      final conf = (r['bc'] as num?)?.toDouble();
      if (model == null) {
        br = null;
      } else if (model != br || conf != bc) {
        final p = 60000 / model;
        final heard = t - 200;
        beat = beat < 0 || heard - beat > 4000
            ? heard
            : beat + ((heard - beat) / p).floorToDouble() * p;
        br = model;
        bc = conf;
      }
      silentFrom = rms < 0.004 ? (silentFrom < 0 ? t : silentFrom) : -1;
      if (silentFrom >= 0 && t - silentFrom >= 4000) {
        before.reset();
        after.reset();
        feed.reset(newShow: false);
        silentFrom = t;
      }
      final age = br == null ? null : t - beat;
      for (final x in [before, after]) {
        x.onFrame(nowMs: t, btlBpm: br, btlConf: bc, btlBeatAgeMs: age);
      }
      feed.onFrame(
        nowMs: t,
        rms: rms,
        modelBpm: br,
        modelConf: bc,
        modelBeatAgeMs: age,
        modelDownAgeMs: null,
        trackerBpm: after.active ? after.bpm : null,
        trackerBeatAgeMs: after.bpm > 0 ? after.phase * 60000 / after.bpm : 0,
        trackerHalfBeats: after.halfBeats(t),
        fold: after.foldToRange,
        beatsPerBar: 4,
        minConf: after.minConf,
      );
      if (!tick || rms < 0.004 || bpm <= 0) continue;
      musicMs += 100;
      final locked = feed.locked(t);
      if (locked) ledMs += 100;
      phone.add((t, bpm));
      old.add((t, before.active ? before.bpm : bpm));
      now.add((t, locked ? clock.bpm : bpm));
      if (before.active) {
        compared++;
        if ((before.bpm / bpm - 1).abs() <= 0.03) same++;
      }
    }
    stdout.writeln(jsonEncode({
      'log': path.split(RegExp(r'[/\\]')).last,
      'music_s': (musicMs / 1000).round(),
      'clock_leads': (ledMs / math.max(1, musicMs) * 100).round(),
      'replay_matches_phone': (same / math.max(1, compared) * 100).round(),
      'phone': _jumps(phone),
      'replay_before': _jumps(old)..remove('at'),
      'after': _jumps(now),
    }));
  }
}
