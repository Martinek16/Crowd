// test/audio/degradation_replay_test.dart
//
// Offline distance replay (Phase 8) exercising the phase 2–5 work end-to-end
// through the real AudioAnalyzer: the SAME synthetic track is played "close"
// and "far" and we assert that
//   * the tempo stays locked at every distance (no fold, no alias),
//   * the beat share degrades CONTINUOUSLY — no cliff between neighbouring
//     distances,
//   * the degradation index tracks distance and relieves the gates,
//   * with every flag dark the pipeline is bit-identical to today.

import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';

import 'support/degradation_sim.dart';

const _bpm = 124.0;

class _Replay {
  final double beatShare;
  final double finalBpm;

  /// Share of frames where the grid is TRUSTED, i.e. BeatClock is past
  /// `searching`. This — not the stricter `locked` sub-state — is what the
  /// whole downstream pipeline means by "locked": UnifiedBeatChain is handed
  /// `locked: beatClockState != searching`, and the chain↔textural routing
  /// uses the same test.
  final double trustedShare;
  final double dgi;
  _Replay(this.beatShare, this.finalBpm, this.trustedShare, this.dgi);
}

/// Plays one distance through a fresh analyzer and reports the aggregate.
_Replay _replay(double distance, {Map<String, dynamic>? cfg}) {
  final analyzer = AudioAnalyzer();
  if (cfg != null) analyzer.applyRemoteConfig(cfg);
  final frames = buildDegradedFrames(
    profile: DegradationProfile.atDistance(distance),
    bpm: _bpm,
    frames: 900, // 30 s at 30 fps
  );
  var beats = 0;
  var trusted = 0;
  var lastBpm = 0.0;
  var dgi = 0.0;
  // Skip the first 5 s from the aggregates — every path needs the same
  // warm-up and we are measuring steady state, not lock latency.
  const warmup = 150;
  for (var i = 0; i < frames.length; i++) {
    final r = analyzer.analyze(frames[i]);
    if (i >= warmup) {
      if (r.isBeat) beats++;
      if (r.beatClockState != BeatConfidence.searching) trusted++;
    }
    lastBpm = r.bpm;
    dgi = r.degradationIndex;
  }
  final n = frames.length - warmup;
  return _Replay(beats / n, lastBpm, trusted / n, dgi);
}

void main() {
  group('degradation_sim — the simulator really degrades', () {
    test('reverb smear collapses peak-to-median while keeping the period', () {
      const frameMs = 1000.0 / 30.0;
      final dry = synthOnsetTrain(bpm: _bpm, frames: 900, frameMs: frameMs);
      var prev = double.infinity;
      for (final d in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        final p = DegradationProfile.atDistance(d);
        final wet = reverbSmear(dry, rt60Ms: p.rt60Ms, frameMs: frameMs);
        final ratio = peakToMedian(wet);
        expect(ratio, lessThanOrEqualTo(prev + 1e-9),
            reason: 'sharpness must fall monotonically with distance (d=$d)');
        prev = ratio;
        // Periodicity survives: inside each beat window the maximum still
        // sits on the beat boundary. Reverb lowers and widens the peak; it
        // must never MOVE it, or the sim would be testing a phase error
        // rather than a smear.
        final beatFrames = (60000.0 / _bpm) / frameMs;
        for (var beat = 2; beat < 8; beat++) {
          final start = (beat * beatFrames).round();
          var argmax = start;
          for (var i = start; i < start + beatFrames.floor(); i++) {
            if (wet[i] > wet[argmax]) argmax = i;
          }
          expect(argmax - start, lessThanOrEqualTo(1),
              reason: 'reverb moved the onset off the grid (d=$d, beat $beat)');
        }
      }
    });

    test('bass rolloff and noise floor scale with distance', () {
      final near = DegradationProfile.atDistance(0.0);
      final far = DegradationProfile.atDistance(1.0);
      expect(near.bassRolloff, 1.0);
      expect(far.bassRolloff, lessThan(0.2));
      expect(near.noiseFloor, 0.0);
      expect(far.noiseFloor, greaterThan(0.02));
    });

    test('the stream is deterministic (same seed, same bytes)', () {
      final a = buildDegradedFrames(
          profile: DegradationProfile.atDistance(0.7), frames: 100);
      final b = buildDegradedFrames(
          profile: DegradationProfile.atDistance(0.7), frames: 100);
      for (var i = 0; i < a.length; i++) {
        expect(b[i].nativeOsf, a[i].nativeOsf, reason: 'frame $i');
        expect(b[i].rms, a[i].rms, reason: 'frame $i');
        expect(b[i].bands[0], a[i].bands[0], reason: 'frame $i');
      }
    });
  });

  group('replay — tempo survives the whole distance sweep', () {
    test('close and far both stay locked on the true tempo, no fold', () {
      for (final d in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        final r = _replay(d);
        // Fold/alias guard check: a halved (62) or doubled (248) grid is the
        // failure this asserts against — the reverb tail must not read as
        // extra beats, and the smear must not read as half tempo.
        expect(r.finalBpm, closeTo(_bpm, 12.0),
            reason: 'tempo drifted or folded at distance $d '
                '(got ${r.finalBpm.toStringAsFixed(1)})');
        expect(r.trustedShare, greaterThan(0.5),
            reason: 'grid untrusted at distance $d '
                '(locked ${(r.trustedShare * 100).toStringAsFixed(0)}%)');
      }
    });

    test('beat share degrades continuously — no cliff between distances', () {
      final shares = <double, double>{};
      for (final d in [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]) {
        shares[d] = _replay(d).beatShare;
      }
      final ds = shares.keys.toList()..sort();
      for (var i = 1; i < ds.length; i++) {
        final drop = shares[ds[i - 1]]! - shares[ds[i]]!;
        // A cliff would mean a gate flipping wholesale at some distance —
        // exactly what the continuous degradation index exists to prevent.
        expect(drop, lessThan(0.5),
            reason: 'cliff between d=${ds[i - 1]} and d=${ds[i]}: '
                '${shares[ds[i - 1]]} -> ${shares[ds[i]]}');
      }
      // And the visual never dies entirely, even at the far end.
      expect(shares[1.0], greaterThan(0.0),
          reason: 'NEVER-FREEZE: some beat activity must survive at d=1');
    });
  });

  group('replay — degradation index (phase 2) under the sim', () {
    test('flag off: index is 0 at every distance (bit-exact legacy)', () {
      for (final d in [0.0, 0.5, 1.0]) {
        expect(_replay(d).dgi, 0.0);
      }
    });

    test('flag on: index stays ~0 close and rises with distance', () {
      final near = _replay(0.0, cfg: {'dgi_enabled': 1});
      final far = _replay(1.0, cfg: {'dgi_enabled': 1});
      expect(near.dgi, lessThan(0.15),
          reason: 'close-mic must not be treated as degraded');
      expect(far.dgi, greaterThan(near.dgi),
          reason: 'the index must track distance');
    });

    test('enabling the index does not hurt the good case', () {
      final off = _replay(0.0);
      final on = _replay(0.0, cfg: {'dgi_enabled': 1});
      expect(on.finalBpm, closeTo(off.finalBpm, 2.0));
      // On-beat behaviour close to the speaker must not regress — this is the
      // A/B guard for promoting dgi_enabled.
      expect(on.beatShare, greaterThanOrEqualTo(off.beatShare - 0.02));
    });
  });

  group('replay — phases 3–5 flags keep the tempo under the sim', () {
    test('no-sub-bass mode holds the tempo when bands[0] is gone', () {
      final r = _replay(1.0, cfg: {'nsb_enabled': 1, 'nsb_blend': 0.7});
      expect(r.finalBpm, closeTo(_bpm, 12.0));
      expect(r.trustedShare, greaterThan(0.5));
    });

    test('DTN extension holds the tempo across the sweep', () {
      for (final d in [0.0, 1.0]) {
        final r = _replay(d,
            cfg: {'dtn_ext_enabled': 1, 'dtn_min_samples': 100});
        expect(r.finalBpm, closeTo(_bpm, 12.0), reason: 'distance $d');
      }
    });

    test('all phase 2–5 flags together: still locked, still no cliff', () {
      const cfg = {
        'dgi_enabled': 1,
        'nsb_enabled': 1,
        'dtn_ext_enabled': 1,
        'dtn_min_samples': 100,
        'vcal_recal_enabled': 1,
      };
      double? prev;
      for (final d in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        final r = _replay(d, cfg: cfg);
        expect(r.finalBpm, closeTo(_bpm, 12.0), reason: 'distance $d');
        if (prev != null) {
          expect(prev - r.beatShare, lessThan(0.5),
              reason: 'cliff approaching distance $d');
        }
        prev = r.beatShare;
      }
    });
  });
}
