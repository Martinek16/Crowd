import 'dart:typed_data';

/// Venue loudness profile detected by [VenueCalibrator].
enum VenueProfile {
  /// Quiet environment — small room, quiet bar. Ambient RMS < 0.015.
  quiet,

  /// Moderate environment — regular bar, medium venue. Ambient RMS 0.015–0.06.
  moderate,

  /// Loud environment — concert, nightclub. Ambient RMS > 0.06.
  loud,
}

/// Calibrated settings applied to audio analysis after [VenueCalibrator] finishes.
///
/// Returned by [VenueCalibrator.settings] and consumed by [AudioAnalyzer]
/// to configure [AutoGain] and [BeatDetector] for the detected venue.
class CalibrationSettings {
  /// AutoGain target RMS (0.0–1.0).
  final double gainTarget;

  /// Multiplier applied to the adaptive onset threshold.
  /// > 1.0 = less sensitive (fewer false positives in noisy venues).
  /// < 1.0 = more sensitive (catches quieter onsets in quiet venues).
  final double onsetSensitivityMultiplier;

  /// Base for BPM confidence exponential decay.
  /// Lower = confidence drops faster; higher = confidence held longer.
  final double bpmDecayBase;

  /// Estimated ambient noise floor (RMS). Used to gate onset below noise.
  final double noiseFloor;

  const CalibrationSettings({
    required this.gainTarget,
    required this.onsetSensitivityMultiplier,
    required this.bpmDecayBase,
    required this.noiseFloor,
  });

  /// Conservative defaults used before calibration completes.
  static const CalibrationSettings defaults = CalibrationSettings(
    gainTarget: 0.25,
    onsetSensitivityMultiplier: 1.0,
    bpmDecayBase: 0.88,
    noiseFloor: 0.02,
  );
}

/// Automatically calibrates audio analysis parameters for the venue.
///
/// Samples ambient RMS for the first ~5 seconds of audio capture (150 frames
/// at 30 Hz) and classifies the environment into [VenueProfile.quiet],
/// [VenueProfile.moderate], or [VenueProfile.loud].
///
/// After [isCalibrated] becomes true, [settings] contains recommended
/// values that [AudioAnalyzer] applies to [AutoGain] and [BeatDetector].
///
/// **Zero user interaction required.** The host simply starts the event and
/// calibration runs silently in the background during the warmup phase.
class VenueCalibrator {
  // Collect for ~5 seconds at 30 Hz = 150 frames.
  static const int _collectFrames = 150;

  // Store one sample every 2 frames → max 75 samples.
  static const int _maxSamples = 75;

  final Float64List _samples = Float64List(_maxSamples);
  int _frameCount = 0;
  int _samplesFilled = 0;

  bool _calibrated = false;
  VenueProfile _venueProfile = VenueProfile.moderate;
  CalibrationSettings _settings = CalibrationSettings.defaults;

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Calibration progress from 0.0 (just started) to 1.0 (complete).
  double get calibrationProgress =>
      (_frameCount / _collectFrames).clamp(0.0, 1.0);

  /// True once calibration has finished and [settings] are ready.
  bool get isCalibrated => _calibrated;

  /// Detected venue loudness profile. Available after [isCalibrated].
  VenueProfile get venueProfile => _venueProfile;

  /// Calibration-derived settings. Defaults until [isCalibrated] is true.
  CalibrationSettings get settings => _settings;

  // ── Core processing ────────────────────────────────────────────────────────

  /// Feed one RMS frame. Call once per audio frame.
  ///
  /// Returns `true` the single frame when calibration just completed —
  /// the caller should apply [settings] to downstream components.
  bool process(double rms) {
    if (_calibrated) return false;

    _frameCount++;

    // Sub-sample: one point every 2 frames spreads coverage over 5 s.
    if (_frameCount % 2 == 0 && _samplesFilled < _maxSamples) {
      _samples[_samplesFilled] = rms;
      _samplesFilled++;
    }

    if (_frameCount >= _collectFrames) {
      _runCalibration();
      return true;
    }
    return false;
  }

  // ── Internal calibration ───────────────────────────────────────────────────

  void _runCalibration() {
    _calibrated = true;

    if (_samplesFilled < 10) {
      // Too few samples — keep defaults, mark calibrated anyway.
      return;
    }

    // Sort only the filled portion — O(n log n) once, not a hot path.
    final filled = Float64List.fromList(_samples.sublist(0, _samplesFilled));
    filled.sort();

    final p50 = filled[_samplesFilled ~/ 2];
    final p80Idx = (_samplesFilled * 0.80).toInt().clamp(0, _samplesFilled - 1);
    final p80 = filled[p80Idx];

    // Noise floor = 80th percentile × 1.25 headroom.
    // Gives ~6 dB margin above typical ambient peaks.
    final noiseFloor = (p80 * 1.25).clamp(0.005, 0.15);

    if (p50 < 0.015) {
      // ── Quiet venue ──────────────────────────────────────────────────────
      // Small room, quiet bar, or recording-studio-like environment.
      // Lower gain target so soft signals don't blow up the visualizer.
      // More sensitive onset threshold — don't miss subtle transients.
      // Slower BPM decay — keep the lock alive; onsets are rare.
      _venueProfile = VenueProfile.quiet;
      _settings = CalibrationSettings(
        gainTarget: 0.20,
        onsetSensitivityMultiplier: 0.80,
        bpmDecayBase: 0.92,
        noiseFloor: noiseFloor,
      );
    } else if (p50 < 0.06) {
      // ── Moderate venue ───────────────────────────────────────────────────
      // Typical bar, medium-size venue, outdoor stage at moderate level.
      // Balanced defaults work well here.
      _venueProfile = VenueProfile.moderate;
      _settings = CalibrationSettings(
        gainTarget: 0.25,
        onsetSensitivityMultiplier: 1.00,
        bpmDecayBase: 0.88,
        noiseFloor: noiseFloor,
      );
    } else {
      // ── Loud venue ───────────────────────────────────────────────────────
      // Nightclub, concert, rave. Sustained crowd noise + heavy compression.
      // Higher gain target — needs more headroom before clipping.
      // Less sensitive onset — suppress false positives from crowd chatter.
      // Faster BPM decay — flush incorrect locks quickly when noise corrupts.
      _venueProfile = VenueProfile.loud;
      _settings = CalibrationSettings(
        gainTarget: 0.30,
        onsetSensitivityMultiplier: 1.25,
        bpmDecayBase: 0.83,
        noiseFloor: noiseFloor,
      );
    }
  }

  /// Reset calibration state (call when a new session starts).
  void reset() {
    _samples.fillRange(0, _maxSamples, 0.0);
    _frameCount = 0;
    _samplesFilled = 0;
    _calibrated = false;
    _venueProfile = VenueProfile.moderate;
    _settings = CalibrationSettings.defaults;
  }
}
