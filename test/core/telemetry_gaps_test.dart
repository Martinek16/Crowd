// work/issue-95.md — telemetry gaps found in 1.0.0+151 field sessions.
import 'dart:convert';
import 'dart:ui' show FrameTiming;

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/core/beta_telemetry_service.dart';
import 'package:crowd/core/session_event_logger.dart';
import 'package:crowd/core/show_log.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('issue-95 #1: event cap', () {
    test('a 4 h show keeps every beat_sample and state change past the cap', () {
      var now = 1000;
      final log = SessionEventLogger(clockNowMs: () => now);
      log.start(effect: 'basic', palette: 'nature', role: 'solo');
      for (var i = 0; i < 5000; i++) {
        now += 1;
        log.logSwap('bl');
      }
      // 4 h of 10 s windows, with state changes and swaps in between.
      for (var w = 0; w < 1440; w++) {
        now += 10000;
        log.sampleBeat(bpm: 120, isBeat: true, clockState: 'locked');
        log.logSwap('bl');
        if (w % 60 == 0) {
          log.logBarEvent((w ~/ 60).isEven ? 'calm_on' : 'calm_off', {'clar': 0.2});
          log.logBarEvent('src_mismatch', {'r': 2.0, 'ms': 1500});
          log.logBeatClockTransition(
              from: 'locked', to: 'drifting', bpm: 120, conf: 0.5);
        }
      }
      final events = log.finish();
      expect(events.where((e) => e['e'] == 'beat_sample').length,
          greaterThanOrEqualTo(1440));
      expect(events.where((e) => e['e'] == 'calm_on').length, 12);
      expect(events.where((e) => e['e'] == 'src_mismatch').length, 24);
      expect(events.where((e) => e['e'] == 'bpm_state_change').length, 24);
      // High-rate rows stay capped.
      expect(events.where((e) => e['e'] == 'swap').length, lessThan(5000));
      expect(events.last['e'], 'session_end');
    });

    test('a flood of one protected type cannot take beat_sample\'s budget', () {
      var now = 1000;
      final log = SessionEventLogger(clockNowMs: () => now);
      log.start(effect: 'basic', palette: 'nature', role: 'solo');
      // Fill the normal cap with an unprotected type; swaps have their own
      // detail budget and no longer fill it (issue-94).
      for (var i = 0; i < 5000; i++) {
        now += 1;
        log.logBarEvent('bar_filler', {'i': i});
      }
      for (var i = 0; i < 3000; i++) {
        now += 1;
        log.logBarEvent('coast_start', {'bpm': 120.0});
      }
      for (var w = 0; w < 100; w++) {
        now += 10000;
        log.sampleBeat(bpm: 120, isBeat: true);
      }
      final events = log.finish();
      expect(events.where((e) => e['e'] == 'coast_start').length, 500);
      expect(events.where((e) => e['e'] == 'beat_sample').length, 100);
    });
  });

  group('issue-95 #2: upload thinning', () {
    test('state changes are never thinned; thinned types carry kept/total', () {
      final events = <Map<String, dynamic>>[
        {'e': 'session_start', 't': 0},
        for (var i = 0; i < 1000; i++) {'e': 'swap', 't': i},
        {'e': 'calm_on', 't': 1001},
        {'e': 'calm_off', 't': 1002},
        {'e': 'bpm_state_change', 't': 1003},
        {'e': 'src_mismatch', 't': 1004},
        for (var i = 0; i < 300; i++) {'e': 'swap_blocked', 't': 1100 + i},
        for (var i = 0; i < 1000; i++) {'e': 'swap', 't': 2000 + i},
        {'e': 'session_end', 't': 4000},
      ];
      final capped = SupabaseService.capEvents(events, maxCount: 1200);
      for (final e in ['calm_on', 'calm_off', 'bpm_state_change', 'src_mismatch']) {
        expect(capped.any((r) => r['e'] == e), isTrue, reason: e);
      }
      final marker = capped.firstWhere((r) => r['e'] == 'events_downsampled');
      final kept = marker['kept'] as Map<String, List<int>>;
      expect(kept['swap']![1], 2000);
      expect(kept['swap_blocked'], [0, 300]);
      final swapsKept = capped.where((r) => r['e'] == 'swap').length;
      expect(kept['swap']![0], swapsKept);
      expect(kept.containsKey('calm_on'), isFalse);
    });

    test('a 4 h log keeps at most ~400 mid beat_sample rows, marked', () {
      final events = <Map<String, dynamic>>[
        {'e': 'session_start', 't': 0},
        for (var i = 0; i < 1440; i++) ...[
          {'e': 'beat_sample', 't': i * 10000},
          {'e': 'swap', 't': i * 10000 + 1},
        ],
        {'e': 'session_end', 't': 14400000},
      ];
      final capped = SupabaseService.capEvents(events);
      final thinned = capped.firstWhere((r) => r['e'] == 'beat_samples_thinned');
      expect(thinned['kept'], lessThanOrEqualTo(400));
      final kept = (capped.firstWhere((r) => r['e'] == 'events_downsampled')['kept']
          as Map<String, List<int>>)['beat_sample']!;
      expect(kept[1], 1440);
      expect(kept[0], capped.where((r) => r['e'] == 'beat_sample').length);
      expect(capped.where((r) => r['e'] == 'beat_sample').length, lessThan(1440));
    });
  });

  group('issue-95 #3: bex_first_ms', () {
    test('is ms since THIS session start, not since the process started', () {
      // A clock ~14 h into the process: the old value was this offset.
      var now = 50 * 1000 * 1000;
      final log = SessionEventLogger(clockNowMs: () => now);
      log.start(effect: 'basic', palette: 'nature', role: 'solo');
      now += 1000;
      log.sampleBeat(bpm: 120, isBeat: false, bexStable: false);
      now += 2500;
      log.sampleBeat(bpm: 120, isBeat: false, bexStable: true);
      now += 4000;
      log.sampleBeat(bpm: 120, isBeat: false, bexStable: true);
      final end = log.finish().last;
      expect(end['e'], 'session_end');
      expect(end['bex_first_ms'], 3500);
    });
  });

  group('issue-95 #4: frame_p95_ms', () {
    test('windows get the measured frame cost, not the vsync interval', () {
      BetaTelemetryService.startSession('issue92-frames', optIn: false, role: 'solo');
      // Vsync every 16.7 ms, but each frame finishes raster 89 ms later.
      final timings = [
        for (var i = 0; i < 20; i++)
          FrameTiming(
            vsyncStart: i * 16700,
            buildStart: i * 16700 + 500,
            buildFinish: i * 16700 + 4000,
            rasterStart: i * 16700 + 4500,
            rasterFinish: i * 16700 + 89000,
            rasterFinishWallTime: i * 16700 + 89000,
          ),
      ];
      BetaTelemetryService.onFrameTimings(timings);
      expect(BetaTelemetryService.winFrameTimes, hasLength(20));
      expect(BetaTelemetryService.winFrameTimes.first, closeTo(89.0, 0.01));
    });
  });

  group('issue-95 #5: show log', () {
    late List<Map<String, dynamic>> rows;
    late ShowLog log;
    AnalyzedAudio frame({double conf = 0.85, double live = 0.31}) =>
        AnalyzedAudio.zero().copyWith(
          raw: const AudioFeatures(
              env: 0, onset: 0, bands: [0, 0, 0, 0, 0, 0], rms: 0.1, peak: 0.1, timestamp: 0),
          bpm: 120,
          bpmConfidence: conf,
          liveConf: live,
          beatPhase: 0.1,
          beatClockState: BeatConfidence.locked,
        );
    setUp(() {
      rows = [];
      log = ShowLog((l) => rows.add(jsonDecode(l) as Map<String, dynamic>));
      log.header(0, const {});
    });

    test('tick rows carry the raw confidence beside the floored conf', () {
      log.frame(100, frame());
      log.tick(0.5);
      expect(rows.last['conf'], 0.85);
      expect(rows.last['lconf'], 0.31);
    });

    test('tick rows carry the R1 state when known, nothing when not', () {
      log.frame(100, frame());
      log.tick(0.5);
      expect(rows.last.containsKey('np'), isFalse);
      log.noPulse = true;
      log.tick(0.5);
      expect(rows.last['np'], 1);
      log.noPulse = false;
      log.tick(0.5);
      expect(rows.last['np'], 0);
    });

    test('held rows are throttled on audio time, a new reason gets through sooner', () {
      for (var t = 0; t <= 300; t += 20) {
        log.frame(t, frame());
        log.held('gap');
      }
      log.frame(420, frame());
      log.held('pg');
      final held = rows.where((r) => (r['why'] as String).startsWith('held:')).toList();
      expect(held.map((r) => '${r['t']} ${r['why']}').toList(),
          ['0 held:gap', '260 held:gap', '420 held:pg']);
    });

    test('a regular onset is its own row', () {
      log.frame(40, frame());
      log.onset();
      expect(rows.last['why'], 'onset');
      expect(rows.last['t'], 40);
    });
  });

  group('issue-95: live duration', () {
    test('elapsedMs is on the logger clock, 0 before start', () {
      var now = 1000000;
      final log = SessionEventLogger(clockNowMs: () => now);
      expect(log.elapsedMs, 0);
      log.start(effect: 'basic', palette: 'nature', role: 'solo');
      now += 65000;
      expect(log.elapsedMs, 65000);
    });
  });
}
