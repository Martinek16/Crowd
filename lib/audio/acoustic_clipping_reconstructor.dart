import 'dart:math';
import 'package:crowd/core/dsp_params.dart';

/// Reconstructed audio dynamics and onset results under acoustic saturation.
class AcousticClippingResult {
  double onset;
  double env;
  bool isClipping;
  double crestFactor;
  double reconstructedImpulse;

  AcousticClippingResult({
    required this.onset,
    required this.env,
    required this.isClipping,
    required this.crestFactor,
    required this.reconstructedImpulse,
  });
}

/// Dynamic range and onset reconstructor for extreme festival levels (110+ dB SPL).
///
/// Motivation:
/// At high sound pressure levels (110 dB+ SPL) near festival stages, mobile phone
/// microphone preamps and ADCs experience severe acoustic and electrical saturation.
/// The recorded waveform hard-clips and squares off, causing the crest factor
/// (peak / RMS) to drop towards 1.0 (theoretical square wave = 1.0, sine wave = 1.414,
/// unclipped dynamic music = 2.0 to 5.0).
///
/// Under heavy clipping:
/// 1. Peak stays pegged at or near 1.0, and RMS saturates.
/// 2. Traditional envelope delta onset detectors and broadband spectral flux collapse
///    to near-zero (flat-top signal), leading to onset starvation and false quiet/idle
///    classification during the climax of the festival.
///
/// This module detects the clipping condition and reconstructs dynamic transients:
/// - Detects low crest factor and peak rail saturation sustained over multiple frames.
/// - Ingests lower-frequency band dynamics (sub-bass 20–60 Hz and bass 60–250 Hz)
///   which retain harmonic phase and inter-frame flux even when broadband ADCs rail.
/// - Expands low-frequency differential flux into synthetic onset impulses scaled by
///   [expansionGain], restoring rhythm detection to downstream beat tracking.
/// - Re-synthesizes envelope dynamics with an adaptive release filter.
///
/// Dark-launched: disabled by default (_enabled = false), activated fleet-side via
/// `acr_enabled=1` in remote config.
class AcousticClippingReconstructor {
  bool _enabled = false;

  /// Peak amplitude threshold above which clipping is suspected.
  double _clipThresh = 0.98;

  /// Crest factor ceiling below which waveform squaring is declared.
  double _crestMin = 1.18;

  /// Gain applied to low-frequency flux to expand reconstructed onsets.
  double _expansionGain = 1.8;

  /// Exponential decay alpha for reconstructed envelope dynamics.
  double _decayAlpha = 0.15;

  /// Minimum consecutive frames meeting clipping criteria before declaring active state.
  int _sustainFrames = 3;

  /// Weight of sub-bass band (20–60 Hz) in flux calculation.
  double _subBassWeight = 0.70;

  /// Weight of bass band (60–250 Hz) in flux calculation.
  double _bassWeight = 0.30;

  // Internal state
  int _consecutiveClipFrames = 0;
  bool _isClipping = false;
  double _prevSubBass = 0.0;
  double _prevBass = 0.0;
  double _reconstructedEnv = 0.0;
  double _lastNowMs = -1.0;

  // Pre-allocated reusable result object to avoid per-frame GC pressure
  final AcousticClippingResult _result = AcousticClippingResult(
    onset: 0.0,
    env: 0.0,
    isClipping: false,
    crestFactor: 2.0,
    reconstructedImpulse: 0.0,
  );

  bool get enabled => _enabled;
  bool get isClipping => _isClipping;
  double get clipThresh => _clipThresh;
  double get crestMin => _crestMin;
  double get expansionGain => _expansionGain;
  double get decayAlpha => _decayAlpha;
  int get sustainFrames => _sustainFrames;
  double get subBassWeight => _subBassWeight;
  double get bassWeight => _bassWeight;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'acr_enabled') ?? _enabled;
    _clipThresh =
        cfgDouble(cfg, 'acr_clip_thresh')?.clamp(0.80, 1.0) ?? _clipThresh;
    _crestMin = cfgDouble(cfg, 'acr_crest_min')?.clamp(1.0, 2.0) ?? _crestMin;
    _expansionGain =
        cfgDouble(cfg, 'acr_expansion_gain')?.clamp(1.0, 4.0) ?? _expansionGain;
    _decayAlpha =
        cfgDouble(cfg, 'acr_decay_alpha')?.clamp(0.01, 0.5) ?? _decayAlpha;
    _sustainFrames =
        cfgDouble(cfg, 'acr_sustain_frames')?.round().clamp(1, 20) ??
            _sustainFrames;
    _subBassWeight =
        cfgDouble(cfg, 'acr_sub_weight')?.clamp(0.0, 1.0) ?? _subBassWeight;
    _bassWeight =
        cfgDouble(cfg, 'acr_bass_weight')?.clamp(0.0, 1.0) ?? _bassWeight;
  }

  /// Clears internal state and resets filters.
  void reset() {
    _consecutiveClipFrames = 0;
    _isClipping = false;
    _prevSubBass = 0.0;
    _prevBass = 0.0;
    _reconstructedEnv = 0.0;
    _lastNowMs = -1.0;
    _result.onset = 0.0;
    _result.env = 0.0;
    _result.isClipping = false;
    _result.crestFactor = 2.0;
    _result.reconstructedImpulse = 0.0;
  }

  /// Processes current frame features and reconstructs dynamics if clipped.
  AcousticClippingResult process({
    required double rms,
    required double peak,
    required double env,
    required double onset,
    required List<double> bands,
    required double nowMs,
  }) {
    final subBass = bands.isNotEmpty ? bands[0] : 0.0;
    final bass = bands.length > 1 ? bands[1] : 0.0;

    final double crest = peak / (rms + 1e-4);
    final bool rawClipCondition = (peak >= _clipThresh) && (crest <= _crestMin);

    if (rawClipCondition) {
      _consecutiveClipFrames++;
      if (_consecutiveClipFrames >= _sustainFrames) {
        _isClipping = true;
      }
    } else {
      _consecutiveClipFrames = max(0, _consecutiveClipFrames - 1);
      if (_consecutiveClipFrames == 0) {
        _isClipping = false;
      }
    }

    double reconstructedImpulse = 0.0;
    double outOnset = onset;
    double outEnv = env;

    if (_enabled && _isClipping) {
      // Calculate low-frequency differential flux
      final double subDelta = max(0.0, subBass - _prevSubBass);
      final double bassDelta = max(0.0, bass - _prevBass);
      final double lowFreqFlux =
          subDelta * _subBassWeight + bassDelta * _bassWeight;

      // Synthesize expanded onset transient
      reconstructedImpulse = (lowFreqFlux * _expansionGain).clamp(0.0, 1.0);

      if (reconstructedImpulse > outOnset) {
        outOnset = reconstructedImpulse;
      }

      // Reconstruct dynamic envelope decay instead of holding pegged 1.0
      final double dtSec = _lastNowMs < 0 ? (1.0 / 60.0) : max(0.001, (nowMs - _lastNowMs) / 1000.0);
      final double alpha = (1.0 - exp(-_decayAlpha * dtSec * 60.0)).clamp(0.01, 1.0);

      if (reconstructedImpulse > _reconstructedEnv) {
        _reconstructedEnv = reconstructedImpulse;
      } else {
        _reconstructedEnv += (0.0 - _reconstructedEnv) * alpha;
      }

      outEnv = max(env * 0.5, _reconstructedEnv).clamp(0.0, 1.0);
    } else {
      // Clear reconstructed envelope during unclipped audio to avoid stale values
      _reconstructedEnv = 0.0;
      if (!_enabled) {
        // Dark-launch: pass through exactly unchanged
        outOnset = onset;
        outEnv = env;
      }
    }

    _prevSubBass = subBass;
    _prevBass = bass;
    _lastNowMs = nowMs;

    _result.onset = outOnset;
    _result.env = outEnv;
    _result.isClipping = _isClipping;
    _result.crestFactor = crest;
    _result.reconstructedImpulse = reconstructedImpulse;

    return _result;
  }
}
