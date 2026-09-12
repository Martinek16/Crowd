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
  bool _timeBased = false;
  double? _nextSampleMs;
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

  // ── Mid-session re-calibration from a true quiet window (vcal_recal_*) ────
  // Field reality: the app is usually started while music already plays, so
  // the startup scan captures music RMS → _calibrationReliable=false and the
  // analyzer runs the whole session on the 0.015 fallback + live minimum.
  // When a genuine quiet window (band break, DJ pause) of at least
  // [_recalMinSilenceMs] appears, re-sample the ambient floor from it and
  // step [_recalFloor] toward the measured value — at most
  // [_recalMaxStep] per completed window, so the gate can never lurch.
  //
  // Deliberately does NOT touch [_settings] or [_calibrationReliable]: the
  // pre-existing 60 s drift re-calibration stays inert exactly as today, and
  // the analyzer reads [recalNoiseFloor] only on its unreliable-fallback
  // path. Flag off ⇒ [recalNoiseFloor] stays null ⇒ bit-exact legacy.
  //
  // A window qualifies below an absolute 0.02 rms — the same order as the
  // SilenceDetector overlay threshold and the defaults floor. Venues whose
  // ambient (crowd) stays above it simply never re-calibrate: conservative.
  bool _recalEnabled = false;          // vcal_recal_enabled
  double _recalMinSilenceMs = 2000.0;  // vcal_recal_min_silence_ms
  double _recalMaxStep = 0.005;        // vcal_recal_max_step (rms units)
  static const double _recalQuietRms = 0.02;
  static const double _recalSeedFloor = 0.015; // the fallback the session ran on
  static const int _recalRingSize = 128;
  static const int _recalMinSamples = 20;
  final Float64List _recalRing = Float64List(_recalRingSize);
  int _recalCount = 0;
  double _quietSinceMs = -1.0;
  double? _recalFloor;

  /// Noise floor re-sampled from a mid-session quiet window. Null until the
  /// first window completes (or while vcal_recal_enabled is off). Consumed by
  /// AudioAnalyzer only when the startup calibration was unreliable.
  double? get recalNoiseFloor => _recalFloor;

  /// Apply vcal_* remote config keys (clamped).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _timeBased = (cfg['aa_time_based'] as num? ?? 0) >= 0.5;
    final en = (cfg['vcal_recal_enabled'] as num?)?.toDouble();
    if (en != null) _recalEnabled = en >= 0.5;
    _recalMinSilenceMs =
        ((cfg['vcal_recal_min_silence_ms'] as num?)?.toDouble() ??
                _recalMinSilenceMs)
            .clamp(500.0, 10000.0);
    _recalMaxStep =
        ((cfg['vcal_recal_max_step'] as num?)?.toDouble() ?? _recalMaxStep)
            .clamp(0.0005, 0.02);
  }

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
  ///
  /// [nowMs] (frame timestamp) enables the mid-session quiet-window
  /// re-calibration; when omitted that path is inert (legacy callers).
  bool process(double rms, {double? nowMs}) {
    if (_timeBased && nowMs != null) {
      _nextSampleMs ??= nowMs;
      if (nowMs < _nextSampleMs!) return false;
      _nextSampleMs = _nextSampleMs! + 1000 / 30;
      if (_nextSampleMs! < nowMs - 100) _nextSampleMs = nowMs + 1000 / 30;
    }
    if (_recalEnabled && _calibrated && !_calibrationReliable && nowMs != null) {
      _recalStep(rms, nowMs);
    }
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

  /// One quiet-window re-calibration step. Tracks a continuous sub-0.02-rms
  /// stretch; once it lasts [_recalMinSilenceMs] with enough samples, steps
  /// [_recalFloor] toward p80·1.25 of the window (max [_recalMaxStep] per
  /// window), then re-arms so a longer break keeps converging.
  void _recalStep(double rms, double nowMs) {
    if (rms >= _recalQuietRms) {
      _quietSinceMs = -1.0;
      _recalCount = 0;
      return;
    }
    if (_quietSinceMs < 0) _quietSinceMs = nowMs;
    if (_recalCount < _recalRingSize) {
      _recalRing[_recalCount++] = rms;
    }
    if (nowMs - _quietSinceMs < _recalMinSilenceMs ||
        _recalCount < _recalMinSamples) {
      return;
    }
    // In-place insertion sort of the filled portion — the ring is discarded
    // right after, and this runs at most once per completed window.
    for (var i = 1; i < _recalCount; i++) {
      final key = _recalRing[i];
      var j = i - 1;
      while (j >= 0 && _recalRing[j] > key) {
        _recalRing[j + 1] = _recalRing[j];
        j--;
      }
      _recalRing[j + 1] = key;
    }
    final p80 = _recalRing[((_recalCount * 0.80).toInt()).clamp(0, _recalCount - 1)];
    final target = (p80 * 1.25).clamp(0.005, 0.15);
    // Seed from the fallback the unreliable session has been running on, so
    // the effective gate floor is continuous when the first window lands.
    final current = _recalFloor ?? _recalSeedFloor;
    _recalFloor =
        current + (target - current).clamp(-_recalMaxStep, _recalMaxStep);
    // Re-arm within the same break: another full window refines further.
    _quietSinceMs = nowMs;
    _recalCount = 0;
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
    _nextSampleMs = null;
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
    _recalRing.fillRange(0, _recalRingSize, 0.0);
    _recalCount = 0;
    _quietSinceMs = -1.0;
    _recalFloor = null;
  }
}
