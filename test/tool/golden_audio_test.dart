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
