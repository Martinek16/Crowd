import '../core/dsp_params.dart';
import 'audio_analyzer.dart';
import 'audio_features.dart';

/// The screen's fixed raw-RMS floor since the first commit (2026-03-15).
const double kScreenNoiseFloorRms = 0.020;

/// `ng_floor_rms` (2026-10-01, dark: default [kScreenNoiseFloorRms]).
///
/// Measured on SM-G780G, device-test 2026-09-30: the same tracks through the
/// same speaker, 8.5 dB quieter at the phone, read raw rms median 0.009
/// (p10 0.002) instead of 0.024–0.035; the room between tracks reads 0.0001.
/// Below the floor this gate scales `nativeOsf` by rms / floor (0.45 at
/// 0.009), so BeatPresence's 0.55 edge never fires and `nativeIsBeat` is
/// dropped under 0.6 — `bl_heard` (live) then hears nothing, blocks every
/// BarCadence swap AND the watchdog: one colour for 85 s of a steady beat.
/// Offline, the played ramp at −26 dB reproduces it (2 swaps vs 179; block
/// reason `hd` 175 times). Missing value / NaN keeps [current]; clamped to
/// [0.0005, 0.05].
double noiseFloorFromConfig(Map<String, dynamic> cfg, double current) {
  final v = cfgDouble(cfg, 'ng_floor_rms');
  if (v == null || !v.isFinite) return current;
  return v.clamp(0.0005, 0.05);
}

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
      nativeKick: a.raw.nativeKick != null ? a.raw.nativeKick! * gate : null,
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
