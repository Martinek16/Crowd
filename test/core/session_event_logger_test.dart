// test/core/session_event_logger_test.dart
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/session_event_logger.dart';

void main() {
  test('swap-phase histogram is bucketed by snr bucket', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
    logger.logSwapPhase(0.05, isDownbeat: true, snrBucket: 'quiet');
    logger.logSwapPhase(0.05, isDownbeat: true, snrBucket: 'loud');
    final snap = logger.debugSwapPhaseSnapshot();
    expect(snap['quiet']![0], 1);
    expect(snap['loud']![0], 1);
    expect(snap['mid']![0], 0);
  });

  test('BarCadence events: logged on their own and counted per window', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'basic', palette: 'neon', role: 'solo');
    logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked');
    logger.logBarEvent('coast_start', {'bpm': 128.0});
    logger.logBarEvent('coast_end', {'ms': 1200, 'how': 'same'});
    logger.logBarEvent('antiphase_flip', {'r': 2.1, 'v': 7, 'why': 'gap'});
    final events = logger.finish();
    final end = events.firstWhere((e) => e['e'] == 'coast_end');
    expect(end['how'], 'same');
    expect(end['ms'], 1200);
    expect(events.any((e) => e['e'] == 'antiphase_flip' && e['v'] == 7),
        isTrue);
    final sample = events.lastWhere((e) => e['e'] == 'beat_sample');
    expect(sample['bl_ev'], {'coast_start': 1, 'coast_end': 1,
        'antiphase_flip': 1});
  });

  test('onset-phase shadow stats per window', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'basic', palette: 'neon', role: 'solo');
    logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked');
    for (var i = 0; i < 10; i++) {
      logger.logOnsetPhase(i.isEven ? 0.1 : -0.1, i < 5 ? 2.0 : 6.0, i >= 5);
    }
    final sample = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
    expect(sample['op_hi'], 0.5);
    expect(sample['op_t'], 0.5);
    expect(sample['op_c10'], 2.0);
    expect(sample['op_c90'], 6.0);
    expect(sample['op_dsd'], closeTo(0.1, 1e-3));
  });

  test('shadow onset candidates: per-name median and share >= 4', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'basic', palette: 'neon', role: 'solo');
    logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked');
    for (var i = 0; i < 4; i++) {
      logger.logOnsetCandidates({'osf': i < 2 ? 2.0 : 6.0, 'nb': 1.0});
    }
    final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
    expect(s['opx_hi_osf'], 0.5);
    expect(s['opx_c50_nb'], 1.0);
    expect(s['opx_hi_nb'], 0.0);
  });

  test('PLL tempo and PLL phase sd per window', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'basic', palette: 'neon', role: 'solo');
    logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked',
        nativeBpm: 85, pllBpm: 128);
    for (var i = 0; i < 8; i++) {
      logger.logPllPhase(0.02);
    }
    final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
    expect(s['pbpm'], 128.0);
    expect(s['nbpm'], 85.0);
    expect(s['pll_sd'], closeTo(0, 1e-3));
  });

  test('nb_v2 telemetry: bank tempo, confidence and ratio classes', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'basic', palette: 'neon', role: 'solo');
    // 2def916a: published 128, bank on 85 (3:2) half the window, then 128.
    for (var i = 0; i < 4; i++) {
      logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked',
          bankBpm: i < 2 ? 85.3 : 128, bankConf: 0.5);
    }
    final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
    expect(s['bank_bpm'], closeTo(106.7, 0.1));
    expect(s['bank_conf'], 0.5);
    expect(s['bk_r32'], 0.5);
    expect(s['bk_r1'], 0.5);
    expect(s['bk_ro'], 0.0);
  });

  test('bank ratio classes: octaves, 3:2, 4:3 both ways, other', () {
    int c(double bank, double pub) =>
        SessionEventLogger.bankRatioClass(bank / pub);
    expect(c(128, 128), 0);
    expect(c(256, 128), 1);
    expect(c(64, 128), 2);
    expect(c(85, 128), 3);
    expect(c(192, 128), 3);
    expect(c(96, 128), 4);
    expect(c(170, 128), 4);
    expect(c(110, 128), 5);
  });

  test('no bank tempo, no bank keys (older native builds)', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'basic', palette: 'neon', role: 'solo');
    logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked');
    final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
    expect(s.containsKey('bank_bpm'), isFalse);
  });

  test('pll_sd of a rotating phase is large', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'basic', palette: 'neon', role: 'solo');
    logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked');
    for (var i = 0; i < 16; i++) {
      logger.logPllPhase(i / 16);
    }
    final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
    expect(s['pll_sd'] as double, greaterThan(0.3));
  });

  group('remote_cfg flags may not rename a field', () {
    // Shipped once: a block counter called `n` replaced the applied-key count,
    // so two builds logged different quantities under the same name with
    // nothing to say the meaning had changed.
    test('a flag named after a reserved field is rejected', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'neon', role: 'solo');
      for (final reserved in SessionEventLogger.reservedEventKeys) {
        expect(
          () => logger.logRemoteConfig(
            applied: 22,
            cfg: const <String, dynamic>{'cm_target_ms': 1100},
            flags: <String, double?>{reserved: 1.0},
          ),
          throwsA(isA<AssertionError>()),
          reason: '"$reserved" is a field logRemoteConfig already writes',
        );
      }
    });

    // The test above only knows the names that exist today, and the collision
    // it guards is "not if but when". This one derives the reserved set from
    // what logRemoteConfig ACTUALLY writes, so adding a field without
    // registering it fails here rather than in a session six weeks later.
    test('every field logRemoteConfig writes is a registered reserved name',
        () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'neon', role: 'solo');
      logger.logRemoteConfig(
        applied: 22,
        cfg: const <String, dynamic>{'cm_target_ms': 1100},
        // A non-empty list so the conditional `miss` field is written too.
        missing: const <String>['some_missing_key'],
      );
      final ev = logger
          .currentEvents
          .lastWhere((e) => e['e'] == 'remote_cfg');
      // `t` is stamped by _log for every event, not by logRemoteConfig.
      final written = ev.keys.toSet()..remove('t');
      expect(
        written,
        SessionEventLogger.reservedEventKeys,
        reason: 'a field written here must also be in reservedEventKeys, or a '
            'flag using that name will silently rename it — and a name dropped '
            'from the set must be dropped from the map too',
      );
    });

    test('the applied count survives a flags map that does not collide', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'neon', role: 'solo');
      logger.logRemoteConfig(
        applied: 22,
        cfg: const <String, dynamic>{'cm_target_ms': 1100},
        flags: const <String, double?>{'abn': 3.0, 'pg': 1.0},
      );
      final ev = logger.currentEvents
          .lastWhere((e) => e['e'] == 'remote_cfg');
      expect(ev['n'], 22, reason: 'the applied-key count, not the block index');
      expect(ev['abn'], 3.0);
      expect(ev['pg'], 1.0);
    });
  });

  group('gridGapFrac — does the cadence follow the tempo', () {
    // 120 BPM = 500 ms per beat.
    test('whole beat multiples count, fractions do not', () {
      expect(gridGapFrac([500, 1000, 1500], 500), 1.0);
      expect(gridGapFrac([250], 500), 0.0, reason: 'half a beat is off-grid');
      expect(gridGapFrac([700], 500), 0.0, reason: '1.4 beats is off-grid');
    });

    test('the ±15 % tolerance widens with the multiple', () {
      expect(gridGapFrac([570], 500), 1.0); // 1 beat + 14 %
      expect(gridGapFrac([580], 500), 0.0); // 1 beat + 16 %
      expect(gridGapFrac([1140], 500), 1.0); // 2 beats + 14 %
    });

    test('nothing to judge → 0', () {
      expect(gridGapFrac(const [], 500), 0.0);
      expect(gridGapFrac([500], 0), 0.0);
    });

    test('cad_frac evaluates swap gaps rather than diluted visual gaps', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');

      // 120 BPM = 500 ms / beat.
      // Swaps are on 2-beat cadence (1000 ms), perfectly on grid:
      logger.debugAddSwapGap(1000);
      logger.debugAddSwapGap(1000);

      // Intermediate breathing pulses created fractional 250 ms visual gaps:
      logger.debugAddVisualGap(250);
      logger.debugAddVisualGap(250);
      logger.debugAddVisualGap(250);
      logger.debugAddVisualGap(250);

      logger.sampleBeat(bpm: 120, isBeat: true, clockState: 'locked');
      final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');

      // If cad_frac judged visual gaps (250 ms), it would be 0.0.
      // Because it judges swap gaps (1000 ms), cad_frac is 1.0.
      expect(s['cad_frac'], 1.0);
    });
  });

  test('logSwapHold counts skipped predicted grid beats per bucket', () {
    final logger = SessionEventLogger();
    logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
    logger.logSwapHold(snrBucket: 'quiet');
    logger.logSwapHold(snrBucket: 'quiet');
    expect(logger.debugHoldCount('quiet'), 2);
    expect(logger.debugHoldCount('mid'), 0);
  });

  test('telemetry methods are no-ops before start()', () {
    final logger = SessionEventLogger();
    logger.logSwapPhase(0.05, snrBucket: 'quiet');
    logger.logSwapHold(snrBucket: 'quiet');
    expect(logger.debugSwapPhaseSnapshot()['quiet']![0], 0);
    expect(logger.debugHoldCount('quiet'), 0);
  });

  group('memory bound — _maxEvents cap', () {
    test('event log never grows past the cap and emits a single cap_reached marker', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');

      // logError → _log directly (no throttle / no dedupe), so this is the
      // tightest way to exercise the unbounded-growth guard.
      for (int i = 0; i < 6000; i++) {
        logger.logError('flood', 'msg $i');
      }

      final events = logger.currentEvents;
      // 4999 errors fill 1..5000 (after session_start), the next push is the
      // cap_reached marker; everything after is dropped.
      expect(events.length, 5001, reason: 'must be hard-capped at _maxEvents + cap marker');
      expect(events.last['e'], 'cap_reached');
      expect(events.last['n'], 5000);
      expect(events.where((e) => e['e'] == 'cap_reached').length, 1,
          reason: 'cap_reached must be emitted exactly once');
    });

    test('finish() appends session_end even after the cap is hit', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      for (int i = 0; i < 6000; i++) {
        logger.logError('flood', 'msg $i');
      }
      final out = logger.finish();
      // session_end bypasses the cap (SQL relies on it to detect complete sessions).
      expect(out.last['e'], 'session_end');
      expect(out.last.containsKey('duration_s'), isTrue);
      expect(out.length, 5002);
    });
  });

  group('detail budget — issue-94', () {
    test('per-swap rows have their own budget and never stop normal events', () {
      var now = 1000;
      final logger = SessionEventLogger(clockNowMs: () => now);
      logger.start(effect: 'basic', palette: 'nature', role: 'solo');
      // ~2 h of swaps at one every 1.1 s: far past the old shared 5000 cap.
      for (var i = 0; i < 6500; i++) {
        now += 1100;
        logger.logSwap('bl');
      }
      // A normal event after all of that must still be recorded.
      logger.logError('still', 'here');
      final events = logger.finish();

      expect(events.where((e) => e['e'] == 'swap').length, 4000,
          reason: 'per-swap detail capped at its own budget');
      expect(events.where((e) => e['e'] == 'detail_cap_reached'), hasLength(1));
      expect(events.where((e) => e['e'] == 'cap_reached'), isEmpty,
          reason: 'swaps must not use up the normal budget');
      expect(events.any((e) => e['e'] == 'error' && e['tag'] == 'still'), isTrue);
      expect(events.last['e'], 'session_end');
    });

    test('swap_blocked shares the detail budget with swap', () {
      var now = 1000;
      final logger = SessionEventLogger(clockNowMs: () => now);
      logger.start(effect: 'basic', palette: 'nature', role: 'solo');
      for (var i = 0; i < 3000; i++) {
        now += 600;
        logger.logSwap('bl');
        now += 300; // past the 250 ms swap_blocked throttle
        logger.logSwapBlocked('swp_rf');
      }
      final events = logger.finish();
      final detail = events.where((e) => e['e'] == 'swap' || e['e'] == 'swap_blocked').length;
      expect(detail, 4000);
      expect(events.where((e) => e['e'] == 'swap_blocked'), isNotEmpty);
      expect(events.where((e) => e['e'] == 'cap_reached'), isEmpty);
    });

    test('swaps are still recorded after the normal budget is full', () {
      var now = 1000;
      final logger = SessionEventLogger(clockNowMs: () => now);
      logger.start(effect: 'basic', palette: 'nature', role: 'solo');
      for (var i = 0; i < 5100; i++) {
        now += 1;
        logger.logError('flood', 'e$i');
      }
      for (var i = 0; i < 10; i++) {
        now += 1100;
        logger.logSwap('bl');
      }
      final events = logger.finish();
      expect(events.where((e) => e['e'] == 'cap_reached'), hasLength(1));
      expect(events.where((e) => e['e'] == 'swap').length, 10);
    });

    test('elapsedMs runs on the logger clock, not the wall clock', () {
      var now = 5000; // SessionClock-style: ms since app launch
      final logger = SessionEventLogger(clockNowMs: () => now);
      expect(logger.elapsedMs, 0);
      logger.start(effect: 'basic', palette: 'nature', role: 'solo');
      now += 61000;
      expect(logger.elapsedMs, 61000);
      // what the old code did: wall clock minus the logger start = ~Unix time
      final wrong = DateTime.now().millisecondsSinceEpoch - logger.startMs!;
      expect(wrong ~/ 1000, greaterThan(1700000000));
    });
  });

  group('finish() — JSONB contract', () {
    test('minimal session always brackets events with session_start and session_end', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      final out = logger.finish();
      expect(out.first['e'], 'session_start');
      expect(out.last['e'], 'session_end');
    });

    test('every event carries t and e keys and the whole list is JSON-serialisable', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      logger.logEffectChange(from: 'pulse', to: 'flow');
      logger.logPaletteChange(from: 'neon', to: 'ocean');
      logger.logError('mic', 'permission denied');
      logger.logBpmJump(from: 120, to: 60, conf: 0.4);
      logger.logVenueCalibration(profile: 'club', noiseFloor: 0.012, sensitivity: 1.2);
      for (int i = 0; i < 5; i++) {
        logger.sampleBeat(bpm: 128, isBeat: true, bpmConf: 0.8, isGoodBeat: true, clockState: 'locked', rms: 0.4);
      }
      final out = logger.finish();

      for (final e in out) {
        expect(e.containsKey('t'), isTrue, reason: 'event missing t: $e');
        expect(e.containsKey('e'), isTrue, reason: 'event missing e: $e');
        expect(e['t'], isA<int>());
      }
      // Must not throw — Supabase stores this verbatim as jsonb.
      expect(() => jsonEncode(out), returnsNormally);
      // Round-trips losslessly through JSON.
      final decoded = jsonDecode(jsonEncode(out)) as List;
      expect(decoded.length, out.length);
    });

    test('finish() on a never-started logger returns an empty list', () {
      expect(SessionEventLogger().finish(), isEmpty);
    });
  });

  group('beat_sample throttle & accumulation', () {
    test('no beat_sample is flushed mid-stream before the 10s interval elapses', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      // Hundreds of rapid frames within the same wall-clock window: the 10s
      // throttle must suppress every periodic flush.
      for (int i = 0; i < 300; i++) {
        logger.sampleBeat(bpm: 120, isBeat: i % 4 == 0, bpmConf: 0.7, clockState: 'locked', rms: 0.3);
      }
      final mid = logger.currentEvents;
      expect(mid.where((e) => e['e'] == 'beat_sample'), isEmpty,
          reason: 'throttle regression would flush a beat_sample every frame');
      expect(mid.length, 1); // only session_start so far
    });

    test('finish() force-flushes accumulated beat stats with correct counts', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      const beats = 12;
      for (int i = 0; i < 120; i++) {
        logger.sampleBeat(
          bpm: 128,
          isBeat: i % 10 == 0, // exactly 12 beats over 120 frames
          bpmConf: 0.8,
          isGoodBeat: true,
          clockState: 'locked',
          rms: 0.5,
        );
      }
      final out = logger.finish();
      final sample = out.firstWhere((e) => e['e'] == 'beat_sample');
      expect(sample['beats'], beats);
      expect(sample['good'], beats);
      expect(sample['bad'], 0);
      expect(sample['avg_bpm'], closeTo(128, 0.1));
      expect(sample['clock'], 'locked');
    });

    test('cluster detection counts 3+ rapid beats within the window', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      for (int i = 0; i < 5; i++) {
        logger.sampleBeat(bpm: 120, isBeat: true, bpmConf: 0.7, clockState: 'locked', rms: 0.4);
      }
      final out = logger.finish();
      final sample = out.firstWhere((e) => e['e'] == 'beat_sample');
      expect(sample['clusters'], greaterThanOrEqualTo(1));
    });
  });

  group('swap anomaly & phase diagnostics', () {
    test('rapid swaps within 1s emit a swap_burst with the running count', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      for (int i = 0; i < 4; i++) {
        logger.logSwap('P0');
      }
      final burst = logger.currentEvents.firstWhere(
        (e) => e['e'] == 'swap_burst',
        orElse: () => <String, dynamic>{},
      );
      expect(burst.isNotEmpty, isTrue, reason: '≥3 swaps in <1s must raise swap_burst');
      expect(burst['n'], greaterThanOrEqualTo(3));
      expect(burst['p'], 'P0');
    });

    test('logSwapPhase buckets phase into 8 bins and splits downbeat hit/miss', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      logger.logSwapPhase(0.0, isDownbeat: true, snrBucket: 'mid');   // bin 0
      logger.logSwapPhase(0.5, isDownbeat: false, snrBucket: 'mid');  // bin 4
      logger.logSwapPhase(0.99, isDownbeat: false, snrBucket: 'mid'); // bin 7
      logger.logSwapPhase(-0.1, isDownbeat: false, snrBucket: 'mid'); // wraps to bin 7
      // A beat sample is required to trigger the flush that emits the phase data.
      logger.sampleBeat(bpm: 120, isBeat: true, bpmConf: 0.7, clockState: 'locked', rms: 0.4);

      final out = logger.finish();
      final sample = out.firstWhere((e) => e['e'] == 'beat_sample');
      final hist = (sample['sphase'] as List).cast<int>();
      expect(hist[0], 1);
      expect(hist[4], 1);
      expect(hist[7], 2); // 0.99 and the wrapped -0.1
      expect(sample['sdb'], 1); // one downbeat hit
      expect(sample['sob'], 3); // three off-downbeat
    });
  });

  group('heard-onset telemetry (Phase 1, logging only)', () {
    test('hear per path, swaps without a heard onset, offset quantiles', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'mono', role: 'solo');
      logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked');
      logger.logSwapHearing('in', true, true, 10);
      logger.logSwapHearing('in', true, false, -30);
      logger.logSwapHearing('in', false, false, 150);
      logger.logSwapHearing('co', false, false, double.nan);
      logger.logSwapHearing('co', false, false, double.nan);
      final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
      expect(s['hear'], {
        'in': [3, 2, 1],
        'co': [2, 0, 0],
      });
      expect(s['hear_miss'], 3);
      expect(s['hoff_n'], 3, reason: 'a swap with no onset has no offset');
      expect(s['hoff10'], -30);
      expect(s['hoff50'], 10);
      expect(s['hoff90'], 150);
    });

    test('hoffr: offsets to the nearest REGULAR onset, separately', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'mono', role: 'solo');
      logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked');
      logger.logSwapHearing('in', true, true, 10, 12);
      logger.logSwapHearing('in', true, false, -30, 40);
      logger.logSwapHearing('in', false, false, 150);
      final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
      expect(s['hoffr_n'], 2, reason: 'no regular onset, no sample');
      expect(s['hoffr10'], 12);
      expect(s['hoffr90'], 40);
      expect(s['hoff_n'], 3);
    });

    test('bl phase source, stride reason, PLL frozen and ratio', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'mono', role: 'solo');
      // 2b6e9cd5: PLL stuck at 158.9 while the song runs at 107.
      for (var i = 0; i < 4; i++) {
        logger.sampleBeat(bpm: 107, isBeat: true, clockState: 'locked',
            pllBpm: 158.9, nativeTempoConf: i == 0 ? 0.5 : 0.1);
      }
      logger.logBlSwap('pll', 'band');
      logger.logBlSwap('pll', 'band');
      logger.logBlSwap('fly', '');
      final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
      expect(s['bl_ps'], {'pll': 2, 'fly': 1});
      expect(s['bl_sw'], {'band': 2});
      expect(s['pll_frz'], 0.75);
      expect(s['pll_r50'], closeTo(158.9 / 107, 1e-3));
    });

    test('bl_density_heard: clarity percentiles and the chosen density', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'mono', role: 'solo');
      logger.sampleBeat(bpm: 120, isBeat: true, clockState: 'locked');
      logger.logDensity(0.1, null);
      logger.logDensity(0.15, 0);
      logger.logDensity(0.5, 1);
      logger.logDensity(0.6, 1);
      logger.logDensity(double.nan, 1);
      final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
      expect(s['clar_50'], 0.5);
      expect(s['clar_10'], 0.1);
      expect(s['dh'], {'n': 1, '0': 1, '1': 3});
    });

    test('no density measured: no clar / dh keys', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'mono', role: 'solo');
      logger.sampleBeat(bpm: 120, isBeat: true, clockState: 'locked');
      final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
      expect(s.containsKey('clar_50'), isFalse);
      expect(s.containsKey('dh'), isFalse);
    });

    test('no native conf reported: no pll_frz (older builds)', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'mono', role: 'solo');
      logger.sampleBeat(bpm: 107, isBeat: true, clockState: 'locked',
          pllBpm: 158.9);
      final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
      expect(s.containsKey('pll_frz'), isFalse);
      expect(s.containsKey('pll_r50'), isFalse);
    });

    test('evidence gate near misses and reasons; init is not a reason', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'mono', role: 'solo');
      logger.sampleBeat(bpm: 128, isBeat: true, clockState: 'locked');
      logger.logEgBeat(0, true, reason: 'a_bar');
      logger.logEgBeat(2, false, missOffsetMs: 120, reason: 'c_miss');
      logger.logEgBeat(2, false, missOffsetMs: -100, reason: 'c_miss');
      logger.logEgBeat(2, false, reason: 'c_deaf');
      logger.logEgBeat(0, true);
      final s = logger.finish().lastWhere((e) => e['e'] == 'beat_sample');
      expect(s['eg_nm'], 2);
      expect(s['eg_nm_off'], 10.0);
      expect(s['eg_nm_abs'], 110.0);
      expect(s['eg_why'], {'a_bar': 1, 'c_miss': 2, 'c_deaf': 1});
    });

    test('logChargingChange records charging_change event', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'basic', palette: 'mono', role: 'solo');
      logger.logChargingChange(charging: true, plugged: 'ac');
      final events = logger.finish();
      final chg = events.firstWhere((e) => e['e'] == 'charging_change');
      expect(chg['charging'], isTrue);
      expect(chg['plugged'], 'ac');
    });
  });

  test('issue-116: an untimed swap (Flash fxk) is counted but not a gap', () {
    var now = 1000;
    final logger = SessionEventLogger(clockNowMs: () => now);
    logger.start(effect: 'flash', palette: 'nature', role: 'solo');
    for (var i = 0; i < 10; i++) {
      now += 1000;
      logger.logSwap('fx');
      now += 300;
      logger.logSwap('fxk', timed: false);
    }
    final events = logger.finish();
    expect(events.where((e) => e['e'] == 'swap').length, 20);
    final end = events.lastWhere((e) => e.containsKey('sgap_ms_p50'));
    expect(end['sgap_ms_p50'], 1300);
  });

  test('issue-116: keep-alives after a long gap do not spam swap_drought', () {
    var now = 1000;
    final logger = SessionEventLogger(clockNowMs: () => now);
    logger.start(effect: 'flash', palette: 'nature', role: 'solo');
    logger.logSwap('fx');
    for (var i = 0; i < 20; i++) {
      now += 1500;
      logger.logSwap('fxk', timed: false);
    }
    now += 1000;
    logger.logSwap('fx');
    final events = logger.finish();
    expect(events.where((e) => e['e'] == 'swap_drought').length, 1);
  });
}
