import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/pulse_detector.dart';

void main() {
  // ── Phase 4 / Phase 5 regression coverage ───────────────────────────────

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

  test('Phase 4: a 2s frame-drop does not send beatIntensity out of [0,1]',
      () {
    final a = AudioAnalyzer();
    var now = 0;
    // Warm up with steady beats so peakComposite has a real ceiling.
    for (var i = 0; i < 40; i++) {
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
    // Simulate a ~2s frame drop (timestamp jumps forward by 2000ms).
    now += 2000;
    final dropped = a.analyze(makeFrame(
      t: now,
      rms: 0.7,
      flux: 0.6,
      bands: [0.7, 0.5, 0.2, 0.05, 0.05, 0.05],
      nativeIsBeat: true,
    ));
    expect(dropped.beatIntensity, inInclusiveRange(0.0, 1.0),
        reason: 'large deltaMs must not push beatIntensity beyond [0,1]');
    // A confirmed beat after the drop should still register visibly.
    expect(dropped.beatIntensity, greaterThan(0.3),
        reason: 'confirmed beat after frame-drop should still be perceptible');
  });

  test('Phase 5: applyRemoteConfig raises the beat-intensity floor', () {
    // Raise the floor to 0.85. Any confirmed beat, however weak against the
    // running peak, must reach at least 0.85 so the floor is clearly the
    // binding constraint (not perceived energy).
    final a = AudioAnalyzer();
    a.applyRemoteConfig({'aa_beat_intensity_floor': 0.85});

    var now = 0;
    // Loud running peak so a weak kick has a small perceived ratio naturally.
    for (var i = 0; i < 40; i++) {
      a.analyze(makeFrame(
        t: now,
        rms: 0.95,
        flux: 0.9,
        bands: [1.0, 0.8, 0.4, 0.05, 0.05, 0.05],
        nativeIsBeat: i % 15 == 0,
        nativeBeatPhase: (i % 15) / 15.0,
      ));
      now += 33;
    }
    final hit = a.analyze(makeFrame(
      t: now,
      rms: 0.25,
      flux: 0.25,
      bands: [0.3, 0.18, 0.05, 0.03, 0.03, 0.03],
      nativeIsBeat: true,
    ));
    expect(hit.beatIntensity, greaterThanOrEqualTo(0.85),
        reason: 'tuned floor (0.85) must be honoured on a weak confirmed beat');
  });

  test('Phase 5: remote config tightens PulseDetector locked refractory', () {
    // Default locked multiplier is 0.55 → 275ms refractory at 500ms period.
    // Set it to 0.40 → 200ms refractory → a pulse candidate at +230ms should
    // now be admitted instead of rejected.
    final pd = PulseDetector();
    pd.applyRemoteConfig({'pd_refractory_lock_mult': 0.40});

    var now = 0;
    for (var i = 0; i < 10; i++) {
      pd.detect(0.85, 0.75, now, subBassDominance: 1.4);
      now += 500;
    }
    final early = pd.detect(
      0.9,
      0.9,
      now + 230,
      subBassDominance: 1.5,
      beatFlywheelLocked: true,
    );
    expect(early.isPulse, isTrue,
        reason: 'looser lock mult should let the 230ms candidate through');
  });
}
