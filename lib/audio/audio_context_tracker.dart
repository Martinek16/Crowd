import 'dart:typed_data';

/// Tracks higher-level musical context signals that complement per-frame audio
/// features. Used by [EffectAutoSelector] to make smarter, event-driven effect
/// decisions — especially when the signal lacks clear beats (vocals, ambient,
/// fade-outs, breakdowns).
///
/// All computations are O(1) per frame with zero allocations after
/// construction. Total per-frame budget ≈ 30 FLOPs + ≈ 400 B of ring buffers.
///
/// Signals exposed:
///   • [spectralNovelty]  — rate of change of centroid + RMS (transition cue)
///   • [peakNovelty]      — peak-held novelty with ~1 s decay (for logging/UI)
///   • [onsetDensity]     — onsets per second over the last ~4 s
///   • [hpr]              — "harmonic-percussive" proxy: slow/fast onset ratio
///                          (high → vocals/ambient, low → percussive)
///   • [rmsDynamicRange]  — max − min RMS over last ~10 s (flat vs dynamic song)
///   • [fadingOut]        — true when RMS has decayed below long-term EMA for 3 s
///   • [transitionEvent]  — true for exactly one frame when a section change
///                          has been detected (novelty spike past threshold,
///                          respecting a 3 s cooldown)
///   • [transitionWindowOpen] — true for ~2 s after a transition event, during
///                          which the selector is allowed to switch effects
///                          without waiting the full hysteresis interval.
class AudioContextTracker {
  // ── Novelty (dual-EMA on centroid + RMS) ────────────────────────────────
  // Fast EMA (~1 s half-life) minus slow EMA (~15 s half-life) gives a cheap
  // novelty score that rises sharply at verse→chorus / drop / breakdown.
  double _fastCentroidEma = 0.5;
  double _slowCentroidEma = 0.5;
  double _fastRmsEma = 0.0;
  double _slowRmsEma = 0.0;
  double _novelty = 0.0;
  double _peakNovelty = 0.0;
  static const double _alphaFast = 0.05;  // ~1 s @30 Hz
  static const double _alphaSlow = 0.003; // ~15 s @30 Hz

  // ── Onset density (ring buffer, 120 @ 30 Hz ≈ 4 s) ──────────────────────
  static const int _onsetRingSize = 120;
  final Uint8List _onsetRing = Uint8List(_onsetRingSize);
  int _onsetRingHead = 0;
  int _onsetRingOnes = 0;
  static const double _onsetThreshold = 0.30;

  // ── HPR proxy: slow vs fast onset EMA ───────────────────────────────────
  double _fastOnsetEma = 0.0;
  double _slowOnsetEma = 0.0;
  static const double _alphaOnsetFast = 0.30; // ~0.1 s response
  static const double _alphaOnsetSlow = 0.02; // ~2 s smoothing

  // ── RMS dynamic range (ring 300 @ 30 Hz = 10 s) + periodic rescan ───────
  static const int _rmsRingSize = 300;
  final Float32List _rmsRing = Float32List(_rmsRingSize);
  int _rmsRingHead = 0;
  int _rmsRingCount = 0;
  double _rmsMin = 0.0;
  double _rmsMax = 0.0;
  int _rmsRescanCountdown = 30; // rescan every ~1 s

  // ── Fade-out detector ────────────────────────────────────────────────────
  double _rmsLongEma = 0.0;
  int _fadingFrames = 0;
  static const double _fadeRatio = 0.55;   // below 55% of long-term EMA
  static const double _fadeMinLongEma = 0.01; // only detect fade from non-trivial volume
  static const int _fadeConfirmFrames = 75;   // ~2.5 s @30 Hz

  // ── Transition event gate ────────────────────────────────────────────────
  int _msSinceEvent = 100000;
  int _transitionWindowRemainingMs = 0;
  bool _eventJustFired = false;
  static const double _noveltyTrigger = 0.13;
  static const int _eventCooldownMs = 3000;
  static const int _transitionWindowMs = 2000;

  // ── Public getters ──────────────────────────────────────────────────────
  double get spectralNovelty => _novelty;
  double get peakNovelty => _peakNovelty;
  double get onsetDensity => _onsetRingOnes * 30.0 / _onsetRingSize; // per sec
  double get hpr => _slowOnsetEma / (_fastOnsetEma + 0.001);
  double get rmsDynamicRange => (_rmsMax - _rmsMin).clamp(0.0, 1.0);
  bool get fadingOut => _fadingFrames >= _fadeConfirmFrames;
  bool get transitionEventThisFrame => _eventJustFired;
  bool get transitionWindowOpen => _transitionWindowRemainingMs > 0;

  /// Feed one frame of per-sample audio features.
  void process({
    required double rms,
    required double centroid,
    required double normalizedOnset,
    required double dtMs,
  }) {
    _eventJustFired = false;
    final dtMsInt = dtMs.round();

    // ── Dual-EMA novelty ──────────────────────────────────────────────────
    _fastCentroidEma =
        _fastCentroidEma * (1 - _alphaFast) + centroid * _alphaFast;
    _slowCentroidEma =
        _slowCentroidEma * (1 - _alphaSlow) + centroid * _alphaSlow;
    _fastRmsEma = _fastRmsEma * (1 - _alphaFast) + rms * _alphaFast;
    _slowRmsEma = _slowRmsEma * (1 - _alphaSlow) + rms * _alphaSlow;

    final cNov = (_fastCentroidEma - _slowCentroidEma).abs();
    final rNov = (_fastRmsEma - _slowRmsEma).abs() * 2.0; // weight volume more
    _novelty = cNov + rNov;

    if (_novelty > _peakNovelty) _peakNovelty = _novelty;
    _peakNovelty *= 0.97; // ~1 s decay

    // ── Onset density ring (O(1)) ─────────────────────────────────────────
    final isOnset = normalizedOnset > _onsetThreshold ? 1 : 0;
    _onsetRingOnes += isOnset - _onsetRing[_onsetRingHead];
    _onsetRing[_onsetRingHead] = isOnset;
    _onsetRingHead = (_onsetRingHead + 1) % _onsetRingSize;

    // ── HPR proxy ─────────────────────────────────────────────────────────
    _fastOnsetEma =
        _fastOnsetEma * (1 - _alphaOnsetFast) + normalizedOnset * _alphaOnsetFast;
    _slowOnsetEma =
        _slowOnsetEma * (1 - _alphaOnsetSlow) + normalizedOnset * _alphaOnsetSlow;

    // ── RMS dynamic range (amortised O(1)) ────────────────────────────────
    _rmsRing[_rmsRingHead] = rms;
    _rmsRingHead = (_rmsRingHead + 1) % _rmsRingSize;
    if (_rmsRingCount < _rmsRingSize) _rmsRingCount++;
    _rmsRescanCountdown--;
    if (_rmsRescanCountdown <= 0) {
      _rmsRescanCountdown = 30;
      double mn = double.infinity;
      double mx = 0.0;
      for (int i = 0; i < _rmsRingCount; i++) {
        final v = _rmsRing[i];
        if (v < mn) mn = v;
        if (v > mx) mx = v;
      }
      _rmsMin = mn == double.infinity ? 0.0 : mn;
      _rmsMax = mx;
    }

    // ── Fade-out detector ─────────────────────────────────────────────────
    _rmsLongEma = _rmsLongEma * 0.995 + rms * 0.005; // ~7 s half-life
    if (_rmsLongEma > _fadeMinLongEma && rms < _rmsLongEma * _fadeRatio) {
      _fadingFrames++;
    } else if (rms >= _rmsLongEma * 0.9) {
      // Clear fade state when volume recovers meaningfully.
      _fadingFrames = 0;
    }

    // ── Transition event gate ─────────────────────────────────────────────
    _msSinceEvent += dtMsInt;
    if (_novelty > _noveltyTrigger && _msSinceEvent >= _eventCooldownMs) {
      _eventJustFired = true;
      _msSinceEvent = 0;
      _transitionWindowRemainingMs = _transitionWindowMs;
    } else if (_transitionWindowRemainingMs > 0) {
      _transitionWindowRemainingMs -= dtMsInt;
      if (_transitionWindowRemainingMs < 0) _transitionWindowRemainingMs = 0;
    }
  }

  void reset() {
    _fastCentroidEma = 0.5;
    _slowCentroidEma = 0.5;
    _fastRmsEma = 0.0;
    _slowRmsEma = 0.0;
    _novelty = 0.0;
    _peakNovelty = 0.0;
    _onsetRing.fillRange(0, _onsetRingSize, 0);
    _onsetRingHead = 0;
    _onsetRingOnes = 0;
    _fastOnsetEma = 0.0;
    _slowOnsetEma = 0.0;
    _rmsRing.fillRange(0, _rmsRingSize, 0.0);
    _rmsRingHead = 0;
    _rmsRingCount = 0;
    _rmsMin = 0.0;
    _rmsMax = 0.0;
    _rmsRescanCountdown = 30;
    _rmsLongEma = 0.0;
    _fadingFrames = 0;
    _msSinceEvent = 100000;
    _transitionWindowRemainingMs = 0;
    _eventJustFired = false;
  }
}
