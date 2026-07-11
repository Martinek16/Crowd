/// Closed-loop grid phase bias — the INTEGRAL leg the flywheel is missing.
///
/// Motivation (sessions 2026-07-06/07, e.g. b0c8eff3: goff median −83 ms,
/// drifting −76 → −87 over 46 min): BeatClock's onset phase corrector is
/// proportional-only — every constant disturbance (native PLL steering that
/// anchors on OSF peaks leading the perceived beat, soft-attack onsets,
/// spectral down-weighting) leaves a steady-state phase offset that the
/// P-term can never remove. AdaptiveFireLead compensates the FIRE timing
/// downstream, but the grid itself stays early: sphase telemetry, anti-strobe
/// windows, group-sync host grids and every grid-relative consumer inherit
/// the bias.
///
/// This module ingests the same goff samples the lead adapter uses (gated
/// onset rising edge vs. grid, measured in SwapEffect) and outputs a small
/// per-frame phase nudge that BeatClock applies after its P-corrections:
///
///   perBeatMs = clamp(gain * emaGoff, ±maxStepMsPerBeat)
///   phaseStep = (perBeatMs / periodMs) * (dtMs / periodMs)
///
/// Sign convention matches goff: positive = onset before the next grid beat
/// (grid LATE) → positive step advances phase → beats arrive earlier.
/// Negative goff (grid EARLY — the measured case) retards the phase.
///
/// The correction only runs while locked, needs [_minSamples] sightings,
/// and freezes when samples go stale (silence/breaks must not keep pushing
/// on an old estimate). The two loops share one target: as the grid
/// converges (goff → 0) the adaptive lead settles at its validated
/// targetTotalEarlyMs, so nothing is counted twice.
///
/// Dark-launched: disabled by default, `bc_bias_enabled=1` turns it on.
class GridPhaseBias {
  bool _enabled = false;

  /// Fraction of the smoothed offset corrected per beat. Loop gain — with
  /// emaAlpha 0.05 the pair is heavily overdamped (no overshoot).
  double _gain = 0.10;

  /// Hard per-beat correction ceiling (ms) — a grid must never lurch.
  double _maxStepMsPerBeat = 6.0;

  /// EMA smoothing per goff sample (~one per beat).
  double _emaAlpha = 0.05;

  /// Sightings required before the loop is allowed to act.
  int _minSamples = 4;

  /// |emaGoff| clamp (ms) — bounds the total correction authority.
  double _maxBiasMs = 120.0;

  /// Freeze the correction when no sample arrived within this window.
  double _staleMs = 4000.0;

  double? _emaGoff;
  int _sampleCount = 0;
  bool _pendingStamp = false;
  double _lastSampleMs = -1.0;

  bool get enabled => _enabled;
  double? get emaGoff => _emaGoff;
  int get sampleCount => _sampleCount;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['bc_bias_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    _gain = ((cfg['bc_bias_gain'] as num?)?.toDouble() ?? _gain)
        .clamp(0.0, 0.5);
    _maxStepMsPerBeat =
        ((cfg['bc_bias_max_step_ms'] as num?)?.toDouble() ?? _maxStepMsPerBeat)
            .clamp(0.0, 20.0);
    _emaAlpha = ((cfg['bc_bias_ema_alpha'] as num?)?.toDouble() ?? _emaAlpha)
        .clamp(0.01, 0.5);
    _minSamples =
        ((cfg['bc_bias_min_samples'] as num?)?.toInt() ?? _minSamples)
            .clamp(1, 50);
    _maxBiasMs = ((cfg['bc_bias_max_ms'] as num?)?.toDouble() ?? _maxBiasMs)
        .clamp(0.0, 300.0);
    _staleMs = ((cfg['bc_bias_stale_ms'] as num?)?.toDouble() ?? _staleMs)
        .clamp(1000.0, 20000.0);
  }

  /// Ingest one goff sample (ms). Same rejection rule as AdaptiveFireLead:
  /// beyond ±400 ms means an octave/phase glitch, not alignment signal.
  /// The sample is timestamped lazily on the next [phaseStep] call so the
  /// module never mixes two clock domains.
  void addSample(double goffMs) {
    if (!goffMs.isFinite || goffMs.abs() > 400.0) return;
    final ema = _emaGoff;
    final next = ema == null ? goffMs : ema + (goffMs - ema) * _emaAlpha;
    _emaGoff = next.clamp(-_maxBiasMs, _maxBiasMs);
    _sampleCount++;
    _pendingStamp = true;
  }

  /// Phase delta (fraction of a beat) BeatClock should add this frame.
  /// Returns 0 when disabled, not locked, warming up, or samples are stale.
  double phaseStep({
    required double dtMs,
    required double periodMs,
    required double nowMs,
    required bool locked,
  }) {
    if (_pendingStamp) {
      _lastSampleMs = nowMs;
      _pendingStamp = false;
    }
    if (!_enabled || !locked || periodMs <= 0) return 0.0;
    final ema = _emaGoff;
    if (ema == null || _sampleCount < _minSamples) return 0.0;
    if (_lastSampleMs < 0 || nowMs - _lastSampleMs > _staleMs) return 0.0;
    final perBeatMs =
        (_gain * ema).clamp(-_maxStepMsPerBeat, _maxStepMsPerBeat);
    final appliedMs = perBeatMs * (dtMs / periodMs);
    // Predictor step: the correction just moved the grid, so the offset
    // estimate must move with it. Without this the lagging EMA keeps pushing
    // after the true offset reaches zero — classic integral overshoot; with
    // it the loop only ever removes what it has measured.
    _emaGoff = (ema - appliedMs).clamp(-_maxBiasMs, _maxBiasMs);
    return appliedMs / periodMs;
  }

  void reset() {
    _emaGoff = null;
    _sampleCount = 0;
    _pendingStamp = false;
    _lastSampleMs = -1.0;
  }
}
