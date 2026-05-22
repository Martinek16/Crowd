import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';

void main() {
  // ── Phase 3 regression coverage ─────────────────────────────────────────

  AudioFeatures makeFrame({
    required int t,
    required double rms,
    double peak = 0.8,
    double onset = 0.3,
    double flux = 0.3,
    List<double>? bands,
    bool nativeIsBeat = false,
    double nativeBeatPhase = 0.0,
    double nativeTempoBpm = 120.0,
    double nativeTempoConf = 0.7,
  }) {
    return AudioFeatures(
      env: rms,
      onset: onset,
      bands: bands ?? [rms * 0.9, rms * 0.6, rms * 0.3, 0.05, 0.04, 0.03],
      rms: rms,
      peak: peak,
      timestamp: t,
      spectralCentroid: 0.3,
      spectralFlux: flux,
      nativeTempoBpm: nativeTempoBpm,
      nativeTempoConf: nativeTempoConf,
      nativeBeatPhase: nativeBeatPhase,
      nativeIsBeat: nativeIsBeat,
    );
  }

  test('beatIntensity default is 0.0 on a silent analyzer', () {
    final a = AudioAnalyzer();
    final out = a.analyze(makeFrame(t: 0, rms: 0.0));
    expect(out.beatIntensity, 0.0);
  });

  test('beatIntensity clears floor on a confirmed quiet beat', () {
    final a = AudioAnalyzer();
    var now = 0;

    // Establish a loud baseline so peakComposite has a real ceiling.
    for (var i = 0; i < 30; i++) {
      a.analyze(makeFrame(
        t: now,
        rms: 0.9,
        flux: 0.85,
        bands: [0.95, 0.7, 0.3, 0.05, 0.05, 0.05],
        nativeIsBeat: i % 15 == 0,
        nativeBeatPhase: (i % 15) / 15.0,
      ));
      now += 33;
    }

    // Let peak decay while no beats come in (~2s of silence).
    for (var i = 0; i < 60; i++) {
      a.analyze(makeFrame(t: now, rms: 0.05, flux: 0.05));
      now += 33;
    }

    // Now deliver a genuinely quiet kick. The raw energy is small, but
    // because peakComposite has also decayed AND the beat is confirmed, the
    // floor must pull intensity up to at least 0.55.
    final hit = a.analyze(makeFrame(
      t: now,
      rms: 0.22,
      flux: 0.25,
      bands: [0.25, 0.18, 0.05, 0.03, 0.03, 0.03],
      nativeIsBeat: true,
    ));
    expect(hit.beatIntensity, greaterThanOrEqualTo(0.55),
        reason: 'weak confirmed beat must reach the 0.55 floor');
  });

  test('beatIntensity decays smoothly between beats', () {
    final a = AudioAnalyzer();
    var now = 0;
    // Warm-up.
    for (var i = 0; i < 20; i++) {
      a.analyze(makeFrame(
        t: now,
        rms: 0.8,
        flux: 0.7,
        nativeIsBeat: i % 15 == 0,
      ));
      now += 33;
    }
    // Fire a beat.
    final onBeat = a.analyze(makeFrame(
      t: now,
      rms: 0.9,
      flux: 0.8,
      bands: [0.9, 0.7, 0.3, 0.05, 0.05, 0.05],
      nativeIsBeat: true,
    ));
    now += 33;
    // One frame later without a beat: intensity should decay but not drop
    // to zero. With a 220ms half-life and ~33ms dt, expect ~0.9× of prev.
    final next = a.analyze(makeFrame(t: now, rms: 0.4, flux: 0.2));

    expect(onBeat.beatIntensity, greaterThan(0.5));
    expect(next.beatIntensity, lessThan(onBeat.beatIntensity),
        reason: 'intensity should decay after the beat');
    expect(next.beatIntensity, greaterThan(0.0),
        reason: 'decay should be gradual, not instant');
  });

  test('beatIntensity stays in [0, 1] under loud continuous input', () {
    final a = AudioAnalyzer();
    var now = 0;
    for (var i = 0; i < 200; i++) {
      final out = a.analyze(makeFrame(
        t: now,
        rms: 0.99,
        peak: 1.0,
        flux: 0.95,
        bands: [1.0, 0.9, 0.5, 0.1, 0.1, 0.1],
        nativeIsBeat: i % 15 == 0,
        nativeBeatPhase: (i % 15) / 15.0,
      ));
      expect(out.beatIntensity, inInclusiveRange(0.0, 1.0));
      now += 33;
    }
  });
}
