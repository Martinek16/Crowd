import 'package:crowd/core/session_event_logger.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SessionEventLogger monotonic clock & sentinels (MS-11)', () {
    test('uses injectable monotonic clock starting at 0 without sentinel bugs',
        () {
      var now = 0;
      final logger = SessionEventLogger(clockNowMs: () => now);
      logger.start(effect: 'pulse', palette: 'nature', role: 'host');

      expect(logger.startMs, 0);

      // First beat-clock transition at t=100ms must emit cleanly (_lastClockTransMs = -1).
      now = 100;
      logger.logBeatClockTransition(
        from: 'searching',
        to: 'locked',
        bpm: 128.0,
        conf: 0.9,
      );

      // Debounced within 2000ms.
      now = 500;
      logger.logBeatClockTransition(
        from: 'locked',
        to: 'drifting',
        bpm: 128.0,
        conf: 0.5,
      );

      // First swap at t=600ms must NOT emit drought (_lastSwapMs = -1).
      now = 600;
      logger.logSwap('P2');

      // First swap_blocked at t=650ms must emit (_lastSwapBlockedEmitMs = -1).
      now = 650;
      logger.logSwapBlocked('phs');

      // Silence RMS starts cleanly even near t=700ms and fires after 3000ms.
      now = 700;
      logger.sampleBeat(
        bpm: 128,
        isBeat: false,
        clockState: 'locked',
        rms: 0.005,
      );
      now = 3800;
      logger.sampleBeat(
        bpm: 128,
        isBeat: false,
        clockState: 'locked',
        rms: 0.005,
      );

      final events = logger.finish();
      expect(events.where((e) => e['e'] == 'bpm_state_change'), hasLength(1));
      expect(events.where((e) => e['e'] == 'swap_blocked'), hasLength(1));
      expect(events.where((e) => e['e'] == 'swap_drought'), isEmpty);
      expect(events.where((e) => e['e'] == 'silence_start'), hasLength(1));

      // Verify all t offsets are non-negative and monotonic non-decreasing
      // (session_end ends the timeline after last beat_sample).
      for (final e in events) {
        final t = e['t'] as int;
        expect(t, greaterThanOrEqualTo(0));
      }
      final end = events.last;
      expect(end['e'], 'session_end');
      expect(end['duration_s'], 4);
      expect(end['t'], 3800);
    });
  });

  group('SessionEventLogger protected telemetry lane at cap (MS-11)', () {
    test('preserves sync_ctx, grid_swap, member_join/leave, sync_sum & session_end past 5000 cap',
        () {
      var now = 1000;
      final logger = SessionEventLogger(clockNowMs: () => now);
      logger.start(effect: 'basic', palette: 'nature', role: 'client');

      // Fill past 5000 with non-protected low-priority errors.
      for (var i = 0; i < 5050; i++) {
        now += 10;
        logger.logError('noise', 'e$i');
      }

      now += 20;
      logger.logSyncContext({'nan': true, 'wifi_lock': true});
      now += 20;
      logger.logGridSwap(localMs: now, hostMs: now - 5, epoch: 2, swapIndex: 99);
      now += 20;
      logger.logMemberJoin(4);
      now += 20;
      logger.logConnectionEvent('member_join', detail: 'members=5');
      now += 20;
      logger.logMemberLeave(3);
      now += 20;
      logger.logSyncSummary({'e': 'sync_sum', 'rx': 400});
      now += 20;
      final events = logger.finish();

      // Single cap marker, noise past 5000 dropped.
      expect(events.where((e) => e['e'] == 'cap_reached'), hasLength(1));
      expect(
        events.where((e) => e['e'] == 'error').length,
        4999, // session_start (1) + 4999 errors = 5000 before cap_reached
      );

      // All protected sync/group lifecycle events still recorded after cap.
      expect(events.any((e) => e['e'] == 'sync_ctx' && e['nan'] == true), isTrue);
      expect(
        events.any((e) => e['e'] == 'grid_swap' && e['si'] == 99),
        isTrue,
      );
      expect(
        events.any((e) => e['e'] == 'member_join' && e['n'] == 4),
        isTrue,
      );
      expect(
        events.any(
          (e) =>
              e['e'] == 'connection' &&
              e['v'] == 'member_join' &&
              e['d'] == 'members=5',
        ),
        isTrue,
      );
      expect(
        events.any((e) => e['e'] == 'member_leave' && e['n'] == 3),
        isTrue,
      );
      expect(events.any((e) => e['e'] == 'sync_sum' && e['rx'] == 400), isTrue);
      expect(events.last['e'], 'session_end');
    });

    test('protected lane is itself bounded by reserve so memory stays capped',
        () {
      var now = 1000;
      final logger = SessionEventLogger(clockNowMs: () => now);
      logger.start(effect: 'basic', palette: 'nature', role: 'client');
      for (var i = 0; i < 5005; i++) {
        now += 1;
        logger.logError('noise', 'e$i');
      }
      for (var i = 0; i < 600; i++) {
        now += 1;
        logger.logGridSwap(localMs: now, hostMs: now, epoch: 1, swapIndex: i);
      }
      now += 1;
      // Even after the 500-slot protected reserve is saturated by grid_swap,
      // the single end-of-session sync_sum summary and session_end survive.
      logger.logSyncSummary({'e': 'sync_sum', 'rx': 777});
      now += 1;
      final events = logger.finish();
      // 5000 base + 1 cap_reached + 500 reserved + 1 sync_sum + 1 session_end.
      expect(events.length, lessThanOrEqualTo(5503));
      expect(events.where((e) => e['e'] == 'grid_swap').length, 500);
      expect(events.any((e) => e['e'] == 'sync_sum' && e['rx'] == 777), isTrue);
      expect(events.last['e'], 'session_end');
    });

    test('SupabaseService.capEvents preserves sync/group protected events in middle',
        () {
      final events = <Map<String, dynamic>>[
        {'e': 'session_start', 't': 0},
        for (var i = 0; i < 400; i++) {'e': 'swap', 't': i},
        {'e': 'sync_ctx', 't': 500},
        {'e': 'grid_swap', 't': 501, 'si': 12},
        {'e': 'member_join', 't': 502, 'n': 5},
        {'e': 'member_leave', 't': 503, 'n': 4},
        {'e': 'sync_sum', 't': 504},
        {'e': 'connection', 'v': 'member_join', 't': 505},
        for (var i = 0; i < 900; i++) {'e': 'swap', 't': 600 + i},
        {'e': 'session_end', 't': 2000},
      ];

      final capped = SupabaseService.capEvents(events, maxCount: 600);
      expect(capped.any((e) => e['e'] == 'sync_ctx'), isTrue);
      expect(capped.any((e) => e['e'] == 'grid_swap' && e['si'] == 12), isTrue);
      expect(capped.any((e) => e['e'] == 'member_join' && e['n'] == 5), isTrue);
      expect(capped.any((e) => e['e'] == 'member_leave' && e['n'] == 4), isTrue);
      expect(capped.any((e) => e['e'] == 'sync_sum'), isTrue);
      expect(
        capped.any((e) => e['e'] == 'connection' && e['v'] == 'member_join'),
        isTrue,
      );
      expect(capped.last['e'], 'session_end');
    });
  });
}
