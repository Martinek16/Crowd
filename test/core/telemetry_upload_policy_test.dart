import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/core/beta_telemetry_service.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:crowd/core/telemetry_upload_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _testPhone = 'aaaaaaaa-1111-2222-3333-444444444444';
const _ordinary = 'bbbbbbbb-1111-2222-3333-444444444444';

Map<String, dynamic> _cfg(Object? level, [Object? devices]) => {
  'telemetry_upload_level': level,
  'telemetry_full_devices':
      devices ?? [TelemetryUpload.hashDeviceId(_testPhone)],
};

void main() {
  group('resolve', () {
    test('off by default', () {
      expect(TelemetryUpload.resolve({}, _ordinary), TelemetryUpload.full);
      expect(TelemetryUpload.resolve(_cfg(0), _ordinary), TelemetryUpload.full);
    });

    test('levels for an ordinary phone', () {
      expect(
        TelemetryUpload.resolve(_cfg(1), _ordinary),
        TelemetryUpload.noRaw,
      );
      expect(
        TelemetryUpload.resolve(_cfg(1.0), _ordinary),
        TelemetryUpload.noRaw,
      );
      expect(
        TelemetryUpload.resolve(_cfg('2'), _ordinary),
        TelemetryUpload.summaryOnly,
      );
    });

    test('a test phone always sends everything', () {
      for (final level in [1, 2, 99]) {
        expect(
          TelemetryUpload.resolve(_cfg(level), _testPhone.toUpperCase()),
          TelemetryUpload.full,
        );
      }
    });

    test('no test phones named, or junk: everyone stays on full', () {
      for (final devices in [
        '',
        <String>[],
        'abc',
        5,
        [_testPhone],
      ]) {
        expect(
          TelemetryUpload.resolve(_cfg(2, devices), _ordinary),
          TelemetryUpload.full,
          reason: '$devices',
        );
      }
      expect(
        TelemetryUpload.resolve(_cfg('two'), _ordinary),
        TelemetryUpload.full,
      );
      expect(TelemetryUpload.resolve(_cfg(2), null), TelemetryUpload.full);
    });
  });

  group('what leaves the phone', () {
    late HttpServer server;
    final sent = <String>[];

    Future<void> phone(String deviceId, int level) async {
      SharedPreferences.setMockInitialValues({
        'device_id': deviceId,
        'remote_config_cache': jsonEncode(_cfg(level)),
      });
    }

    setUp(() async {
      sent.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        final body = await utf8.decoder.bind(r).join().catchError((_) => '');
        sent.add('${r.uri.path} $body');
        r.response.statusCode = 201;
        r.response.headers.contentType = ContentType.json;
        r.response.write('{}');
        await r.response.close();
      });
      SupabaseService.debugClient = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-key',
      );
      SupabaseService.setTelemetryOptIn(true);
    });

    tearDown(() async {
      SupabaseService.debugClient = null;
      SupabaseService.setTelemetryOptIn(false);
      await server.close(force: true);
    });

    Future<void> wholeSession() async {
      final events = [
        {'t': 1, 'e': 'beat_sample'},
      ];
      await SupabaseService.patchAppSessionProgress(
        sessionId: 's',
        durationS: 60,
        peakMembers: 1,
        events: events,
      );
      await SupabaseService.updateAppSession(
        sessionId: 's',
        durationS: 90,
        peakMembers: 1,
        events: events,
        report: {'score': 80},
        telemetryTier: 1,
        heavyReasons: ['beta'],
      );
      await SupabaseService.sendBetaDspBatch(
        sessionId: 's',
        snapshots: [
          {'t_s': 1},
        ],
      );
      await SupabaseService.sendBeatEvents(
        sessionId: 's',
        events: [
          {'t_s': 1},
        ],
      );
      await SupabaseService.uploadShowLogPart('s/0.gz', Uint8List(4));
      await SupabaseService.upsertShowLog({'session_id': 's'});
    }

    bool any(String part) => sent.any((r) => r.contains(part));

    test('test phone on level 2 sends everything', () async {
      await phone(_testPhone, 2);
      await wholeSession();
      for (final part in [
        'beat_sample',
        'beta_dsp_log',
        'beta_beat_events',
        'show-logs',
        'rest/v1/show_logs',
        '"telemetry_tier":1',
      ]) {
        expect(any(part), isTrue, reason: part);
      }
    });

    test('level 1 keeps the event log and drops the raw streams', () async {
      await phone(_ordinary, 1);
      await wholeSession();
      expect(any('beat_sample'), isTrue);
      expect(any('"telemetry_tier":0'), isTrue);
      expect(any('beta_'), isFalse);
      expect(any('show'), isFalse);
    });

    Future<void> deltaCheckpoint() async {
      BetaTelemetryService.resetDeltaForTest();
      await BetaTelemetryService.flushDeltaForTest(
        's',
        [
          {'t_s': 1},
        ],
        [
          {'t_s': 1},
        ],
      );
    }

    test('delta checkpoints obey the level too', () async {
      await phone(_ordinary, 1);
      await deltaCheckpoint();
      expect(sent, isEmpty);
      expect(BetaTelemetryService.dspDeltaSent, 0);

      await phone(_testPhone, 2);
      await deltaCheckpoint();
      expect(any('beta_dsp_log'), isTrue);
      expect(any('beta_beat_events'), isTrue);
    });

    test('level 2 sends only the session row and report', () async {
      await phone(_ordinary, 2);
      await wholeSession();
      expect(sent, isNotEmpty);
      expect(sent.every((r) => r.startsWith('/rest/v1/app_sessions')), isTrue);
      expect(any('"report"'), isTrue);
      expect(any('beat_sample'), isFalse);
    });
  });

  test('a stalled legacy config fetch gives up', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((_) {}); // never answers
    SupabaseService.debugClient = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-key',
    );
    addTearDown(() async {
      SupabaseService.debugClient = null;
      await server.close(force: true);
    });
    final row = await SupabaseService.fetchDspVersionConfig(
      '1.0.0',
    ).timeout(const Duration(seconds: 6));
    expect(row, isNull);
  });
}
