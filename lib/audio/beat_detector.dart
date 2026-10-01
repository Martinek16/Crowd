import 'dart:math';
import 'dart:typed_data';

/// Detects musical tempo (BPM) and beat phase from audio onset/envelope data.
///
/// Uses Inter-Onset Interval (IOI) histogram for BPM detection, which is
/// 3-5x more stable than autocorrelation for TV speaker acoustic environments.
/// Tracks beat phase with prediction and self-correction.
///
/// Hot-path allocations eliminated:
///   - _onsetTimestamps: was `List<int>` + removeAt(0) → Int64List ring buffer
///   - _recentOnsets: was `List<double>` + removeAt(0) → Float64List ring buffer
class BeatDetector {
  // --- IOI Histogram BPM detection ---
  // O(1) ring buffer of recent onset timestamps (was List<int> + removeAt(0))
  static const int _maxOnsets = 24;
  final Int64List _onsetRing = Int64List(_maxOnsets);
  int _onsetRingHead = 0; // next write position
  int _onsetRingCount = 0;

  // IOI histogram: 5ms bins, range 250-2000ms (30-240 BPM)
  static const int _histMinMs = 250;
  static const int _histMaxMs = 2000;
  static const int _histBinMs = 5;
  static const int _histBins = (_histMaxMs - _histMinMs) ~/ _histBinMs;

  // BPM detection
  double _bpm = 0.0;
  double _bpmConfidence = 0.0;
  double _beatPhase = 0.0;
  bool _isBeat = false;

  // Beat tracking state
  double _lastBeatTime = 0.0; // ms
  double _beatInterval = 0.0; // ms between beats at current BPM
  double _adaptiveOnsetThreshold = 0.3;

  // Beat prediction & self-correction
  int _predictedBeatsWithoutOnset = 0;
  double _lastOnsetTime = 0.0;
  double _phaseError = 0.0;
  // After a BPM snap (tempo change), suppress the next predicted beat so
  // the phase grid can re-lock to an onset before firing again.
  bool _suppressNextBeat = false;

  // Consecutive confirmed beats at confidence ≥ 0.60.
  // Used by isRhythmLocked to require a sustained lock before effects fire.
  int _consecutiveLockedBeats = 0;

  // Configuration
  static const double _minBpm = 60.0;
  static const double _maxBpm = 200.0;
  static const double _bpmSmoothing = 0.80;
  static const double _thresholdSmoothing = 0.90;
  static const int _maxMissedBeats = 6;
  static const double _phaseSnapWindow = 0.15;
  static const double _phaseCorrectionStrength = 0.5;

  // Onset median tracking — O(1) ring (was List<double> + removeAt(0))
  static const int _medianWindowSize = 40;
  final Float64List _recentOnsetRing = Float64List(_medianWindowSize);
  int _recentOnsetHead = 0;
  int _recentOnsetCount = 0;
  // Scratch buffer reused for sorting (avoids allocation on every median computation)
  final Float64List _sortScratch = Float64List(_medianWindowSize);

  // Scratch buffers for IOI histogram — pre-allocated to avoid hot-path heap
  // allocation at ~40 Hz.  Both are fully overwritten before each use.
  final Float64List _histogram = Float64List(_histBins);
  final Float64List _smoothed = Float64List(_histBins);

  // Dynamic onset gap: base 40ms, adapts to beat interval
  double _minOnsetGapMs = 40.0;

  // ── Venue calibration inputs ──────────────────────────────────────────────
  // Set by AudioAnalyzer once VenueCalibrator finishes. Kept at safe defaults
  // until then so the detector works correctly before calibration completes.

  /// Multiplier on the adaptive onset threshold.
  /// Loud venues get > 1.0 (harder to trigger) to suppress crowd noise.
  /// Quiet venues get < 1.0 (easier to trigger) to catch soft transients.
  double _sensitivityMultiplier = 1.0;

  /// Exponential decay base for BPM confidence when beats are missed.
  /// Range 0.75–0.97. Lower = confidence falls faster.
  double _bpmDecayBase = 0.88;

  double get bpm => _bpm;
  double get bpmConfidence => _bpmConfidence;
  double get beatPhase => _beatPhase;
  bool get isBeat => _isBeat;

  /// Number of onset timestamps currently in the IOI buffer (max 24).
  int get onsetBufferCount => _onsetRingCount;

  /// True when rhythm is solidly locked.
  ///
  /// Three conditions must ALL hold:
  ///   1. BPM confidence ≥ 0.62 — histogram shows a clear dominant tempo.
  ///   2. ≥ 8 consecutive phase-predicted beats — the grid has been stable.
  ///   3. ≤ 2 predicted beats without an onset in a row — real audio is
  ///      confirming the predictions. This is the key guard: if the phase
  ///      grid fires "beat" but no actual drum hit confirms it, the system
  ///      is locked onto ghost beats (reverb tail, sustained chord, silence)
  ///      and must NOT trigger effect swaps.
  bool get isRhythmLocked =>
      _bpmConfidence >= 0.62 &&
      _consecutiveLockedBeats >= 8 &&
      _predictedBeatsWithoutOnset <= 2;

  /// Fires 25 ms before the next predicted beat when rhythm is locked.
  ///
  /// Effects should use this (instead of [isBeat]) to pre-trigger color
  /// changes so the visual update is on-screen exactly when the beat hits,
  /// compensating for Flutter render-pipeline latency (~16–33 ms).
  /// Falls silent during the first 5% of the beat cycle to avoid overlap
  /// with the previous beat's window.
  bool get isBeatImminent {
    if (!isRhythmLocked || _beatInterval <= 0) return false;
    final msToNextBeat = (1.0 - _beatPhase) * _beatInterval;
    // 40 ms window guarantees at least one frame fires even at 30 Hz (33 ms/frame).
    // Guard _beatPhase > 0.05 prevents re-firing immediately after the beat itself.
    return msToNextBeat < 40.0 && _beatPhase > 0.05;
  }

  /// Apply venue calibration: onset sensitivity multiplier (VenueCalibrator output).
  void setSensitivity(double multiplier) {
    _sensitivityMultiplier = multiplier.clamp(0.5, 2.0);
  }

  /// Apply venue calibration: BPM confidence decay base (VenueCalibrator output).
  void setBpmDecayBase(double base) {
    _bpmDecayBase = base.clamp(0.75, 0.97);
  }

  /// Process a new audio frame. Call at feature rate (30-60Hz).
  void process(double onset, double env, int timestampMs) {
    _updateAdaptiveThreshold(onset);

    // Dynamic onset gap: max(50ms, 0.45 × beat interval)
    // Wider window suppresses double-kick false onsets (e.g. kick+snare 60ms apart)
    _minOnsetGapMs = _beatInterval > 0
        ? max(50.0, _beatInterval * 0.45)
        : 50.0;

    // Detect onset event with dynamic reverb suppression
    final timeSinceLastOnset = timestampMs - _lastOnsetTime;
    // Loosen env gate: kick drums in a loud sustained mix can have
    // onset < 50% of envelope — dropping to 30% catches them.
    final isOnset = onset >= _adaptiveOnsetThreshold &&
        onset > env * 0.30 &&
        timeSinceLastOnset >= _minOnsetGapMs;

    if (isOnset) {
      _lastOnsetTime = timestampMs.toDouble();

      // Record onset timestamp into O(1) ring buffer
      _onsetRing[_onsetRingHead] = timestampMs;
      _onsetRingHead = (_onsetRingHead + 1) % _maxOnsets;
      if (_onsetRingCount < _maxOnsets) _onsetRingCount++;

      // Run BPM detection when we have enough onsets
      if (_onsetRingCount >= 4) {
        _detectBpmFromIOI();
      }
    }

    // Track beat phase with prediction
    _updateBeatPhase(timestampMs, isOnset);
  }

  /// Update adaptive onset threshold using running median.
  /// Uses O(1) ring buffer; scratch array reused for sort (no heap allocation).
  void _updateAdaptiveThreshold(double onset) {
    _recentOnsetRing[_recentOnsetHead] = onset;
    _recentOnsetHead = (_recentOnsetHead + 1) % _medianWindowSize;
    if (_recentOnsetCount < _medianWindowSize) _recentOnsetCount++;

    if (_recentOnsetCount >= 10) {
      // Copy ring contents into scratch buffer in chronological order for sort
      final oldest = (_recentOnsetHead - _recentOnsetCount + _medianWindowSize * 2) % _medianWindowSize;
      for (int k = 0; k < _recentOnsetCount; k++) {
        _sortScratch[k] = _recentOnsetRing[(oldest + k) % _medianWindowSize];
      }
      // Sort only the filled portion via a view that shares the same buffer (no allocation)
      Float64List.view(_sortScratch.buffer, 0, _recentOnsetCount).sort();
      final median = _sortScratch[_recentOnsetCount ~/ 2];
      // Scale by venue calibration: loud venues raise the bar to suppress noise.
      final rawThreshold = (median * 1.5 + 0.05).clamp(0.04, 0.6);
      final newThreshold = (rawThreshold * _sensitivityMultiplier).clamp(0.04, 0.75);
      _adaptiveOnsetThreshold = _adaptiveOnsetThreshold * _thresholdSmoothing +
          newThreshold * (1 - _thresholdSmoothing);
    }
  }

  /// IOI Histogram BPM detection.
  /// Much more stable than autocorrelation for TV speaker environments.
  void _detectBpmFromIOI() {
    if (_onsetRingCount < 4) return;

    // Build histogram of all inter-onset intervals (reuse pre-allocated buffer)
    _histogram.fillRange(0, _histBins, 0.0);
    final histogram = _histogram;

    // Iterate ring in chronological order (oldest → newest)
    final oldest = (_onsetRingHead - _onsetRingCount + _maxOnsets * 2) % _maxOnsets;
    for (int i = 0; i < _onsetRingCount; i++) {
      final ti = _onsetRing[(oldest + i) % _maxOnsets];
      for (int j = i + 1; j < _onsetRingCount; j++) {
        final interval = _onsetRing[(oldest + j) % _maxOnsets] - ti;
        if (interval < _histMinMs || interval > _histMaxMs) continue;

        final bin = (interval - _histMinMs) ~/ _histBinMs;
        if (bin >= 0 && bin < _histBins) {
          // Weight by recency: recent intervals count more
          final recencyWeight = (j + i) / (2.0 * _onsetRingCount);
          histogram[bin] += 0.5 + recencyWeight * 0.5;

          // Also vote for integer multiples/divisors (harmonic support)
          // Half interval (double BPM)
          final halfInterval = interval ~/ 2;
          if (halfInterval >= _histMinMs && halfInterval <= _histMaxMs) {
            final halfBin = (halfInterval - _histMinMs) ~/ _histBinMs;
            if (halfBin >= 0 && halfBin < _histBins) {
              histogram[halfBin] += 0.3 * (0.5 + recencyWeight * 0.5);
            }
          }

          // Double interval (half BPM)
          final doubleInterval = interval * 2;
          if (doubleInterval >= _histMinMs && doubleInterval <= _histMaxMs) {
            final doubleBin = (doubleInterval - _histMinMs) ~/ _histBinMs;
            if (doubleBin >= 0 && doubleBin < _histBins) {
              histogram[doubleBin] += 0.3 * (0.5 + recencyWeight * 0.5);
            }
          }
        }
      }
    }

    // Smooth histogram (3-bin moving average for bin noise; reuse pre-allocated buffer)
    _smoothed.fillRange(0, _histBins, 0.0);
    final smoothed = _smoothed;
    for (int i = 1; i < _histBins - 1; i++) {
      smoothed[i] = (histogram[i - 1] + histogram[i] * 2 + histogram[i + 1]) / 4.0;
    }
    smoothed[0] = histogram[0];
    smoothed[_histBins - 1] = histogram[_histBins - 1];

    // Apply a gentle prior for dance music BPM range (90–145 BPM = 414–667 ms).
    // Bins in this range get a 20% boost so ambiguous histograms prefer the
    // groove zone over harmonics at 60 BPM or 180 BPM.
    for (int i = 0; i < _histBins; i++) {
      final intervalMs = _histMinMs + i * _histBinMs + _histBinMs / 2;
      final bpmForBin = 60000.0 / intervalMs;
      if (bpmForBin >= 90.0 && bpmForBin <= 145.0) {
        smoothed[i] *= 1.20;
      }
    }

    // Find peak bin
    double bestScore = 0;
    int bestBin = 0;
    double totalScore = 0;
    for (int i = 0; i < _histBins; i++) {
      totalScore += smoothed[i];
      if (smoothed[i] > bestScore) {
        bestScore = smoothed[i];
        bestBin = i;
      }
    }

    if (bestScore <= 0) return;

    // Convert bin to BPM
    final intervalMs = _histMinMs + bestBin * _histBinMs + _histBinMs / 2;
    final detectedBpm = (60000.0 / intervalMs).clamp(_minBpm, _maxBpm);

    // Confidence: peak strength relative to total histogram energy
    final confidence = totalScore > 0
        ? (bestScore / (totalScore * 0.1 + bestScore * 0.5)).clamp(0.0, 1.0)
        : 0.0;

    // Only update BPM when confidence is reasonable
    if (confidence < 0.4) {
      // Low confidence — decay existing confidence
      _bpmConfidence *= 0.95;
      return;
    }

    // Smooth BPM update — adaptive: fast convergence when uncertain, stable when locked
    if (_bpm == 0) {
      _bpm = detectedBpm;
    } else {
      final ratio = detectedBpm / _bpm;
      if (ratio > 0.75 && ratio < 1.25) {
        // Adaptive smoothing: low confidence → learn fast; high confidence → hold steady
        final smooth = _bpmConfidence > 0.65 ? _bpmSmoothing : 0.45;
        _bpm = _bpm * smooth + detectedBpm * (1 - smooth);
      } else if (confidence > 0.5) {
        // Big tempo change with high confidence — snap
        _bpm = detectedBpm;
        _predictedBeatsWithoutOnset = 0;
        // Phase grid is now wrong — suppress next predicted beat until an
        // onset re-locks the phase, preventing a spurious color swap.
        _suppressNextBeat = true;
      }
    }

    _beatInterval = 60000.0 / _bpm;

    // Confidence with decay for unconfirmed predictions.
    // _bpmDecayBase is venue-calibrated: quiet venues decay slower (0.92),
    // loud venues decay faster (0.83) to flush bad locks quickly.
    final decayFactor = _predictedBeatsWithoutOnset > 2
        ? pow(_bpmDecayBase, _predictedBeatsWithoutOnset - 2).toDouble()
        : 1.0;
    _bpmConfidence = (confidence * decayFactor).clamp(0.0, 1.0);
  }

  /// Update beat phase tracking with prediction and self-correction.
  void _updateBeatPhase(int timestampMs, bool isOnset) {
    _isBeat = false;

    if (_beatInterval <= 0) {
      if (isOnset) {
        _isBeat = true;
        _beatPhase = 0.0;
        _lastBeatTime = timestampMs.toDouble();
      }
      return;
    }

    final elapsed = timestampMs - _lastBeatTime;
    _beatPhase = (elapsed / _beatInterval) % 1.0;

    // Beat prediction: fire beat when phase wraps around.
    // Gate on confidence — at loud events, low-confidence BPM should not
    // trigger beat flashes since the grid is likely drifted off the music.
    if (elapsed >= _beatInterval * 0.85 && _beatPhase < 0.15) {
      // Raise confidence gate to 0.60; skip if phase grid just snapped.
      // Higher gate (was 0.42) prevents spurious swaps on partial BPM locks —
      // at fast tempos histogram confidence hovers 0.42–0.58 without a true lock.
      _isBeat = _bpmConfidence > 0.60 && !_suppressNextBeat;
      if (_isBeat) {
        _consecutiveLockedBeats++;
        // If beats are predicted but never confirmed by real onsets, the grid
        // is drifting off the music.  Decay the consecutive counter so
        // isRhythmLocked loses its _predictedBeatsWithoutOnset ≤ 2 condition.
        // (No explicit action needed here — _predictedBeatsWithoutOnset handles it.)
      } else {
        _consecutiveLockedBeats = 0;
      }
      _suppressNextBeat = false; // consumed — re-enable after this beat
      _lastBeatTime += _beatInterval;
      final drift = timestampMs - _lastBeatTime;
      if (drift.abs() > _beatInterval * 0.3) {
        _lastBeatTime = timestampMs.toDouble();
      }
      _beatPhase = 0.0;
      _predictedBeatsWithoutOnset++;

      if (_predictedBeatsWithoutOnset >= _maxMissedBeats) {
        _bpmConfidence *= 0.5;
        // Also reset lock counter: too many unconfirmed beats = grid is wrong.
        _consecutiveLockedBeats = 0;
      }
    }

    // Phase correction from onset events
    if (isOnset) {
      final phaseToNext = 1.0 - _beatPhase;
      final phaseToPrev = _beatPhase;

      if (phaseToNext < _phaseSnapWindow) {
        _lastBeatTime = timestampMs.toDouble();
        _beatPhase = 0.0;
        _isBeat = true;
        _predictedBeatsWithoutOnset = 0;
        _phaseError = 0.0;
        _suppressNextBeat = false; // onset confirmed phase — re-enable prediction
      } else if (phaseToPrev < _phaseSnapWindow) {
        _isBeat = true;
        _predictedBeatsWithoutOnset = 0;
        final correction =
            phaseToPrev * _beatInterval * _phaseCorrectionStrength;
        _lastBeatTime += correction;
        _phaseError *= 0.5;
      } else {
        _phaseError += (phaseToPrev < 0.5 ? phaseToPrev : -phaseToNext) *
            _phaseCorrectionStrength *
            0.3;
        _phaseError = _phaseError.clamp(-0.15, 0.15);
      }
    }

    // Gentle drift correction
    if (_phaseError.abs() > 0.01) {
      _lastBeatTime += _phaseError * _beatInterval * 0.05;
      _phaseError *= 0.95;
    }
  }

  /// Reset all state.
  void reset() {
    _onsetRing.fillRange(0, _maxOnsets, 0);
    _onsetRingHead = 0;
    _onsetRingCount = 0;
    _recentOnsetRing.fillRange(0, _medianWindowSize, 0.0);
    _recentOnsetHead = 0;
    _recentOnsetCount = 0;
    _bpm = 0.0;
    _bpmConfidence = 0.0;
    _beatPhase = 0.0;
    _isBeat = false;
    _lastBeatTime = 0.0;
    _beatInterval = 0.0;
    _adaptiveOnsetThreshold = 0.3;
    _predictedBeatsWithoutOnset = 0;
    _lastOnsetTime = 0.0;
    _phaseError = 0.0;
    _suppressNextBeat = false;
    _consecutiveLockedBeats = 0;
    _minOnsetGapMs = 50.0;
    _sensitivityMultiplier = 1.0;
    _bpmDecayBase = 0.88;
  }
}
