// issue-135: delta telemetry checkpoints (dark `tel_delta_enabled`).
//
// Pure payload tests: what each checkpoint sends, and how many bytes a long
// session uploads with and without the flag. No network.
import 'dart:convert';

import 'package:crowd/core/beta_telemetry_service.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _snapKeys = [
  'a2v_lat_avg_ms', 'a2v_lat_max_ms', 'a2v_lat_samples', 'agc_gain',
  'bass_ratio_avg', 'battery_current_ma', 'battery_pct', 'battery_temp_c',
  'boredom_force_events', 'boredom_soft_events', 'bpm', 'bpm_conf',
  'bpm_vel_avg', 'bpm_vel_max', 'break_pct', 'brt_avg', 'brt_max', 'brt_min',
  'buildup_pct', 'centroid', 'clarity', 'dart_bpm', 'drifting_pct', 'drop_pct',
  'dsp_only_ms', 'energy', 'force_swaps', 'frame_drop_pct', 'frame_p95_ms',
  'freeze_escapes', 'freeze_pct', 'gap1', 'gap2', 'gap3', 'gap4', 'gap5p',
  'gate_knee_margin_avg', 'gate_mask_avg', 'gate_nf_avg', 'gate_pass_pct',
  'gate_snr_avg', 'is_beat_pct', 'is_charging', 'kick_refractories',
  'latency_ms', 'locked_pct', 'noct_sus', 'osf_avg', 'osf_max',
  'pipeline_susp_pct', 'plugin_frozen_pct', 'presence_avg', 'pulse_conf_avg',
  'rms', 'rms_db', 'sal_avg', 'sal_p10', 'sal_p50', 'searching_pct',
  'silent_pct', 'soft_resets', 'src_nat', 'steady_pct', 'swap_count',
  'sync_off_ms', 'sync_stale_pct', 'tg_rejects', 'thermal',
];

Map<String, dynamic> _snap(int i) => {
      for (final k in _snapKeys) k: (i * 7 % 97) / 97.0 + 0.123,
      't_s': i * 2,
      'bands': [0.1, 0.2, 0.3, 0.4, 0.5, 0.6],
      'blk': i % 10 == 0 ? 'pg:1' : '',
      'noct_ev': '',
      'jump_ev': i % 50 == 0 ? '120>60:1:120' : '',
    };

Map<String, dynamic> _beat(int i) => {
      't_s': i * 0.47,
      'osf': 0.5,
      'bpm_conf': 0.85,
      'bpm': 128.0,
      'bass': 0.4,
      'treble': 0.2,
      'bands': [0.1, 0.2, 0.3, 0.4, 0.5, 0.6],
      'section': 'steady',
      'clk': 'L',
      'conf_raw': 0.71,
      'bass_raw': 0.44,
    };

void main() {
  group('betaDspPayload', () {
    final snaps = [for (var i = 0; i < 10; i++) _snap(i)];

    test('offset 0 is a full row and carries no flush_offset', () {
      final p = SupabaseService.betaDspPayload(sessionId: 's', snapshots: snaps);
      expect(p.containsKey('flush_offset'), isFalse);
      expect((p['t_s'] as List).length, 10);
      expect((p['bpm'] as List).length, 10);
    });

    test('offset k: columns hold the tail, summary the whole session', () {
      final p = SupabaseService.betaDspPayload(
          sessionId: 's', snapshots: snaps, offset: 7);
      expect(p['flush_offset'], 7);
      expect(p['t_s'], [14, 16, 18]);
      expect((p['bands'] as List).length, 3);
      expect((p['swap_count'] as List).length, 3);
      final summary = p['summary'] as Map<String, dynamic>;
      // Not named by the append trigger → replaced → must be complete.
      expect((summary['sal_avg'] as List).length, 10);
      expect((summary['gap1'] as List).length, 10);
      expect(summary['blk'], ['0|pg:1']);
      expect(summary['jump_ev'], ['0|120>60:1:120']);
    });

    test('every column but summary/role is per-window and sliced', () {
      final full = SupabaseService.betaDspPayload(sessionId: 's', snapshots: snaps);
      final tail = SupabaseService.betaDspPayload(
          sessionId: 's', snapshots: snaps, offset: 4);
      for (final k in full.keys) {
        if (full[k] is! List) continue;
        expect((tail[k] as List).length, 6, reason: k);
        expect(tail[k], (full[k] as List).sublist(4), reason: k);
      }
    });
  });

  group('beatEventsDeltaPayload', () {
    final beats = [for (var i = 0; i < 8; i++) _beat(i)];

    test('trigger-appended columns are sliced, raw channels stay whole', () {
      final p = SupabaseService.beatEventsDeltaPayload(
          sessionId: 's', events: beats, offset: 5);
      expect(p['flush_offset'], 5);
      for (final k in ['t_s', 'osf', 'bpm_conf', 'bpm', 'bass', 'treble',
          'bands', 'section', 'clk']) {
        expect((p[k] as List).length, 3, reason: k);
      }
      expect((p['conf_raw'] as List).length, 8);
      expect((p['bass_raw'] as List).length, 8);
    });

    test('offset 0 is a full row without flush_offset', () {
      final p = SupabaseService.beatEventsDeltaPayload(
          sessionId: 's', events: beats, offset: 0);
      expect(p.containsKey('flush_offset'), isFalse);
      expect((p['t_s'] as List).length, 8);
    });
  });

  group('eventsDeltaOffset', () {
    test('appends from a confirmed prefix', () {
      expect(SupabaseService.eventsDeltaOffset(300, 420), 300);
    });
    test('nothing confirmed yet → full write', () {
      expect(SupabaseService.eventsDeltaOffset(0, 420), isNull);
    });
    test('buffer shorter than the belief (new session, reset) → full write', () {
      expect(SupabaseService.eventsDeltaOffset(500, 420), isNull);
    });
    test('above the cap the stored array is a cut, not a prefix → full', () {
      expect(SupabaseService.eventsDeltaOffset(1200, 1201), isNull);
      expect(SupabaseService.eventsDeltaOffset(1100, 1200), 1100);
    });
  });


  group('BetaTelemetryService delta checkpoints', () {
    final calls = <(String, int, int)>[]; // table, offset, rows sent
    var accept = true;

    setUp(() {
      calls.clear();
      accept = true;
      BetaTelemetryService.resetDeltaForTest();
      BetaTelemetryService.rowDeltaSender = ({
        required String table,
        required String sessionId,
        required Map<String, dynamic> payload,
        required int offset,
      }) async {
        calls.add((table, offset, (payload['t_s'] as List).length));
        return accept;
      };
    });
    tearDown(() {
      BetaTelemetryService.rowDeltaSender = SupabaseService.sendRowDelta;
      BetaTelemetryService.resetDeltaForTest();
    });

    List<Map<String, dynamic>> snaps(int n) => [for (var i = 0; i < n; i++) _snap(i)];
    List<Map<String, dynamic>> beats(int n) => [for (var i = 0; i < n; i++) _beat(i)];

    test('first checkpoint is a full row, then only the tail', () async {
      await BetaTelemetryService.flushDeltaForTest('s', snaps(10), beats(20));
      await BetaTelemetryService.flushDeltaForTest('s', snaps(15), beats(29));
      expect(calls, [
        ('beta_dsp_log', 0, 10),
        ('beta_beat_events', 0, 20),
        ('beta_dsp_log', 10, 5),
        ('beta_beat_events', 20, 9),
      ]);
      expect(BetaTelemetryService.dspDeltaSent, 15);
      expect(BetaTelemetryService.beatDeltaSent, 29);
    });

    test('a rejected checkpoint does not advance; the next re-sends from there',
        () async {
      await BetaTelemetryService.flushDeltaForTest('s', snaps(10), beats(20));
      accept = false;
      await BetaTelemetryService.flushDeltaForTest('s', snaps(15), beats(29));
      expect(BetaTelemetryService.dspDeltaSent, 10);
      expect(BetaTelemetryService.beatDeltaSent, 20);
      accept = true;
      calls.clear();
      await BetaTelemetryService.flushDeltaForTest('s', snaps(20), beats(35));
      expect(calls, [('beta_dsp_log', 10, 10), ('beta_beat_events', 20, 15)]);
    });

    test('a failed first write keeps offset 0 → the retry is a full row',
        () async {
      accept = false;
      await BetaTelemetryService.flushDeltaForTest('s', snaps(10), beats(20));
      accept = true;
      calls.clear();
      await BetaTelemetryService.flushDeltaForTest('s', snaps(12), beats(22));
      expect(calls, [('beta_dsp_log', 0, 12), ('beta_beat_events', 0, 22)]);
    });

    test('nothing new → nothing sent', () async {
      await BetaTelemetryService.flushDeltaForTest('s', snaps(10), beats(20));
      calls.clear();
      await BetaTelemetryService.flushDeltaForTest('s', snaps(10), beats(20));
      expect(calls, isEmpty);
    });
  });

  test('60-min session: delta checkpoints upload a fraction of the bytes', () {
    // 2-s DSP windows, 128 BPM beats (write cap 7200), 2-min checkpoints.
    const sessionS = 3600;
    var fullBytes = 0, deltaBytes = 0;
    var dspSent = 0, beatSent = 0;
    for (var t = 120; t <= sessionS; t += 120) {
      final snaps = [for (var i = 0; i < t ~/ 2; i++) _snap(i)];
      final nBeats = (t * 128 / 60).floor().clamp(0, 7200);
      final beats = [for (var i = 0; i < nBeats; i++) _beat(i)];
      fullBytes += utf8.encode(jsonEncode(SupabaseService.betaDspPayload(
              sessionId: 's', snapshots: snaps)))
          .length;
      fullBytes += utf8.encode(jsonEncode(SupabaseService.beatEventsDeltaPayload(
              sessionId: 's', events: beats, offset: 0)))
          .length;
      deltaBytes += utf8.encode(jsonEncode(SupabaseService.betaDspPayload(
              sessionId: 's', snapshots: snaps, offset: dspSent)))
          .length;
      deltaBytes += utf8.encode(jsonEncode(SupabaseService.beatEventsDeltaPayload(
              sessionId: 's', events: beats, offset: beatSent)))
          .length;
      dspSent = snaps.length;
      beatSent = beats.length;
    }
    // ignore: avoid_print
    print('issue-135 60-min beta checkpoints: full ${fullBytes ~/ 1024} kB, '
        'delta ${deltaBytes ~/ 1024} kB '
        '(${(100 * deltaBytes / fullBytes).toStringAsFixed(0)} %)');
    expect(deltaBytes, lessThan(fullBytes * 0.45));
  });
}
