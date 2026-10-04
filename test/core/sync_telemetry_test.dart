import 'dart:io';

import 'package:crowd/audio/swap_scheduler.dart';
import 'package:crowd/core/sync_telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

SyncTelemetry _on() => SyncTelemetry()
  ..applyRemoteConfig({'sync_tel_enabled': 1, 'sync_click_enabled': 1});

void main() {
  group('flags', () {
    test('default off, numeric >= 0.5 is on', () {
      final t = SyncTelemetry();
      expect(t.active, isFalse);
      t.applyRemoteConfig({'sync_tel_enabled': 0.5, 'sync_click_enabled': 0.4});
      expect(t.telemetryEnabled, isTrue);
      expect(t.clickEnabled, isFalse);
      t.applyRemoteConfig({'sync_tel_enabled': '1', 'sync_click_enabled': null});
      expect(t.active, isFalse, reason: 'non-numeric and null are off');
    });
  });

  group('beatAt', () {
    test('first call seeds, every forward boundary counts once', () {
      final t = _on();
      expect(t.beatAt(hostMs: 1000, beatIndex: 5, epoch: 1), isFalse);
      expect(t.beatAt(hostMs: 1010, beatIndex: 5, epoch: 1), isFalse);
      expect(t.beatAt(hostMs: 1500, beatIndex: 6, epoch: 1), isTrue);
      expect(t.beatAt(hostMs: 1516, beatIndex: 6, epoch: 1), isFalse);
      expect(t.beats, 1);
    });

    test('a jump of several beats (stalled frame) is one beat', () {
      final t = _on();
      t.beatAt(hostMs: 0, beatIndex: 0, epoch: 1);
      expect(t.beatAt(hostMs: 2000, beatIndex: 4, epoch: 1), isTrue);
      expect(t.beats, 1);
    });

    test('one-step drop holds and does not double count the boundary', () {
      final t = _on();
      t.beatAt(hostMs: 0, beatIndex: 3, epoch: 1);
      expect(t.beatAt(hostMs: 500, beatIndex: 4, epoch: 1), isTrue);
      // Clock jitter pulls the index back by one: no beat, seed kept.
      expect(t.beatAt(hostMs: 498, beatIndex: 3, epoch: 1), isFalse);
      // Back on 4: the same boundary again, must NOT count a second time.
      expect(t.beatAt(hostMs: 502, beatIndex: 4, epoch: 1), isFalse);
      expect(t.beatAt(hostMs: 1000, beatIndex: 5, epoch: 1), isTrue);
      expect(t.beats, 2);
    });

    test('drop of two or more adopts the new timeline without a beat', () {
      final t = _on();
      t.beatAt(hostMs: 0, beatIndex: 10, epoch: 1);
      expect(t.beatAt(hostMs: 10, beatIndex: 2, epoch: 1), isFalse);
      expect(t.beatAt(hostMs: 500, beatIndex: 3, epoch: 1), isTrue);
      expect(t.beats, 1);
    });

    test('new epoch re-seeds; its first boundary counts from the next one', () {
      final t = _on();
      t.beatAt(hostMs: 0, beatIndex: 0, epoch: 1);
      t.beatAt(hostMs: 500, beatIndex: 1, epoch: 1);
      expect(t.beatAt(hostMs: 600, beatIndex: 0, epoch: 2), isFalse);
      expect(t.beatAt(hostMs: 1100, beatIndex: 1, epoch: 2), isTrue);
      expect(t.beats, 2);
    });

    test('telemetry off: beats still detected (click), host times not kept',
        () {
      final t = SyncTelemetry()..applyRemoteConfig({'sync_click_enabled': 1});
      t.beatAt(hostMs: 0, beatIndex: 0, epoch: 1);
      expect(t.beatAt(hostMs: 500, beatIndex: 1, epoch: 1), isTrue);
      final s = t.summary();
      expect(s['beats_n'], 1);
      expect(s.containsKey('b0'), isFalse);
    });

    test('stored beats stop at maxBeats, the count does not', () {
      final t = _on();
      t.beatAt(hostMs: 0, beatIndex: 0, epoch: 1);
      for (var i = 1; i <= SyncTelemetry.maxBeats + 10; i++) {
        t.beatAt(hostMs: i * 500, beatIndex: i, epoch: 1);
      }
      final s = t.summary();
      expect(s['beats_n'], SyncTelemetry.maxBeats + 10);
      expect((s['bd'] as List).length, SyncTelemetry.maxBeats - 1);
    });

    test('summary delta-codes host times from b0', () {
      final t = _on();
      t.beatAt(hostMs: 0, beatIndex: 0, epoch: 1);
      t.beatAt(hostMs: 1000, beatIndex: 1, epoch: 1);
      t.beatAt(hostMs: 1497, beatIndex: 2, epoch: 1);
      t.beatAt(hostMs: 2003, beatIndex: 3, epoch: 1);
      final s = t.summary();
      expect(s['b0'], 1000);
      expect(s['bd'], [497, 506]);
    });

    test('works on real SwapScheduler beat indices across a boundary', () {
      final sch = SwapScheduler()
        ..updateGrid(bpm: 120, anchorHostMs: 10000, swapStride: 4, epoch: 7);
      final t = _on();
      var n = 0;
      for (var host = 10000; host < 12000; host += 16) {
        if (t.beatAt(
          hostMs: host,
          beatIndex: sch.currentBeatIndex(host),
          epoch: sch.epoch,
        )) {
          n++;
        }
      }
      // 2 s at 120 BPM from the anchor: boundaries at 10500, 11000, 11500.
      expect(n, 3);
    });
  });

  group('frame', () {
    test('first frame adds nothing, gaps clamp to 200 ms', () {
      final t = _on();
      t.frame(1000, null);
      t.frame(1016, 'no_grid');
      t.frame(5000, 'no_grid'); // app stalled 4 s: counts 200
      t.frame(5016, null);
      final s = t.summary();
      expect(s['show_ms'], 16 + 200 + 16);
      expect(s['unsync'], {'no_grid': 216});
    });

    test('clock going backwards adds nothing', () {
      final t = _on();
      t.frame(1000, 'lost');
      t.frame(900, 'lost');
      expect(t.summary()['unsync'], {'lost': 0});
    });
  });

  group('firstSynced', () {
    test('only the first sync counts', () {
      final t = _on();
      t.firstSynced(10000, 4000);
      t.firstSynced(20000, 4000);
      expect(t.joinToSyncMs, 6000);
    });

    test('missing, stale or future join time is not a join time', () {
      for (final join in [null, 10000 - 120001, 10001]) {
        final t = _on();
        t.firstSynced(10000, join);
        expect(t.joinToSyncMs, isNull, reason: 'join=$join');
      }
    });

    test('reset clears it', () {
      final t = _on()..firstSynced(10, 0);
      t.reset();
      t.firstSynced(50, 0);
      expect(t.joinToSyncMs, 50);
    });
  });

  test('channelOf: IPv6 = NAN data path, peer id = NAN message, else UDP', () {
    expect(
      SyncTelemetry.channelOf(sourceAddress: 'fe80::1', nanPeerId: '3'),
      'nd',
    );
    expect(SyncTelemetry.channelOf(nanPeerId: '3'), 'nm');
    expect(SyncTelemetry.channelOf(sourceAddress: '192.168.1.4'), 'udp');
    expect(SyncTelemetry.channelOf(), 'udp');
  });

  test('toneHzFor: deterministic, always in the table', () {
    expect(SyncTelemetry.toneHzFor('00000a'), SyncTelemetry.toneTableHz[10]);
    expect(
      SyncTelemetry.toneHzFor('a1b2c3'),
      SyncTelemetry.toneHzFor('a1b2c3'),
    );
    for (final s in ['ffffff', 'zz', '', '123456']) {
      expect(SyncTelemetry.toneTableHz, contains(SyncTelemetry.toneHzFor(s)));
    }
  });

  test('click summary only when the click flag is on', () {
    // Two player runs (a pause in between) add up.
    final t = _on()
      ..clicksPlayed(played: 30, late: 2)
      ..clicksPlayed(played: 10, late: 0);
    expect(t.summary(toneHz: 1500)['click'], {'n': 40, 'late': 2, 'hz': 1500});
    final off = SyncTelemetry()..applyRemoteConfig({'sync_tel_enabled': 1});
    expect(off.summary().containsKey('click'), isFalse);
  });

  test('tools/sync_clicks.py uses the same tone table', () {
    final py = File('tools/sync_clicks.py').readAsStringSync();
    final m = RegExp(r'TONES_HZ = \[([^\]]*)\]').firstMatch(py);
    expect(m, isNotNull);
    final tones = m!
        .group(1)!
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .map(int.parse)
        .toList();
    expect(tones, SyncTelemetry.toneTableHz);
  });
}
