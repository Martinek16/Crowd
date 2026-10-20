import 'dart:math';
import 'package:crowd/core/dsp_params.dart';

/// Output result of the drop recovery controller.
class DropRecoveryResult {
  final bool triggered;
  final double snapTimestampMs;
  final double subBassDelta;
  final double rmsDelta;

  const DropRecoveryResult({
    required this.triggered,
    required this.snapTimestampMs,
    required this.subBassDelta,
    required this.rmsDelta,
  });
}

/// Instantaneous drop recovery controller for post-breakdown phase alignment.
///
/// Motivation:
/// In dance music, festival tracks, and EDM, extended breakdowns strip away the
/// kick drum and sub-bass for 8–32 bars. During this time, the beat tracking
/// flywheel enters COAST or DRIFTING state, slowly accumulating phase uncertainty.
///
/// When the drop hits, a massive sub-bass kick arrives simultaneously across the venue.
/// Proportional-only PLL phase tracking takes 2 to 4 beats to converge back onto the beat,
/// causing the visuals to stutter or flash off-beat on the single most anticipated
/// moment of the song: the first beat of the drop.
///
/// This controller detects the signature of a breakdown-to-drop transition:
/// 1. A sustained period of calm, breakdown, or missing sub-bass ($\ge drop\_calm\_ms$, default 1200 ms).
/// 2. An abrupt, violent transient in both sub-bass ($\Delta sub \ge drop\_sub\_thresh$)
///    and overall RMS ($\Delta rms \ge drop\_rms\_thresh$).
/// 3. Immediate phase snap trigger dispatched to align the visual beat clock precisely
///    with the physical drop impact.
/// 4. A refractory lockout ($\ge drop\_refractory\_ms$, default 2000 ms) to prevent
///    re-triggering on subsequent normal beats of the drop.
///
/// Dark-launched: disabled by default (_enabled = false), activated fleet-side via
/// `drop_rec_enabled=1` in remote config.
class DropRecoveryController {
  bool _enabled = false;

  /// Duration in ms that music must remain calm/in breakdown before qualifying for drop snap.
  double _calmMsThreshold = 1200.0;

  /// Sub-bass surge delta threshold required to declare the drop.
  double _subThresh = 0.45;

  /// RMS envelope surge delta threshold required to declare the drop.
  double _rmsThresh = 0.35;

  /// Refractory period in ms after a drop trigger during which no new snaps can fire.
  double _refractoryMs = 2000.0;

  // Internal state
  double _accumulatedCalmMs = 0.0;
  double _lastNowMs = -1.0;
  double _lastTriggerMs = -100000.0;
  double _prevSubBass = 0.0;
  double _prevRms = 0.0;

  bool get enabled => _enabled;
  double get calmMsThreshold => _calmMsThreshold;
  double get subThresh => _subThresh;
  double get rmsThresh => _rmsThresh;
  double get refractoryMs => _refractoryMs;
  double get accumulatedCalmMs => _accumulatedCalmMs;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'drop_rec_enabled') ?? _enabled;
    _calmMsThreshold =
        cfgDouble(cfg, 'drop_calm_ms')?.clamp(500.0, 5000.0) ??
            _calmMsThreshold;
    _subThresh =
        cfgDouble(cfg, 'drop_sub_thresh')?.clamp(0.20, 0.80) ?? _subThresh;
    _rmsThresh =
        cfgDouble(cfg, 'drop_rms_thresh')?.clamp(0.10, 0.80) ?? _rmsThresh;
    _refractoryMs =
        cfgDouble(cfg, 'drop_refractory_ms')?.clamp(1000.0, 5000.0) ??
            _refractoryMs;
  }

  /// Clears internal state and resets tracking deterministically.
  void reset() {
    _accumulatedCalmMs = 0.0;
    _lastNowMs = -1.0;
    _lastTriggerMs = -100000.0;
    _prevSubBass = 0.0;
    _prevRms = 0.0;
  }

  /// Processes frame dynamics and detects breakdown-to-drop transition.
  DropRecoveryResult process({
    required double subBass,
    required double rms,
    required bool isCalmOrBreakdown,
    required double nowMs,
  }) {
    final double dt = (_lastNowMs < 0.0) ? 20.0 : (nowMs - _lastNowMs).clamp(0.0, 200.0);
    _lastNowMs = nowMs;

    // Track calm / breakdown duration
    if (isCalmOrBreakdown || subBass < 0.15) {
      _accumulatedCalmMs += dt;
    } else {
      // Faster decay when loud non-transient audio plays
      _accumulatedCalmMs = max(0.0, _accumulatedCalmMs - dt * 2.0);
    }

    final double deltaSub = subBass - _prevSubBass;
    final double deltaRms = rms - _prevRms;

    _prevSubBass = subBass;
    _prevRms = rms;

    bool triggered = false;

    if (_enabled) {
      final bool hadCalmHistory = _accumulatedCalmMs >= _calmMsThreshold;
      final bool meetsSurge = (deltaSub >= _subThresh) && (deltaRms >= _rmsThresh);
      final bool pastRefractory = (nowMs - _lastTriggerMs) >= _refractoryMs;

      if (hadCalmHistory && meetsSurge && pastRefractory) {
        triggered = true;
        _lastTriggerMs = nowMs;
        _accumulatedCalmMs = 0.0;
      }
    }

    return DropRecoveryResult(
      triggered: triggered,
      snapTimestampMs: triggered ? nowMs : -1.0,
      subBassDelta: deltaSub,
      rmsDelta: deltaRms,
    );
  }
}
