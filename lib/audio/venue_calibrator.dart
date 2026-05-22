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
    bpmDecayBase: 0.92,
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
/// **Periodic re-calibration**: continues sampling after initial calibration
/// and re-evaluates every ~60 seconds. If the ambient level drifts by more
/// than 2× (e.g. opening act → main act loudness jump), settings update
/// automatically to maintain correct onset sensitivity and noise gating.
///
/// **Zero user interaction required.** The host simply starts the event and
/// calibration runs silently in the background during the warmup phase.
class VenueCalibrator {
  // Collect for ~5 seconds at 30 Hz = 150 frames.
  static const int _collectFrames = 150;

  // Store one sample every 2 frames → max 75 samples.
  static const int _maxSamples = 75;

  // Re-calibration constants.
  // Check every ~60s at 30 Hz (1800 frames); trigger if ambient shifts >2×.
  static const int _recalibEveryFrames = 1800;
  static const double _driftRatio = 2.0;

  final Float64List _samples = Float64List(_maxSamples);
  int _frameCount = 0;
  int _samplesFilled = 0;

  // Rolling window: collects post-calibration ambient samples for drift check.
  final Float64List _ambientRing = Float64List(_maxSamples);
  int _ambientHead = 0;
  int _ambientFilled = 0;
  int _ambientFrameCount = 0;

  bool _calibrated = false;
  VenueProfile _venueProfile = VenueProfile.moderate;
  CalibrationSettings _settings = CalibrationSettings.defaults;

  // True when the calibration window likely captured music rather than ambient.
  // Happens when RMS is already high (>0.05) during the first few frames.
  // Callers can use this to warn the user or skip calibration-dependent logic.
  bool _calibrationReliable = true;
  static const double _musicStartRmsThresh = 0.05;
  static const int _musicCheckFrames = 10; // check first 10 frames (~333ms)

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Calibration progress from 0.0 (just started) to 1.0 (complete).
  double get calibrationProgress =>
      (_frameCount / _collectFrames).clamp(0.0, 1.0);

  /// True once calibration has finished and [settings] are ready.
  bool get isCalibrated => _calibrated;

  /// True when the calibration window captured actual ambient noise.
  /// False if music was already playing when calibration started —
  /// in that case [settings] are based on music RMS, not ambient RMS,
  /// and venue profile classification may be inaccurate.
  bool get isCalibrationReliable => _calibrationReliable;

  /// Detected venue loudness profile. Available after [isCalibrated].
  VenueProfile get venueProfile => _venueProfile;

  /// Calibration-derived settings. Defaults until [isCalibrated] is true.
  CalibrationSettings get settings => _settings;

  // ── Core processing ────────────────────────────────────────────────────────

  /// Feed one RMS frame. Call once per audio frame.
  ///
  /// Returns `true` when calibration settings have changed — either the
  /// initial calibration just completed, or a periodic re-calibration
  /// detected significant ambient drift and updated [settings].
  /// The caller should re-apply [settings] to downstream components.
  bool process(double rms) {
    if (!_calibrated) {
      // ── Initial calibration phase ──────────────────────────────────────
      _frameCount++;

      // Check whether music is already playing during the first few frames.
      // If RMS is above the music threshold early on, mark calibration as
      // unreliable — the window captured music, not ambient silence.
      if (_frameCount <= _musicCheckFrames && rms > _musicStartRmsThresh) {
        _calibrationReliable = false;
      }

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

    // ── Post-calibration: rolling ambient monitor ──────────────────────
    // Collect into a sliding window (same 75-sample / 5s structure).
    // Every ~60s, check whether ambient level has drifted significantly.
    _ambientFrameCount++;
    if (_ambientFrameCount % 2 == 0) {
      _ambientRing[_ambientHead] = rms;
      _ambientHead = (_ambientHead + 1) % _maxSamples;
      if (_ambientFilled < _maxSamples) _ambientFilled++;
    }

    if (_ambientFrameCount >= _recalibEveryFrames &&
        _ambientFilled >= _maxSamples) {
      _ambientFrameCount = 0;
      return _tryRecalibrate();
    }
    return false;
  }

  /// Compare the rolling ambient window against current calibration.
  /// If the ambient RMS p50 has drifted by more than [_driftRatio], re-run
  /// calibration using the current window and update [settings].
  bool _tryRecalibrate() {
    // Sort a copy of the rolling buffer to compute the median (p50).
    final snapshot = Float64List.fromList(_ambientRing);
    snapshot.sort();
    final newP50 = snapshot[_ambientFilled ~/ 2];

    // Compare against the noise floor recorded at the last calibration.
    // noiseFloor = p80 × 1.25, so recover approximate p80 and then p50.
    // For the drift check a rough comparison against noiseFloor is enough.
    final currentFloor = _settings.noiseFloor;
    // newP50 vs. currentFloor / 1.25 (undo headroom factor) ≈ old p80 / 1.25
    final refLevel = currentFloor / 1.25;
    final ratio =
        newP50 / (refLevel + 0.001); // +epsilon avoids divide-by-zero

    if (ratio > _driftRatio || ratio < 1.0 / _driftRatio) {
      // Significant drift — re-calibrate using the current ambient window.
      // Reuse _samples buffer (already sorted snapshot fits directly).
      _samplesFilled = _ambientFilled;
      for (int i = 0; i < _ambientFilled; i++) {
        _samples[i] = snapshot[i]; // snapshot is already sorted
      }
      _calibrated = false;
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
      // Raised 0.88→0.92: session data showed avg_conf=0.301 in locked state
      // (below 0.42 prediction threshold) even at moderate loudness — slower
      // decay keeps confidence alive through brief DJ mix transitions.
      _venueProfile = VenueProfile.moderate;
      _settings = CalibrationSettings(
        gainTarget: 0.25,
        onsetSensitivityMultiplier: 1.00,
        bpmDecayBase: 0.92,
        noiseFloor: noiseFloor,
      );
    } else {
      // ── Loud venue ───────────────────────────────────────────────────────
      // Nightclub, concert, rave. Sustained crowd noise + heavy compression.
      // Higher gain target — needs more headroom before clipping.
      // Less sensitive onset — suppress false positives from crowd chatter.
      // Raised 0.83→0.88: at 0.83 avg_conf=0.285 in locked (loud session data),
      // causing predictions to be skipped entirely. 0.88 still flushes bad locks
      // faster than moderate/quiet while keeping confidence above 0.42 threshold.
      _venueProfile = VenueProfile.loud;
      _settings = CalibrationSettings(
        gainTarget: 0.30,
        onsetSensitivityMultiplier: 1.25,
        bpmDecayBase: 0.88,
        noiseFloor: noiseFloor,
      );
    }

    // When music was already playing during the calibration window, the
    // computed profile and sensitivity are derived from music RMS rather than
    // ambient noise — the data is wrong. Fall back to neutral defaults so
    // BeatDetector is not permanently crippled by an inflated sensitivity
    // multiplier. _venueProfile is kept for informational logging only.
    if (!_calibrationReliable) {
      _settings = CalibrationSettings.defaults;
    }
  }

  /// Reset calibration state (call when a new session starts).
  void reset() {
    _samples.fillRange(0, _maxSamples, 0.0);
    _frameCount = 0;
    _samplesFilled = 0;
    _ambientRing.fillRange(0, _maxSamples, 0.0);
    _ambientHead = 0;
    _ambientFilled = 0;
    _ambientFrameCount = 0;
    _calibrated = false;
    _calibrationReliable = true;
    _venueProfile = VenueProfile.moderate;
    _settings = CalibrationSettings.defaults;
  }
}
