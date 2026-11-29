import 'package:crowd/core/session_event_logger.dart';
import 'package:crowd/core/sync_telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

/// issue-23 logger paths: what the sync flags add, and nothing when off.
void main() {
  SessionEventLogger started() =>
      SessionEventLogger()..start(effect: 'basic', palette: 'neon', role: 'client');

  void diag(SessionEventLogger l, {String? src, int? err, double? bconf}) =>
      l.logGridDiag(
        clockReady: true,
        offsetMs: 12.4,
        rttMs: 3.6,
        schedReady: true,
        seedIndex: 4,
        gridAgeMs: 120,
        syncTicks: 30,
        effSwap: true,
        clockSource: src,
        clockErrMs: err,
        beatConf: bconf,
      );

  test('grid_diag without the sync fields has exactly the old keys', () {
    final l = started();
    diag(l);
    final e = l.currentEvents.lastWhere((e) => e['e'] == 'grid_diag');
    expect(
      e.keys.toSet(),
      {'e', 'ck', 'off', 'rtt', 'sch', 'seed', 'age', 'ticks', 'eff', 't'},
    );
  });

  test('grid_diag with the sync fields', () {
    final l = started();
    diag(l, src: 'ts2', err: 2, bconf: 0.8765);
    final e = l.currentEvents.lastWhere((e) => e['e'] == 'grid_diag');
    expect(e['src'], 'ts2');
    expect(e['err'], 2);
    expect(e['bconf'], 0.88);
  });

  test('sync summary is written past the event cap, session_end stays last',
      () {
    final l = started();
    for (var i = 0; i < 6000; i++) {
      l.logError('flood', 'msg $i');
    }
    final t = SyncTelemetry()..applyRemoteConfig({'sync_tel_enabled': 1});
    t.beatAt(hostMs: 0, beatIndex: 0, epoch: 1);
    t.beatAt(hostMs: 500, beatIndex: 1, epoch: 1);
    l.logSyncSummary(t.summary());
    l.logSyncContext({'role': 'client'}); // MS-11 protected telemetry lane
    final events = l.finish();
    expect(events.where((e) => e['e'] == 'sync_sum').length, 1);
    expect(events.where((e) => e['e'] == 'sync_ctx').length, 1);
    expect(events.last['e'], 'session_end');
    final sum = events.firstWhere((e) => e['e'] == 'sync_sum');
    expect(sum['beats_n'], 1);
    expect(sum['t'], isA<int>());
  });

  test('nothing is logged before start', () {
    final l = SessionEventLogger();
    l.logSyncSummary({'e': 'sync_sum'});
    l.logSyncContext({'role': 'host'});
    expect(l.currentEvents, isEmpty);
  });
}
