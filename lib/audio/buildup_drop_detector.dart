import 'dart:math' as math;

import '../core/dsp_params.dart';

/// Structural tension/climax state produced by [BuildupDropDetector].
enum BddState {
  /// Normal verse/groove — no active buildup or drop.
  steady,

  /// Rising pre-drop tension (risers / centroid climb / sub-bass strip).
  buildup,

  /// Short micro-silence or vocal cut (0.5–2 beats) right after a buildup.
  /// Keeps the detector ARMED so the upcoming drop fires with zero lag.
  preDropBreath,

  /// Confirmed structural drop impact (holds briefly after the drop edge).
  drop,
}

/// Per-frame output of [BuildupDropDetector.process].
class BddResult {
  final BddState state;

  /// True on the exact frame a drop impact is declared (one-shot edge).
  final bool dropEdge;

  /// True while in [BddState.preDropBreath] (allows effects like Flash to
  /// dip dark right before exploding ON at the drop).
  final bool isPreDropBreath;

  /// Normalized tension `[0, 1]` during buildup/breath (0 in steady).
  final double tension;

  const BddResult({
    required this.state,
    required this.dropEdge,
    required this.isPreDropBreath,
    required this.tension,
  });

  static const BddResult idle = BddResult(
    state: BddState.steady,
    dropEdge: false,
    isPreDropBreath: false,
    tension: 0.0,
  );
}

/// Pure-Dart, zero-lag buildup → pre-drop breath → drop detector (issue-143).
///
/// Motivation (168 min live v1.0.0+173 audit: `291bfbf8`, `8aba6ce7`,
/// `e61ad69e`):
/// - Legacy [MusicalSectionDetector] ran on post-AutoGain `energyLevel` (flat
///   0.42–0.55) and required 4 monotonic bar boundaries (~7.5 s), resulting in
///   `buildup_pct = 0.1–0.2%` across ~3 hours of music, and instantly reset
///   `buildup -> steady` on the very first frame of a pre-drop silence.
/// - Legacy [DropRecoveryController] measured single-frame (16 ms) deltas,
///   missing 30–50 ms kick attacks.
///
/// Design:
/// 1. Operates on pre-AutoGain `rawRms`, `subBass` (`bands[0]`), `highEnergy`
///    (`bands[4]+bands[5]`), and `spectralCentroid`.
/// 2. Detects buildups in ~1.8 s (`bdd_buildup_ms`) via sub-bass strip + high
///    frequency / centroid rise, with gentle decay on brief pauses.
/// 3. Latches through a pre-drop breath / micro-silence for up to 2.5 s
///    (`bdd_breath_hold_ms`) without resetting buildup state.
/// 4. Uses a fast-down / slow-up 150 ms rolling floor (`_floorSub`, `_floorRms`)
///    so 30–50 ms drop attacks register full surge height in 1–2 frames (<20 ms).
/// 5. Asymmetric error cost: when ARMED (`buildup` or `preDropBreath`), lower
///    drop thresholds give high recall on climaxes; when UNARMED (`steady`),
///    stricter thresholds prevent false drops during normal verses.
///
/// Dark launch: `_enabled = false` by default (`bdd_enabled`).
class BuildupDropDetector {
  bool _enabled = false;

  // Remote-configurable parameters (`bdd_*`), clamped in [applyRemoteConfig].
  double _buildupMinMs = 1800.0;
  double _breathHoldMs = 2500.0;
  double _armedSubSurge = 0.22;
  double _armedRmsSurge = 0.06;
  double _unarmedSubSurge = 0.40;
  double _unarmedRmsSurge = 0.15;
  double _refractoryMs = 4000.0;
  double _dropHoldMs = 3500.0;

  // Strict unarmed mode (`bdd_strict`, dark): an UNARMED drop needs a real
  // bass gap before the hit and a warm-up after seeding. Field: the plain
  // unarmed surge fires on every kick (2-3 false drops per 10 s), which
  // forces Flash off-grid (work/issue-145 follow-up, flash_drop_grid_test).
  bool _strict = false;
  double _strictWarmupMs = 12000.0;
  double _strictGapMs = 1200.0;
  double _seedMs = -1.0;
  double _subLowMs = 0.0;
  double _lastGapMs = 0.0;
  double _gapEndMs = -100000.0;

  // Slow baselines (frozen while armed so breakdowns don't drag them down).
  bool _seeded = false;
  double _baseRms = 0.0;
  double _baseSub = 0.0;
  double _baseHigh = 0.0;
  double _baseCentroid = 0.0;

  // Fast envelopes.
  double _fastRms = 0.0;
  double _fastSub = 0.0;
  double _fastHigh = 0.0;
  double _fastCentroid = 0.0;

  // Rolling ~150 ms floor (instant drop, slow rise) for multi-frame attacks.
  double _floorSub = 0.0;
  double _floorRms = 0.0;

  // State machine.
  BddState _state = BddState.steady;
  double _buildupMs = 0.0;
  double _breathMs = 0.0;
  double _lastNowMs = -1.0;
  double _lastDropMs = -100000.0;

  bool get enabled => _enabled;
  BddState get state => _state;
  bool get isArmed =>
      _state == BddState.buildup || _state == BddState.preDropBreath;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'bdd_enabled') ?? _enabled;
    _buildupMinMs =
        cfgDouble(cfg, 'bdd_buildup_ms')?.clamp(600.0, 6000.0) ?? _buildupMinMs;
    _breathHoldMs =
        cfgDouble(cfg, 'bdd_breath_hold_ms')?.clamp(500.0, 5000.0) ??
            _breathHoldMs;
    _armedSubSurge =
        cfgDouble(cfg, 'bdd_armed_sub')?.clamp(0.08, 0.60) ?? _armedSubSurge;
    _armedRmsSurge =
        cfgDouble(cfg, 'bdd_armed_rms')?.clamp(0.02, 0.40) ?? _armedRmsSurge;
    _unarmedSubSurge =
        cfgDouble(cfg, 'bdd_unarmed_sub')?.clamp(0.20, 0.80) ??
            _unarmedSubSurge;
    _unarmedRmsSurge =
        cfgDouble(cfg, 'bdd_unarmed_rms')?.clamp(0.05, 0.60) ??
            _unarmedRmsSurge;
    _refractoryMs =
        cfgDouble(cfg, 'bdd_refractory_ms')?.clamp(1500.0, 10000.0) ??
            _refractoryMs;
    _dropHoldMs =
        cfgDouble(cfg, 'bdd_drop_hold_ms')?.clamp(1000.0, 8000.0) ??
            _dropHoldMs;
    _strict = cfgBool(cfg, 'bdd_strict') ?? _strict;
    _strictWarmupMs =
        cfgDouble(cfg, 'bdd_strict_warmup_ms')?.clamp(0.0, 30000.0) ??
            _strictWarmupMs;
    _strictGapMs =
        cfgDouble(cfg, 'bdd_strict_gap_ms')?.clamp(500.0, 4000.0) ??
            _strictGapMs;
  }

  void reset() {
    _seeded = false;
    _baseRms = 0.0;
    _baseSub = 0.0;
    _baseHigh = 0.0;
    _baseCentroid = 0.0;
    _fastRms = 0.0;
    _fastSub = 0.0;
    _fastHigh = 0.0;
    _fastCentroid = 0.0;
    _floorSub = 0.0;
    _floorRms = 0.0;
    _state = BddState.steady;
    _buildupMs = 0.0;
    _breathMs = 0.0;
    _lastNowMs = -1.0;
    _lastDropMs = -100000.0;
    _seedMs = -1.0;
    _subLowMs = 0.0;
    _lastGapMs = 0.0;
    _gapEndMs = -100000.0;
  }

  static double _emaAlpha(double dtMs, double tauMs) =>
      1.0 - math.exp(-dtMs / tauMs);

  BddResult process({
    required double nowMs,
    required double rawRms,
    required double subBass,
    required double highEnergy,
    required double spectralCentroid,
  }) {
    if (!nowMs.isFinite ||
        !rawRms.isFinite ||
        !subBass.isFinite ||
        !highEnergy.isFinite ||
        !spectralCentroid.isFinite) {
      return BddResult.idle;
    }

    final dt = (_lastNowMs < 0.0 || nowMs < _lastNowMs)
        ? 16.67
        : (nowMs - _lastNowMs).clamp(0.0, 200.0);
    _lastNowMs = nowMs;

    final rms = rawRms.clamp(0.0, 1.0);
    final sub = subBass.clamp(0.0, 1.0);
    final high = highEnergy.clamp(0.0, 1.0);
    final cent = spectralCentroid.clamp(0.0, 1.0);

    if (!_seeded) {
      if (rms < 0.004) return BddResult.idle;
      _baseRms = rms;
      _baseSub = sub;
      _baseHigh = high;
      _baseCentroid = cent;
      _fastRms = rms;
      _fastSub = sub;
      _fastHigh = high;
      _fastCentroid = cent;
      _floorSub = sub;
      _floorRms = rms;
      _seedMs = nowMs;
      _seeded = true;
      return BddResult.idle;
    }

    // Fast envelopes.
    final aFastRms = _emaAlpha(dt, 80.0);
    final aFastSub = _emaAlpha(dt, 60.0);
    final aFastHigh = _emaAlpha(dt, 250.0);
    final aFastCent = _emaAlpha(dt, 400.0);
    _fastRms += aFastRms * (rms - _fastRms);
    _fastSub += aFastSub * (sub - _fastSub);
    _fastHigh += aFastHigh * (high - _fastHigh);
    _fastCentroid += aFastCent * (cent - _fastCentroid);

    // Compute surge against rolling floor BEFORE updating the floor upward,
    // so a 30–50 ms attack registers its full jump over the pre-hit floor.
    final subSurge = sub - _floorSub;
    final rmsSurge = rms - _floorRms;

    // Fast-down, slow-up rolling floor (~250 ms rise tau).
    final aFloorUp = _emaAlpha(dt, 250.0);
    _floorSub = sub < _floorSub ? sub : _floorSub + aFloorUp * (sub - _floorSub);
    _floorRms = rms < _floorRms ? rms : _floorRms + aFloorUp * (rms - _floorRms);

    // Update slow baselines only when steady (never while armed/dropping).
    if (_state == BddState.steady && rms >= 0.004) {
      final aBase = _emaAlpha(dt, 10000.0);
      final aCent = _emaAlpha(dt, 8000.0);
      _baseRms += aBase * (rms - _baseRms);
      _baseSub += aBase * (sub - _baseSub);
      _baseHigh += aBase * (high - _baseHigh);
      _baseCentroid += aCent * (cent - _baseCentroid);
    }

    if (!_enabled) return BddResult.idle;

    // 1. Drop trigger check (highest priority, asymmetric armed vs unarmed).
    final pastRefractory = (nowMs - _lastDropMs) >= _refractoryMs;
    final armed = isArmed;
    final bool dropHit;
    if (armed) {
      dropHit = pastRefractory &&
          subSurge >= _armedSubSurge &&
          sub >= 0.28 &&
          rmsSurge >= _armedRmsSurge &&
          rms >= math.max(0.03, _baseRms * 0.80);
    } else {
      final strictOk = !_strict ||
          ((nowMs - _seedMs) >= _strictWarmupMs &&
              (_subLowMs >= _strictGapMs ||
                  ((nowMs - _gapEndMs) <= 300.0 &&
                      _lastGapMs >= _strictGapMs)));
      dropHit = pastRefractory &&
          strictOk &&
          subSurge >= _unarmedSubSurge &&
          sub >= 0.45 &&
          rmsSurge >= _unarmedRmsSurge &&
          rms >= math.max(0.06, _baseRms * 1.25);
    }

    // Track bass gaps (raw sub below a low level) for strict mode.
    if (sub < math.max(0.10, _baseSub * 0.35)) {
      _subLowMs += dt;
    } else {
      if (_subLowMs > 0.0) {
        _lastGapMs = _subLowMs;
        _gapEndMs = nowMs;
      }
      _subLowMs = 0.0;
    }

    if (dropHit) {
      _state = BddState.drop;
      _lastDropMs = nowMs;
      _buildupMs = 0.0;
      _breathMs = 0.0;
      return const BddResult(
        state: BddState.drop,
        dropEdge: true,
        isPreDropBreath: false,
        tension: 1.0,
      );
    }

    // 2. Hold drop state briefly before returning to steady.
    if (_state == BddState.drop) {
      if ((nowMs - _lastDropMs) >= _dropHoldMs) {
        _state = BddState.steady;
      } else {
        return const BddResult(
          state: BddState.drop,
          dropEdge: false,
          isPreDropBreath: false,
          tension: 0.0,
        );
      }
    }

    // 3. Buildup / pre-drop breath state machine.
    final subStripped =
        _fastSub < math.max(0.16, _baseSub * 0.65);
    final highRising =
        _fastHigh > math.max(0.10, _baseHigh * 1.15) ||
        _fastCentroid > (_baseCentroid + 0.06);
    final energyRamp =
        _fastRms > _baseRms * 1.08 && _fastCentroid > (_baseCentroid + 0.05);
    final isBreathNow =
        rms < _baseRms * 0.55 || (_fastSub < 0.12 && _fastRms < _baseRms * 0.65);
    final isBuildingNow = !isBreathNow && ((subStripped && highRising) || energyRamp);

    if (_state == BddState.preDropBreath) {
      if (isBuildingNow) {
        // Riser resumed after a short vocal/snare gap — stay armed in buildup.
        _state = BddState.buildup;
        _breathMs = 0.0;
      } else {
        _breathMs += dt;
        if (_breathMs >= _breathHoldMs) {
          // Breath lasted too long (>2.5 s) -> real breakdown/silence, disarm.
          _state = BddState.steady;
          _buildupMs = 0.0;
          _breathMs = 0.0;
        }
      }
    } else if (_state == BddState.buildup) {
      if (isBreathNow) {
        // Classic pre-drop breath / micro-silence! Stay ARMED!
        _state = BddState.preDropBreath;
        _breathMs = 0.0;
      } else if (isBuildingNow) {
        _buildupMs = math.min(_buildupMs + dt, _buildupMinMs * 3.0);
      } else {
        // Gentle decay so a 1-beat vocal dip doesn't disarm buildup.
        _buildupMs = math.max(0.0, _buildupMs - dt * 0.5);
        if (_buildupMs <= _buildupMinMs * 0.4) {
          _state = BddState.steady;
        }
      }
    } else {
      // Steady: accumulate buildup evidence.
      if (isBuildingNow) {
        _buildupMs += dt;
        if (_buildupMs >= _buildupMinMs) {
          _state = BddState.buildup;
        }
      } else {
        _buildupMs = math.max(0.0, _buildupMs - dt * 0.75);
      }
    }

    final tension = _state == BddState.preDropBreath
        ? 1.0
        : (_buildupMs / _buildupMinMs).clamp(0.0, 1.0);

    return BddResult(
      state: _state,
      dropEdge: false,
      isPreDropBreath: _state == BddState.preDropBreath,
      tension: tension,
    );
  }
}
