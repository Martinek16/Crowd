import 'dart:math' as math;

import '../core/dsp_params.dart';

/// 7-state unified musical structure classification (issue-145).
enum UnifiedSection {
  silence,
  introCalm,
  groove,
  buildup,
  preDropBreath,
  drop,
  outro,
}

/// Immutable per-frame snapshot produced by [MusicalStateEngine] and consumed
/// by all 4 effects (`Basic`, `Pulse`, `Flow`, `Flash`) and
/// `UnifiedBrightnessEnvelope`.
class UnifiedMusicalState {
  final UnifiedSection section;
  final UnifiedSection previousSection;
  final double nowMs;
  final double sectionEnteredMs;
  final double dropEnteredMs;
  final bool isDropEdge;
  final bool isSectionChange;

  /// Perceptual loudness normalized by asymmetric 45 s P90 (`[0, 1]`).
  final double energy;

  /// Sub-bass energy (`bands[0]`, `[0, 1]`).
  final double subBass;

  /// Instant buildup tension (`[0, 1]`).
  final double tension;

  /// Asymmetric tension memory (`tau_charge=1.5*T`, `tau_hold=8*T`,
  /// `tau_release=0.5*T`) — survives 1–2 bar pre-drop silences.
  final double tensionMemory;

  /// Fused rhythmic pulse confidence (`[0, 1]`) from BeatML, bank salience, and
  /// `SingleMasterClock` phase variance.
  final double pulseConfidence;

  /// Single unified hysteresis gate (`enter >= 0.45`, `exit < 0.30`).
  final bool isRhythmic;

  /// Current tempo from `SingleMasterClock` (BPM) and beat period `T_beat` (s).
  final double bpm;
  final double beatPeriodSec;

  /// Hypermeter / phrase fields (populated in Phase 2; safe neutral defaults
  /// in Phase 1).
  final double phraseProgress;
  final double beatsToBoundary;
  final double phraseConfidence;

  /// Harmonic / HCDF fields (populated in Phase 2; `0.0` in Phase 1).
  final double harmonicFlux;
  final double chromaEntropy;

  /// Predictive drop arming score (`[0, 1]`).
  final double dropArmed;

  const UnifiedMusicalState({
    required this.section,
    required this.previousSection,
    required this.nowMs,
    required this.sectionEnteredMs,
    required this.dropEnteredMs,
    required this.isDropEdge,
    required this.isSectionChange,
    required this.energy,
    required this.subBass,
    required this.tension,
    required this.tensionMemory,
    required this.pulseConfidence,
    required this.isRhythmic,
    required this.bpm,
    required this.beatPeriodSec,
    this.phraseProgress = 0.0,
    this.beatsToBoundary = 4.0,
    this.phraseConfidence = 0.0,
    this.harmonicFlux = 0.0,
    this.chromaEntropy = 0.0,
    this.dropArmed = 0.0,
  });

  double get timeInSectionSec =>
      math.max(0.0, (nowMs - sectionEnteredMs) / 1000.0);

  double get timeSinceDropSec =>
      dropEnteredMs < 0.0 ? 999.0 : math.max(0.0, (nowMs - dropEnteredMs) / 1000.0);

  static const UnifiedMusicalState initial = UnifiedMusicalState(
    section: UnifiedSection.silence,
    previousSection: UnifiedSection.silence,
    nowMs: 0.0,
    sectionEnteredMs: 0.0,
    dropEnteredMs: -1.0,
    isDropEdge: false,
    isSectionChange: false,
    energy: 0.0,
    subBass: 0.0,
    tension: 0.0,
    tensionMemory: 0.0,
    pulseConfidence: 0.0,
    isRhythmic: false,
    bpm: 120.0,
    beatPeriodSec: 0.5,
  );
}

/// Single unified musical state engine replacing the 5 independent `NO PULSE`
/// detectors and disconnected `BuildupDropDetector` of v179 (issue-145).
///
/// Pure Dart, deterministic, beat-relative timing (`T_beat = 60 / BPM`).
class MusicalStateEngine {
  bool _enabled = false;

  // Asymmetric 45 s P90 perceptual loudness normalizer (90 buckets @ 0.5 s).
  static const int _p90Buckets = 90;
  static const double _p90BucketMs = 500.0;
  final List<double> _p90Ring = List<double>.filled(_p90Buckets, 0.0);
  int _p90Index = 0;
  int _p90Filled = 0;
  double _p90BucketAccumMs = 0.0;
  double _p90BucketPeak = 0.0;
  double _p90Ref = 0.12;

  // Envelopes & baselines.
  double _energy = 0.0;
  double _fastSub = 0.0;
  double _floorSub = 0.0;
  double _baseSub = 0.0;
  double _fastHigh = 0.0;
  double _baseHigh = 0.0;
  double _fastCentroid = 0.5;
  double _baseCentroid = 0.5;
  double _baseEnergy = 0.3;
  bool _seeded = false;

  // Tension & asymmetric memory.
  double _tension = 0.0;
  double _tensionMemory = 0.0;

  // Pulse confidence & single hysteresis gate.
  double _pulseConf = 0.0;
  bool _isRhythmic = false;

  // 7-state machine timers.
  UnifiedSection _section = UnifiedSection.silence;
  UnifiedSection _prevSection = UnifiedSection.silence;
  double _sectionEnteredMs = 0.0;
  double _dropEnteredMs = -1.0;
  double _lastNowMs = -1.0;
  double _silenceAccumSec = 0.0;
  double _buildupAccumSec = 0.0;
  double _breathElapsedSec = 0.0;
  double _outroAccumSec = 0.0;
  double _lastDropMs = -100000.0;

  UnifiedMusicalState _lastState = UnifiedMusicalState.initial;

  bool get enabled => _enabled;
  UnifiedMusicalState get state => _lastState;
  double get breathElapsedSec => _breathElapsedSec;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'ums_enabled') ?? _enabled;
  }

  void reset() {
    for (var i = 0; i < _p90Buckets; i++) {
      _p90Ring[i] = 0.0;
    }
    _p90Index = 0;
    _p90Filled = 0;
    _p90BucketAccumMs = 0.0;
    _p90BucketPeak = 0.0;
    _p90Ref = 0.12;
    _energy = 0.0;
    _fastSub = 0.0;
    _floorSub = 0.0;
    _baseSub = 0.0;
    _fastHigh = 0.0;
    _baseHigh = 0.0;
    _fastCentroid = 0.5;
    _baseCentroid = 0.5;
    _baseEnergy = 0.3;
    _seeded = false;
    _tension = 0.0;
    _tensionMemory = 0.0;
    _pulseConf = 0.0;
    _isRhythmic = false;
    _section = UnifiedSection.silence;
    _prevSection = UnifiedSection.silence;
    _sectionEnteredMs = 0.0;
    _dropEnteredMs = -1.0;
    _lastNowMs = -1.0;
    _silenceAccumSec = 0.0;
    _buildupAccumSec = 0.0;
    _breathElapsedSec = 0.0;
    _outroAccumSec = 0.0;
    _lastDropMs = -100000.0;
    _lastState = UnifiedMusicalState.initial;
  }

  static double _alpha(double dtSec, double tauSec) =>
      tauSec <= 1e-6 ? 1.0 : 1.0 - math.exp(-dtSec / tauSec);

  UnifiedMusicalState update({
    required double nowMs,
    required double rawRms,
    required double subBass,
    required double highEnergy,
    required double spectralCentroid,
    required double bpm,
    required double bmlConfidence,
    required double bankSalience,
    required double clockPhaseVariance,
    double phraseProgress = 0.0,
    double beatsToBoundary = 4.0,
    double phraseConfidence = 0.0,
    double harmonicFlux = 0.0,
    double chromaEntropy = 0.0,
    double? externalTension,
    double? outroScore,
    double? preDropScore,
  }) {
    if (!nowMs.isFinite) return _lastState;
    final dtSec = (_lastNowMs < 0.0 || nowMs < _lastNowMs)
        ? 0.01667
        : ((nowMs - _lastNowMs) / 1000.0).clamp(0.0, 0.25);
    _lastNowMs = nowMs;

    final safeBpm = bpm.isFinite ? bpm.clamp(50.0, 200.0) : 120.0;
    final tBeat = 60.0 / safeBpm;

    final rms = rawRms.isFinite ? rawRms.clamp(0.0, 1.0) : 0.0;
    final sub = subBass.isFinite ? subBass.clamp(0.0, 1.0) : 0.0;
    final high = highEnergy.isFinite ? highEnergy.clamp(0.0, 1.0) : 0.0;
    final cent =
        spectralCentroid.isFinite ? spectralCentroid.clamp(0.0, 1.0) : 0.5;

    // 1. Asymmetric 45 s P90 perceptual loudness normalizer.
    final rawLoudness = 0.65 * rms + 0.35 * sub;
    if (rawLoudness > _p90BucketPeak) _p90BucketPeak = rawLoudness;
    _p90BucketAccumMs += dtSec * 1000.0;
    if (_p90BucketAccumMs >= _p90BucketMs) {
      _p90BucketAccumMs -= _p90BucketMs;
      if (_p90BucketPeak > 0.004) {
        _p90Ring[_p90Index] = _p90BucketPeak;
        _p90Index = (_p90Index + 1) % _p90Buckets;
        if (_p90Filled < _p90Buckets) _p90Filled++;
        _recomputeP90();
      }
      _p90BucketPeak = 0.0;
    }
    final normEnergy = (rawLoudness / math.max(_p90Ref, 0.025)).clamp(0.0, 1.0);
    final aE = normEnergy > _energy
        ? _alpha(dtSec, 0.06)
        : _alpha(dtSec, 0.25);
    _energy += aE * (normEnergy - _energy);

    // Seed baselines on first audible frame.
    if (!_seeded && rms >= 0.004) {
      _fastSub = sub;
      _floorSub = sub;
      _baseSub = sub;
      _fastHigh = high;
      _baseHigh = high;
      _fastCentroid = cent;
      _baseCentroid = cent;
      _baseEnergy = math.max(0.25, _energy);
      _seeded = true;
    }

    // Fast spectral envelopes & rolling sub-bass floor (for multi-frame attacks).
    _fastSub += _alpha(dtSec, 0.06) * (sub - _fastSub);
    _fastHigh += _alpha(dtSec, 0.25) * (high - _fastHigh);
    _fastCentroid += _alpha(dtSec, 0.40) * (cent - _fastCentroid);

    final subSurge = sub - _floorSub;
    _floorSub = sub < _floorSub
        ? sub
        : _floorSub + _alpha(dtSec, 0.25) * (sub - _floorSub);

    // Slow baselines (frozen while armed in buildup / preDropBreath).
    if (_section != UnifiedSection.buildup &&
        _section != UnifiedSection.preDropBreath &&
        rms >= 0.004) {
      final aBase = _alpha(dtSec, 10.0);
      _baseSub += aBase * (sub - _baseSub);
      _baseHigh += aBase * (high - _baseHigh);
      _baseCentroid += _alpha(dtSec, 8.0) * (cent - _baseCentroid);
      _baseEnergy += aBase * (_energy - _baseEnergy);
    }

    // 2. Single fused pulseConfidence R in [0, 1] + hysteresis (0.45 / 0.30).
    final bmlC = bmlConfidence.isFinite ? bmlConfidence.clamp(0.0, 1.0) : 0.0;
    final salNorm = bankSalience.isFinite
        ? ((bankSalience - 1.2) / 3.0).clamp(0.0, 1.0)
        : 0.0;
    final clkTerm = clockPhaseVariance.isFinite
        ? (1.0 / (1.0 + 25.0 * math.max(0.0, clockPhaseVariance)))
        : 0.0;
    final rawPulseConf =
        (0.50 * bmlC + 0.25 * salNorm + 0.25 * clkTerm).clamp(0.0, 1.0);
    // Cold-start fast-track: enter groove in <0.5 s on rhythmic songs while
    // keeping ballads/piano (rawPulseConf < 0.25) 100% calm.
    final fastTrack =
        (_section == UnifiedSection.silence ||
            _section == UnifiedSection.introCalm) &&
        rawPulseConf >= 0.45 &&
        _energy >= 0.30;
    final pulseTau = fastTrack ? 0.08 : 0.35;
    _pulseConf += _alpha(dtSec, pulseTau) * (rawPulseConf - _pulseConf);

    if (!_isRhythmic && _pulseConf >= 0.45) {
      _isRhythmic = true;
    } else if (_isRhythmic && _pulseConf < 0.30) {
      _isRhythmic = false;
    }

    // 3. Tension & asymmetric tensionMemory.
    final subVacuum =
        (1.0 - (_fastSub / math.max(_baseSub, 0.12))).clamp(0.0, 1.0);
    final highLift =
        ((_fastHigh - _baseHigh) / math.max(_baseHigh, 0.12)).clamp(0.0, 1.0);
    final centLift = ((_fastCentroid - _baseCentroid) / 0.12).clamp(0.0, 1.0);
    final fallbackTension =
        (0.40 * subVacuum + 0.35 * centLift + 0.25 * highLift).clamp(0.0, 1.0);
    final targetTension = (externalTension != null && externalTension.isFinite)
        ? externalTension.clamp(0.0, 1.0)
        : fallbackTension;
    _tension += _alpha(dtSec, 0.25) * (targetTension - _tension);

    // Asymmetric tensionMemory:
    //   charge fast (1.5 * T_beat), hold slow through preDropBreath (8 * T_beat),
    //   release fast on drop/outro (0.5 * T_beat).
    if (_section == UnifiedSection.drop || _section == UnifiedSection.outro) {
      _tensionMemory += _alpha(dtSec, 0.5 * tBeat) * (0.0 - _tensionMemory);
    } else if (_tension > _tensionMemory) {
      _tensionMemory +=
          _alpha(dtSec, 1.5 * tBeat) * (_tension - _tensionMemory);
    } else {
      final holdTau = (_section == UnifiedSection.preDropBreath ||
              _section == UnifiedSection.buildup)
          ? 8.0 * tBeat
          : 4.0 * tBeat;
      _tensionMemory += _alpha(dtSec, holdTau) * (_tension - _tensionMemory);
    }
    _tensionMemory = _tensionMemory.clamp(0.0, 1.0);

    // Predictive drop arming score P_drop.
    final nearBoundary = beatsToBoundary <= 1.5 ? 1.0 : 0.0;
    final dropArmed = (_tensionMemory *
            (0.45 + 0.55 * phraseConfidence.clamp(0.0, 1.0) * nearBoundary))
        .clamp(0.0, 1.0);

    // 4. 7-State MusicalSection transitions.
    final prev = _section;
    var next = _section;
    var dropEdge = false;

    final refractorySec = (6.0 * tBeat).clamp(2.5, 5.0);
    final pastDropRefractory =
        ((nowMs - _lastDropMs) / 1000.0) >= refractorySec;
    final sharpSubCut =
        (_energy < _baseEnergy * 0.55 && _fastSub < 0.16) ||
        (_energy < 0.22 && _fastHigh < 0.20);

    // Silence check (2.0 s entry, instant exit >= 0.10) — never interrupts
    // an active preDropBreath before its beat-scaled max duration!
    if (_energy < 0.06) {
      _silenceAccumSec += dtSec;
    } else {
      _silenceAccumSec = 0.0;
    }

    final breathMaxSec = (8.0 * tBeat).clamp(2.5, 5.5);

    if (_section == UnifiedSection.silence) {
      if (_energy >= 0.10) {
        next = _isRhythmic ? UnifiedSection.groove : UnifiedSection.introCalm;
      }
    } else if (_silenceAccumSec >= 2.0 &&
        _section != UnifiedSection.preDropBreath) {
      next = UnifiedSection.silence;
    } else {
      // Check drop impact from buildup / preDropBreath (or high-armed groove).
      final armedForDrop = _section == UnifiedSection.buildup ||
          _section == UnifiedSection.preDropBreath;
      final atBoundary = beatsToBoundary.abs() <= 0.20 ||
          (phraseConfidence > 0.4 && beatsToBoundary <= 0.25);
      final dropHit = pastDropRefractory &&
          ((armedForDrop &&
                  subSurge > 0.35 &&
                  normEnergy > 0.65 &&
                  sub >= 0.28) ||
              (armedForDrop &&
                  (dropArmed > 0.65 || atBoundary) &&
                  subSurge > 0.22 &&
                  normEnergy > 0.55 &&
                  sub >= 0.25));

      if (dropHit) {
        next = UnifiedSection.drop;
        dropEdge = true;
        _dropEnteredMs = nowMs;
        _lastDropMs = nowMs;
        _buildupAccumSec = 0.0;
        _breathElapsedSec = 0.0;
        _outroAccumSec = 0.0;
      } else {
        switch (_section) {
          case UnifiedSection.drop:
            final minDropHoldSec = 8.0 * tBeat;
            if (((nowMs - _dropEnteredMs) / 1000.0) >= minDropHoldSec) {
              next = _isRhythmic
                  ? UnifiedSection.groove
                  : UnifiedSection.introCalm;
            }
            break;

          case UnifiedSection.preDropBreath:
            _breathElapsedSec += dtSec;
            if (_breathElapsedSec >= breathMaxSec) {
              // Timed out without drop -> disarm cleanly to introCalm or outro.
              next = (outroScore != null && outroScore > 0.62)
                  ? UnifiedSection.outro
                  : UnifiedSection.introCalm;
              _breathElapsedSec = 0.0;
              _buildupAccumSec = 0.0;
            } else if (!sharpSubCut && _tension > 0.48) {
              // Riser resumed after a short breath.
              next = UnifiedSection.buildup;
              _breathElapsedSec = 0.0;
            }
            break;

          case UnifiedSection.buildup:
            if (sharpSubCut) {
              // Classic pre-drop silence/breath: stay ARMED, never drop to calm!
              next = UnifiedSection.preDropBreath;
              _breathElapsedSec = 0.0;
            } else if (_tension < 0.25 && _tensionMemory < 0.30) {
              next = _isRhythmic
                  ? UnifiedSection.groove
                  : UnifiedSection.introCalm;
              _buildupAccumSec = 0.0;
            }
            break;

          case UnifiedSection.groove:
            if (preDropScore != null &&
                outroScore != null &&
                preDropScore > 0.55 &&
                preDropScore > outroScore &&
                sharpSubCut) {
              next = UnifiedSection.preDropBreath;
              _breathElapsedSec = 0.0;
            } else if (sharpSubCut && _tensionMemory > 0.55) {
              next = UnifiedSection.preDropBreath;
              _breathElapsedSec = 0.0;
            } else if (_tension > 0.42) {
              _buildupAccumSec += dtSec;
              if (_buildupAccumSec >= 2.0 * tBeat) {
                next = UnifiedSection.buildup;
              }
            } else {
              _buildupAccumSec = math.max(0.0, _buildupAccumSec - dtSec * 0.5);
              // Outro check (Phase 2 classifier if supplied, else Phase 1 guard).
              final isOutroNow = (outroScore != null && preDropScore != null)
                  ? (outroScore > 0.62 && preDropScore < 0.30)
                  : (_tensionMemory < 0.30 &&
                      _energy < _baseEnergy * 0.68 &&
                      _fastCentroid < _baseCentroid - 0.04);
              if (isOutroNow) {
                _outroAccumSec += dtSec;
                if (_outroAccumSec >= 2.5) {
                  next = UnifiedSection.outro;
                }
              } else {
                _outroAccumSec = math.max(0.0, _outroAccumSec - dtSec);
                final dwellSec = (nowMs - _sectionEnteredMs) / 1000.0;
                if (dwellSec >= 3.0 &&
                    (!_isRhythmic ||
                        (_energy < 0.30 && _tensionMemory < 0.30))) {
                  next = UnifiedSection.introCalm;
                }
              }
            }
            break;

          case UnifiedSection.introCalm:
            if (_tension > 0.42) {
              _buildupAccumSec += dtSec;
              if (_buildupAccumSec >= 2.0 * tBeat) {
                next = UnifiedSection.buildup;
              }
            } else {
              _buildupAccumSec = math.max(0.0, _buildupAccumSec - dtSec * 0.5);
              final isOutroNow = (outroScore != null && preDropScore != null)
                  ? (outroScore > 0.62 && preDropScore < 0.30)
                  : false;
              if (isOutroNow) {
                _outroAccumSec += dtSec;
                if (_outroAccumSec >= 2.5) next = UnifiedSection.outro;
              } else {
                _outroAccumSec = 0.0;
                if (_isRhythmic && _energy >= 0.35) {
                  next = UnifiedSection.groove;
                }
              }
            }
            break;

          case UnifiedSection.outro:
            if (_energy >= 0.50 && _isRhythmic) {
              next = UnifiedSection.groove;
              _outroAccumSec = 0.0;
            }
            break;

          case UnifiedSection.silence:
            break;
        }
      }
    }

    final changed = next != prev;
    if (changed) {
      _prevSection = prev;
      _section = next;
      _sectionEnteredMs = nowMs;
    }

    _lastState = UnifiedMusicalState(
      section: _section,
      previousSection: _prevSection,
      nowMs: nowMs,
      sectionEnteredMs: _sectionEnteredMs,
      dropEnteredMs: _dropEnteredMs,
      isDropEdge: dropEdge,
      isSectionChange: changed,
      energy: _energy,
      subBass: sub,
      tension: _tension,
      tensionMemory: _tensionMemory,
      pulseConfidence: _pulseConf,
      isRhythmic: _isRhythmic,
      bpm: safeBpm,
      beatPeriodSec: tBeat,
      phraseProgress: phraseProgress,
      beatsToBoundary: beatsToBoundary,
      phraseConfidence: phraseConfidence,
      harmonicFlux: harmonicFlux,
      chromaEntropy: chromaEntropy,
      dropArmed: dropArmed,
    );
    return _lastState;
  }

  void _recomputeP90() {
    if (_p90Filled <= 0) return;
    final copy = _p90Ring.sublist(0, _p90Filled)..sort();
    final idx = ((_p90Filled - 1) * 0.90).round().clamp(0, _p90Filled - 1);
    final p90 = copy[idx];
    // Asymmetric smoothing: adapts fast upward (club peak), slow downward.
    final alpha = p90 > _p90Ref ? 0.35 : 0.08;
    _p90Ref = (_p90Ref + alpha * (p90 - _p90Ref)).clamp(0.025, 1.0);
  }
}
