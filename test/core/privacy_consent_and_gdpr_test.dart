// Unit tests for MS-09 P0 Privacy Consent Enforcement, GDPR Art. 17 Erasure,
// hardened Supabase RLS migration SQL, and append-only cfg_write.sh checks.

import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/core/analytics.dart';
import 'package:crowd/core/supabase_outbox.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpOutbox;
  late Directory tmpExtOutbox;
  late Directory tmpShowLogs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tmpOutbox = await Directory.systemTemp.createTemp('ms09_outbox_');
    tmpExtOutbox = await Directory.systemTemp.createTemp('ms09_outbox_ext_');
    tmpShowLogs = await Directory.systemTemp.createTemp('ms09_showlogs_');
    SupabaseOutbox.debugDirOverride = tmpOutbox;
    SupabaseOutbox.debugExternalDirOverride = tmpExtOutbox;
    SupabaseOutbox.keepLocal = false;
    SupabaseService.debugShowLogsDirOverride = tmpShowLogs;
    SupabaseService.resetDeviceIdCacheForTest();
    SupabaseService.setTelemetryOptIn(false);
    Analytics.debugOptInHook = null;
    Analytics.debugOptOutHook = null;
    Analytics.debugResetHook = null;
  });

  tearDown(() async {
    Analytics.debugOptInHook = null;
    Analytics.debugOptOutHook = null;
    Analytics.debugResetHook = null;
    SupabaseService.debugShowLogsDirOverride = null;
    SupabaseService.resetDeviceIdCacheForTest();
    SupabaseService.setTelemetryOptIn(false);
    SupabaseOutbox.debugDirOverride = null;
    SupabaseOutbox.debugExternalDirOverride = null;
    SupabaseOutbox.keepLocal = false;
    if (await tmpOutbox.exists()) await tmpOutbox.delete(recursive: true);
    if (await tmpExtOutbox.exists()) await tmpExtOutbox.delete(recursive: true);
    if (await tmpShowLogs.exists()) await tmpShowLogs.delete(recursive: true);
  });

  group('Analytics SDK opt-in/out & resetIdentity', () {
    test('setOptIn invokes PostHog optIn/optOut hooks and updates state',
        () async {
      var optInCalls = 0;
      var optOutCalls = 0;
      Analytics.debugOptInHook = () async => optInCalls++;
      Analytics.debugOptOutHook = () async => optOutCalls++;

      Analytics.setOptIn(true);
      await Future<void>.delayed(Duration.zero);
      expect(Analytics.isOptedIn, isTrue);
      expect(optInCalls, 1);

      Analytics.startSession();
      expect(Analytics.currentSessionId, isNotEmpty);

      Analytics.setOptIn(false);
      await Future<void>.delayed(Duration.zero);
      expect(Analytics.isOptedIn, isFalse);
      expect(Analytics.currentSessionId, isEmpty);
      expect(optOutCalls, 1);
    });

    test('resetIdentity clears session, calls reset + optOut', () async {
      var resets = 0;
      var optOuts = 0;
      Analytics.debugResetHook = () async => resets++;
      Analytics.debugOptOutHook = () async => optOuts++;

      Analytics.setOptIn(true);
      Analytics.startSession();
      await Analytics.resetIdentity();

      expect(Analytics.isOptedIn, isFalse);
      expect(Analytics.currentSessionId, isEmpty);
      expect(resets, 1);
      expect(optOuts, 1);
    });
  });

  group('SupabaseService telemetry opt-out & GDPR erasure', () {
    test('opted-out state blocks telemetry and clears queued outbox writes',
        () async {
      await SupabaseOutbox.enqueue(const PendingWrite(
        table: 'app_sessions',
        mode: WriteMode.insert,
        payload: {'session_id': 'queued-1'},
      ));
      expect(await SupabaseOutbox.hasPending(), isTrue);

      SupabaseService.setTelemetryOptIn(false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await SupabaseOutbox.hasPending(), isFalse);

      var upsertShowLogExecuted = false;
      await SupabaseService.upsertShowLog(
        {'session_id': 's1', 'parts': 1},
        debugExec: (_) async => upsertShowLogExecuted = true,
      );
      expect(upsertShowLogExecuted, isFalse);

      // Every other background telemetry sink returns cleanly as a no-op.
      await SupabaseService.upsertBetaTester(appVersion: '1.7.3');
      await SupabaseService.sendCrashReport(
        screen: 'home',
        error: 'err',
        stackTrace: 'trace',
        appVersion: '1.7.3',
      );
      await SupabaseService.sendJoinAttempt(
        eventCode: 'ABC123',
        method: 'code',
        result: 'timeout',
      );
      await SupabaseService.insertAppSession(
        sessionId: 's1',
        role: 'solo',
        effect: 'basic',
        paletteColors: '#000000,#FFFFFF',
        appVersion: '1.7.3',
      );
      await SupabaseService.updateAppSession(
        sessionId: 's1',
        durationS: 30,
        peakMembers: 1,
      );
      expect(
        await SupabaseService.uploadShowLogPart('p1', Uint8List.fromList([1])),
        isFalse,
      );
      await SupabaseService.patchAppSessionProgress(
        sessionId: 's1',
        durationS: 10,
        peakMembers: 1,
      );
      await SupabaseService.patchSessionBattery(
        sessionId: 's1',
        batteryEnd: 0.9,
      );
      await SupabaseService.sendBetaDspBatch(
        sessionId: 's1',
        snapshots: const [<String, dynamic>{'t_s': 2.0}],
      );
      expect(
        await SupabaseService.sendBeatEvents(
          sessionId: 's1',
          events: const [<String, dynamic>{'t_s': 1.0}],
        ),
        isFalse,
      );
      await SupabaseService.sendSessionRating(sessionId: 's1', rating: 5);
      await SupabaseService.flushOutbox();
      expect(await SupabaseOutbox.hasPending(), isFalse);
    });

    test('deleteAllDeviceData clears outbox, resets device_id & opt-in on RPC success',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'analytics_opt_in': true,
      });
      SupabaseService.setTelemetryOptIn(true);
      final originalId = await SupabaseService.getDeviceId();
      expect(originalId, isNotEmpty);

      await SupabaseOutbox.enqueue(const PendingWrite(
        table: 'app_sessions',
        mode: WriteMode.insert,
        payload: {'session_id': 's1'},
      ));
      final logSessionDir = Directory('${tmpShowLogs.path}/s1')..createSync();
      File('${logSessionDir.path}/part_0000.jsonl.gz').writeAsBytesSync([1, 2]);
      expect(await SupabaseOutbox.hasPending(), isTrue);
      expect(logSessionDir.existsSync(), isTrue);

      var resetCalls = 0;
      Analytics.debugResetHook = () async => resetCalls++;
      Analytics.debugOptOutHook = () async {};

      String? deletedId;
      final ok = await SupabaseService.deleteAllDeviceData(
        debugDeleteRpc: (id) async => deletedId = id,
      );

      expect(ok, isTrue);
      expect(deletedId, originalId);
      expect(resetCalls, 1);
      expect(SupabaseService.telemetryOptIn, isFalse);
      expect(await SupabaseOutbox.hasPending(), isFalse);
      expect(tmpShowLogs.listSync(), isEmpty);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('device_id'), isNull);
      expect(prefs.getBool('analytics_opt_in'), isFalse);

      // Next session generates a fresh unrelated device UUID.
      final nextId = await SupabaseService.getDeviceId();
      expect(nextId, isNot(originalId));
    });

    test('deleteAllDeviceData never fakes success when RPC fails', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'analytics_opt_in': true,
      });
      SupabaseService.setTelemetryOptIn(true);
      final originalId = await SupabaseService.getDeviceId();

      final ok = await SupabaseService.deleteAllDeviceData(
        debugDeleteRpc: (_) async => throw const SocketException('offline'),
      );

      expect(ok, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('device_id'), originalId);
      expect(prefs.getBool('analytics_opt_in'), isTrue);
      expect(SupabaseService.telemetryOptIn, isTrue);
    });
  });

  group('Migration & config tooling hygiene', () {
    test('20261128_stage4_rls_and_gdpr.sql hardens events, telemetry & storage',
        () {
      final sql = File('supabase/20261128_stage4_rls_and_gdpr.sql')
          .readAsStringSync();
      final bootstrap = File('supabase/bootstrap.sql').readAsStringSync();
      expect(sql, contains('create or replace function public.delete_device_data'));
      expect(sql, contains('set search_path = public, pg_temp'));
      expect(sql, contains('gdpr_storage_purge_queue'));
      expect(sql, isNot(contains('delete from storage.objects')));
      expect(sql, contains('create or replace function public.lookup_event_public'));
      expect(sql, contains('create or replace function public.verify_event_pin'));
      expect(sql, contains('drop policy if exists "anon can read events" on public.events'));
      expect(sql, contains('drop policy if exists "app delete sessions" on public.app_sessions'));
      expect(sql, contains('file_size_limit = 2097152'));
      expect(bootstrap, contains('set search_path = public, pg_temp'));
      expect(bootstrap, contains('gdpr_storage_purge_queue'));
      expect(bootstrap, isNot(contains('delete from storage.objects')));
      expect(bootstrap, contains('file_size_limit = 2097152'));
      expect(bootstrap, isNot(contains('"anon can read events"')));
      expect(bootstrap, isNot(contains('"app delete sessions"')));

      final consolidated = File('supabase/20261204_all_pending_release_migrations.sql')
          .readAsStringSync();
      final hotfix = File('supabase/20261206_fix_gdpr_storage_delete.sql')
          .readAsStringSync();
      for (final doc in [sql, bootstrap, consolidated, hotfix]) {
        expect(doc, contains('gdpr_storage_purge_queue'));
        expect(doc, isNot(contains('delete from storage.objects')));
        expect(doc, contains('crowd_request_device_id(), \'\') <> v_clean'));
        expect(doc, contains('v_caller_role in (\'anon\', \'authenticated\')'));
        expect(doc, isNot(contains('current_user in (\'anon\', \'authenticated\')')));
      }
    });

    test('tools/cfg_write.sh enforces append-only rollback & WCAG bounds', () {
      final script = File('tools/cfg_write.sh').readAsStringSync();
      expect(script, contains('rollback)'));
      expect(script, contains('FAILED REACTIVATE'));
      expect(script, contains('fl_max_per_s'));
      expect(script, contains('fl_delta_l'));
      expect(script, contains('fe_min_toggle_gap_ms'));
      expect(script, contains('-X POST'));
    });
  });
}
