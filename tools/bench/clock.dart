// The master clock alone (issue-175): recorded model readings -> tracker ->
// MasterClockFeed -> beats. Seconds instead of minutes, for tuning.
//
//   dart run tools/bench/clock.dart <job.json> [key=value ...]
// job: as bench.dart. Writes {"beats": [t...], "lock": t} per track to <out>.
import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/beat_this_live_tracker.dart';
import 'package:crowd/audio/master_clock_feed.dart';
import 'package:crowd/audio/single_master_clock.dart';

void main(List<String> args) {
  final job =
      jsonDecode(File(args[0]).readAsStringSync()) as Map<String, dynamic>;
  final cfg = <String, dynamic>{
    ...jsonDecode(File(job['config'] as String).readAsStringSync()) as Map,
    ...(job['set'] as Map? ?? {}),
    for (final a in args.skip(1)) a.split('=')[0]: num.parse(a.split('=')[1]),
  };
  final out = Directory(job['out'] as String)..createSync(recursive: true);
  for (final t in (job['tracks'] as List).cast<Map<String, dynamic>>()) {
    final clock = SingleMasterClock()..applyRemoteConfig(cfg);
    final tracker = BeatThisLiveTracker()..applyRemoteConfig(cfg)
      ..masterLeads = true;
    final feed = MasterClockFeed(clock);
    final beats = <List<double>>[];
    double? lock;
    var last = 0;
    for (final l in File(t['btl'] as String).readAsLinesSync()) {
      if (l.isEmpty) continue;
      final r = (jsonDecode(l) as List).cast<num>();
      final now = r[0].toDouble();
      final has = r[1] > 0;
      final bpm = has ? r[1].toDouble() : null;
      final conf = has ? r[2].toDouble() : null;
      final age = has ? r[3].toDouble() : null;
      tracker.onFrame(
          nowMs: now, btlBpm: bpm, btlConf: conf, btlBeatAgeMs: age);
      feed.onFrame(
        nowMs: now,
        rms: 0.1,
        modelBpm: bpm,
        modelConf: conf,
        modelBeatAgeMs: age,
        modelDownAgeMs: has && r[4] >= 0 ? r[4].toDouble() : null,
        trackerBpm: tracker.active ? tracker.bpm : null,
        trackerBeatAgeMs:
            tracker.bpm > 0 ? tracker.phase * 60000 / tracker.bpm : 0,
        trackerHalfBeats: tracker.halfBeats(now),
        fold: tracker.foldToRange,
        minConf: tracker.minConf,
        beatsPerBar: 4,
      );
      if (!feed.locked(now)) continue;
      if (lock == null) {
        lock = now;
        last = clock.screenBeat;
      }
      if (clock.screenBeat > last) beats.add([now, clock.bpm]);
      last = clock.screenBeat;
    }
    File('${out.path}/${t['name']}.json').writeAsStringSync(jsonEncode({
      'basic': {'events': beats},
      'pulse': {'events': beats},
      'lock': lock,
    }));
  }
}
