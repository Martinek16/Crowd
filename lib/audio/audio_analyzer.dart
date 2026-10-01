import 'dart:typed_data';
import 'audio_features.dart';
import 'beat_detector.dart';
import 'auto_gain.dart';
import 'venue_calibrator.dart';

/// Energy profile classification for the current audio.
enum EnergyProfile { calm, moderate, intense }

/// Enriched audio data produced by [AudioAnalyzer].
///
/// Contains both raw and processed audio features including
/// BPM detection, beat phase, auto-gain normalization, and
/// spectral analysis — everything effects need to react intelligently.
class AnalyzedAudio {
  /// Original raw audio features from native DSP.
  final AudioFeatures raw;

  /// Auto-gain normalized envelope (0–1).
  final double normalizedEnv;

  /// Auto-gain normalized onset (0–1).
  final double normalizedOnset;

  /// Auto-gain normalized RMS (0–1).
  final double normalizedRms;

  /// Detected BPM (0 = not yet detected).
  final double bpm;

  /// Confidence in BPM detection (0–1).
  final double bpmConfidence;

  /// Current position within the beat cycle (0–1).
  /// 0.0 = on the beat, 0.5 = halfway between beats.
  final double beatPhase;

  /// True when a beat is happening right now.
  final bool isBeat;

  /// Spectral centroid — brightness of the sound (0–1).
  /// Low = dark/bassy, High = bright/trebly.
  /// Now computed on raw FFT bins in native layer (much more accurate).
  final double spectralCentroid;

  /// Overall energy level (0–1).
  final double energyLevel;

  /// Classified energy profile.
  final EnergyProfile energyProfile;

  /// Current auto-gain factor.
  final double gainFactor;

  /// Number of onset timestamps in the IOI histogram buffer (0–24).
  /// Used by the debug overlay to show IOI detection progress.
  final int onsetBufferCount;

  /// Noise-floor-gated onset (0–1).
  ///
  /// Same as [normalizedOnset] but multiplied by the venue noise-floor
  /// gating mask so values below the ambient noise floor are suppressed.
  /// Effects should prefer this over [normalizedOnset] for fallback triggers
  /// to avoid false positives from crowd chatter and HVAC rumble.
  final double gatedOnset;

  /// True when the beat grid is solidly locked: BPM confidence ≥ 0.62,
  /// ≥ 8 consecutive beats, and recent beats confirmed by real onsets.
  /// Effects should gate color swaps on this flag.
  final bool isRhythmLocked;

  /// True 25 ms before the next predicted beat when rhythm is locked.
  /// Use this to pre-trigger visuals so the color change is on-screen
  /// exactly at beat-time, compensating for Flutter render latency.
  final bool isBeatImminent;

  const AnalyzedAudio({
    required this.raw,
    required this.normalizedEnv,
    required this.normalizedOnset,
    required this.normalizedRms,
    required this.bpm,
    required this.bpmConfidence,
    required this.beatPhase,
    required this.isBeat,
    required this.spectralCentroid,
    required this.energyLevel,
    required this.energyProfile,
    required this.gainFactor,
    this.onsetBufferCount = 0,
    this.gatedOnset = 0.0,
    this.isRhythmLocked = false,
    this.isBeatImminent = false,
  });

  /// Silent/zero analyzed audio for initialization.
  factory AnalyzedAudio.zero() {
    return AnalyzedAudio(
      raw: AudioFeatures.zero(),
      normalizedEnv: 0,
      normalizedOnset: 0,
      normalizedRms: 0,
      bpm: 0,
      bpmConfidence: 0,
      beatPhase: 0,
      isBeat: false,
      spectralCentroid: 0.5,
      energyLevel: 0,
      energyProfile: EnergyProfile.calm,
      gainFactor: 1.0,
      onsetBufferCount: 0,
    );
  }
}

/// Central audio analysis brain.
///
/// Combines [BeatDetector] and [AutoGain] with spectral centroid
/// and energy classification to produce [AnalyzedAudio] from raw
/// [AudioFeatures].
class AudioAnalyzer {
  final BeatDetector _beatDetector = BeatDetector();
  final AutoGain _autoGain = AutoGain();
  final VenueCalibrator _venueCalibrator = VenueCalibrator();

  // Energy level smoothing
  double _smoothEnergy = 0.0;

  // Spectral centroid smoothing (only used as fallback when native centroid unavailable)
  double _smoothCentroid = 0.5;

  // Hysteresis state for energy profile
  EnergyProfile _currentProfile = EnergyProfile.calm;

  // Rolling energy average — O(1) circular buffer (was O(n) List.removeAt + sum loop).
  // 1200 slots ≈ 30 seconds at 40 Hz.
  static const int _energyHistorySize = 1200;
  final Float64List _energyRing = Float64List(_energyHistorySize);
  int _energyRingHead = 0;
  int _energyRingCount = 0;
  double _rollingEnergySum = 0.0;
  double _rollingEnergyAvg = 0.2;

  /// Process raw audio features and produce enriched analysis.
  AnalyzedAudio analyze(AudioFeatures features) {
    // 1. Auto-gain normalization
    final agResult = _autoGain.process(
      features.rms,
      features.peak,
      features.env,
      features.onset,
    );

    // 1b. Venue calibration — samples ambient noise for the first ~5 s and
    //     auto-tunes AutoGain target, onset sensitivity, and BPM decay base.
    //     Zero user interaction required: calibration runs silently on startup.
    if (_venueCalibrator.process(features.rms)) {
      _applyCalibration(_venueCalibrator.settings);
    }

    // 1c. Noise floor gate — smooth 0→1 ramp that suppresses onset signal
    //     below the ambient noise floor.  Reduces false BPM detections from
    //     sustained crowd chatter or HVAC rumble. Gate formula:
    //       mask = ((rms / noiseFloor) - 0.8) / 0.5   clamped [0, 1]
    //     Opens fully once signal is 1.3× the noise floor (~2 dB SNR).
    final nf = _venueCalibrator.settings.noiseFloor;
    final snr = features.rms / (nf + 0.001);
    final gatingMask = ((snr - 0.8) / 0.5).clamp(0.0, 1.0);

    // 2. Beat detection — reinforce onset with sub-bass energy (bands[0]).
    // Kick drums live in sub-bass (20–80 Hz) and are the most reliable tempo
    // signal in dance music. Adding a fraction of bands[0] to the onset makes
    // the detector pick up kick hits even when the overall onset is suppressed
    // by a loud sustained mix (reverb, pads, crowd noise).
    final subBassBoost = features.bands.isNotEmpty
        ? (features.bands[0] * 0.45).clamp(0.0, 0.5)
        : 0.0;
    final combinedOnset =
        ((agResult.normalizedOnset + subBassBoost) * gatingMask).clamp(0.0, 1.0);
    _beatDetector.process(
      combinedOnset,
      agResult.normalizedEnv,
      features.timestamp,
    );

    // 3. Spectral centroid — prefer native FFT-based, fallback to band estimation
    double centroid;
    if (features.spectralCentroid != null) {
      // Use native centroid (computed on raw FFT bins, much more accurate)
      // Smooth to avoid frame-to-frame jitter
      final rawCentroid = features.spectralCentroid!;
      if (agResult.normalizedRms > 0.02) {
        _smoothCentroid += (rawCentroid - _smoothCentroid) * 0.2;
      } else {
        _smoothCentroid += (0.5 - _smoothCentroid) * 0.005;
      }
      centroid = _smoothCentroid;
    } else {
      // Fallback: estimate from 3+ bands
      centroid = _computeSpectralCentroidFallback(features.bands);
    }

    // 4. Energy level (smoothed mix of RMS and envelope)
    final rawEnergy =
        (agResult.normalizedRms * 0.6 + agResult.normalizedEnv * 0.4);
    if (rawEnergy > _smoothEnergy) {
      _smoothEnergy =
          _smoothEnergy * 0.75 + rawEnergy * 0.25; // Fast attack
    } else {
      _smoothEnergy =
          _smoothEnergy * 0.92 + rawEnergy * 0.08; // Gradual release
    }

    // 5. Update rolling energy average — O(1) circular buffer.
    // Subtract the slot we're about to overwrite, add the new value.
    if (_energyRingCount >= _energyHistorySize) {
      _rollingEnergySum -= _energyRing[_energyRingHead];
    } else {
      _energyRingCount++;
    }
    _energyRing[_energyRingHead] = _smoothEnergy;
    _rollingEnergySum += _smoothEnergy;
    _energyRingHead = (_energyRingHead + 1) % _energyHistorySize;
    if (_energyRingCount >= 40) {
      _rollingEnergyAvg = _rollingEnergySum / _energyRingCount;
    }

    // 6. Classify energy profile with hysteresis (relative thresholds)
    _currentProfile = _classifyEnergyWithHysteresis(_smoothEnergy);

    return AnalyzedAudio(
      raw: features,
      normalizedEnv: agResult.normalizedEnv,
      normalizedOnset: agResult.normalizedOnset,
      normalizedRms: agResult.normalizedRms,
      bpm: _beatDetector.bpm,
      bpmConfidence: _beatDetector.bpmConfidence,
      beatPhase: _beatDetector.beatPhase,
      isBeat: _beatDetector.isBeat,
      spectralCentroid: centroid.clamp(0.0, 1.0),
      energyLevel: _smoothEnergy.clamp(0.0, 1.0),
      energyProfile: _currentProfile,
      gainFactor: agResult.gain,
      onsetBufferCount: _beatDetector.onsetBufferCount,
      gatedOnset: (agResult.normalizedOnset * gatingMask).clamp(0.0, 1.0),
      isRhythmLocked: _beatDetector.isRhythmLocked,
      isBeatImminent: _beatDetector.isBeatImminent,
    );
  }

  /// Fallback spectral centroid from band energies (when native centroid unavailable).
  double _computeSpectralCentroidFallback(List<double> bands) {
    if (bands.isEmpty) return 0.5;

    double total = 0;
    double weighted = 0;
    final step = 1.0 / bands.length;

    for (int i = 0; i < bands.length; i++) {
      total += bands[i];
      weighted += bands[i] * (i * step + step / 2);
    }

    if (total < 0.001) return 0.5;
    final raw = (weighted / total).clamp(0.0, 1.0);

    // Smooth
    if (total > 0.005) {
      _smoothCentroid += (raw - _smoothCentroid) * 0.15;
    } else {
      _smoothCentroid += (0.5 - _smoothCentroid) * 0.005;
    }
    return _smoothCentroid;
  }

  /// Classify energy with hysteresis using relative thresholds.
  /// Thresholds adapt to the 30-second rolling energy average.
  EnergyProfile _classifyEnergyWithHysteresis(double energy) {
    // Relative thresholds based on rolling average
    // This works correctly even when AutoGain is at extremes
    final avg = _rollingEnergyAvg.clamp(0.05, 0.8);
    final calmToModerate = avg * 0.8;
    final moderateToCalm = avg * 0.6; // hysteresis
    final moderateToIntense = avg * 1.8;
    final intenseToModerate = avg * 1.4; // hysteresis

    switch (_currentProfile) {
      case EnergyProfile.calm:
        if (energy >= calmToModerate) return EnergyProfile.moderate;
        return EnergyProfile.calm;

      case EnergyProfile.moderate:
        if (energy >= moderateToIntense) return EnergyProfile.intense;
        if (energy < moderateToCalm) return EnergyProfile.calm;
        return EnergyProfile.moderate;

      case EnergyProfile.intense:
        if (energy < intenseToModerate) return EnergyProfile.moderate;
        return EnergyProfile.intense;
    }
  }

  // ── Venue calibration API ──────────────────────────────────────────────────

  /// Calibration progress from 0.0 (started) to 1.0 (complete).
  double get calibrationProgress => _venueCalibrator.calibrationProgress;

  /// True once the 5-second ambient noise scan has finished.
  bool get isCalibrated => _venueCalibrator.isCalibrated;

  /// Detected venue loudness profile. Meaningful only after [isCalibrated].
  VenueProfile get venueProfile => _venueCalibrator.venueProfile;

  /// Apply calibrated settings to AutoGain and BeatDetector.
  void _applyCalibration(CalibrationSettings s) {
    _autoGain.setTargetRms(s.gainTarget);
    _beatDetector.setSensitivity(s.onsetSensitivityMultiplier);
    _beatDetector.setBpmDecayBase(s.bpmDecayBase);
  }

  /// Reset all state (e.g. when audio restarts).
  void reset() {
    _beatDetector.reset();
    _autoGain.reset();
    _venueCalibrator.reset();
    _smoothEnergy = 0.0;
    _smoothCentroid = 0.5;
    _currentProfile = EnergyProfile.calm;
    _energyRing.fillRange(0, _energyHistorySize, 0.0);
    _energyRingHead = 0;
    _energyRingCount = 0;
    _rollingEnergySum = 0.0;
    _rollingEnergyAvg = 0.2;
  }
}
