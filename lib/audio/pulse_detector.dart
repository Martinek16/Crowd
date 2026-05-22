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
  static const int _ringSize = 20; // ~0.67s at 30 Hz — better dominant-interval stability for songs < 100 BPM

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
  final Int64List _pulseTimes = Int64List(_maxPulses);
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

  // ── Adaptive threshold factor (bounded by _factorMin/_factorMax) ─────
  double _factor = 1.5;
  double _factorMin = 1.3;
  double _factorMax = 2.0;

  // ── Tunable thresholds (remotely configurable via dsp_version_config) ─
  double _fluxThreshMult    = 1.25;
  double _strongBypassMult  = 2.0;
  double _confDeltaWeight   = 0.35;
  double _confFluxWeight    = 0.25;
  double _confRhythmWeight  = 0.40;
  double _preferSlowRatio   = 0.40;
  double _subBassGate       = 0.80;
  double _refractoryLockMult = 0.55;

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _factorMin          = (cfg['pd_factor_min']        as num?)?.toDouble() ?? _factorMin;
    _factorMax          = (cfg['pd_factor_max']        as num?)?.toDouble() ?? _factorMax;
    _fluxThreshMult     = (cfg['pd_flux_thresh_mult']  as num?)?.toDouble() ?? _fluxThreshMult;
    _strongBypassMult   = (cfg['pd_strong_bypass_mult'] as num?)?.toDouble() ?? _strongBypassMult;
    _confDeltaWeight    = (cfg['pd_conf_delta_w']      as num?)?.toDouble() ?? _confDeltaWeight;
    _confFluxWeight     = (cfg['pd_conf_flux_w']       as num?)?.toDouble() ?? _confFluxWeight;
    _confRhythmWeight   = (cfg['pd_conf_rhythm_w']     as num?)?.toDouble() ?? _confRhythmWeight;
    _preferSlowRatio    = (cfg['pd_prefer_slow_ratio'] as num?)?.toDouble() ?? _preferSlowRatio;
    _subBassGate        = (cfg['pd_sub_bass_gate']     as num?)?.toDouble() ?? _subBassGate;
    _refractoryLockMult = (cfg['pd_refractory_lock_mult'] as num?)?.toDouble() ?? _refractoryLockMult;
  }

  // ── Histogram decay throttle ───────────────────────────────────────────
  // Decay has ~11s half-life — applying every 10 frames (≈250ms at 40Hz)
  // is perceptually identical but cuts the per-frame multiply cost by 10×.
  int _decayFrameCounter = 0;
  static const int _decayEveryNFrames = 10;
  // Precomputed: 0.998^10 ≈ 0.9802 (equivalent batch decay factor).
  static const double _decayBatch = 0.9802;

  // ── Scratch buffer for _computeIntervals / _medianInterval ────────────
  // _maxPulses = 10 → max 9 gaps. Avoids two List allocations per detect() call.
  final Float64List _gapsScratch = Float64List(_maxPulses - 1);
  int _gapsCount = 0;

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
  ///
  /// [beatFlywheelLocked] — when true and confidence is in a mid band, apply a
  /// stricter tempo-phase gate so snare ghosts do not fire while the grid is locked.
  ///
  /// [subBassDominance] — ratio of sub-bass energy to upper-mid/high energy.
  /// Values ≥ 1.0 mean the kick/bass dominates the spectrum; values < 0.8
  /// indicate cymbal/hat-dominated frames that should not fire unless the
  /// energy delta is unambiguously strong. Pass 1.0 (the default) to disable.
  PulseResult detect(
    double lowBandEnergy,
    double spectralFlux,
    int nowMs, {
    double beatPhase = 0.0,
    double bpmConfidence = 0.0,
    bool beatFlywheelLocked = false,
    double subBassDominance = 1.0,
    bool isSaturating = false,
  }) {
    // ── Layer 1: Band-weighted energy delta ──────────────────────────────
    final eAvg = _eCount > 0 ? _eSum / _eCount : lowBandEnergy;
    final energyDelta = lowBandEnergy - eAvg;

    // Update ring AFTER computing delta (delta compares current vs history).
    // Use _eRing.length (actual buffer size) instead of _ringSize to stay
    // correct even if _ringSize is changed while the instance is live (hot reload).
    if (_eCount < _eRing.length) {
      _eSum += lowBandEnergy;
      _eCount++;
    } else {
      _eSum += lowBandEnergy - _eRing[_eHead];
    }
    _eRing[_eHead] = lowBandEnergy;
    _eHead = (_eHead + 1) % _eRing.length;

    // Dynamic threshold from recent positive deltas
    final posDelta = energyDelta > 0 ? energyDelta : 0.0;
    if (_deltaCount < _deltaRing.length) {
      _deltaSum += posDelta;
      _deltaCount++;
    } else {
      _deltaSum += posDelta - _deltaRing[_deltaHead];
    }
    _deltaRing[_deltaHead] = posDelta;
    _deltaHead = (_deltaHead + 1) % _deltaRing.length;

    final deltaAvg = _deltaCount > 0 ? _deltaSum / _deltaCount : 0.01;

    // Adapt factor toward _factorMax in chaotic audio, _factorMin in steady.
    if (deltaAvg > 0.001) {
      final ratio = posDelta / deltaAvg;
      final mid = (_factorMin + _factorMax) * 0.5;
      final target = ratio > 2.5 ? _factorMax : (ratio < 0.3 ? _factorMin : mid);
      _factor += (target - _factor) * 0.05;
      _factor = _factor.clamp(_factorMin, _factorMax);
    }
    final dynamicThreshold = deltaAvg * _factor;

    // Flux threshold
    if (_fluxCount < _fluxRing.length) {
      _fluxSum += spectralFlux;
      _fluxCount++;
    } else {
      _fluxSum += spectralFlux - _fluxRing[_fluxHead];
    }
    _fluxRing[_fluxHead] = spectralFlux;
    _fluxHead = (_fluxHead + 1) % _fluxRing.length;

    final fluxAvg = _fluxCount > 0 ? _fluxSum / _fluxCount : 0.01;
    final fluxThreshold = fluxAvg * _fluxThreshMult;

    // Energy + flux gates
    final energyOk = energyDelta > dynamicThreshold;
    final strongEnergy = energyDelta > dynamicThreshold * 1.9;
    final fluxOk = spectralFlux > fluxThreshold;
    final fluxRelaxed = spectralFlux > fluxThreshold * 0.55;
    bool candidate = (energyOk && fluxOk) || (strongEnergy && fluxRelaxed);

    // ── Sub-bass dominance gate ──────────────────────────────────────────
    // Frames where cymbals/hats dominate the spectrum should not fire unless
    // the low-band delta is unambiguously strong. This protects layered
    // rhythms: hi-hat rolls between kicks carry high-band energy and flux
    // but very little sub-bass, so we keep the cadence anchored to kicks.
    //
    // When the mic is saturating the dominance ratio becomes unreliable
    // (everything clips to peak), so the gate is disabled.
    final effectiveSubBassGate = isSaturating ? 0.0 : _subBassGate;
    if (candidate &&
        subBassDominance < effectiveSubBassGate &&
        !strongEnergy) {
      candidate = false;
    }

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
    var phaseConf = bpmConfidence;
    if (beatFlywheelLocked &&
        bpmConfidence > 0.30 &&
        bpmConfidence < 0.52) {
      phaseConf = 0.52;
    }
    if (candidate && phaseConf > 0.45) {
      final distFromBeat = _phaseDistance(beatPhase);
      if (distFromBeat > 0.20) {
        final penaltyStrength = phaseConf > 0.65 ? 6.5 : 3.5;
        final phaseMultiplier = 1.0 + (distFromBeat - 0.20) * penaltyStrength;
        if (energyDelta < dynamicThreshold * phaseMultiplier) {
          candidate = false;
        }
      }
    }

    // ── Anti-spam ────────────────────────────────────────────────────────
    final minInterval =
        _computeMinInterval(beatFlywheelLocked: beatFlywheelLocked);
    final strongBypass =
        energyDelta > dynamicThreshold * _strongBypassMult && fluxRelaxed;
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

    // Weights (configurable): delta + flux + rhythm. Rhythm is usually heaviest
    // — periodic events win. Weights are normalized so changes only shift
    // relative importance, not the overall magnitude.
    final wSum = (_confDeltaWeight + _confFluxWeight + _confRhythmWeight)
        .clamp(0.01, 3.0);
    final confidence = (((normDelta * _confDeltaWeight +
                    normFlux * _confFluxWeight) /
                2.0 +
            rhythmScore * _confRhythmWeight) /
        wSum).clamp(0.0, 1.0);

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

    // Decay histogram slowly (old song fades out over ~11s half-life).
    // Throttled: runs every _decayEveryNFrames frames to reduce per-frame cost.
    _decayFrameCounter++;
    if (_decayFrameCounter >= _decayEveryNFrames) {
      _decayHistogram();
      _decayFrameCounter = 0;
    }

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

    _pulseTimes.fillRange(0, _maxPulses, 0);
    _pulseHead = 0;
    _pulseCount = 0;
    _lastPulseMs = 0;
    _factor = ((_factorMin + _factorMax) * 0.5).clamp(_factorMin, _factorMax);

    _intervalHist.fillRange(0, _histBins, 0.0);
    _dominantIntervalMs = 0.0;
    _decayFrameCounter = 0;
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
    if (bestScore < 1.8 || bestBin < 0) return;

    var chosenBin = bestBin;

    // Prefer the slower beat when a secondary peak sits near 2× the primary
    // period with a comparable score. Layered rhythms (hi-hat over kick) pile
    // votes on the subdivision because hi-hats outnumber kicks; the musical
    // "real beat" is typically the slower one. The harmonic vote we add in
    // _addToIntervalHistogram (0.3 at 2×) makes this comparison stable.
    final bestCenterMs = _histMinMs + (bestBin + 0.5) * _histBinWidth;
    final doubleCenterMs = bestCenterMs * 2;
    if (doubleCenterMs <= _histMaxMs) {
      final target =
          ((doubleCenterMs - _histMinMs) / _histBinWidth)
              .floor()
              .clamp(0, _histBins - 1);
      final lo = (target - 1).clamp(0, _histBins - 1);
      final hi = (target + 1).clamp(0, _histBins - 1);
      double doubleScore = 0;
      int doubleBin = -1;
      for (int i = lo; i <= hi; i++) {
        if (_intervalHist[i] > doubleScore) {
          doubleScore = _intervalHist[i];
          doubleBin = i;
        }
      }
      if (doubleBin >= 0 && doubleScore >= bestScore * _preferSlowRatio) {
        chosenBin = doubleBin;
      }
    }

    final centerMs = _histMinMs + (chosenBin + 0.5) * _histBinWidth;
    if (_dominantIntervalMs > 0) {
      _dominantIntervalMs = _dominantIntervalMs * 0.6 + centerMs * 0.4;
    } else {
      _dominantIntervalMs = centerMs;
    }
  }

  void _decayHistogram() {
    // Applied every _decayEveryNFrames frames — equivalent to 0.998 per frame.
    for (int i = 0; i < _histBins; i++) {
      _intervalHist[i] *= _decayBatch;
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

  int _computeMinInterval({bool beatFlywheelLocked = false}) {
    // When the flywheel is locked, tighten the refractory window (0.55× vs
    // 0.45×). This keeps ghost snares and 16th-note hats from slipping
    // through between confirmed downbeats while still allowing real double-
    // time fills at the edge of the band.
    final mult = beatFlywheelLocked
        ? _refractoryLockMult
        : (_refractoryLockMult - 0.10).clamp(0.25, 0.70);
    final dominant = _dominantIntervalMs;
    if (dominant > 0) {
      return (dominant * mult).round().clamp(100, 360);
    }
    final median = _medianInterval();
    if (median <= 0) return 180;
    return (median * mult).round().clamp(80, 320);
  }

  /// Rhythm score: how well recent pulse intervals match the dominant interval.
  /// Returns 0–1 where 1.0 = all recent intervals match the dominant pattern.
  double _computeRhythmScore(int nowMs) {
    if (_pulseCount < 3 || _dominantIntervalMs <= 0) return 0.0;

    _fillGapsScratch();
    if (_gapsCount == 0) return 0.0;

    int matching = 0;
    for (int i = 0; i < _gapsCount; i++) {
      if (_matchesDominantInterval(_gapsScratch[i])) matching++;
    }
    return (matching / _gapsCount).clamp(0.0, 1.0);
  }

  /// Fills [_gapsScratch] with consecutive inter-pulse gaps and sets [_gapsCount].
  /// Zero-allocation: writes directly into the pre-allocated Float64List.
  void _fillGapsScratch() {
    _gapsCount = 0;
    if (_pulseCount < 2) return;
    final count = _pulseCount;
    final start = (_pulseHead - count + _maxPulses) % _maxPulses;
    final cap = _gapsScratch.length; // never write past the buffer
    for (int i = 1; i < count && _gapsCount < cap; i++) {
      final gap = (_pulseTimes[(start + i) % _maxPulses] -
                   _pulseTimes[(start + i - 1) % _maxPulses]).toDouble();
      if (gap > 0) _gapsScratch[_gapsCount++] = gap;
    }
  }

  double _medianInterval() {
    _fillGapsScratch();
    if (_gapsCount < 1) return 500.0;
    // Inline insertion sort — avoids Float64List.view construction which
    // throws RangeError(length) when the view length is validated against
    // the backing buffer after AOT inlining shifts apparent line numbers.
    for (int i = 1; i < _gapsCount; i++) {
      final key = _gapsScratch[i];
      int j = i - 1;
      while (j >= 0 && _gapsScratch[j] > key) {
        _gapsScratch[j + 1] = _gapsScratch[j];
        j--;
      }
      _gapsScratch[j + 1] = key;
    }
    final mid = _gapsCount ~/ 2;
    return _gapsCount.isOdd
        ? _gapsScratch[mid]
        : (_gapsScratch[mid - 1] + _gapsScratch[mid]) / 2.0;
  }
}
