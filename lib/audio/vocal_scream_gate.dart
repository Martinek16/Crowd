import 'dart:math';
import 'package:crowd/core/dsp_params.dart';

/// Output result of the vocal & scream gate.
class VocalScreamResult {
  bool isScream;
  double midRatio;
  double suppressedOnset;
  double suppressionFactor;

  VocalScreamResult({
    required this.isScream,
    required this.midRatio,
    required this.suppressedOnset,
    required this.suppressionFactor,
  });
}

/// Vocal and crowd scream gate for breakdown and build-up stability.
///
/// Motivation:
/// During EDM/festival breakdowns and build-ups, audience cheering, screaming,
/// and sing-alongs introduce sudden bursts of high-energy acoustic noise.
/// Because these vocal bursts have sharp transients, standard onset detectors
/// (spectral flux, peak picking) interpret them as musical beats.
///
/// Acoustic profile of crowd screaming:
/// 1. Energy is overwhelmingly concentrated in vocal formant bands: low-mid (250–500 Hz)
///    and mid (500–2000 Hz) — bands[2] and bands[3].
/// 2. Sub-bass (< 60 Hz, bands[0]) is near zero because human vocal tracts cannot
///    produce powerful sub-bass sound waves.
/// 3. The ratio `(bands[2] + bands[3]) / totalEnergy` spikes dramatically above 0.60–0.70.
///
/// Consequences when ungated:
/// - Injects false onsets into the beat tracker's inter-onset interval (IOI) histogram.
/// - Pollutes the PLL phase alignment right before the drop, causing the light show
///   to desynchronize precisely when the drop hits.
///
/// This module isolates vocal formant dominance in the absence of sub-bass rhythm:
/// - Rejects spurious vocal onsets by attenuating them by `vsg_suppression_factor` (default 0.15).
/// - Preserves real musical drops where sub-bass is present.
///
/// Dark-launched: disabled by default (_enabled = false), activated fleet-side via
/// `vsg_enabled=1` in remote config.
class VocalScreamGate {
  bool _enabled = false;

  /// Mid vocal formant energy ratio threshold above which vocal screaming is suspected.
  double _midRatioThresh = 0.65;

  /// Maximum sub-bass energy allowed to declare a vocal scream.
  /// If sub-bass exceeds this threshold, the transient is recognized as musical kick/bass.
  double _subBassMax = 0.12;

  /// Factor applied to onset strength when vocal scream is detected (0.0 = complete mute, 1.0 = pass through).
  double _suppressionFactor = 0.15;

  /// Consecutive frames meeting scream criteria before activating suppression.
  int _sustainFrames = 2;

  // Internal state
  int _consecutiveScreamFrames = 0;
  bool _isScream = false;

  // Pre-allocated reusable result
  final VocalScreamResult _result = VocalScreamResult(
    isScream: false,
    midRatio: 0.0,
    suppressedOnset: 0.0,
    suppressionFactor: 1.0,
  );

  bool get enabled => _enabled;
  bool get isScream => _isScream;
  double get midRatioThresh => _midRatioThresh;
  double get subBassMax => _subBassMax;
  double get suppressionFactor => _suppressionFactor;
  int get sustainFrames => _sustainFrames;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'vsg_enabled') ?? _enabled;
    _midRatioThresh =
        cfgDouble(cfg, 'vsg_mid_ratio_thresh')?.clamp(0.40, 0.90) ??
            _midRatioThresh;
    _subBassMax =
        cfgDouble(cfg, 'vsg_sub_bass_max')?.clamp(0.01, 0.30) ?? _subBassMax;
    _suppressionFactor =
        cfgDouble(cfg, 'vsg_suppression_factor')?.clamp(0.0, 0.50) ??
            _suppressionFactor;
    _sustainFrames =
        cfgDouble(cfg, 'vsg_sustain_frames')?.round().clamp(1, 20) ??
            _sustainFrames;
  }

  /// Clears internal state and resets tracking deterministically.
  void reset() {
    _consecutiveScreamFrames = 0;
    _isScream = false;
    _result.isScream = false;
    _result.midRatio = 0.0;
    _result.suppressedOnset = 0.0;
    _result.suppressionFactor = 1.0;
  }

  /// Evaluates current frame spectral distribution and suppresses vocal scream transients.
  VocalScreamResult process({
    required List<double> bands,
    required double onset,
    required double nowMs,
  }) {
    if (bands.isEmpty) {
      _result.isScream = false;
      _result.midRatio = 0.0;
      _result.suppressedOnset = onset;
      _result.suppressionFactor = 1.0;
      return _result;
    }

    final subBass = bands[0];
    final lowMid = bands.length > 2 ? bands[2] : 0.0;
    final mid = bands.length > 3 ? bands[3] : 0.0;

    double totalEnergy = 0.0;
    for (int i = 0; i < bands.length; i++) {
      totalEnergy += bands[i];
    }

    final vocalEnergy = lowMid + mid;
    final double midRatio = vocalEnergy / (totalEnergy + 1e-4);

    final bool meetsScream = (midRatio >= _midRatioThresh) &&
        (subBass <= _subBassMax) &&
        (totalEnergy >= 0.05);

    if (meetsScream) {
      _consecutiveScreamFrames++;
      if (_consecutiveScreamFrames >= _sustainFrames) {
        _isScream = true;
      }
    } else {
      _consecutiveScreamFrames = max(0, _consecutiveScreamFrames - 1);
      if (_consecutiveScreamFrames == 0) {
        _isScream = false;
      }
    }

    double effectiveOnset = onset;
    double currentFactor = 1.0;

    if (_enabled && _isScream) {
      currentFactor = _suppressionFactor;
      effectiveOnset = onset * currentFactor;
    } else if (!_enabled) {
      effectiveOnset = onset;
      currentFactor = 1.0;
    }

    _result.isScream = _isScream;
    _result.midRatio = midRatio;
    _result.suppressedOnset = effectiveOnset;
    _result.suppressionFactor = currentFactor;

    return _result;
  }
}
