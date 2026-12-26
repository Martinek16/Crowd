import 'dart:math' as math;

import 'section_level.dart' show DynRate;

/// Operating mode of [PulseV2Engine].
enum PulseV2Mode {
  /// Confident rhythmic pulse: rings are born on the beat grid.
  pulse,

  /// Beat lost: 2-bar flywheel coast at the last interval, quiet width.
  coast,

  /// Extended NO PULSE: one slow ring every 4 s.
  breathing,

  /// Silence: one very slow ring every 8 s.
  silence,
}

/// One ring owned by [PulseV2Engine] (issue-130 geometry).
///
/// A ring is born from nothing in the centre: a filled disc that grows, turns
/// into a ring once its radius exceeds its width, travels outwards and leaves
/// the screen past the corner. Every value is a pure function of
/// `nowMs - emitMs` and the parameters frozen at birth, so the picture at a
/// given instant is the same at 30, 60 or 120 fps.
///
/// Lengths are in units of the shorter screen side `S`; `cornerNorm` is the
/// centre-to-corner distance (`Rc`) in the same unit.
class PulseV2Ring {
  PulseV2Ring({
    required this.emitMs,
    required this.lifeMs,
    required this.w0,
    required this.accent,
  });

  final double emitMs;

  /// Travel time `L` until the outer edge reaches the corner.
  final double lifeMs;

  /// Width at birth (in S).
  final double w0;
  final bool accent;

  /// Ease-out exponent `p` (owner 2026-12-14: "blag ease-out p ≈ 1.5").
  static const double ease = 1.5;

  /// Virtual span of the ease curve: at `u = 1` the speed is still
  /// `(1 - 1/U)^(p-1) = 0.6` of the start speed, the same ratio as the width
  /// thinning, so the ring never parks at the edge.
  static const double easeSpan = 1.5625;

  /// Width at the corner relative to [w0].
  static const double exitWidthFrac = 0.6;

  static final double _norm =
      1.0 - math.pow(1.0 - 1.0 / easeSpan, ease).toDouble();

  /// `E'(0)`: start speed of the normalised curve (≈ 1.2245).
  static final double startSlope = ease / easeSpan / _norm;

  /// `E'(1)`: speed when the outer edge reaches the corner (≈ 0.735).
  static final double endSlope = startSlope *
      math.pow(1.0 - 1.0 / easeSpan, ease - 1.0).toDouble();

  /// Normalised progress `u = (now - emit) / L`, not clamped (> 1 after the
  /// outer edge passed the corner). Never negative.
  double progress(double nowMs) {
    if (lifeMs <= 0) return 1e9;
    final u = (nowMs - emitMs) / lifeMs;
    return u < 0 ? 0.0 : u;
  }

  /// Ease curve `E(u)`: 0 at birth, 1 when the outer edge is at the corner,
  /// continuing linearly with the end slope afterwards.
  static double easeAt(double u) {
    if (u <= 0) return 0.0;
    if (u <= 1.0) {
      return (1.0 - math.pow(1.0 - u / easeSpan, ease).toDouble()) / _norm;
    }
    return 1.0 + endSlope * (u - 1.0);
  }

  /// Outer radius (in S) at [nowMs] for a screen with corner distance [cornerNorm].
  double outerRadius(double nowMs, double cornerNorm) =>
      cornerNorm * easeAt(progress(nowMs));

  /// Width (in S) at [nowMs]: thins from [w0] to `0.6 * w0` at the corner.
  double width(double nowMs) {
    final e = easeAt(progress(nowMs));
    final f = e >= 1.0 ? 1.0 : e;
    return w0 * (1.0 - (1.0 - exitWidthFrac) * f);
  }

  /// Inner radius (in S), 0 while the ring is still a filled disc.
  double innerRadius(double nowMs, double cornerNorm) {
    final r = outerRadius(nowMs, cornerNorm) - width(nowMs);
    return r < 0 ? 0.0 : r;
  }

  /// True once the inner edge passed the corner: the ring left the screen.
  bool hasLeft(double nowMs, double cornerNorm) =>
      outerRadius(nowMs, cornerNorm) - width(nowMs) >= cornerNorm;

  /// True while some part of the ring is on screen.
  bool onScreen(double nowMs, double cornerNorm) =>
      nowMs >= emitMs && !hasLeft(nowMs, cornerNorm);

  /// Area (in S²) of the ring, ignoring the screen clip — test helper for the
  /// "brightest at birth" envelope.
  double area(double nowMs, double cornerNorm) {
    final ro = outerRadius(nowMs, cornerNorm);
    final ri = innerRadius(nowMs, cornerNorm);
    return math.pi * (ro * ro - ri * ri);
  }
}

/// Pure-Dart, deterministic engine for Pulse v2 (issue-129, redesigned in
/// issue-130; dark `pe_v2`).
///
/// - **Rings only** — no core, no pop, no anticipation, no alpha, no
///   background mix (owner 2026-12-14: the core with rings read as "a sun
///   with rays"). Colours A (background) and B (ring), opaque.
/// - **Birth on the shared beat grid** (`ShowClock` / host `syncTick`):
///   stride 1 for slow music, 2 for fast, chosen on bar edges; ring travel
///   time `L = clamp(k·I, 900, 3200)`, `L >= 1.6·I`, so the previous ring is
///   always still on screen when the next one is born.
/// - **Width from the music:** quiet 0.06 S, normal 0.10 S, drop 0.15 S,
///   accent ×1.3, thinning to 0.6× at the corner (brightest on the beat).
/// - **Smooth at 30 fps:** the 30 fps edge jump stays ≤ max(2 % S, ½ width)
///   by slowing the ring (up to `2.6·I`) and then thickening it.
/// - **Clock-pure:** geometry is a function of `now - t_birth` only.
/// - **Safety:** ≥ 400 ms between births (≥ 500 ms for saturated red B),
///   ≤ 3 rings.
///
/// Zero Flutter imports, injected `nowMs`, deterministic.
class PulseV2Engine {
  /// `pe_v2` (dark, default OFF).
  bool _enabled = false;

  /// `pe_v2_bg` (dark, default OFF). Parsed for config compatibility; the
  /// issue-130 design paints a solid colour A background, so it has no effect.
  bool _bgEnabled = false;

  // Hard safety floors (WCAG 2.3.1 / ITU-R BT.1702).
  static const int minSpawnGapMs = 400;
  static const int minSpawnGapRedMs = 500;
  static const int maxRings = 3;
  static const double maxBgLuminanceDelta = 0.08;

  // Geometry (issue-130, owner values).
  static const double widthQuiet = 0.06;
  static const double widthNormal = 0.10;
  static const double widthDrop = 0.15;
  static const double accentWidthMult = 1.3;
  static const double maxWidth = 0.20;
  static const double minLifeMs = 900.0;
  static const double maxLifeMs = 3200.0;
  static const double minLifePerInterval = 1.6;
  static const double maxLifePerInterval = 2.6;

  /// Frame time the smoothness rule is judged at (30 fps = 33.3 ms, rounded
  /// up for margin).
  static const double judderFrameMs = 34.0;

  /// Allowed edge jump per 30 fps frame: max(2 % S, ½ current width).
  static const double judderAbsNorm = 0.02;
  static const double judderWidthFrac = 0.5;

  /// Default corner distance (half diagonal / S) for a 9:19.5 phone.
  static const double defaultCornerNorm = 1.1927;

  // Loss-of-pulse / recovery hysteresis constants.
  static const double _lossConfThreshold = 0.35;
  static const double _recoverConfThreshold = 0.55;
  static const double _lossHoldMs = 2000.0;

  /// NO PULSE: one ring every 4 s; silence: one every 8 s.
  static const double breathingPeriodMs = 4000.0;
  static const double silencePeriodMs = 8000.0;
  static const double calmLifeFactor = 1.25;

  /// A pulse fill ring is born when no ring would be on screen this soon.
  static const double fillLeadMs = 120.0;

  // Active rings (always <= 3, iterated by index with zero allocations).
  final List<PulseV2Ring> _rings = <PulseV2Ring>[];

  // Mode and hysteresis state.
  PulseV2Mode _mode = PulseV2Mode.silence;
  bool _everHadPulse = false;
  double _lowConfSinceMs = -1.0;
  int _recoveryBeats = 0;
  int _recoveryWaitBeats = 0;

  // Coast / calm state.
  double _coastStartMs = -1.0;
  double _coastDurationMs = 4000.0;
  double _coastNextEmitMs = -1.0;
  double _lastCalmRingMs = -100000.0;

  // Rhythm & stride state (stride updated only on bar edges).
  int _stride = 1;
  bool _strideSet = false;
  int _dropLeft = 0;
  int _localBeatCount = 0;
  int _lastSeenBeatIdx = -1;
  double _lastBpm = 120.0;
  double _lastIntervalMs = 500.0;
  double _lastSpawnMs = -100000.0;

  // Clock state: newest audio frame time and the render clock.
  double _clockMs = 0.0;
  bool _clockSeeded = false;
  double _renderMs = 0.0;

  // Screen geometry.
  double _cornerNorm = defaultCornerNorm;

  bool get enabled => _enabled;
  bool get bgEnabled => _bgEnabled;
  PulseV2Mode get mode => _mode;
  int get stride => _stride;
  double get intervalMs => _lastIntervalMs;
  int get activeRingCount => _rings.length;
  List<PulseV2Ring> get rings => _rings;
  double get cornerNorm => _cornerNorm;

  /// Time the last [renderAt] drew (or the newest frame time before any render).
  double get renderNowMs => _renderMs > _clockMs ? _renderMs : _clockMs;

  /// Background mix towards B: always 0 in the issue-130 design.
  double get bgMix => 0.0;

  /// Report the screen size so rings leave past the real corner.
  void setViewport(double width, double height) {
    if (!(width > 0) || !(height > 0)) return;
    final s = math.min(width, height);
    final c = 0.5 * math.sqrt(width * width + height * height) / s;
    if ((c - _cornerNorm).abs() > 1e-6) _cornerNorm = c;
  }

  /// Apply remote config (`pe_v2`, `pe_v2_bg`). Missing/null keys keep current
  /// values; both default OFF (dark launch).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final v2 = (cfg['pe_v2'] as num?)?.toDouble();
    if (v2 != null && !v2.isNaN) _enabled = v2 >= 0.5;
    final bg = (cfg['pe_v2_bg'] as num?)?.toDouble();
    if (bg != null && !bg.isNaN) _bgEnabled = bg >= 0.5;
  }

  /// Minimum interval in ms between births.
  static double minIntervalFor({bool saturatedRedB = false}) =>
      saturatedRedB ? minSpawnGapRedMs.toDouble() : minSpawnGapMs.toDouble();

  /// Stride in `{1, 2, 4}`: quiet/normal 1 at <= 110 BPM else 2; drop 1 at
  /// <= 150 BPM else 2; raised further only if the safety floor needs it.
  static int strideFor(
    double bpm,
    DynRate section, {
    bool saturatedRedB = false,
  }) {
    final safeBpm = (bpm.isFinite && bpm > 0) ? bpm : 120.0;
    final beatMs = 60000.0 / safeBpm;
    final limit = section == DynRate.drop ? 150.0 : 110.0;
    final want = safeBpm <= limit ? 1 : 2;
    final floor = minIntervalFor(saturatedRedB: saturatedRedB);
    for (final s in const [1, 2, 4]) {
      if (s < want) continue;
      if (s * beatMs >= floor) return s;
    }
    return 4;
  }

  /// Width at birth (in S) for [section] and [accent].
  static double widthFor(DynRate section, {bool accent = false}) {
    final base = switch (section) {
      DynRate.quiet => widthQuiet,
      DynRate.normal => widthNormal,
      DynRate.drop => widthDrop,
    };
    final w = accent ? base * accentWidthMult : base;
    return w > maxWidth ? maxWidth : w;
  }

  /// Travel factor `k`: 2.5 at <= 70 BPM down to 1.6 at >= 150 BPM.
  static double travelFactorFor(double bpm) {
    final safeBpm = (bpm.isFinite && bpm > 0) ? bpm : 120.0;
    final t = ((safeBpm - 70.0) / 80.0).clamp(0.0, 1.0);
    return 2.5 + (1.6 - 2.5) * t;
  }

  /// Shortest travel time that keeps the 30 fps edge jump within
  /// max(2 % S, ½ current width) along the whole path of a ring of birth width
  /// [w0]. Speed and width both shrink with travel, but not in the same ratio
  /// mid-way, so the bound is taken over the path (sampled, ~1 % margin via
  /// [judderFrameMs] rounded up).
  static double judderLifeFor(double w0, double cornerNorm) {
    var worst = 0.0;
    for (var i = 0; i <= _judderSamples; i++) {
      final u = i / _judderSamples;
      final speed = _speedFactor(u);
      final e = PulseV2Ring.easeAt(u);
      final wf = 1.0 - (1.0 - PulseV2Ring.exitWidthFrac) * (e >= 1.0 ? 1.0 : e);
      final allowed = math.max(judderAbsNorm, judderWidthFrac * w0 * wf);
      final need = speed / allowed;
      if (need > worst) worst = need;
    }
    return cornerNorm * PulseV2Ring.startSlope * judderFrameMs * worst;
  }

  static const int _judderSamples = 64;

  /// Ease speed relative to the start speed, `E'(u) / E'(0)`.
  static double _speedFactor(double u) {
    if (u >= 1.0) return PulseV2Ring.endSlope / PulseV2Ring.startSlope;
    return math
        .pow(1.0 - u / PulseV2Ring.easeSpan, PulseV2Ring.ease - 1.0)
        .toDouble();
  }

  /// Travel time and birth width for interval [intervalMs] (issue-130 §6–7).
  static ({double lifeMs, double w0}) planFor({
    required double intervalMs,
    required double bpm,
    required double w0,
    required double cornerNorm,
  }) {
    final i = intervalMs > 0 ? intervalMs : 500.0;
    var life = (travelFactorFor(bpm) * i).clamp(minLifeMs, maxLifeMs);
    if (life < minLifePerInterval * i) life = minLifePerInterval * i;
    final cap = maxLifePerInterval * i;
    var w = w0;
    final need = judderLifeFor(w, cornerNorm);
    if (need > life) {
      // Slow down first, as far as the 3-ring cap allows ...
      life = need < cap ? need : (cap > life ? cap : life);
      // ... then thicken so the jump fits the width.
      if (judderLifeFor(w, cornerNorm) > life) {
        var lo = w;
        var hi = maxWidth;
        if (judderLifeFor(hi, cornerNorm) > life) {
          w = hi;
        } else {
          for (var k = 0; k < 30; k++) {
            final mid = 0.5 * (lo + hi);
            if (judderLifeFor(mid, cornerNorm) > life) {
              lo = mid;
            } else {
              hi = mid;
            }
          }
          w = hi;
        }
      }
    }
    return (lifeMs: life, w0: w);
  }

  /// Process one analyzed audio / conductor frame at injected [nowMs].
  ///
  /// Returns `true` ONLY when a confident-pulse beat ring was born (for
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
    final now = !_clockSeeded ? rawNow : (rawNow > _clockMs ? rawNow : _clockMs);
    _clockSeeded = true;
    _clockMs = now;
    if (bpm.isFinite && bpm > 20.0 && bpm <= 300.0) {
      _lastBpm = bpm;
    }

    _pruneGone(now);

    // 1. Silence: one very slow ring every 8 s.
    if (isSilent) {
      _mode = PulseV2Mode.silence;
      _lowConfSinceMs = -1.0;
      _recoveryBeats = 0;
      _recoveryWaitBeats = 0;
      _dropLeft = 0;
      _stepCalm(now, silencePeriodMs, saturatedRedB: saturatedRedB);
      return false;
    }

    // 2. Beat trigger (group mode dropped-packet beatIdx step only when the
    // host's beats drive us, so local anticipated edges never double-fire).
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
      final strongConf = isConfidentPulse && conf > _recoverConfThreshold;
      if (!_everHadPulse && isConfidentPulse && effectiveBeat) {
        // Cold start (SPEC R5): enter pulse immediately on first confident beat.
        _enterPulse();
      } else if (strongConf) {
        if (effectiveBeat) {
          _recoveryBeats++;
          if (_recoveryBeats >= 2) {
            _recoveryWaitBeats++;
            if (downbeatEdge || isAccentBeat || _recoveryWaitBeats >= 4) {
              _enterPulse();
            }
          }
        }
      } else {
        _recoveryBeats = 0;
        _recoveryWaitBeats = 0;
        if (_mode == PulseV2Mode.silence) {
          _enterBreathing();
        }
      }
    }

    // 4. Execute active mode.
    var bornOnBeat = false;
    switch (_mode) {
      case PulseV2Mode.pulse:
        bornOnBeat = _stepPulse(
          now: now,
          beatEdge: effectiveBeat,
          downbeatEdge: downbeatEdge,
          dropEdge: dropEdge,
          isAccentBeat: isAccentBeat,
          beatIdx: beatIdx,
          section: section,
          saturatedRedB: saturatedRedB,
        );
      case PulseV2Mode.coast:
        _stepCoast(now, saturatedRedB: saturatedRedB);
      case PulseV2Mode.breathing:
        _stepCalm(now, breathingPeriodMs, saturatedRedB: saturatedRedB);
      case PulseV2Mode.silence:
        break;
    }

    return bornOnBeat && isConfidentPulse;
  }

  /// Forget the clocks after a frame-clock jump (audio restart, clock step):
  /// rings and timing restart; flags and viewport are kept.
  void resyncClock() => reset();

  /// Set the render instant (absolute ms on the frame clock) and drop rings
  /// that left the screen. Geometry is read from [rings] at [renderNowMs].
  /// Never moves backwards; does not spawn rings.
  void renderAt(double nowMs) {
    if (!nowMs.isFinite) return;
    if (nowMs > _renderMs) _renderMs = nowMs;
    _pruneGone(renderNowMs);
  }

  bool _stepPulse({
    required double now,
    required bool beatEdge,
    required bool downbeatEdge,
    required bool dropEdge,
    required bool isAccentBeat,
    required int beatIdx,
    required DynRate section,
    required bool saturatedRedB,
  }) {
    final beatMs = 60000.0 / _lastBpm;
    final pos = beatIdx >= 0 ? beatIdx : _localBeatCount;

    if (!beatEdge && !dropEdge) {
      _lastIntervalMs = (_stride > 0 ? _stride : 1) * beatMs;
      _fillIfEmptySoon(now, section, saturatedRedB: saturatedRedB);
      return false;
    }

    if (beatEdge && beatIdx < 0) {
      _localBeatCount++;
    }

    final isDropHit = dropEdge;
    if (isDropHit) {
      _dropLeft = 4;
    }
    final inDropBurst = _dropLeft > 0;
    if (inDropBurst && beatEdge) {
      _dropLeft--;
    }
    final effectiveSection = inDropBurst ? DynRate.drop : section;

    // Stride changes only on bar edges (or before the first lock).
    final isBarBoundary = downbeatEdge || (pos >= 0 && pos % 4 == 0);
    if (!_strideSet || isBarBoundary) {
      _stride =
          strideFor(_lastBpm, effectiveSection, saturatedRedB: saturatedRedB);
      _strideSet = true;
    }
    final stride = _stride;
    _lastIntervalMs = stride * beatMs;

    final onStrideGrid = pos % stride == 0;
    if (!onStrideGrid && !isDropHit) {
      return false;
    }

    final hardFloor = minIntervalFor(saturatedRedB: saturatedRedB);
    if (now - _lastSpawnMs < hardFloor) {
      return false;
    }

    final accent = isDropHit || isAccentBeat;
    final plan = planFor(
      intervalMs: _lastIntervalMs < hardFloor ? hardFloor : _lastIntervalMs,
      bpm: _lastBpm,
      w0: widthFor(effectiveSection, accent: accent),
      cornerNorm: _cornerNorm,
    );
    return _addRing(PulseV2Ring(
      emitMs: now,
      lifeMs: plan.lifeMs,
      w0: plan.w0,
      accent: accent,
    ));
  }

  /// Never an empty screen during a pulse: when a missed or skipped beat would
  /// leave no ring on screen within [fillLeadMs], a fill ring is born now
  /// (no `pu` event — it is not a beat).
  void _fillIfEmptySoon(
    double now,
    DynRate section, {
    required bool saturatedRedB,
  }) {
    if (ringsOnScreenAt(now + fillLeadMs) > 0) return;
    final hardFloor = minIntervalFor(saturatedRedB: saturatedRedB);
    if (now - _lastSpawnMs < hardFloor) return;
    final plan = planFor(
      intervalMs: _lastIntervalMs < hardFloor ? hardFloor : _lastIntervalMs,
      bpm: _lastBpm,
      w0: widthFor(section),
      cornerNorm: _cornerNorm,
    );
    _addRing(PulseV2Ring(
      emitMs: now,
      lifeMs: plan.lifeMs,
      w0: plan.w0,
      accent: false,
    ));
  }

  void _stepCoast(double now, {required bool saturatedRedB}) {
    final elapsed = now - _coastStartMs;
    if (elapsed >= _coastDurationMs) {
      _enterBreathing();
      _stepCalm(now, breathingPeriodMs, saturatedRedB: saturatedRedB);
      return;
    }
    final hardFloor = minIntervalFor(saturatedRedB: saturatedRedB);
    final stepMs = _lastIntervalMs < hardFloor ? hardFloor : _lastIntervalMs;
    if (now >= _coastNextEmitMs && now - _lastSpawnMs >= hardFloor) {
      _coastNextEmitMs = now + stepMs;
      final plan = planFor(
        intervalMs: stepMs,
        bpm: _lastBpm,
        w0: widthQuiet,
        cornerNorm: _cornerNorm,
      );
      _addRing(PulseV2Ring(
        emitMs: now,
        lifeMs: plan.lifeMs,
        w0: plan.w0,
        accent: false,
      ));
    }
  }

  /// NO PULSE / silence: one slow ring every [periodMs], travel
  /// `1.25 * period` so the previous ring is still out when the next is born.
  void _stepCalm(double now, double periodMs, {required bool saturatedRedB}) {
    final hardFloor = minIntervalFor(saturatedRedB: saturatedRedB);
    if (now - _lastCalmRingMs >= periodMs && now - _lastSpawnMs >= hardFloor) {
      _lastCalmRingMs = now;
      _addRing(PulseV2Ring(
        emitMs: now,
        lifeMs: calmLifeFactor * periodMs,
        w0: widthQuiet,
        accent: false,
      ));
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
    _coastNextEmitMs = _lastSpawnMs + _lastIntervalMs;
  }

  void _enterBreathing() {
    _mode = PulseV2Mode.breathing;
    _recoveryBeats = 0;
    _recoveryWaitBeats = 0;
    _dropLeft = 0;
  }

  /// Takes a ring's place in the flash budget; false = it is not born.
  bool Function(int nowMs)? admit;

  /// Add [ring] unless the 3-ring cap is full of rings still on screen: a
  /// visible ring is never cut mid-flight (after a stride drop the old,
  /// slower rings may still be out). Skipping is safe — three rings are on
  /// screen. Returns whether the ring was added.
  bool _addRing(PulseV2Ring ring) {
    _pruneGone(ring.emitMs);
    final full = _rings.length >= maxRings;
    if (full && !_rings.first.hasLeft(ring.emitMs, _cornerNorm)) return false;
    if (!(admit?.call(ring.emitMs.round()) ?? true)) return false;
    if (full) _rings.removeAt(0);
    _rings.add(ring);
    _lastSpawnMs = ring.emitMs;
    return true;
  }

  void _pruneGone(double now) {
    for (var i = _rings.length - 1; i >= 0; i--) {
      if (_rings[i].hasLeft(now, _cornerNorm)) {
        _rings.removeAt(i);
      }
    }
  }

  /// Rings with some part on screen at [nowMs].
  int ringsOnScreenAt(double nowMs) {
    var n = 0;
    for (var i = 0; i < _rings.length; i++) {
      if (_rings[i].onScreen(nowMs, _cornerNorm)) n++;
    }
    return n;
  }

  /// Total colour-B ring area (in S², unclipped) at [nowMs].
  double coverageAt(double nowMs) {
    var total = 0.0;
    for (var i = 0; i < _rings.length; i++) {
      if (_rings[i].onScreen(nowMs, _cornerNorm)) {
        total += _rings[i].area(nowMs, _cornerNorm);
      }
    }
    return total;
  }

  /// Reset all dynamic state; keeps remote config flags and the viewport.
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
    _lastCalmRingMs = -100000.0;
    _stride = 1;
    _strideSet = false;
    _dropLeft = 0;
    _localBeatCount = 0;
    _lastSeenBeatIdx = -1;
    _lastBpm = 120.0;
    _lastIntervalMs = 500.0;
    _lastSpawnMs = -100000.0;
    _clockMs = 0.0;
    _clockSeeded = false;
    _renderMs = 0.0;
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
