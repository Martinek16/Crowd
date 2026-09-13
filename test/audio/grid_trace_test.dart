import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/grid_engine.dart';
import 'package:crowd/audio/grid_trace.dart';
import 'package:crowd/audio/musical_section.dart' show MusicalSection;
import 'package:flutter_test/flutter_test.dart';

/// The golden-trace half of §14 — tests 29 and 30.
///
/// 29 and 30 need traces captured from the real Kotlin pipeline (§14.1), and
/// this file runs against whatever is in `test/audio/goldens/`. With that
/// directory empty they are **skipped with a reason**, which the runner counts
/// separately (`~2`) — not passed. A golden test that runs with no goldens in
/// it and reports green is the empty test of §15.23; one that says it could not
/// run is a missing input, and those are two different things. The moment the
/// first trace lands they run, with no switch to remember.
///
/// Everything above that group — the format and the replay — runs today, so the
/// machinery tests 29 and 30 depend on is not itself untested.
void main() {
  group('trace format', () {
    test('round-trips every field', () {
      const f = GridTraceFrame(
        tUs: 1234567,
        bpm: 128.5,
        bpmConfidence: 0.77,
        isBeat: true,
        beatIntensity: 0.61,
        beatInBar: 2,
        beatsPerBar: 3,
        isDownbeat: true,
        energyLevel: 0.42,
        gainFactor: 2.5,
        gatedOnset: 0.31,
        gatedOsf: 0.52,
        osfTrigger: 0.63,
        subBassTrigger: 0.22,
        onsetThreshold: 0.45,
        isPulse: true,
        gateSnr: 18.0,
        gatingMask: 0.9,
        gateNoiseFloor: 0.013,
        clarity: 0.58,
        gridTrust: 0.66,
        accentContrast: 0.19,
        isDropEdge: true,
        section: MusicalSection.drop,
        captureLatencyUs: 41000,
      );
      final back = GridTraceFrame.fromJson(
        jsonDecode(jsonEncode(f.toJson())) as Map<String, dynamic>,
      );
      expect(back.toJson(), f.toJson());

      // And the mapping reads what the round-trip preserved.
      final gi = back.toGridInput();
      expect(gi.nowUs, 1234567);
      expect(gi.bpm, 128.5);
      expect(gi.meter, Meter.threeFour);
      expect(gi.beatInBar, 2);
      expect(gi.section, MusicalSection.drop);
      expect(gi.texturalNovelty, isTrue);
      expect(gi.captureLatencyUs, 41000);
      expect(gi.snrNorm, closeTo(0.6, 0.001));
    });

    test('an unknown bar position stays unknown, it does not become beat 0', () {
      const f = GridTraceFrame(tUs: 0, beatInBar: -1);
      expect(f.toGridInput().beatInBar, isNull);
      expect(GridTraceFrame.fromJson(f.toJson()).beatInBar, -1);
    });

    test('the capture path survives the file — §14.1 requires it', () {
      const t = GridTrace(
        name: 'x',
        capture: TraceCapture.speakerToMic,
        device: 'SM-G780G',
        appVersion: '1.5.1',
        micSource: 'unprocessed',
        frames: <GridTraceFrame>[GridTraceFrame(tUs: 0)],
      );
      final back = GridTrace.fromJsonString(t.toJsonString());
      expect(back.capture, TraceCapture.speakerToMic);
      expect(back.device, 'SM-G780G');
      expect(back.appVersion, '1.5.1');
      expect(back.micSource, 'unprocessed');
    });
  });

  group('replay', () {
    test('a steady trace produces a steady grid', () {
      final t = _steadyTrace(bpm: 120, seconds: 40);
      final r = replayTrace(t);

      expect(r.swapUs.length, greaterThan(20));
      for (final i in r.intervalsUs) {
        expect(i, greaterThanOrEqualTo(GridEngine.kAbsMinIntervalUs));
      }
      expect(r.finalEpoch.intervalUs, closeTo(1000000, 20000));
      expect(r.modeChanges.map((m) => m.$2), contains(GridMode.gridLock));
    });

    test('30. the same trace twice gives the same swaps — determinism', () {
      final t = _steadyTrace(bpm: 174, seconds: 30);
      final a = replayTrace(t);
      final b = replayTrace(t);
      expect(b.swapUs, a.swapUs);
      expect(b.epochIds, a.epochIds);
      expect(b.finalEpoch.anchorUs, a.finalEpoch.anchorUs);
      expect(b.finalEpoch.parity, a.finalEpoch.parity);

      // A fresh engine, not a reused one: state left over from the previous
      // replay would make the second run agree for the wrong reason.
      final c = replayTrace(t, into: GridEngine());
      expect(c.swapUs, a.swapUs);
    });

    test('a trace written to disk replays identically to one in memory', () {
      final t = _steadyTrace(bpm: 96, seconds: 20);
      final file = File('${Directory.systemTemp.path}/crowd_trace_rt.json')
        ..writeAsStringSync(t.toJsonString());
      final fromDisk = GridTrace.fromJsonString(file.readAsStringSync());
      expect(replayTrace(fromDisk).swapUs, replayTrace(t).swapUs);
      file.deleteSync();
    });
  });

  group('goldens (§14 tests 29–30)', () {
    final dir = Directory('test/audio/goldens');
    final traces = dir.existsSync()
        ? dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
        : <File>[];

    // The data lives on a device, not in the repo (§14.1). Capture it with:
    //   dart run tool/capture_trace.dart --in raw.jsonl --out test/audio/goldens/x.json
    // Needed, per §14: house 128, DnB 174, a ballad at 68, solo piano, a DJ mix
    // with a cut, and a live band.
    final skip = traces.isEmpty
        ? 'test/audio/goldens/ is empty — capture traces first (§14.1)'
        : null;

    test('29. every captured trace: epochs and swaps match the reference', () {
      expect(
        traces,
        isNotEmpty,
        reason: 'test/audio/goldens/ is empty. The traces are captured with\n'
            '  dart run tool/capture_trace.dart --in raw.jsonl --out ...\n'
            'from a native event dump (§14.1). Until at least house 128,\n'
            'DnB 174, a ballad at 68, solo piano, a DJ mix with a cut and a\n'
            'live band are in there, test 29 has nothing to assert and says\n'
            'so rather than passing.',
      );
      for (final file in traces) {
        final trace = GridTrace.fromJsonString(file.readAsStringSync());
        final r = replayTrace(trace);
        for (final i in r.intervalsUs) {
          expect(i, greaterThanOrEqualTo(GridEngine.kAbsMinIntervalUs),
              reason: '${trace.name}: invariant 2');
        }
        final ref = File('${file.path.substring(0, file.path.length - 5)}'
            '.expected.json');
        expect(ref.existsSync(), isTrue,
            reason: '${trace.name}: no reference beside the trace');
        final want = jsonDecode(ref.readAsStringSync()) as Map<String, dynamic>;
        expect(r.swapUs, want['swaps'], reason: '${trace.name}: swaps');
        expect(r.finalEpoch.intervalUs, want['finalIntervalUs'],
            reason: '${trace.name}: final interval');
      }
    }, skip: skip);

    test('30. 100 replays of the same trace are identical', () {
      for (final file in traces) {
        final trace = GridTrace.fromJsonString(file.readAsStringSync());
        final first = replayTrace(trace).swapUs;
        for (var i = 0; i < 100; i++) {
          expect(replayTrace(trace).swapUs, first,
              reason: '${trace.name}: replay $i diverged');
        }
      }
    }, skip: skip);
  });
}

/// A trace shaped like a steady stream, built here rather than captured.
///
/// Enough to exercise the format and the replay, and **not** a golden: it never
/// went through the Kotlin pipeline, so it carries no OSF, no mel weighting and
/// no native PLL. Tests 29 and 30 need real captures and say so.
GridTrace _steadyTrace({required double bpm, required int seconds}) {
  final beatUs = (60000000 / bpm).round();
  final frames = <GridTraceFrame>[];
  var nextBeatUs = 0;
  var beatIndex = 0;
  for (var t = 0; t < seconds * 1000000; t += 10000) {
    final isBeat = t >= nextBeatUs;
    if (isBeat) nextBeatUs += beatUs;
    frames.add(GridTraceFrame(
      tUs: t,
      bpm: bpm,
      bpmConfidence: 0.85,
      isBeat: isBeat,
      beatIntensity: isBeat ? 0.7 : 0.1,
      beatInBar: isBeat ? beatIndex % 4 : -1,
      energyLevel: 0.6,
      gateSnr: 24.0,
      gatingMask: 1.0,
      onsetThreshold: 0.5,
      osfTrigger: isBeat ? 0.2 : 0.0,
    ));
    if (isBeat) beatIndex++;
  }
  return GridTrace(
    name: 'synthetic_${bpm.round()}',
    capture: TraceCapture.synthetic,
    frames: frames,
  );
}
