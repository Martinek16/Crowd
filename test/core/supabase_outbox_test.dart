import 'dart:io';

import 'package:crowd/core/supabase_outbox.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Directory tmpExt;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('outbox_test_');
    tmpExt = await Directory.systemTemp.createTemp('outbox_ext_test_');
    SupabaseOutbox.debugDirOverride = tmp;
    SupabaseOutbox.debugExternalDirOverride = tmpExt;
    SupabaseOutbox.keepLocal = false;
  });

  tearDown(() async {
    SupabaseOutbox.debugDirOverride = null;
    SupabaseOutbox.debugExternalDirOverride = null;
    SupabaseOutbox.keepLocal = false;
    if (await tmp.exists()) await tmp.delete(recursive: true);
    if (await tmpExt.exists()) await tmpExt.delete(recursive: true);
  });

  // A predicate matching the real classifier closely enough for these tests:
  // a thrown _Net is "still offline", anything else is permanent.
  bool isNet(Object e) => e is _Net;

  group('PendingWrite serialization', () {
    test('update round-trips all targeting fields', () {
      const w = PendingWrite(
        table: 'app_sessions',
        mode: WriteMode.update,
        payload: {'duration_s': 42, 'nested': [1, 2, 3]},
        eqColumn: 'session_id',
        eqValue: 'abc',
        dedupKey: 'app_sessions_update_abc',
      );
      final back = PendingWrite.fromJson(w.toJson());
      expect(back.table, 'app_sessions');
      expect(back.mode, WriteMode.update);
      expect(back.eqColumn, 'session_id');
      expect(back.eqValue, 'abc');
      expect(back.dedupKey, 'app_sessions_update_abc');
      expect(back.payload['duration_s'], 42);
      expect(back.payload['nested'], [1, 2, 3]);
    });
  });

  group('flush ordering (FK chain)', () {
    test('replays oldest-first: parent insert before child upsert', () async {
      await SupabaseOutbox.enqueue(const PendingWrite(
        table: 'app_sessions',
        mode: WriteMode.insert,
        payload: {'session_id': 's1'},
        dedupKey: 'app_sessions_insert_s1',
      ));
      await SupabaseOutbox.enqueue(const PendingWrite(
        table: 'beta_dsp_log',
        mode: WriteMode.upsert,
        payload: {'session_id': 's1'},
        onConflict: 'session_id',
        dedupKey: 'beta_dsp_log_s1',
      ));

      final order = <String>[];
      await SupabaseOutbox.flush((w) async => order.add(w.table), isNet);

      expect(order, ['app_sessions', 'beta_dsp_log']);
      expect(await SupabaseOutbox.hasPending(), isFalse);
    });
  });

  group('flush error handling', () {
    test('stops on network error and preserves the rest in order', () async {
      await SupabaseOutbox.enqueue(const PendingWrite(
          table: 'app_sessions', mode: WriteMode.insert, payload: {'i': 0}));
      await SupabaseOutbox.enqueue(const PendingWrite(
          table: 'beta_dsp_log', mode: WriteMode.upsert, payload: {'i': 1}));
      await SupabaseOutbox.enqueue(const PendingWrite(
          table: 'beta_beat_events', mode: WriteMode.upsert, payload: {'i': 2}));

      // Go offline right after the first write.
      var calls = 0;
      await SupabaseOutbox.flush((w) async {
        calls++;
        if (calls == 2) throw _Net();
      }, isNet);

      // First sent+deleted; the failing one and everything after it remain.
      expect(calls, 2);
      expect(await SupabaseOutbox.hasPending(), isTrue);

      // Reconnect: the remaining two replay in original order.
      final order = <int>[];
      await SupabaseOutbox.flush((w) async => order.add(w.payload['i'] as int), isNet);
      expect(order, [1, 2]);
      expect(await SupabaseOutbox.hasPending(), isFalse);
    });

    test('concurrent flushes are mutually exclusive (mutex guard)', () async {
      await SupabaseOutbox.enqueue(const PendingWrite(
          table: 'app_sessions', mode: WriteMode.insert, payload: {'i': 0}));

      var concurrentCalls = 0;
      var maxConcurrency = 0;

      final future1 = SupabaseOutbox.flush((w) async {
        concurrentCalls++;
        if (concurrentCalls > maxConcurrency) maxConcurrency = concurrentCalls;
        await Future.delayed(const Duration(milliseconds: 50));
        concurrentCalls--;
      }, isNet);

      final future2 = SupabaseOutbox.flush((w) async {
        concurrentCalls++;
        if (concurrentCalls > maxConcurrency) maxConcurrency = concurrentCalls;
        await Future.delayed(const Duration(milliseconds: 50));
        concurrentCalls--;
      }, isNet);

      await Future.wait([future1, future2]);

      expect(maxConcurrency, 1,
          reason: 'flush mutex must guarantee at most one execution at a time');
      expect(await SupabaseOutbox.hasPending(), isFalse);
    });

    test('drops a permanently-failing write so it cannot wedge the queue',
        () async {
      await SupabaseOutbox.enqueue(const PendingWrite(
          table: 'beta_dsp_log', mode: WriteMode.upsert, payload: {'i': 0}));
      await SupabaseOutbox.enqueue(const PendingWrite(
          table: 'beta_beat_events', mode: WriteMode.upsert, payload: {'i': 1}));

      final sent = <int>[];
      await SupabaseOutbox.flush((w) async {
        final i = w.payload['i'] as int;
        if (i == 0) throw StateError('schema drift'); // permanent
        sent.add(i);
      }, isNet);

      // The bad one was dropped, the good one went through.
      expect(sent, [1]);
      expect(await SupabaseOutbox.hasPending(), isFalse);
    });
  });

  group('dedup', () {
    test('same dedupKey keeps only the latest queued write', () async {
      await SupabaseOutbox.enqueue(const PendingWrite(
        table: 'beta_dsp_log',
        mode: WriteMode.upsert,
        payload: {'v': 1},
        onConflict: 'session_id',
        dedupKey: 'beta_dsp_log_s1',
      ));
      await SupabaseOutbox.enqueue(const PendingWrite(
        table: 'beta_dsp_log',
        mode: WriteMode.upsert,
        payload: {'v': 2},
        onConflict: 'session_id',
        dedupKey: 'beta_dsp_log_s1',
      ));

      final values = <int>[];
      await SupabaseOutbox.flush((w) async => values.add(w.payload['v'] as int), isNet);

      expect(values, [2]); // one file, latest payload
    });
  });

  group('outbox_keep_local external queue', () {
    test('applyConfig switches active queue directory between internal and external', () async {
      SupabaseOutbox.applyConfig({'outbox_keep_local': 0});
      await SupabaseOutbox.enqueue(const PendingWrite(
        table: 'app_sessions',
        mode: WriteMode.insert,
        payload: {'session_id': 'internal-s1'},
      ));
      expect(tmp.listSync().whereType<File>(), hasLength(1));
      expect(tmpExt.listSync().whereType<File>(), isEmpty);

      SupabaseOutbox.applyConfig({'outbox_keep_local': 1});
      await SupabaseOutbox.enqueue(const PendingWrite(
        table: 'app_sessions',
        mode: WriteMode.insert,
        payload: {'session_id': 'external-s1'},
      ));
      expect(tmpExt.listSync().whereType<File>(), hasLength(1));

      final extPayloads = <String>[];
      await SupabaseOutbox.flush(
        (w) async => extPayloads.add(w.payload['session_id'] as String),
        isNet,
      );
      expect(extPayloads, ['external-s1']);
      expect(tmpExt.listSync().whereType<File>(), isEmpty);
      expect(tmp.listSync().whereType<File>(), hasLength(1));
    });
  });

  group('SupabaseService.upsertShowLog offline queueing', () {
    setUp(() => SupabaseService.setTelemetryOptIn(true));
    tearDown(() => SupabaseService.setTelemetryOptIn(false));

    test('queues deduplicated show_logs upsert on SocketException', () async {
      await SupabaseService.upsertShowLog(
        {'session_id': 's1', 'parts': 1, 'rows': 10},
        debugExec: (_) async => throw const SocketException('offline'),
      );
      await SupabaseService.upsertShowLog(
        {'session_id': 's1', 'parts': 2, 'rows': 25},
        debugExec: (_) async => throw const SocketException('offline'),
      );

      final flushed = <PendingWrite>[];
      await SupabaseOutbox.flush((w) async => flushed.add(w), isNet);

      expect(flushed, hasLength(1));
      expect(flushed.single.table, 'show_logs');
      expect(flushed.single.mode, WriteMode.upsert);
      expect(flushed.single.onConflict, 'session_id');
      expect(flushed.single.dedupKey, 'show_logs_s1');
      expect(flushed.single.payload['parts'], 2);
      expect(flushed.single.payload['rows'], 25);
    });

    test('does not queue show_logs write on PostgrestException', () async {
      await SupabaseService.upsertShowLog(
        {'session_id': 's1', 'parts': 1},
        debugExec: (_) async => throw const PostgrestException(message: 'bad col'),
      );
      expect(await SupabaseOutbox.hasPending(), isFalse);
    });
  });
}

class _Net implements Exception {}
