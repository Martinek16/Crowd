import 'dart:math' as math;

import 'section_level.dart' show DynRate;

/// Operating mode of [PulseV2Engine].
enum PulseV2Mode {
  /// Confident rhythmic pulse: core pops on beat, rings spawn on the grid.
  pulse,

  /// Beat lost: 2-bar flywheel coast with decaying pop and alpha.
  coast,

  /// Extended NO PULSE: calm 4 s core breathing + 1 slow ring every 4 s.
  breathing,

  /// Silence: slow 8 s core breathing + 1 resting ring at 0.6 * R_max.
  silence,
}

/// One ring owned by [PulseV2Engine].
///
/// Parameters are frozen at spawn so section/stride/BPM transitions never
/// cause a mid-flight ring to jump or vanish. All radii and widths are
/// normalized to the screen's shortest side `S` (`R_max = 0.47`).
class PulseV2Ring {
  PulseV2Ring({
    required this.emitMs,
    required this.lifeMs,
    required this.ease,
    required this.w0,
    required this.alpha0,
    required this.rStart,
    required this.accent,
  });

  final double emitMs;
  final double lifeMs;
  final double ease;
  final double w0;
  final double alpha0;
  final double rStart;
  final bool accent;

  /// Maximum normalized radius (`0.47 * S`) — ring stays fully inside screen.
  static const double rMax = 0.47;

  /// Minimum normalized ring width (`0.018 * S`).
  static const double minWidthNorm = 0.018;

  /// Normalized lifetime progress `u` in `[0, 1]`. Values >= 1 mean expired.
  double progress(double nowMs) {
    if (lifeMs <= 0) return 1.0;
    return ((nowMs - emitMs) / lifeMs).clamp(0.0, 1.0);
  }

  /// Ease-out curve `1 - (1 - u)^p`.
  double eased(double u) => 1.0 - math.pow(1.0 - u.clamp(0.0, 1.0), ease);

  /// Normalized ring center radius `r(u)` from `rStart` to `rMax`.
  double radiusNorm(double u) {
    final e = eased(u);
    return rStart + (rMax - rStart) * e;
  }

  /// Normalized stroke width `w(u)` — thins as the ring expands so a 2D
  /// circular wavefront stays physically grounded and keeps total screen
  /// luminance peaking on the beat (for 5–20 m viewing).
  double widthNorm(double u) {
    final e = eased(u);
    final raw = w0 * (1.0 - 0.72 * e);
    return raw < minWidthNorm ? minWidthNorm : raw;
  }

  /// Ring opacity `alpha(u)`: starts at `alpha0` (emerging seamlessly from the
  /// core), decays gently as it expands, and fades cleanly to 0 in the last
  /// 40–45 % of its life via smoothstep.
  double alpha(double u) {
    final uc = u.clamp(0.0, 1.0);
    if (uc >= 1.0) return 0.0;
    final e = eased(uc);
    // Gentle expansion attenuation keeps 2*pi*r*w*alpha monotonically
    // non-increasing after impact, followed by smoothstep fade-out to 0.
    final expandDecay = 1.0 - 0.42 * e;
    final fade = 1.0 - _smoothstep(0.55, 1.0, uc);
    return (alpha0 * expandDecay * fade).clamp(0.0, 1.0);
  }

  /// Normalized area-weighted brightness contribution `alpha * 2*pi*r*w`
  /// (in units of `S^2`) at time [nowMs].
  double luminanceContribution(double nowMs) {
    final u = progress(nowMs);
    if (u >= 1.0) return 0.0;
    final r = radiusNorm(u);
    final w = widthNorm(u);
    final a = alpha(u);
    return a * 2.0 * math.pi * r * w;
  }

  static double _smoothstep(double edge0, double edge1, double x) {
    if (x <= edge0) return 0.0;
    if (x >= edge1) return 1.0;
    final t = (x - edge0) / (edge1 - edge0);
    return t * t * (3.0 - 2.0 * t);
  }
}

/// Pure-Dart, deterministic engine for Pulse v2 (issue-129, dark `pe_v2`).
///
/// Hybrid core + phase-clocked rings:
/// - **Core**: always visible in every frame and every state (pulse, coast,
///   breathing, silence). Pure function of interval phase `phaseI` (small
///   anticipation contraction in the last 15 %, Broca-Sulzer pop `exp(-dt/90)`
///   on hit).
/// - **Rings**: spawned on the `ShowClock` (or host `syncTick`) beat grid
///   (`beatIdx % stride == 0`) with parameters frozen at spawn so transitions
///   never cause mid-flight jumps or forced evictions. Rings land at
///   `R_max = 0.47 * S` and fade smoothly into the background.
/// - **Safety**: hard >= 400 ms spawn spacing (>= 500 ms for saturated red B),
///   <= 3 concurrent rings, WCAG background luminance delta < 0.08.
///
/// Zero Flutter imports, injected `nowMs`, deterministic.
class PulseV2Engine {
  /// `pe_v2` (dark, default OFF).
  bool _enabled = false;

  /// `pe_v2_bg` (dark, default OFF): subtle A->B background pulse clamped to
  /// WCAG relative luminance delta < 0.08.
  bool _bgEnabled = false;

  // Hard safety floors (WCAG 2.3.1 / ITU-R BT.1702).
  static const int minSpawnGapMs = 400;
  static const int minSpawnGapRedMs = 500;
  static const int maxRings = 3;
  static const double maxBgLuminanceDelta = 0.08;

  // Core geometry constants (normalized to shortest side S).
  static const double minCoreRadiusNorm = 0.07;
  static const double restingRingRadius = 0.60 * PulseV2Ring.rMax;
  static const double restingRingWidth = 0.036;
  static const double restingRingAlpha = 0.40;

  // Loss-of-pulse / recovery hysteresis constants.
  static const double _lossConfThreshold = 0.35;
  static const double _recoverConfThreshold = 0.55;
  static const double _lossHoldMs = 2000.0;
  static const double _breathingTransitionMs = 1500.0;
  static const double _breathingPeriodMs = 4000.0;
  static const double _silencePeriodMs = 8000.0;

  // Active rings (always <= 3, iterated by index with zero allocations).
  final List<PulseV2Ring> _rings = <PulseV2Ring>[];

  // Mode and hysteresis state.
  PulseV2Mode _mode = PulseV2Mode.silence;
  bool _everHadPulse = false;
  double _lowConfSinceMs = -1.0;
  int _recoveryBeats = 0;
  int _recoveryWaitBeats = 0;

  // Coast / breathing state.
  double _coastStartMs = -1.0;
  double _coastDurationMs = 4000.0;
  double _coastNextEmitMs = -1.0;
  double _breathStartMs = -1.0;
  double _breathFromCore = 0.13;
  double _lastBreathRingMs = -100000.0;

  // Rhythm & stride state (stride updated only on downbeat).
  int _stride = 1;
  bool _strideSet = false;
  int _dropLeft = 0;
  int _localBeatCount = 0;
  int _lastSeenBeatIdx = -1;
  double _lastBpm = 120.0;
  double _lastIntervalMs = 500.0;
  DynRate _lastSection = DynRate.normal;
  double _lastSpawnMs = -100000.0;

  // Last hit state for core pop & bg pulse.
  double _lastHitMs = -100000.0;
  double _lastPopAmp = 0.25;
  double _lastEnergyPrime = 0.5;
  double _phaseI = 0.0;
  double _clockMs = 0.0;
  bool _clockSeeded = false;

  // Evaluated frame outputs (updated on onFrame and advanceRender).
  double _coreRadiusNorm = 0.14;
  double _bgMix = 0.0;

  bool get enabled => _enabled;
  bool get bgEnabled => _bgEnabled;
  PulseV2Mode get mode => _mode;
  int get stride => _stride;
  double get intervalMs => _lastIntervalMs;
  double get coreRadiusNorm => _coreRadiusNorm;
  double get bgMix => _bgEnabled ? _bgMix : 0.0;
  int get activeRingCount => _rings.length;
  List<PulseV2Ring> get rings => _rings;
  double get renderNowMs => _clockMs;
  bool get hasRestingRing =>
      _mode == PulseV2Mode.silence && _rings.length < maxRings;

  /// Apply remote config (`pe_v2`, `pe_v2_bg`). Missing/null keys keep current
  /// values; both default OFF (dark launch).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final v2 = (cfg['pe_v2'] as num?)?.toDouble();
    if (v2 != null && !v2.isNaN) _enabled = v2 >= 0.5;
    final bg = (cfg['pe_v2_bg'] as num?)?.toDouble();
    if (bg != null && !bg.isNaN) _bgEnabled = bg >= 0.5;
  }

  /// Stretch post-AGC energy (~0.40..0.60) into `[0, 1]` for subtle modulation.
  static double stretchEnergy(double energy) {
    if (!energy.isFinite) return 0.5;
    return ((energy - 0.40) / 0.20).clamp(0.0, 1.0);
  }

  /// Minimum interval in ms for [section] and [saturatedRedB].
  static double minIntervalFor(DynRate section, {bool saturatedRedB = false}) {
    final base = switch (section) {
      DynRate.quiet => 800.0,
      DynRate.normal => 450.0,
      DynRate.drop => 400.0,
    };
    final hard =
        saturatedRedB ? minSpawnGapRedMs.toDouble() : minSpawnGapMs.toDouble();
    return base > hard ? base : hard;
  }

  /// Choose stride in `{1, 2, 4}` for [bpm] and [section].
  ///
  /// Above 170 BPM (often double-time), enforces half-time (`stride >= 2`).
  static int strideFor(
    double bpm,
    DynRate section, {
    bool saturatedRedB = false,
  }) {
    final safeBpm = (bpm.isFinite && bpm > 0) ? bpm : 120.0;
    final beatMs = 60000.0 / safeBpm;
    final floor = minIntervalFor(section, saturatedRedB: saturatedRedB);
    final minStride = safeBpm > 170.0 ? 2 : 1;
    for (final s in const [1, 2, 4]) {
      if (s < minStride) continue;
      if (s * beatMs >= floor) return s;
    }
    return 4;
  }

  /// Ring lifetime in ms for [intervalMs] and [section]:
  /// `T = clamp(n * I, 700, 2800)` capped at `2.95 * I` so at most 3 rings
  /// ever overlap without forced eviction.
  static double lifetimeFor(double intervalMs, DynRate section) {
    final n = switch (section) {
      DynRate.quiet => 1.5,
      DynRate.normal => 2.0,
      DynRate.drop => 3.0,
    };
    final raw = (n * intervalMs).clamp(700.0, 2800.0);
    // Hard ceiling below 3 intervals ensures ring 0 has expired before ring 3
    // spawns, guaranteeing <= 3 concurrent rings with zero evictions.
    final cap = 2.95 * intervalMs;
    return raw < cap ? raw : cap;
  }

  /// Ease-out exponent `p` in `[2.2, 3.0]` derived from tempo (`beatMs`).
  static double easeForBeatMs(double beatMs) {
    final t = ((beatMs - 400.0) / 600.0).clamp(0.0, 1.0);
    return 2.2 + 0.8 * t;
  }

  /// Process one analyzed audio / conductor frame at injected [nowMs].
  ///
  /// Returns `true` ONLY when a confident-pulse beat ring was spawned (for
  /// `emitVisualEvent('pu', leadMs)` telemetry — never in NO PULSE or silence).
  bool onFrame({
    required int nowMs,
    required bool isSilent,
    required bool isConfidentPulse,
    required double bpmConfidence,
    required double bpm,
    required bool beatEdge,
    required bool downbeatEdge,
    required bool dropEdge,
    required bool isAccentBeat,
    required bool isSecondaryAccent,
    required int beatIdx,
    required double beatPhase,
    required DynRate section,
    required double energy,
    bool saturatedRedB = false,
    bool allowBeatIdxStep = false,
  }) {
    final rawNow = nowMs.toDouble();
    // Single monotonic clock: never move backwards when 60-120 Hz render
    // interpolation ran slightly ahead of a jittered 30 Hz audio timestamp.
    final now = !_clockSeeded ? rawNow : (rawNow > _clockMs ? rawNow : _clockMs);
    _clockSeeded = true;
    _clockMs = now;
    _lastSection = section;
    _lastEnergyPrime = stretchEnergy(energy);
    if (bpm.isFinite && bpm > 20.0 && bpm <= 300.0) {
      _lastBpm = bpm;
    }

    _pruneExpired(now);

    // 1. Silence handling.
    if (isSilent) {
      _mode = PulseV2Mode.silence;
      _lowConfSinceMs = -1.0;
      _recoveryBeats = 0;
      _recoveryWaitBeats = 0;
      _dropLeft = 0;
      _updateCoreAndBg(now);
      return false;
    }

    // 2. Detect beat trigger (handles Group Mode dropped-packet beatIdx step
    // ONLY when hostBeats is active so local anticipated edges never double-fire).
    var effectiveBeat = beatEdge;
    if (allowBeatIdxStep && beatIdx >= 0) {
      if (_lastSeenBeatIdx >= 0 && beatIdx != _lastSeenBeatIdx) {
        final diff = (beatIdx - _lastSeenBeatIdx) & 0xFFFF;
        if (diff > 0 && diff < 16) {
          effectiveBeat = true;
        }
      }
      _lastSeenBeatIdx = beatIdx;
    }

    // 3. Mode transitions (pulse <-> coast <-> breathing <-> silence).
    final conf = bpmConfidence.isFinite ? bpmConfidence.clamp(0.0, 1.0) : 0.0;
    final pulseLost = !isConfidentPulse || conf < _lossConfThreshold;

    if (_mode == PulseV2Mode.pulse) {
      if (pulseLost) {
        if (_lowConfSinceMs < 0) {
          _lowConfSinceMs = now;
        } else if (now - _lowConfSinceMs >= _lossHoldMs) {
          _enterCoast(now);
        }
      } else {
        _lowConfSinceMs = -1.0;
      }
    } else {
      // Currently in silence, coast, or breathing — check recovery to pulse.
      final strongConf = isConfidentPulse && conf > _recoverConfThreshold;
      if (!_everHadPulse && isConfidentPulse && effectiveBeat) {
        // Cold start (SPEC R5): enter pulse immediately on first confident beat.
        _enterPulse();
      } else if (strongConf) {
        if (effectiveBeat) {
          _recoveryBeats++;
          if (_recoveryBeats >= 2) {
            _recoveryWaitBeats++;
            // Quantize re-entry to next downbeat/accent (cap at 4 beats if
            // no downbeat is anchored so we never stay stuck).
            if (downbeatEdge || isAccentBeat || _recoveryWaitBeats >= 4) {
              _enterPulse();
            }
          }
        }
      } else {
        _recoveryBeats = 0;
        _recoveryWaitBeats = 0;
        if (_mode == PulseV2Mode.silence) {
          // Sound returned without confident pulse yet -> breathing.
          _enterBreathing(now);
        }
      }
    }

    // 4. Execute active mode.
    var emittedConfidentRing = false;
    switch (_mode) {
      case PulseV2Mode.pulse:
        emittedConfidentRing = _stepPulse(
          now: now,
          beatEdge: effectiveBeat,
          downbeatEdge: downbeatEdge,
          dropEdge: dropEdge,
          isAccentBeat: isAccentBeat,
          isSecondaryAccent: isSecondaryAccent,
          beatIdx: beatIdx,
          beatPhase: beatPhase,
          section: section,
          saturatedRedB: saturatedRedB,
        );
      case PulseV2Mode.coast:
        _stepCoast(now, saturatedRedB: saturatedRedB);
      case PulseV2Mode.breathing:
        _stepBreathing(now, section: section, saturatedRedB: saturatedRedB);
      case PulseV2Mode.silence:
        break;
    }

    _updateCoreAndBg(now);
    return emittedConfidentRing && isConfidentPulse;
  }

  /// Advance smooth render-rate interpolation between audio frames (60–120 Hz)
  /// without allocating or spawning new beat rings.
  void advanceRender(double deltaTimeMs) {
    final dt = deltaTimeMs.clamp(0.0, 100.0);
    _clockMs += dt;
    if (_mode == PulseV2Mode.pulse && _lastIntervalMs > 0) {
      _phaseI = (_phaseI + dt / _lastIntervalMs).clamp(0.0, 1.0);
    }
    _pruneExpired(_clockMs);
    _updateCoreAndBg(_clockMs);
  }

  bool _stepPulse({
    required double now,
    required bool beatEdge,
    required bool downbeatEdge,
    required bool dropEdge,
    required bool isAccentBeat,
    required bool isSecondaryAccent,
    required int beatIdx,
    required double beatPhase,
    required DynRate section,
    required bool saturatedRedB,
  }) {
    final beatMs = 60000.0 / _lastBpm;
    final pos = beatIdx >= 0 ? beatIdx : _localBeatCount;

    // Update continuous interval phase `phaseI` from ShowClock beatPhase.
    final clampedPhase = beatPhase.isFinite ? beatPhase.clamp(0.0, 1.0) : 0.0;
    final sCur = _stride > 0 ? _stride : 1;
    final subBeat = pos >= 0 ? (pos % sCur) : 0;
    _phaseI = ((subBeat + clampedPhase) / sCur).clamp(0.0, 1.0);

    if (!beatEdge && !dropEdge) {
      _lastIntervalMs = sCur * beatMs;
      return false;
    }

    if (beatEdge && beatIdx < 0) {
      _localBeatCount++;
    }

    final isDropHit = dropEdge;
    if (isDropHit) {
      _dropLeft = 4;
    }

    // Update stride ONLY on downbeat (or before first lock).
    final isBarBoundary = downbeatEdge || (pos >= 0 && pos % 4 == 0);
    if (!_strideSet || isBarBoundary) {
      _stride = strideFor(_lastBpm, section, saturatedRedB: saturatedRedB);
      _strideSet = true;
    }

    final inDropBurst = _dropLeft > 0;
    if (inDropBurst && beatEdge) {
      _dropLeft--;
    }

    // During drop burst (4 beats), allow stride 1 only if beatMs >= hard floor.
    final hardFloor =
        saturatedRedB ? minSpawnGapRedMs.toDouble() : minSpawnGapMs.toDouble();
    final effectiveStride =
        (inDropBurst && beatMs >= hardFloor) ? 1 : _stride;
    final effectiveSection = inDropBurst ? DynRate.drop : section;

    _lastIntervalMs = effectiveStride * beatMs;

    // Check grid alignment.
    final onStrideGrid = pos % effectiveStride == 0;
    if (!onStrideGrid && !isDropHit) {
      return false;
    }

    // Hard safety spacing floor (>= 400 ms, >= 500 ms for saturated red).
    if (now - _lastSpawnMs < hardFloor) {
      return false;
    }

    // Spawn ring with frozen parameters.
    final interval = _lastIntervalMs;
    final lifeMs = lifetimeFor(interval, effectiveSection);
    final ease = easeForBeatMs(beatMs);

    final accentMult = isDropHit
        ? 1.50
        : isAccentBeat
            ? 1.35
            : isSecondaryAccent
                ? 1.15
                : 1.0;

    final w0 = (0.075 + 0.030 * _lastEnergyPrime) * accentMult;

    final baseAlpha = switch (effectiveSection) {
      DynRate.quiet => 0.70,
      DynRate.normal => 0.85,
      DynRate.drop => 1.00,
    };
    final alpha0 = (isAccentBeat || isDropHit)
        ? math.min(1.0, baseAlpha + 0.15)
        : baseAlpha;

    var popAmp = isDropHit
        ? 0.55
        : isAccentBeat
            ? 0.42
            : switch (effectiveSection) {
                DynRate.quiet => 0.24,
                DynRate.normal => 0.34,
                DynRate.drop => 0.42,
              };
    if (saturatedRedB) {
      popAmp *= 0.70;
    }

    _lastSpawnMs = now;
    _lastHitMs = now;
    _lastPopAmp = popAmp;
    _phaseI = 0.0;

    // Evaluate core radius at hit so the ring emerges seamlessly from the core.
    final hitCoreR = _computePulseCoreRadius(now);
    _addRing(
      PulseV2Ring(
        emitMs: now,
        lifeMs: lifeMs,
        ease: ease,
        w0: w0,
        alpha0: alpha0,
        rStart: hitCoreR * 0.85,
        accent: isDropHit || isAccentBeat,
      ),
    );
    return true;
  }

  void _stepCoast(double now, {required bool saturatedRedB}) {
    final elapsed = now - _coastStartMs;
    if (elapsed >= _coastDurationMs) {
      _enterBreathing(now);
      _stepBreathing(now, section: _lastSection, saturatedRedB: saturatedRedB);
      return;
    }

    final coastFrac = (elapsed / _coastDurationMs).clamp(0.0, 1.0);
    final decayScale = 1.0 - 0.50 * coastFrac; // linearly fades to 50%

    final hardFloor =
        saturatedRedB ? minSpawnGapRedMs.toDouble() : minSpawnGapMs.toDouble();
    final stepMs = _lastIntervalMs < hardFloor ? hardFloor : _lastIntervalMs;

    if (now >= _coastNextEmitMs && now - _lastSpawnMs >= hardFloor) {
      _coastNextEmitMs = now + stepMs;
      _lastSpawnMs = now;
      _lastHitMs = now;
      _lastPopAmp = 0.25 * decayScale;
      final lifeMs = lifetimeFor(stepMs, DynRate.quiet);
      final beatMs = 60000.0 / _lastBpm;
      final hitCoreR = _computePulseCoreRadius(now);
      _addRing(
        PulseV2Ring(
          emitMs: now,
          lifeMs: lifeMs,
          ease: easeForBeatMs(beatMs),
          w0: 0.070,
          alpha0: 0.70 * decayScale,
          rStart: hitCoreR * 0.85,
          accent: false,
        ),
      );
    }
  }

  void _stepBreathing(
    double now, {
    required DynRate section,
    required bool saturatedRedB,
  }) {
    final period = section == DynRate.drop ? 3000.0 : _breathingPeriodMs;
    final hardFloor =
        saturatedRedB ? minSpawnGapRedMs.toDouble() : minSpawnGapMs.toDouble();
    final alpha0 = switch (section) {
      DynRate.quiet => 0.45,
      DynRate.normal => 0.55,
      DynRate.drop => 0.60,
    };

    if (now - _lastBreathRingMs >= period && now - _lastSpawnMs >= hardFloor) {
      _lastBreathRingMs = now;
      _lastSpawnMs = now;
      _addRing(
        PulseV2Ring(
          emitMs: now,
          lifeMs: period,
          ease: 2.0,
          w0: 0.055,
          alpha0: alpha0,
          rStart: _coreRadiusNorm * 0.85,
          accent: false,
        ),
      );
    }
  }

  void _enterPulse() {
    _mode = PulseV2Mode.pulse;
    _everHadPulse = true;
    _lowConfSinceMs = -1.0;
    _recoveryBeats = 0;
    _recoveryWaitBeats = 0;
  }

  void _enterCoast(double now) {
    _mode = PulseV2Mode.coast;
    _lowConfSinceMs = -1.0;
    _recoveryBeats = 0;
    _recoveryWaitBeats = 0;
    _dropLeft = 0;
    final beatMs = 60000.0 / _lastBpm;
    _coastStartMs = now;
    // 2 bars (8 beats), bounded to 2.5–8.0 s.
    _coastDurationMs = (8.0 * beatMs).clamp(2500.0, 8000.0);
    _coastNextEmitMs = now + _lastIntervalMs;
  }

  void _enterBreathing(double now) {
    _breathFromCore = _coreRadiusNorm;
    _mode = PulseV2Mode.breathing;
    _breathStartMs = now;
    _recoveryBeats = 0;
    _recoveryWaitBeats = 0;
    _dropLeft = 0;
  }

  void _addRing(PulseV2Ring ring) {
    // Hard safety cap: never exceed 3 concurrent rings.
    if (_rings.length >= maxRings) {
      return;
    }
    _rings.add(ring);
  }

  void _pruneExpired(double now) {
    for (var i = _rings.length - 1; i >= 0; i--) {
      if (_rings[i].progress(now) >= 1.0) {
        _rings.removeAt(i);
      }
    }
  }

  double _computePulseCoreRadius(double now) {
    final dt = math.max(0.0, now - _lastHitMs);
    final pop = _lastPopAmp * math.exp(-dt / 90.0);
    final antRaw = ((_phaseI - 0.85) / 0.15).clamp(0.0, 1.0);
    final antic = 0.05 * antRaw * antRaw; // easeIn
    final base = 0.13 + 0.03 * _lastEnergyPrime;
    final r = base * (1.0 + pop - antic);
    return r < minCoreRadiusNorm ? minCoreRadiusNorm : r;
  }

  void _updateCoreAndBg(double now) {
    switch (_mode) {
      case PulseV2Mode.pulse:
      case PulseV2Mode.coast:
        _coreRadiusNorm = _computePulseCoreRadius(now);
        final dt = math.max(0.0, now - _lastHitMs);
        final mBase = switch (_lastSection) {
          DynRate.quiet => 0.00,
          DynRate.normal => 0.03,
          DynRate.drop => 0.05,
        };
        final decay = _mode == PulseV2Mode.coast ? 0.5 : 1.0;
        _bgMix = (mBase + 0.06 * decay * math.exp(-dt / 150.0)).clamp(0.0, 0.11);

      case PulseV2Mode.breathing:
        final amp = _lastSection == DynRate.drop ? 0.10 : 0.08;
        final breath =
            0.12 * (1.0 + amp * math.sin(2.0 * math.pi * now / _breathingPeriodMs));
        final transT = _breathStartMs >= 0
            ? ((now - _breathStartMs) / _breathingTransitionMs).clamp(0.0, 1.0)
            : 1.0;
        final prevCore = _breathFromCore;
        final r = prevCore + (breath - prevCore) * transT;
        _coreRadiusNorm = r < minCoreRadiusNorm ? minCoreRadiusNorm : r;
        _bgMix = 0.0;

      case PulseV2Mode.silence:
        final r =
            0.11 * (1.0 + 0.04 * math.sin(2.0 * math.pi * now / _silencePeriodMs));
        _coreRadiusNorm = r < minCoreRadiusNorm ? minCoreRadiusNorm : r;
        _bgMix = 0.0;
    }
  }

  /// Total normalized colour-B area-weighted coverage `C(t)` (in units of `S^2`):
  /// `coreArea + sum(alpha_i * 2*pi*r_i*w_i) + restingRing`.
  ///
  /// Used by deterministic tests to verify the distant-viewing luminance
  /// envelope (peak in first 15% of interval, `C(end)/C(peak) <= 0.7`, and
  /// `C(t) > 0` in every frame).
  double coverageAt(double nowMs) {
    var total = math.pi * _coreRadiusNorm * _coreRadiusNorm;
    for (var i = 0; i < _rings.length; i++) {
      total += _rings[i].luminanceContribution(nowMs);
    }
    if (hasRestingRing) {
      total += restingRingAlpha *
          2.0 *
          math.pi *
          restingRingRadius *
          restingRingWidth;
    }
    return total;
  }

  /// Reset all dynamic state; preserves remote config flags (`pe_v2`, `pe_v2_bg`).
  void reset() {
    _rings.clear();
    _mode = PulseV2Mode.silence;
    _everHadPulse = false;
    _lowConfSinceMs = -1.0;
    _recoveryBeats = 0;
    _recoveryWaitBeats = 0;
    _coastStartMs = -1.0;
    _coastDurationMs = 4000.0;
    _coastNextEmitMs = -1.0;
    _breathStartMs = -1.0;
    _breathFromCore = 0.13;
    _lastBreathRingMs = -100000.0;
    _stride = 1;
    _strideSet = false;
    _dropLeft = 0;
    _localBeatCount = 0;
    _lastSeenBeatIdx = -1;
    _lastBpm = 120.0;
    _lastIntervalMs = 500.0;
    _lastSection = DynRate.normal;
    _lastSpawnMs = -100000.0;
    _lastHitMs = -100000.0;
    _lastPopAmp = 0.25;
    _lastEnergyPrime = 0.5;
    _phaseI = 0.0;
    _clockMs = 0.0;
    _clockSeeded = false;
    _coreRadiusNorm = 0.11;
    _bgMix = 0.0;
  }

  // ── Pure WCAG 2.1 luminance & saturated-red helpers (zero Flutter deps) ──

  /// WCAG 2.1 relative luminance `[0, 1]` from a 32-bit `0xAARRGGBB` colour.
  static double relativeLuminance(int argb) {
    final r = _linearize(((argb >> 16) & 0xFF) / 255.0);
    final g = _linearize(((argb >> 8) & 0xFF) / 255.0);
    final b = _linearize((argb & 0xFF) / 255.0);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  }

  static double _linearize(double c) {
    return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  /// Linearly interpolate two `0xAARRGGBB` colours in sRGB (matching Flutter's
  /// `Color.lerp`) and return the resulting `0xAARRGGBB`.
  static int lerpArgb(int argbA, int argbB, double t) {
    final tc = t.clamp(0.0, 1.0);
    final aA = (argbA >> 24) & 0xFF;
    final rA = (argbA >> 16) & 0xFF;
    final gA = (argbA >> 8) & 0xFF;
    final bA = argbA & 0xFF;
    final aB = (argbB >> 24) & 0xFF;
    final rB = (argbB >> 16) & 0xFF;
    final gB = (argbB >> 8) & 0xFF;
    final bB = argbB & 0xFF;
    final a = (aA + (aB - aA) * tc).round().clamp(0, 255);
    final r = (rA + (rB - rA) * tc).round().clamp(0, 255);
    final g = (gA + (gB - gA) * tc).round().clamp(0, 255);
    final b = (bA + (bB - bA) * tc).round().clamp(0, 255);
    return (a << 24) | (r << 16) | (g << 8) | b;
  }

  /// Maximum safe sRGB lerp factor `t` in `[0, wantedMaxMix]` such that
  /// `|L(lerp(A, B, t)) - L(A)| < maxDeltaL` (default `0.08`, strictly below
  /// the WCAG 2.3.1 0.10 general-flash threshold).
  ///
  /// Intended to be cached once per palette change (not called per frame).
  static double maxSafeBgMix(
    int argbA,
    int argbB, {
    double wantedMaxMix = 0.11,
    double maxDeltaL = maxBgLuminanceDelta,
  }) {
    final lumA = relativeLuminance(argbA);
    final fullMixLum = relativeLuminance(lerpArgb(argbA, argbB, wantedMaxMix));
    if ((fullMixLum - lumA).abs() < maxDeltaL) {
      return wantedMaxMix;
    }
    // Binary search for the largest safe mix in [0, wantedMaxMix].
    var lo = 0.0;
    var hi = wantedMaxMix;
    for (var i = 0; i < 12; i++) {
      final mid = (lo + hi) * 0.5;
      final lum = relativeLuminance(lerpArgb(argbA, argbB, mid));
      if ((lum - lumA).abs() < maxDeltaL) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// WCAG 2.1 saturated-red check: `R / (R + G + B) >= 0.8` and `R >= 0.5`.
  /// When colour B is saturated red, [PulseV2Engine] raises the spawn floor to
  /// 500 ms and dampens core pop.
  static bool isSaturatedRed(int argb) {
    final r = ((argb >> 16) & 0xFF) / 255.0;
    final g = ((argb >> 8) & 0xFF) / 255.0;
    final b = (argb & 0xFF) / 255.0;
    final sum = r + g + b;
    if (sum <= 0.0) return false;
    return r >= 0.5 && (r / sum) >= 0.8;
  }
}
