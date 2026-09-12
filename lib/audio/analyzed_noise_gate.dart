import 'audio_analyzer.dart';
import 'audio_features.dart';

/// Attenuate amplitude without dropping timing or evidence fields.
AnalyzedAudio applyAnalyzedNoiseGate(AnalyzedAudio a, double floor) {
    if (!floor.isFinite || floor <= 0) return a;
    final rawRms = a.raw.rms;
    if (rawRms >= floor) return a;
    final gate = (rawRms / floor).clamp(0.0, 1.0);
    final gatedRaw = AudioFeatures(
      env: a.raw.env * gate,
      onset: a.raw.onset * gate,
      bands: [for (final b in a.raw.bands) b * gate],
      rms: rawRms * gate,
      peak: a.raw.peak * gate,
      timestamp: a.raw.timestamp,
      spectralCentroid: a.raw.spectralCentroid,
      spectralFlux: a.raw.spectralFlux != null ? a.raw.spectralFlux! * gate : null,
      // Native DSP fields are NOT amplitude features — dropping them made every
      // gated frame look like "no native DSP" to the effects (nativeOsf null,
      // no PLL phase/beat, no tempo). Scale only what the gate is about.
      nativeTempoBpm: a.raw.nativeTempoBpm,
      nativeTempoConf: a.raw.nativeTempoConf,
      nativeBeatPhase: a.raw.nativeBeatPhase,
      nativeIsBeat: gate > 0.6 ? a.raw.nativeIsBeat : false,
      nativeOsf: a.raw.nativeOsf != null ? a.raw.nativeOsf! * gate : null,
      nativeBassRaw: a.raw.nativeBassRaw,
      nativeTempoStale: a.raw.nativeTempoStale,
    );
    return a.copyWith(
      raw: gatedRaw,
      normalizedEnv: a.normalizedEnv * gate,
      normalizedOnset: a.normalizedOnset * gate,
      normalizedRms: a.normalizedRms * gate,
      energyLevel: a.energyLevel * gate,
      gatedOnset: a.gatedOnset * gate,
      gatedOsf: a.gatedOsf * gate,
      beatIntensity: a.beatIntensity * gate,
      isBeat: gate > 0.6 && a.isBeat,
      isPulse: gate > 0.6 && a.isPulse,
      isOnBeatPulse: gate > 0.6 && a.isOnBeatPulse,
    );
}
