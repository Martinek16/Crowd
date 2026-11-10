import 'dart:math';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:flutter_test/flutter_test.dart';

/// §6.5-g — the tempo source changes on EVIDENCE, never on its absence.
///
/// The owner hears the stopping as the show "waiting", and it is not a bad
/// source but a CHANGING one: on session 56c7ab48 the measure was the source in
/// 63 % of frames and the old arbiter in the rest, and the fused tempo averaged
/// 149.3 while both estimators sat near 128.
void main() {
  test('holding the last accepted tempo removes the jumps', () {
    ({int jumps, int frames, double share}) run(bool on) {
      final a = AudioAnalyzer();
      a.applyRemoteConfig(<String, dynamic>{
        'bex_enabled': 1,
        'bex_tempo_src': on ? 1 : 0,
      });
      final rng = Random(11);
      var nextBeatUs = 0;
      var prev = 0.0;
      var jumps = 0;
      var frames = 0;
      var src = 0;
      // 128 BPM rock, a third of the beats weak, and a native bank that flaps
      // between 140 and 200 the way the field session did.
      for (var tMs = 0; tMs < 180000; tMs += 21) {
        final tUs = tMs * 1000;
        var isBeat = false;
        if (tUs >= nextBeatUs) {
          isBeat = true;
          nextBeatUs += 468750; // 128 BPM
        }
        final weak = isBeat && rng.nextDouble() < 0.33;
        final nativeBpm = (tMs ~/ 7000) % 2 == 0 ? 140.0 : 200.0;
        final r = a.analyze(AudioFeatures(
          env: 0.5,
          onset: isBeat ? (weak ? 0.30 : 0.95) : 0.05,
          bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
          rms: 0.25,
          peak: 0.6,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: nativeBpm,
          nativeTempoConf: 0.85,
          nativeOsf: isBeat ? (weak ? 0.30 : 0.95) : 0.05,
        ));
        frames++;
        if (a.bexIsTempoSource) src++;
        if (prev > 0 && r.bpm > 0 && (r.bpm - prev).abs() / prev > 0.10) {
          jumps++;
        }
        prev = r.bpm;
      }
      return (jumps: jumps, frames: frames, share: src / frames);
    }

    final off = run(false);
    final on = run(true);
    // Measured: 25 jumps against 1, on 8572 frames, with the measure as the
    // source 98 % of the time BECAUSE it holds rather than hands back.
    expect(off.jumps, greaterThan(10),
        reason: 'the old arbiter jumped ${off.jumps} times — if it stops '
            'jumping, this test is measuring the wrong thing');
    expect(on.jumps, lessThanOrEqualTo(3),
        reason: 'with the hold: ${on.jumps} jumps');
    expect(on.share, greaterThan(0.9), reason: 'source share ${on.share}');
  });

  group('Issue 36 — BEX hold expiry (bex_hold_max_ms)', () {
    test('bex_hold_max_ms yields back to live arbiter after staleness timeout', () {
      final a = AudioAnalyzer();
      a.applyRemoteConfig(<String, dynamic>{
        'bex_enabled': 1,
        'bex_tempo_src': 1,
        'bex_hold_max_ms': 5000, // 5 seconds
      });

      // 1. Establish stable BEX at 128 BPM for 8 seconds
      var nextBeatUs = 0;
      for (var tMs = 0; tMs < 8000; tMs += 21) {
        final tUs = tMs * 1000;
        final isBeat = tUs >= nextBeatUs;
        if (isBeat) nextBeatUs += 468750;

        a.analyze(AudioFeatures(
          env: 0.5,
          onset: isBeat ? 0.95 : 0.05,
          bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
          rms: 0.25,
          peak: 0.6,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: 128.0,
          nativeTempoConf: 0.85,
          nativeOsf: isBeat ? 0.95 : 0.05,
        ));
      }
      expect(a.bexIsTempoSource, isTrue);

      // 2. Music transitions: random attacks where BEX has no stable take (score drops, BEX unstable)
      // Live native says 170 BPM at conf 0.50
      final rng = Random(42);
      for (var tMs = 8000; tMs <= 25000; tMs += 21) {
        final hasAttack = rng.nextDouble() < 0.2; // random attacks ~10 Hz
        a.analyze(AudioFeatures(
          env: 0.5,
          onset: hasAttack ? 0.90 : 0.05,
          bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
          rms: 0.20,
          peak: 0.5,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: 170.0,
          nativeTempoConf: 0.50,
          nativeBankBpm: 170.0,
          nativeBankConf: 0.60,
          nativeOsf: hasAttack ? 0.90 : 0.05,
        ));
      }
      expect(a.bexIsTempoSource, isFalse);
    });

    test('breakdown / silence pauses the staleness timer', () {
      final a = AudioAnalyzer();
      a.applyRemoteConfig(<String, dynamic>{
        'bex_enabled': 1,
        'bex_tempo_src': 1,
        'bex_hold_max_ms': 5000, // 5 seconds
      });

      // 1. Establish stable BEX at 128 BPM
      var nextBeatUs = 0;
      for (var tMs = 0; tMs < 8000; tMs += 21) {
        final tUs = tMs * 1000;
        final isBeat = tUs >= nextBeatUs;
        if (isBeat) nextBeatUs += 468750;

        a.analyze(AudioFeatures(
          env: 0.5,
          onset: isBeat ? 0.95 : 0.05,
          bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
          rms: 0.25,
          peak: 0.6,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: 128.0,
          nativeTempoConf: 0.85,
          nativeOsf: isBeat ? 0.95 : 0.05,
        ));
      }
      expect(a.bexIsTempoSource, isTrue);

      // 2. Quiet breakdown for 10 seconds (rms < 0.004, no alt detectors)
      for (var tMs = 8000; tMs < 18000; tMs += 21) {
        a.analyze(AudioFeatures(
          env: 0.01,
          onset: 0.0,
          bands: const <double>[0.01, 0.01, 0.01, 0.01, 0.0, 0.0],
          rms: 0.002,
          peak: 0.01,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: 0.0,
          nativeTempoConf: 0.0,
          nativeOsf: 0.0,
        ));
      }
      // Breakdown paused the timer, so hold is NOT dropped!
      expect(a.bexIsTempoSource, isTrue);
    });

    test('Issue 44 — track-gap silence flushes stale BEX and Dwell', () {
      final a = AudioAnalyzer();
      a.applyRemoteConfig(<String, dynamic>{
        'bex_enabled': 1,
        'bex_tempo_src': 1,
        'bex_hold_max_ms': 3000,
        'aa_silence_flush_ms': 1500,
        'aa_tempo_dwell_enabled': 1,
      });

      // 1. Establish stable BEX at 91.3 BPM
      var nextBeatUs = 0;
      for (var tMs = 0; tMs < 8000; tMs += 21) {
        final tUs = tMs * 1000;
        final isBeat = tUs >= nextBeatUs;
        if (isBeat) nextBeatUs += (60000000 / 91.3).round();

        a.analyze(AudioFeatures(
          env: 0.5,
          onset: isBeat ? 0.95 : 0.05,
          bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
          rms: 0.25,
          peak: 0.6,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: 91.3,
          nativeTempoConf: 0.85,
          nativeOsf: isBeat ? 0.95 : 0.05,
        ));
      }
      expect(a.bexIsTempoSource, isTrue);
      expect(a.bexBpm, closeTo(91.3, 1.5));

      // 2. Track gap silence for 2 seconds (rms < 0.004)
      for (var tMs = 8000; tMs < 10000; tMs += 21) {
        a.analyze(AudioFeatures(
          env: 0.001,
          onset: 0.0,
          bands: const <double>[0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
          rms: 0.001,
          peak: 0.001,
          timestamp: tMs,
          spectralCentroid: 0.1,
          nativeTempoBpm: 0.0,
          nativeTempoConf: 0.0,
          nativeOsf: 0.0,
        ));
      }

      // After > 1500ms silence flush, BEX held tempo and dwell must be cleanly flushed
      expect(a.bexIsTempoSource, isFalse);
    });

    test('bex_hold_max_ms expiry does not jump onto a 3:2 or 2:1 alias of the last stable BEX tempo', () {
      final a = AudioAnalyzer();
      a.applyRemoteConfig(<String, dynamic>{
        'bex_enabled': 1,
        'bex_tempo_src': 1,
        'bex_hold_max_ms': 4000,
        'aa_tempo_dwell_enabled': 1,
        'tdw_earned_only': 1,
        'tdw_alias_require_dwell': 1,
      });

      // 1. Establish stable BEX at 100 BPM for 8 seconds
      var nextBeatUs = 0;
      for (var tMs = 0; tMs < 8000; tMs += 21) {
        final tUs = tMs * 1000;
        final isBeat = tUs >= nextBeatUs;
        if (isBeat) nextBeatUs += 600000; // 100 BPM
        a.analyze(AudioFeatures(
          env: 0.5,
          onset: isBeat ? 0.95 : 0.05,
          bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
          rms: 0.25,
          peak: 0.6,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: 100.0,
          nativeTempoConf: 0.85,
          nativeOsf: isBeat ? 0.95 : 0.05,
        ));
      }
      expect(a.bexIsTempoSource, isTrue);

      // 2. BEX goes unstable on irregular attacks while fallback native sits on 150 BPM (3:2 alias)
      final rng = Random(42);
      var lastBpm = 100.0;
      for (var tMs = 8000; tMs <= 22000; tMs += 21) {
        final hasAttack = rng.nextDouble() < 0.2;
        final r = a.analyze(AudioFeatures(
          env: 0.5,
          onset: hasAttack ? 0.90 : 0.05,
          bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
          rms: 0.20,
          peak: 0.5,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: 150.0,
          nativeTempoConf: 0.85,
          nativeBankBpm: 150.0,
          nativeBankConf: 0.60,
          nativeOsf: hasAttack ? 0.90 : 0.05,
        ));
        lastBpm = r.bpm;
      }
      expect(a.bexIsTempoSource, isFalse);
      expect(lastBpm, closeTo(100.0, 2.0),
          reason: 'Fallback on a 3:2 alias after BEX hold expiry must fold back to the song tempo');
    });
  });
}
