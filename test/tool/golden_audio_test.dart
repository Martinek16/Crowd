import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/generate_golden_audio.dart';

/// The golden corpus is only useful if regenerating it produces the same bytes
/// — spec §14 test 30 ("100 repeats of the same WAV → identical hash") is
/// meaningless otherwise. The generator takes a seed and no wall clock, and
/// these pin that.
void main() {
  test('every source is byte-identical across runs', () {
    expect(encodeWav(clickTrack(bpm: 128, seconds: 2)),
        encodeWav(clickTrack(bpm: 128, seconds: 2)));
    expect(encodeWav(rubato()), encodeWav(rubato()));
    expect(encodeWav(crowdNoise(seconds: 2)), encodeWav(crowdNoise(seconds: 2)));
    expect(encodeWav(spinback()), encodeWav(spinback()));
  });

  test('WAV header is a valid 48 kHz mono 16-bit PCM stream', () {
    final bytes = encodeWav(List<double>.filled(kSampleRate, 0.5));
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
    expect(String.fromCharCodes(bytes.sublist(36, 40)), 'data');
    expect(bytes.length, 44 + kSampleRate * 2);
    // 24..28 = sample rate, little-endian.
    final sr = bytes[24] | bytes[25] << 8 | bytes[26] << 16 | bytes[27] << 24;
    expect(sr, 48000);
    expect(bytes[22], 1, reason: 'mono');
    expect(bytes[34], 16, reason: '16-bit');
  });

  test('normalisation lands every file at -3 dBFS, silence excepted', () {
    for (final src in <List<double>>[
      clickTrack(bpm: 128, seconds: 2),
      heldTone(seconds: 2),
      crowdNoise(seconds: 2),
    ]) {
      final bytes = encodeWav(src);
      var peakInt = 0;
      for (var i = 44; i + 1 < bytes.length; i += 2) {
        var v = bytes[i] | bytes[i + 1] << 8;
        if (v > 32767) v -= 65536;
        if (v.abs() > peakInt) peakInt = v.abs();
      }
      expect(peakInt / 32767, closeTo(0.708, 0.01));
    }
    // A silent buffer must stay silent rather than be normalised to noise.
    final silent = encodeWav(List<double>.filled(1000, 0.0));
    expect(silent.sublist(44).every((b) => b == 0), isTrue);
  });

  /// Frame energies at the pipeline's 512-sample hop, Hann-windowed.
  ///
  /// The window is not cosmetic. A rectangular frame of a 220 Hz tone at 48 kHz
  /// spans ~2.3 cycles, so raw frame energy ripples by tens of percent purely
  /// from where the boundary falls — an artifact of the measurement, not of the
  /// signal. AudioReactivePlugin windows before its FFT, so measuring without
  /// one would test something the detector never sees.
  List<double> frames(List<double> buf, {int count = 0}) {
    const hop = 512;
    final w = <double>[
      for (var i = 0; i < hop; i++) 0.5 * (1 - cos(2 * pi * i / (hop - 1))),
    ];
    final n = count > 0 ? count : buf.length ~/ hop;
    return <double>[
      for (var f = 0; f < n; f++)
        () {
          var e = 0.0;
          for (var i = 0; i < hop; i++) {
            final v = buf[f * hop + i] * w[i];
            e += v * v;
          }
          return e;
        }(),
    ];
  }

  test('a hit spans several analysis frames and dies inside 250 ms', () {
    final buf = List<double>.filled(kSampleRate, 0.0);
    renderHit(buf, 0, _fixedRandom());
    final e = frames(buf, count: 26); // ~277 ms
    final peakE = e.reduce((a, b) => a > b ? a : b);

    // More than one frame carries real energy — a mathematical impulse would
    // not, and an attack detector tuned on one would never fire on real music.
    expect(e.where((v) => v > peakE * 0.1).length, greaterThanOrEqualTo(3));
    // The 15 ms attack spans two hops, so frame 1 is still near the peak.
    expect(e[1], greaterThan(peakE * 0.3));
    // Gone by ~260 ms, so a 174 BPM grid (345 ms) never overlaps two hits.
    expect(e[25], lessThan(peakE * 0.005));
  });

  test('the held tone never produces a hit-sized flux jump', () {
    // Scale-free comparison: largest frame-to-frame energy RISE relative to the
    // signal's own mean frame energy. That is what a normalised flux detector
    // sees, and comparing raw energies of two differently-scaled buffers would
    // measure nothing.
    double maxRelativeRise(List<double> e, {int skipFrames = 0}) {
      final mean = e.reduce((a, b) => a + b) / e.length;
      var worst = 0.0;
      for (var i = skipFrames + 1; i < e.length; i++) {
        final rise = (e[i] - e[i - 1]) / mean;
        if (rise > worst) worst = rise;
      }
      return worst;
    }

    // Skip the deliberate 1.5 s fade-in (~140 frames).
    final tone = maxRelativeRise(frames(heldTone(seconds: 4)), skipFrames: 150);

    final hitBuf = List<double>.filled(kSampleRate, 0.0);
    renderHit(hitBuf, kSampleRate ~/ 4, _fixedRandom());
    final hit = maxRelativeRise(frames(hitBuf));

    // Absolute values are meaningless on their own; the separation is the
    // claim. Measured 2026-09-13: hit 16.8, tone 0.178 — 95x apart.
    // The tone's residual comes from 512-sample frames not landing on whole
    // cycles of 220/440/660 Hz, not from the tremolo — production reads the
    // same non-overlapping frames, so this is what the detector sees too.
    expect(hit, greaterThan(5.0), reason: 'a hit must be an obvious rise: $hit');
    expect(tone, lessThan(0.5), reason: 'tone must stay flat-ish: $tone');
    expect(hit / tone, greaterThan(50.0),
        reason: 'hit $hit vs tone $tone — must be orders apart');
  });

  group('room impulse response', () {
    test('every preset starts with the direct sound at unit gain', () {
      for (final p in RoomPreset.values) {
        expect(roomImpulseResponse(p)[0], closeTo(1.0, 0.35),
            reason: '${p.name}: tail noise may sit on top, direct must dominate');
      }
    });

    test('reflection delays follow the geometry, not a taste setting', () {
      // 2 * backWall / 343 m/s. small 4 m -> 23 ms, club 8 m -> 47 ms,
      // hall 22 m -> 128 ms. The last one is what breaks the 70 ms dedup.
      expect(roomReflections(RoomPreset.small).last.delayMs, closeTo(23.3, 1));
      expect(roomReflections(RoomPreset.club).last.delayMs, closeTo(46.6, 1));
      expect(roomReflections(RoomPreset.hall).last.delayMs, closeTo(128.3, 1));
      expect(roomReflections(RoomPreset.hall).last.delayMs, greaterThan(70));
      expect(roomReflections(RoomPreset.club).last.delayMs, lessThan(70));
    });

    test('later reflections are quieter than earlier ones', () {
      for (final p in RoomPreset.values) {
        final r = roomReflections(p);
        for (var i = 1; i < r.length; i++) {
          expect(r[i].gain, lessThan(r[i - 1].gain), reason: '${p.name} tap $i');
        }
      }
    });

    test('a bigger room rings longer', () {
      final lengths = <int>[
        for (final p in RoomPreset.values) roomImpulseResponse(p).length,
      ];
      expect(lengths[0], lessThan(lengths[1]));
      expect(lengths[1], lessThan(lengths[2]));
    });

    test('is deterministic', () {
      expect(roomImpulseResponse(RoomPreset.club),
          roomImpulseResponse(RoomPreset.club));
    });
  });

  group('convolution', () {
    test('a unit impulse response is the identity', () {
      final x = clickTrack(bpm: 128, seconds: 1);
      final y = convolve(x, <double>[1.0]);
      expect(y.length, x.length);
      for (var i = 0; i < x.length; i++) {
        expect(y[i], closeTo(x[i], 1e-9));
      }
    });

    test('a delayed impulse shifts the signal by exactly that many samples', () {
      final x = <double>[1.0, 2.0, 3.0, 4.0, ...List<double>.filled(60, 0.0)];
      final h = <double>[0.0, 0.0, 0.0, 0.5];
      final y = convolve(x, h);
      expect(y[3], closeTo(0.5, 1e-9));
      expect(y[4], closeTo(1.0, 1e-9));
      expect(y[5], closeTo(1.5, 1e-9));
      expect(y[0], closeTo(0.0, 1e-9));
    });

    test('matches a direct O(n*m) convolution', () {
      // The FFT overlap-add replaced a naive loop that was correct but
      // unusably slow. This pins that the replacement kept the result.
      final rng = Random(5);
      final x = <double>[for (var i = 0; i < 3000; i++) rng.nextDouble() * 2 - 1];
      final h = <double>[for (var i = 0; i < 400; i++) rng.nextDouble() * 2 - 1];
      final naive = List<double>.filled(x.length, 0.0);
      for (var i = 0; i < h.length; i++) {
        for (var j = 0; j < x.length && i + j < x.length; j++) {
          naive[i + j] += h[i] * x[j];
        }
      }
      final fast = convolve(x, h);
      for (var i = 0; i < x.length; i++) {
        expect(fast[i], closeTo(naive[i], 1e-6), reason: 'sample $i');
      }
    });
  });

  group('noise at a target SNR', () {
    test('lands within a tenth of a dB of the requested ratio', () {
      final x = clickTrack(bpm: 128, seconds: 3);
      for (final target in <double>[30, 15, 6, 0]) {
        final y = addNoiseAtSnr(x, target);
        final noise = <double>[
          for (var i = 0; i < x.length; i++) y[i] - x[i],
        ];
        final measured = 20 * log(rms(x) / rms(noise)) / ln10;
        expect(measured, closeTo(target, 0.1), reason: 'target $target dB');
      }
    });

    test('leaves a silent signal alone rather than dividing by zero', () {
      final silent = List<double>.filled(1000, 0.0);
      expect(addNoiseAtSnr(silent, 15), silent);
    });

    test('is deterministic for a given seed', () {
      final x = clickTrack(bpm: 128, seconds: 1);
      expect(addNoiseAtSnr(x, 12, seed: 7), addNoiseAtSnr(x, 12, seed: 7));
    });

    test('pink noise really does fall with frequency', () {
      // If it came out white, the SNR sweep would flatter the detector: the
      // OSF mel weighting barely looks above 4 kHz.
      final n = pinkNoise(1 << 15, Random(3));
      var lowEnergy = 0.0;
      var highEnergy = 0.0;
      // Crude split: energy of the signal vs energy of its first difference,
      // which emphasises high frequencies.
      for (var i = 1; i < n.length; i++) {
        lowEnergy += n[i] * n[i];
        final d = n[i] - n[i - 1];
        highEnergy += d * d;
      }
      expect(highEnergy, lessThan(lowEnergy),
          reason: 'a white sequence would have highEnergy ~ 2x lowEnergy');
    });
  });
}

// Same seed every call — the generator's own sources do the same.
_FixedRandom _fixedRandom() => _FixedRandom();

class _FixedRandom implements Random {
  int _s = 12345;

  @override
  double nextDouble() {
    _s = (_s * 1103515245 + 12345) & 0x7FFFFFFF;
    return _s / 0x7FFFFFFF;
  }

  @override
  bool nextBool() => nextDouble() < 0.5;

  @override
  int nextInt(int max) => (nextDouble() * max).floor();
}
