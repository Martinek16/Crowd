import 'dart:math';
import 'package:crowd/core/dsp_params.dart';

/// Output result of the [MuffledMicCompensator].
class MuffledMicResult {
  bool isMuffled;
  double spectralTilt;
  double subBassBoostMultiplier;
  double effectiveSubBass;
  double noiseGateRelaxation;
  double lowFreqEnergy;
  double highFreqEnergy;

  MuffledMicResult({
    required this.isMuffled,
    required this.spectralTilt,
    required this.subBassBoostMultiplier,
    required this.effectiveSubBass,
    required this.noiseGateRelaxation,
    required this.lowFreqEnergy,
    required this.highFreqEnergy,
  });
}

/// Dynamic compensator for muffled microphone conditions (palm covering mic or phone in pocket).
///
/// Motivation:
/// In crowd and festival environments, users frequently cover the microphone opening with their
/// palm, hold the device close to their chest, or keep the phone in their pocket.
///
/// Acoustic consequence:
/// 1. Severe acoustic low-pass filtering: high and mid frequencies (>500–1000 Hz) are attenuated
///    by 15–30 dB, causing spectral centroid to plummet (< 0.20) and high-frequency band energy
///    (high-mid and treble) to approach zero.
/// 2. Sub-bass (20–60 Hz) and bass (60–250 Hz) continue to propagate through body tissue and
///    clothing with minimal acoustic and mechanical loss.
/// 3. Without compensation, downstream beat detection (which relies on broadband spectral flux and
///    high-mid snare/hi-hat transients) declares false silence or loses beat tracking, while the
///    room is actively booming with heavy bass.
///
/// Algorithm:
/// - Monitors spectral tilt: ratio of high-frequency energy (bands 4 & 5) to low-frequency
///   energy (bands 0 & 1).
/// - Validates that low-frequency energy exceeds a minimum active threshold (to avoid false
///   triggers during true silence).
/// - Detects low spectral centroid (< [centroidThresh]) combined with low tilt (< [tiltThresh])
///   sustained over [sustainFrames].
/// - When muffled state is declared:
///   Provides dynamic sub-bass boost multiplier ([subBoostMultiplier]) and [effectiveSubBass]
///   to redirect onset energy calculations entirely into the surviving sub-bass/bass corridor.
///   Also relaxes the noise gate mask ([noiseGateRelaxation]) so muffled audio does not drop
///   into silence.
///
/// Dark-launched: disabled by default (_enabled = false), activated fleet-side via `mmc_enabled=1`.
class MuffledMicCompensator {
  bool _enabled = false;

  /// Spectral centroid threshold below which sound is considered muffled low-pass.
  double _centroidThresh = 0.22;

  /// High-to-low energy ratio below which acoustic occlusion is declared.
  double _tiltThresh = 0.08;

  /// Multiplier applied to sub-bass onset weighting when muffled.
  double _subBoost = 2.2;

  /// Minimum consecutive frames meeting muffled conditions before declaring active state.
  int _sustainFrames = 3;

  /// Minimum low frequency energy required to differentiate muffled music from pure silence.
  double _minBassEnergy = 0.05;

  // Internal state
  int _consecutiveMuffledFrames = 0;
  bool _isMuffled = false;

  // Pre-allocated reusable result object to avoid per-frame GC pressure
  final MuffledMicResult _result = MuffledMicResult(
    isMuffled: false,
    spectralTilt: 1.0,
    subBassBoostMultiplier: 1.0,
    effectiveSubBass: 0.0,
    noiseGateRelaxation: 0.0,
    lowFreqEnergy: 0.0,
    highFreqEnergy: 0.0,
  );

  bool get enabled => _enabled;
  bool get isMuffled => _isMuffled;
  double get centroidThresh => _centroidThresh;
  double get tiltThresh => _tiltThresh;
  double get subBoost => _subBoost;
  int get sustainFrames => _sustainFrames;
  double get minBassEnergy => _minBassEnergy;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'mmc_enabled') ?? _enabled;
    _centroidThresh =
        cfgDouble(cfg, 'mmc_centroid_thresh')?.clamp(0.05, 0.40) ??
            _centroidThresh;
    _tiltThresh =
        cfgDouble(cfg, 'mmc_tilt_thresh')?.clamp(0.01, 0.30) ?? _tiltThresh;
    _subBoost =
        cfgDouble(cfg, 'mmc_sub_boost')?.clamp(1.0, 4.0) ?? _subBoost;
    _sustainFrames =
        cfgDouble(cfg, 'mmc_sustain_frames')?.round().clamp(1, 30) ??
            _sustainFrames;
    _minBassEnergy =
        cfgDouble(cfg, 'mmc_min_bass')?.clamp(0.01, 0.30) ??
            _minBassEnergy;
  }

  /// Clears internal state and resets frame counters.
  void reset() {
    _consecutiveMuffledFrames = 0;
    _isMuffled = false;
    _result.isMuffled = false;
    _result.spectralTilt = 1.0;
    _result.subBassBoostMultiplier = 1.0;
    _result.effectiveSubBass = 0.0;
    _result.noiseGateRelaxation = 0.0;
    _result.lowFreqEnergy = 0.0;
    _result.highFreqEnergy = 0.0;
  }

  /// Evaluates spectrum and calculates compensation.
  MuffledMicResult process({
    required List<double> bands,
    required double? spectralCentroid,
    double rms = 0.0,
    required double nowMs,
  }) {
    final subBass = bands.isNotEmpty ? bands[0] : 0.0;
    final bass = bands.length > 1 ? bands[1] : 0.0;
    final highMid = bands.length > 4 ? bands[4] : 0.0;
    final treble = bands.length > 5 ? bands[5] : 0.0;

    final lowEnergy = subBass + bass;
    final highEnergy = highMid + treble;

    final double tilt = highEnergy / (lowEnergy + 1e-4);
    final double centroid = spectralCentroid ?? 0.5;

    // A muffled mic has substantial low energy, low tilt, and low centroid.
    final bool hasLowEnergy = lowEnergy >= _minBassEnergy;
    final bool isOccluded = (tilt <= _tiltThresh) && (centroid <= _centroidThresh);
    final bool muffledCondition = hasLowEnergy && isOccluded;

    if (muffledCondition) {
      _consecutiveMuffledFrames++;
      if (_consecutiveMuffledFrames >= _sustainFrames) {
        _isMuffled = true;
      }
    } else {
      _consecutiveMuffledFrames = max(0, _consecutiveMuffledFrames - 1);
      if (_consecutiveMuffledFrames == 0) {
        _isMuffled = false;
      }
    }

    _result.spectralTilt = tilt;
    _result.lowFreqEnergy = lowEnergy;
    _result.highFreqEnergy = highEnergy;

    if (_enabled && _isMuffled) {
      _result.isMuffled = true;
      _result.subBassBoostMultiplier = _subBoost;
      _result.effectiveSubBass = (subBass * _subBoost).clamp(0.0, 1.0);
      _result.noiseGateRelaxation = 0.30;
    } else {
      _result.isMuffled = false;
      _result.subBassBoostMultiplier = 1.0;
      _result.effectiveSubBass = subBass;
      _result.noiseGateRelaxation = 0.0;
    }

    return _result;
  }
}
