import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/core/show_log.dart';
import 'package:crowd/core/show_log_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

AnalyzedAudio frame({double bpm = 120, double phase = 0.1, double rms = 0.2}) =>
    AnalyzedAudio.zero().copyWith(
      raw: AudioFeatures(
        env: 0, onset: 0, bands: const [0, 0, 0, 0, 0, 0], rms: rms, peak: rms, timestamp: 0),
      bpm: bpm,
      bpmConfidence: 0.8,
      beatPhase: phase,
      beatClockState: BeatConfidence.locked,
    );

void main() {
  group('ShowLog rows', () {
    late List<Map<String, dynamic>> rows;
    late ShowLog log;
    setUp(() {
      rows = [];
      log = ShowLog((l) => rows.add(jsonDecode(l) as Map<String, dynamic>));
    });

    test('carries the loudness compared at the end of music, source and bar',
        () {
      log.header(0, const {});
      log.frame(0, frame().copyWith(beatInBar: 2));
      log.showState = const ShowState(
          mode: ShowMode.calm, sure: 1, level: 0.5, sinceMs: 0,
          over: true, musicRef: 0.41234, musicNow: 0.0123);
      log.phaseSource = 'smc';
      log.tick(0.5);
      final tick = rows.last;
      expect(tick['rf'], 0.4123);
      expect(tick['sl'], 0.0123);
      expect(tick['ps'], 'smc');
      expect(tick['bi'], 2);
      log.effectEvent('fx', c: 1);
      expect(rows.last['bi'], 2);
    });

    test('a tick says what the lamp got, a short flash included', () {
      log.header(0, const {});
      log.frame(0, frame());
      log.tick(0.5);
      expect(rows.last.containsKey('tl'), isFalse);
      log.torchSent(0.75);
      log.torchSent(0);
      log.tick(0.5);
      expect(rows.last['tl'], 0);
      expect(rows.last['th'], 0.75);
      log.tick(0.5);
      expect(rows.last['th'], 0);
    });

    test('tick rows carry how long the lamp took, and its refusals', () {
      final log = ShowLog(
        (l) => rows.add(jsonDecode(l) as Map<String, dynamic>),
        now: () => 0,
      )..header(0, const {});
      log.frame(0, frame());
      log.tick(0.5);
      expect(rows.last.containsKey('tw'), isFalse);
      expect(rows.last.containsKey('tx'), isFalse);
      log
        ..torchAnswered(12.4, true)
        ..torchAnswered(31.6, true)
        ..torchAnswered(4, false)
        ..tick(0.5);
      expect(rows.last['tw'], 32);
      expect(rows.last['tx'], 1);
      log.tick(0.5);
      expect(rows.last.containsKey('tw'), isFalse);
      expect(rows.last.containsKey('tx'), isFalse);
      log.torchLost(120);
      expect(rows.last['why'], 'held:lost');
      expect(rows.last['dl'], 120);
    });

    test('a kick row says how far the change is from the attack', () {
      var wall = 0;
      final log = ShowLog(
        (l) => rows.add(jsonDecode(l) as Map<String, dynamic>),
        now: () => wall,
      )..header(1000000, const {});
      AnalyzedAudio bass(double v) => frame().copyWith(
        raw: AudioFeatures(
          env: 0, onset: 0, bands: [v, 0, 0, 0, 0, 0],
          rms: 0.2, peak: 0.2, timestamp: 0),
      );
      for (var t = 1000000; t <= 1002000; t += 20) {
        // Kicks at 1000500 and 1001500; the lights change 60 ms early once.
        log.frame(t, bass(t % 1000 == 500 ? 1 : 0.1));
        wall = t;
        if (t == 1001440) log.swap('bl');
      }
      final kick = rows.singleWhere((r) => r['why'] == 'kick');
      expect(kick['ko'], -60);
      expect(kick['at'], 1440);
      expect(kick['of'], 'bl');
      expect(kick['n'], 1);
      expect(kick['res'], 20);
      expect(kick['k'], 1);
    });

    test('no kick row without an attack, or with audio on another clock', () {
      var wall = 0;
      final log = ShowLog(
        (l) => rows.add(jsonDecode(l) as Map<String, dynamic>),
        now: () => wall,
      )..header(0, const {});
      for (var t = 0; t < 1000; t += 20) {
        log.frame(t, frame());
        wall = t;
        if (t == 400) log.swap('bl');
      }
      wall = 9000000;
      log.swap('bl');
      for (var t = 1000; t < 2000; t += 20) {
        log.frame(t, frame());
      }
      expect(rows.where((r) => r['why'] == 'kick'), isEmpty);
    });

    test('every row carries every schema field, times relative to the header', () {
      log.header(1000000, {'source': 'test'});
      log.frame(1000250, frame());
      log.swap('bl');
      log.tick(0.4);
      for (final r in rows) {
        expect(r.keys, containsAll(['t', 'c', 'b', 'why', 'bpm', 'conf', 'st', 'rms']));
      }
      expect(rows.first['why'], 'header');
      expect(rows.first['t0'], 1000000);
      expect(rows[1]['t'], 250);
      expect(rows[1]['why'], 'swap:bl');
      expect(rows[1]['st'], 'locked');
    });

    test('lo is the largest low end since the last tick, sr the sureness', () {
      log.header(0, const {});
      log.engineInput(3.456, 0.5);
      log.engineInput(9.0, 0.25);
      log.tick(0.4);
      expect(rows.last['lo'], 9.0);
      expect(rows.last['sr'], 0.25);
      log.engineInput(double.nan, 1);
      log.tick(0.4);
      expect(rows.last.containsKey('lo'), isFalse);
      expect(rows.last['sr'], 1.0);
    });

    test('br and bc are the model reading, absent without one', () {
      log.header(0, const {});
      log.modelInput(170.9, 0.62);
      log.tick(0.4);
      expect(rows.last['br'], 170.9);
      expect(rows.last['bc'], 0.62);
      log.modelInput(0, null);
      log.tick(0.4);
      expect(rows.last.containsKey('br'), isFalse);
      expect(rows.last.containsKey('bc'), isFalse);
    });

    test('brightness is null until a value was written — never NaN (JSON.parse)', () {
      log.header(0, const {});
      log.frame(10, frame());
      log.pulse();
      expect(rows.last['b'], isNull);
      log.tick(double.nan);
      expect(rows.last['b'], isNull);
    });

    test('a swap flips the colour; colourIs only logs a real change', () {
      log.header(0, const {});
      log.swap('bl');
      log.swap('wd');
      expect(rows.map((r) => r['c']).skip(1).toList(), [1, 0]);
      log.colourIs(0, 'swap:host');
      expect(rows.length, 3);
      log.colourIs(1, 'swap:host');
      expect(rows.last['c'], 1);
      expect(rows.last['why'], 'swap:host');
    });

    test('effectEvent: swap:<path> row; c only when given; extras kept (issue-118)', () {
      log.header(0, {});
      log.frame(100, frame());
      log.effectEvent('pu', extra: {'life': 480, 's': 0.62});
      expect(rows.last['why'], 'swap:pu');
      expect(rows.last['c'], 0, reason: 'a ring is not a colour change');
      expect(rows.last['life'], 480);
      expect(rows.last['s'], 0.62);
      log.effectEvent('fx', c: 1);
      expect(rows.last['why'], 'swap:fx');
      expect(rows.last['c'], 1);
      final n = rows.length;
      log.colourIs(1, 'torch');
      expect(rows.length, n, reason: 'torch already on: no duplicate row');
      log.colourIs(0, 'torch');
      expect(rows.last['why'], 'torch');
      expect(rows.last['c'], 0);
      for (final r in rows) {
        expect(r.keys, containsAll(['t', 'c', 'b', 'why', 'bpm', 'conf', 'st', 'rms']));
      }
    });

    test('a beat row on the grid phase wrap only, and not without a tempo', () {
      log.header(0, const {});
      log.frame(0, frame(phase: 0.9));
      log.frame(20, frame(phase: 0.05));
      log.frame(40, frame(phase: 0.3));
      log.frame(60, frame(phase: 0.95, bpm: 0));
      log.frame(80, frame(phase: 0.02, bpm: 0));
      expect(rows.where((r) => r['why'] == 'beat').map((r) => r['t']).toList(), [20]);
    });
  });

  group('ShowLogRecorder', () {
    late Directory root;
    setUp(() async => root = await Directory.systemTemp.createTemp('showlog_'));
    tearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    List<File> parts() => root
        .listSync(recursive: true)
        .whereType<File>()
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    test('flag off: rows are dropped, nothing is written or sent', () async {
      var sent = 0;
      final rec = ShowLogRecorder(root: root, sessionId: 's1', upload: (_, _) async {
        sent++;
        return true;
      });
      rec.add('{"t":0}');
      await rec.flush(keep: false);
      expect(parts(), isEmpty);
      expect(sent, 0);
      expect(rec.parts, 0);
    });

    test('offline: the part stays on disk, and is sent (then deleted) later', () async {
      var online = false;
      final got = <String, Uint8List>{};
      Future<bool> up(String n, Uint8List gz) async {
        if (!online) return false;
        got[n] = gz;
        return true;
      }

      final rec = ShowLogRecorder(root: root, sessionId: 's1', upload: up);
      rec.add('{"t":0,"why":"header"}');
      rec.add('{"t":5,"why":"swap:bl"}');
      await rec.flush(keep: true);
      expect(parts().length, 1);

      online = true;
      rec.add('{"t":9,"why":"tick"}');
      await rec.flush(keep: true);
      expect(parts(), isEmpty, reason: 'both parts accepted, both deleted');
      expect(got.keys, ['s1/part_0000.jsonl.gz', 's1/part_0001.jsonl.gz']);
      final first = utf8.decode(gzip.decode(got['s1/part_0000.jsonl.gz']!));
      expect(first.trim().split('\n').length, 2, reason: 'lossless: every row of the part');
      expect(Directory('${root.path}/s1').existsSync(), isFalse);
    });

    test('an upload failure stops the sweep: no later part overtakes an earlier one', () async {
      final order = <String>[];
      var failFirst = true;
      Future<bool> up(String n, Uint8List _) async {
        if (failFirst && n.endsWith('0000.jsonl.gz')) {
          failFirst = false;
          return false;
        }
        order.add(n);
        return true;
      }

      final a = ShowLogRecorder(root: root, sessionId: 'a', upload: up);
      a.add('x');
      await a.flush(keep: true); // fails, stays
      a.add('y');
      await a.flush(keep: true); // sweep: 0000 now ok, then 0001
      expect(order, ['a/part_0000.jsonl.gz', 'a/part_0001.jsonl.gz']);
    });

    test('keepLocal: part goes to the kept root, is uploaded once, then kept as .uploaded', () async {
      final kept = await Directory.systemTemp.createTemp('showlog_kept_');
      addTearDown(() => kept.delete(recursive: true));
      final sent = <String>[];
      final rec = ShowLogRecorder(root: root, sessionId: 's1', keptRoot: kept, upload: (n, _) async {
        sent.add(n);
        return true;
      });
      rec.add('{"t":0}');
      await rec.flush(keep: true, keepLocal: true);
      rec.add('{"t":1}');
      await rec.flush(keep: true, keepLocal: true);
      expect(sent, ['s1/part_0000.jsonl.gz', 's1/part_0001.jsonl.gz'],
          reason: 'each part uploaded exactly once, never re-sent once marked');
      final files = kept.listSync(recursive: true).whereType<File>().map((f) => f.uri.pathSegments.last).toList()
        ..sort();
      expect(files, ['part_0000.jsonl.gz.uploaded', 'part_0001.jsonl.gz.uploaded']);
      expect(parts(), isEmpty, reason: 'nothing in the normal root');
    });

    test('an earlier session left on disk is sent at the next sweep, first', () async {
      final order = <String>[];
      Future<bool> no(String n, Uint8List _) async => false;
      final old = ShowLogRecorder(root: root, sessionId: '2026-09-29_old', upload: no);
      old.add('old');
      await old.flush(keep: true);
      final now = ShowLogRecorder(root: root, sessionId: '2026-09-30_new', upload: (n, _) async {
        order.add(n);
        return true;
      });
      now.add('new');
      await now.flush(keep: true);
      expect(order.first, startsWith('2026-09-29_old/'));
      expect(order.length, 2);
    });
  });
}
