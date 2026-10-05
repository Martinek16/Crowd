import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/audio/grid_descriptor.dart';
import 'package:crowd/audio/swap_scheduler.dart';
import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/sync_telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

const _me = '3f2a9c10-1111-4222-8333-444455556666';

SyncTelemetry _on() => SyncTelemetry()
  ..applyRemoteConfig({
    'sync_tel_enabled': 1,
    'sync_click_enabled': 1,
    'sync_click_devices': [_me],
  })
  ..deviceId = _me;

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
      final t = SyncTelemetry()
        ..applyRemoteConfig({
          'sync_click_enabled': 1,
          'sync_click_devices': [_me],
        })
        ..deviceId = _me;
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

  group('click device list', () {
    SyncTelemetry withList(Object? list, String? id) => SyncTelemetry()
      ..applyRemoteConfig({'sync_click_enabled': 1, 'sync_click_devices': list})
      ..deviceId = id;

    test('no list, empty list or wrong type: nobody clicks', () {
      for (final l in [null, <String>[], '', 7, {'a': 1}]) {
        final t = withList(l, _me);
        expect(t.clickEnabled, isFalse, reason: '$l');
        expect(t.clickFlagButUnlisted, isTrue, reason: '$l');
      }
    });

    test('listed id clicks: full id, 8+ char prefix, comma string, any case',
        () {
      expect(withList([_me], _me).clickEnabled, isTrue);
      expect(withList(['3F2A9C10'], _me).clickEnabled, isTrue);
      expect(withList('other-id, 3f2a9c10-1111', _me).clickEnabled, isTrue);
    });

    test('a short prefix or another id does not match', () {
      expect(withList(['3f2a9c1'], _me).clickEnabled, isFalse);
      expect(withList(['99999999-0000'], _me).clickEnabled, isFalse);
    });

    test('device id still loading: off, and on once it arrives', () {
      final t = withList([_me], null);
      expect(t.clickEnabled, isFalse);
      t.deviceId = _me;
      expect(t.clickEnabled, isTrue);
    });

    test('flag off: listed device does not click', () {
      final t = SyncTelemetry()
        ..applyRemoteConfig({'sync_click_enabled': 0, 'sync_click_devices': [_me]})
        ..deviceId = _me;
      expect(t.clickEnabled, isFalse);
      expect(t.clickFlagButUnlisted, isFalse);
    });
  });

  group('SyncRxStats', () {
    test('steady 5 Hz: gaps ~200, no burst, no loss', () {
      final s = SyncRxStats();
      for (var i = 0; i < 50; i++) {
        s.add(recvMs: 1000 + i * 200, seq: 10 + i, ageMs: 20);
      }
      final m = s.summary();
      expect(m['n'], 50);
      expect(m['gap'], {'p50': 200, 'p95': 200, 'max': 200});
      expect(m['burst'], 0.0);
      expect(m['loss'], 0.0);
      expect(m['age'], {'p50': 20, 'p95': 20, 'max': 20});
      // 200 ms falls in the 150..300 bucket.
      expect(m['gap_hist'], [0, 0, 0, 49, 0, 0, 0]);
    });

    test('bursts every ~524 ms are obvious: p50 near 0, p95 at the period', () {
      final s = SyncRxStats();
      var seq = 0;
      for (var burst = 0; burst < 20; burst++) {
        final t0 = 1000 + burst * 524;
        for (var k = 0; k < 3; k++) {
          // three ticks queued up, delivered 1 ms apart; ages 524/350/175 ms
          s.add(recvMs: t0 + k, seq: seq++, ageMs: 524 - k * 175);
        }
      }
      final m = s.summary();
      expect((m['gap'] as Map)['p50'], lessThan(10));
      expect((m['gap'] as Map)['p95'], greaterThanOrEqualTo(500));
      expect(m['burst'] as double, greaterThan(0.6));
      expect((m['gap_hist'] as List)[0], greaterThan(30));
      expect((m['gap_hist'] as List)[5], 19); // 450..600 bucket: the cycle
      expect((m['age'] as Map)['max'], 524);
    });

    test('loss counts the holes between first and highest sequence', () {
      final s = SyncRxStats();
      for (final seq in [1, 2, 3, 5, 6, 10]) {
        s.add(recvMs: seq * 33, seq: seq);
      }
      expect(s.summary()['loss'], 0.4); // 6 of 10
    });

    test('a second copy on the same channel is a dup, not a sample', () {
      final s = SyncRxStats()
        ..add(recvMs: 0, seq: 1)
        ..add(recvMs: 1, seq: 1)
        ..add(recvMs: 33, seq: 2);
      final m = s.summary();
      expect(m['n'], 2);
      expect(m['dup'], 1);
      expect(m['gap'], {'p50': 33, 'p95': 33, 'max': 33});
      expect(m['loss'], 0.0);
    });

    test('UDP unicast now + broadcast held to DTIM: copies are dups, no fake '
        'burst, a tick lost on unicast but caught by broadcast is not lost',
        () {
      final s = SyncRxStats();
      // Unicast 1..9 every 33 ms except seq 4 (lost); then the broadcast
      // copies of 1..9 arrive together at the beacon.
      for (var seq = 1; seq <= 9; seq++) {
        if (seq != 4) s.add(recvMs: seq * 33, seq: seq);
      }
      for (var seq = 1; seq <= 9; seq++) {
        s.add(recvMs: 300 + seq, seq: seq);
      }
      final m = s.summary();
      expect(m['n'], 9); // 8 unicast + the broadcast copy of 4
      expect(m['dup'], 8);
      // Only the one real late arrival (4, by broadcast, 7 ms after 9) is a
      // short gap; the eight held-back copies add none.
      expect((m['gap_hist'] as List)[0], 1, reason: 'no fake <10 ms gaps');
      expect(m['loss'], 0.0); // 4 arrived by broadcast
    });

    test('host restart (sequence far back) opens a new segment, no fake loss',
        () {
      final s = SyncRxStats();
      for (var i = 0; i < 100; i++) {
        s.add(recvMs: i * 33, seq: 5000 + i);
      }
      for (var i = 0; i < 100; i++) {
        s.add(recvMs: 4000 + i * 33, seq: i);
      }
      expect(s.summary()['loss'], 0.0);
    });

    test('restart re-using numbers seen at the start is not a dup', () {
      final s = SyncRxStats();
      for (var i = 0; i < 80; i++) {
        s.add(recvMs: i * 33, seq: i); // a short first host session
      }
      for (var i = 0; i < 10; i++) {
        // Host restarted: 0 < 79 - 64 opens a new segment while slots 0..9
        // still hold 0..9 from the first session.
        s.add(recvMs: 5000 + i * 33, seq: i);
      }
      expect(s.summary()['n'], 90);
      expect(s.summary().containsKey('dup'), isFalse);
      expect(s.summary()['loss'], 0.0);
    });

    test('ages are optional (clock not ready yet)', () {
      final s = SyncRxStats()..add(recvMs: 0, seq: 0);
      expect(s.summary().containsKey('age'), isFalse);
    });
  });

  test('noteSyncTick: a tick without the grid descriptor (old host) has no '
      'age even with a ready clock, and is still counted', () {
    final t = _on();
    final short = Uint8List(
      GridDescriptor.syncTickOffset + GridDescriptor.byteLength - 1,
    );
    final full = Uint8List(
      GridDescriptor.syncTickOffset + GridDescriptor.byteLengthV2,
    );
    const GridDescriptor(
      hostTimeMs: 1000,
      anchorHostMs: 1000,
      swapStride: 1,
      paletteSeed: 0,
      epoch: 1,
    ).writeInto(full, GridDescriptor.syncTickOffset);
    double clock(num local) => local.toDouble();
    t
      ..noteSyncTick(
        BinaryPacket(type: PacketType.syncTick, sequence: 1, payload: short),
        recvMs: 1010,
        hostClock: clock,
        ageClock: 'ow',
      )
      ..noteSyncTick(
        BinaryPacket(type: PacketType.syncTick, sequence: 2, payload: full),
        recvMs: 1040,
        hostClock: clock,
        ageClock: 'ow',
      );
    final udp = (t.summary()['rx'] as Map)['udp'] as Map;
    expect(udp['n'], 2);
    expect(udp['age'], {'p50': 40, 'p95': 40, 'max': 40});
  });

  test('summary carries rx per channel, host tx and the age clock', () {
    final t = _on()
      ..noteRx('nm', recvMs: 0, seq: 1, ageMs: 40, ageClock: 'ow')
      ..noteRx('nm', recvMs: 200, seq: 7, ageMs: 45, ageClock: 'ow')
      ..noteRx('udp', recvMs: 3, seq: 1, ageMs: 5, ageClock: 'ow');
    final s = t.summary(txTicks: {'nm': 2, 'udp': 7});
    expect((s['rx'] as Map).keys, unorderedEquals(['nm', 'udp']));
    expect(((s['rx'] as Map)['nm'] as Map)['n'], 2);
    expect(s['tx'], {'nm': 2, 'udp': 7});
    expect(s['age_clock'], 'ow');
    t.reset();
    expect(t.summary().containsKey('rx'), isFalse);
    expect(t.summary().containsKey('age_clock'), isFalse);
  });

  test('age_clock is mixed when ages came from both clocks', () {
    final t = _on()
      ..noteRx('nm', recvMs: 0, seq: 1) // no age yet: no label
      ..noteRx('nm', recvMs: 200, seq: 2, ageMs: 30, ageClock: 'ow');
    expect(t.summary()['age_clock'], 'ow');
    t.noteRx('nm', recvMs: 400, seq: 3, ageMs: 12, ageClock: 'ts2');
    expect(t.summary()['age_clock'], 'mixed');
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
