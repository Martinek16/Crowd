import 'dart:typed_data';

/// Result from a single [PulseDetector.detect] call.
class PulseResult {
  final bool isPulse;

  /// Weighted confidence 0–1.
  final double confidence;

  /// Raw energy delta (low-band-weighted): current − short moving average.
  final double energyDelta;

  /// Median inter-pulse interval in ms. Defaults to 500ms until ≥2 pulses seen.
  final double medianIntervalMs;

  const PulseResult({
    required this.isPulse,
    required this.confidence,
    required this.energyDelta,
    required this.medianIntervalMs,
  });
}

/// Detects dominant rhythmic pulses from live audio.
///
/// Three-layer filtering ensures only "the real beat" triggers:
///
/// **Layer 1 — Band-weighted energy delta**
///   Uses low-frequency energy (kick/bass bands) instead of flat RMS.
///   Hi-hats and cymbals barely register; kick drums dominate.
///
/// **Layer 2 — Dominant interval filter (self-learning)**
///   Maintains a lightweight histogram of recent pulse intervals.
///   Finds the most common spacing ("dominant interval").
///   Rejects pulses whose spacing doesn't match ±25% of the dominant.
///
/// **Layer 3 — Tempo-phase gate**
///   When BPM is established externally (PLL / resonant filter bank),
///   pulses far from beat phase 0 (the downbeat) need 2× the energy
///   to pass. Off-beat hi-hats and ghost notes are suppressed.
///
/// All ring buffers are O(1) circular arrays — no allocations per frame.
class PulseDetector {
  static const int _ringSize = 12; // ~0.4s at 30 Hz (matches original allocation)

  // ── Low-band energy short-window baseline ──────────────────────────────
  final Float64List _eRing = Float64List(_ringSize);
  int _eHead = 0;
  int _eCount = 0;
  double _eSum = 0.0;

  // ── Positive-delta history (threshold baseline) ────────────────────────
  final Float64List _deltaRing = Float64List(_ringSize);
  int _deltaHead = 0;
  int _deltaCount = 0;
  double _deltaSum = 0.0;

  // ── Spectral flux history (flux threshold baseline) ────────────────────
  final Float64List _fluxRing = Float64List(_ringSize);
  int _fluxHead = 0;
  int _fluxCount = 0;
  double _fluxSum = 0.0;

  // ── Pulse timestamp ring (last 10 confirmed pulses) ────────────────────
  static const int _maxPulses = 10;
  final List<int> _pulseTimes = List.filled(_maxPulses, 0);
  int _pulseHead = 0;
  int _pulseCount = 0;

  // ── Interval histogram for dominant interval detection ─────────────────
  // 20 bins covering 150–1200ms (50–400 BPM range), bin width = ~53ms.
  // Updated on every confirmed pulse; decays slowly so old songs fade out.
  static const int _histBins = 20;
  static const double _histMinMs = 150.0;
  static const double _histMaxMs = 1200.0;
  static const double _histBinWidth =
      (_histMaxMs - _histMinMs) / _histBins;
  final Float64List _intervalHist = Float64List(_histBins);
  double _dominantIntervalMs = 0.0; // 0 = not yet established

  // ── Anti-spam ─────────────────────────────────────────────────────────
  int _lastPulseMs = 0;

  // ── Adaptive threshold factor (1.3–2.0) ───────────────────────────────
  double _factor = 1.5;

  // ── Public API ────────────────────────────────────────────────────────

  /// Detect a pulse from audio features.
  ///
  /// [lowBandEnergy] — kick/bass-weighted energy (0–1), computed as:
  ///   `bands[0]*0.50 + bands[1]*0.30 + bands[2]*0.20`
  ///   This makes kick drums ~5× more influential than hi-hats.
  ///
  /// [spectralFlux] — half-wave rectified spectral change (0–1) from native FFT.
  ///
  /// [nowMs] — wall-clock timestamp in milliseconds.
  ///
  /// [beatPhase] — PLL beat phase (0–1), 0.0 = on the beat. Pass 0 if unknown.
  ///
  /// [bpmConfidence] — how confident the BPM detection is (0–1). Pass 0 if unknown.
  PulseResult detect(
    double lowBandEnergy,
    double spectralFlux,
    int nowMs, {
    double beatPhase = 0.0,
    double bpmConfidence = 0.0,
  }) {
    // ── Layer 1: Band-weighted energy delta ──────────────────────────────
    final eAvg = _eCount > 0 ? _eSum / _eCount : lowBandEnergy;
    final energyDelta = lowBandEnergy - eAvg;

    // Update ring AFTER computing delta (delta compares current vs history).
    if (_eCount < _ringSize) {
      _eSum += lowBandEnergy;
      _eCount++;
    } else {
      _eSum += lowBandEnergy - _eRing[_eHead];
    }
    _eRing[_eHead] = lowBandEnergy;
    _eHead = (_eHead + 1) % _ringSize;

    // Dynamic threshold from recent positive deltas
    final posDelta = energyDelta > 0 ? energyDelta : 0.0;
    if (_deltaCount < _ringSize) {
      _deltaSum += posDelta;
      _deltaCount++;
    } else {
      _deltaSum += posDelta - _deltaRing[_deltaHead];
    }
    _deltaRing[_deltaHead] = posDelta;
    _deltaHead = (_deltaHead + 1) % _ringSize;

    final deltaAvg = _deltaCount > 0 ? _deltaSum / _deltaCount : 0.01;

    // Adapt factor toward 2.0 in chaotic audio, 1.3 in steady audio.
    if (deltaAvg > 0.001) {
      final ratio = posDelta / deltaAvg;
      final target = ratio > 2.5 ? 2.0 : (ratio < 0.3 ? 1.3 : 1.5);
      _factor += (target - _factor) * 0.05;
    }
    final dynamicThreshold = deltaAvg * _factor;

    // Flux threshold
    if (_fluxCount < _ringSize) {
      _fluxSum += spectralFlux;
      _fluxCount++;
    } else {
      _fluxSum += spectralFlux - _fluxRing[_fluxHead];
    }
    _fluxRing[_fluxHead] = spectralFlux;
    _fluxHead = (_fluxHead + 1) % _ringSize;

    final fluxAvg = _fluxCount > 0 ? _fluxSum / _fluxCount : 0.01;
    final fluxThreshold = fluxAvg * 1.25;

    // Energy + flux gates
    final energyOk = energyDelta > dynamicThreshold;
    final strongEnergy = energyDelta > dynamicThreshold * 1.9;
    final fluxOk = spectralFlux > fluxThreshold;
    final fluxRelaxed = spectralFlux > fluxThreshold * 0.55;
    bool candidate = (energyOk && fluxOk) || (strongEnergy && fluxRelaxed);

    // ── Layer 2: Dominant interval filter ────────────────────────────────
    // Only activate after enough pulses to build a reliable histogram.
    // Before that, accept everything (Layer 1 energy gate is sufficient).
    if (candidate &&
        _dominantIntervalMs > 0 &&
        _lastPulseMs > 0 &&
        _pulseCount >= 4) {
      final gap = (nowMs - _lastPulseMs).toDouble();
      if (!_matchesDominantInterval(gap)) {
        if (energyDelta < dynamicThreshold * 1.8) {
          candidate = false;
        }
      }
    }

    // ── Layer 3: Tempo-phase gate ─────────────────────────────────────────
    // Off-beat instruments (snares slightly late, ghost kicks before the beat)
    // need significantly more energy to pass as confidence grows.
    // At conf > 0.65: penalty up to 4.25× → effectively blocks off-beat noise.
    // At conf > 0.45: penalty up to 2.25× → soft gate for medium confidence.
    // On-beat zone (dist < 0.20): always passes without penalty.
    if (candidate && bpmConfidence > 0.45) {
      final distFromBeat = _phaseDistance(beatPhase);
      if (distFromBeat > 0.20) {
        final penaltyStrength = bpmConfidence > 0.65 ? 6.5 : 3.5;
        final phaseMultiplier = 1.0 + (distFromBeat - 0.20) * penaltyStrength;
        if (energyDelta < dynamicThreshold * phaseMultiplier) {
          candidate = false;
        }
      }
    }

    // ── Anti-spam ────────────────────────────────────────────────────────
    final minInterval = _computeMinInterval();
    final strongBypass =
        energyDelta > dynamicThreshold * 2.0 && fluxRelaxed;
    if (candidate &&
        !strongBypass &&
        _lastPulseMs > 0 &&
        (nowMs - _lastPulseMs) < minInterval) {
      candidate = false;
    }

    // ── Confidence score ────────────────────────────────────────────────
    final normDelta = dynamicThreshold > 0.0001
        ? (energyDelta / dynamicThreshold).clamp(0.0, 2.0)
        : 0.0;
    final normFlux = fluxThreshold > 0.0001
        ? (spectralFlux / fluxThreshold).clamp(0.0, 2.0)
        : 0.0;
    final rhythmScore = _computeRhythmScore(nowMs);

    // Weights: delta(35%) + flux(25%) + rhythm(40%).
    // Rhythm score is now the heaviest component — periodic events win.
    final confidence =
        ((normDelta * 0.35 + normFlux * 0.25) / 2.0 + rhythmScore * 0.40)
            .clamp(0.0, 1.0);

    // ── Commit confirmed pulse + update interval histogram ──────────────
    if (candidate) {
      if (_lastPulseMs > 0) {
        final gap = (nowMs - _lastPulseMs).toDouble();
        _addToIntervalHistogram(gap);
        _updateDominantInterval();
      }
      _lastPulseMs = nowMs;
      _pulseTimes[_pulseHead] = nowMs;
      _pulseHead = (_pulseHead + 1) % _maxPulses;
      if (_pulseCount < _maxPulses) _pulseCount++;
    }

    // Decay histogram slowly (old song fades out over ~3–4 seconds).
    _decayHistogram();

    return PulseResult(
      isPulse: candidate,
      confidence: confidence,
      energyDelta: energyDelta,
      medianIntervalMs: _dominantIntervalMs > 0
          ? _dominantIntervalMs
          : _medianInterval(),
    );
  }

  /// Reset all state (call when audio session restarts).
  void reset() {
    _eRing.fillRange(0, _ringSize, 0.0);
    _eHead = 0;
    _eCount = 0;
    _eSum = 0.0;

    _deltaRing.fillRange(0, _ringSize, 0.0);
    _deltaHead = 0;
    _deltaCount = 0;
    _deltaSum = 0.0;

    _fluxRing.fillRange(0, _ringSize, 0.0);
    _fluxHead = 0;
    _fluxCount = 0;
    _fluxSum = 0.0;

    for (int i = 0; i < _maxPulses; i++) {
      _pulseTimes[i] = 0;
    }
    _pulseHead = 0;
    _pulseCount = 0;
    _lastPulseMs = 0;
    _factor = 1.5;

    _intervalHist.fillRange(0, _histBins, 0.0);
    _dominantIntervalMs = 0.0;
  }

  // ── Dominant interval histogram ──────────────────────────────────────

  void _addToIntervalHistogram(double gapMs) {
    if (gapMs < _histMinMs || gapMs > _histMaxMs) return;
    final bin = ((gapMs - _histMinMs) / _histBinWidth).floor().clamp(0, _histBins - 1);
    _intervalHist[bin] += 1.0;

    // Also vote for double (half-time) and half (double-time).
    final doubleGap = gapMs * 2;
    if (doubleGap >= _histMinMs && doubleGap <= _histMaxMs) {
      final db = ((doubleGap - _histMinMs) / _histBinWidth).floor().clamp(0, _histBins - 1);
      _intervalHist[db] += 0.3;
    }
    final halfGap = gapMs / 2;
    if (halfGap >= _histMinMs && halfGap <= _histMaxMs) {
      final hb = ((halfGap - _histMinMs) / _histBinWidth).floor().clamp(0, _histBins - 1);
      _intervalHist[hb] += 0.3;
    }
  }

  void _updateDominantInterval() {
    double bestScore = 0;
    int bestBin = -1;
    for (int i = 0; i < _histBins; i++) {
      if (_intervalHist[i] > bestScore) {
        bestScore = _intervalHist[i];
        bestBin = i;
      }
    }
    // Need at least ~2 accumulated votes to trust the histogram.
    if (bestScore >= 1.8 && bestBin >= 0) {
      final centerMs = _histMinMs + (bestBin + 0.5) * _histBinWidth;
      // Smooth: don't jump instantly.
      if (_dominantIntervalMs > 0) {
        _dominantIntervalMs =
            _dominantIntervalMs * 0.6 + centerMs * 0.4;
      } else {
        _dominantIntervalMs = centerMs;
      }
    }
  }

  void _decayHistogram() {
    // ~0.998 per frame at 30 Hz → half-life ≈ 11 seconds.
    for (int i = 0; i < _histBins; i++) {
      _intervalHist[i] *= 0.998;
    }
  }

  /// Does [gap] match the dominant interval (±30%) or its 2×/0.5× multiples?
  bool _matchesDominantInterval(double gap) {
    final d = _dominantIntervalMs;
    if (d <= 0) return true;

    const tolerance = 0.30;
    if ((gap - d).abs() / d < tolerance) return true;
    if ((gap - d * 2).abs() / (d * 2) < tolerance) return true;
    if ((gap - d * 0.5).abs() / (d * 0.5) < tolerance) return true;
    // 3× match (triple-time, e.g. after a brief breakdown)
    if ((gap - d * 3).abs() / (d * 3) < 0.20) return true;

    return false;
  }

  // ── Phase helpers ────────────────────────────────────────────────────

  /// Distance from beat phase 0 (the downbeat). Returns 0.0–0.5.
  double _phaseDistance(double phase) {
    final p = phase % 1.0;
    return p < 0.5 ? p : 1.0 - p;
  }

  // ── Timing helpers ───────────────────────────────────────────────────

  int _computeMinInterval() {
    final dominant = _dominantIntervalMs;
    if (dominant > 0) {
      return (dominant * 0.45).round().clamp(100, 300);
    }
    final median = _medianInterval();
    if (median <= 0) return 180;
    return (median * 0.45).round().clamp(80, 280);
  }

  /// Rhythm score: how well recent pulse intervals match the dominant interval.
  /// Returns 0–1 where 1.0 = all recent intervals match the dominant pattern.
  double _computeRhythmScore(int nowMs) {
    if (_pulseCount < 3 || _dominantIntervalMs <= 0) return 0.0;

    final intervals = _computeIntervals();
    if (intervals.isEmpty) return 0.0;

    int matching = 0;
    for (final gap in intervals) {
      if (_matchesDominantInterval(gap)) matching++;
    }
    return (matching / intervals.length).clamp(0.0, 1.0);
  }

  List<double> _computeIntervals() {
    if (_pulseCount < 2) return [];
    final count = _pulseCount;
    final start = (_pulseHead - count + _maxPulses) % _maxPulses;
    final times = <int>[];
    for (int i = 0; i < count; i++) {
      times.add(_pulseTimes[(start + i) % _maxPulses]);
    }
    final gaps = <double>[];
    for (int i = 1; i < times.length; i++) {
      final gap = (times[i] - times[i - 1]).toDouble();
      if (gap > 0) gaps.add(gap);
    }
    return gaps;
  }

  double _medianInterval() {
    final intervals = _computeIntervals();
    if (intervals.isEmpty) return 500.0;
    final sorted = List<double>.from(intervals)..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) / 2.0;
  }
}
