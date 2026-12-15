import 'dart:math' as math;

import '../../audio/section_level.dart' show DynRate;

/// One ring as [PulseRingPlanner] wants it drawn.
class PulseRingPlan {
  const PulseRingPlan({
    required this.lifeMs,
    required this.ease,
    required this.intensity,
    required this.bandScale,
    required this.accent,
  });

  /// Time from the centre to fully past the screen edge.
  final int lifeMs;

  /// 1.0 = constant speed; > 1 = opens a little faster, then glides.
  final double ease;

  /// Ring alpha 0–1.
  final double intensity;

  /// Half-thickness multiplier (units of 1/8 of the short side).
  final double bandScale;

  /// Downbeat or drop ring.
  final bool accent;
}

/// Music-shaped rings for sharp Pulse (issue-131, redefines dark `pe_adapt`,
/// needs `pe_sharp`).
///
/// Motivation: owner 2026-12-15 — Pulse is "too fast" and does not feel like
/// the music; nothing may be a fixed number, ring count, thickness and travel
/// time must follow the music. Live sharp Pulse (row 39, `pe_sharp=1`,
/// `pe_adapt` off): ring life = one beat clamped 300–800 ms, ≤ 2 rings, ease
/// 2.0 — at 128 BPM a ring crosses the screen in 470 ms so only one is ever
/// visible; at 70 BPM it is gone after 800 ms and the screen sits empty.
/// (The issue-120 energy-gap version of this class chose the spacing from
/// `energyLevel`, which is post-AGC and flat at 0.42–0.55 — it barely moved.)
///
/// Rule — one ring per beat of the shared ShowClock grid, never more:
///   - stride 1, or 2 when a beat is shorter than the 400 ms spawn floor
///     (> 150 BPM). A drop keeps every-beat rings for 4 beats where legal;
///   - rings on screen at once N = slow … fast by tempo (80 → 140 BPM,
///     defaults 2.0 … 3.2), ± 0.5 by the section (quiet −, drop +),
///     clamped [2, 3.8]. N ≥ 2 means: when a new ring is born in the centre,
///     the previous one is still on its way to the edge;
///   - travel time (life) = N · ring spacing, 900–4200 ms — so fast music has
///     more rings, slow music fewer, slower ones;
///   - thickness ∝ 1/N: fast = more, thinner rings, slow = fewer, thicker
///     ones; × 0.8–1.2 by the local loudness (stretched energy), × 1.25 on a
///     downbeat or drop;
///   - ease 1.0 (constant speed, quiet) … 1.5 (drop: a bit of punch);
///   - brightness 0.7–1.0 by loudness, 1.0 on a downbeat or drop.
/// Timing (N, life, ease) depends only on tempo + section, which the host
/// shares in group mode, so every phone draws the same rings at the same
/// time; local loudness only changes thickness and brightness.
/// N is chosen on the bar line and held for the bar; every ring's numbers
/// are frozen at spawn, so nothing jumps mid-flight.
/// Pure Dart, injected time, deterministic.
class PulseRingPlanner {
  bool _enabled = false;
  double _ringsSlow = 2.0;
  double _ringsFast = 3.2;

  double _energy = 0.5;
  int _lastObserveMs = -1;
  int _stride = 1;
  double _barRings = 2.0;
  int _beatInBar = -1;
  int _beatCount = 0;
  int _dropLeft = 0;
  int _lastSpawnMs = -100000;
  bool _barSet = false;

  static const int minSpawnGapMs = 400;
  static const int maxRings = 4;
  static const double minRingsOnScreen = 2.0;
  static const double maxRingsOnScreen = 3.8;
  static const int minLifeMs = 900;
  static const int maxLifeMs = 4200;
  static const double _tauMs = 2000;

  /// At the ring cap, the oldest ring may make room only from 70 % of its
  /// life — never pop a ring in the middle of the screen.
  static bool mayEvict(double ageMs, int lifeMs) => ageMs >= 0.7 * lifeMs;

  bool get enabled => _enabled;

  /// Smoothed, stretched loudness 0–1.
  double get energy => _energy;
  int get stride => _stride;

  /// Rings on screen chosen for the current bar.
  double get ringsOnScreen => _barRings;

  /// Keys: `pe_adapt` (>= 0.5 on), `pe_adapt_rings_slow` (2–3, default 2.0),
  /// `pe_adapt_rings_fast` (2–3.8, default 3.2).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['pe_adapt'] as num?)?.toDouble();
    if (en != null && !en.isNaN) _enabled = en >= 0.5;
    final s = (cfg['pe_adapt_rings_slow'] as num?)?.toDouble();
    if (s != null && s.isFinite) _ringsSlow = s.clamp(2.0, 3.0);
    final f = (cfg['pe_adapt_rings_fast'] as num?)?.toDouble();
    if (f != null && f.isFinite) _ringsFast = f.clamp(2.0, maxRingsOnScreen);
  }

  /// Post-AGC `energyLevel` sits at ~0.40–0.60; stretch it to 0–1.
  static double stretchEnergy(double e) =>
      e.isFinite ? ((e - 0.40) / 0.20).clamp(0.0, 1.0) : 0.5;

  /// Once per frame: smooth the stretched [energy] on the injected clock.
  void observe(int nowMs, double energy) {
    final e = energy.isFinite ? stretchEnergy(energy) : _energy;
    if (_lastObserveMs < 0 || nowMs <= _lastObserveMs) {
      if (_lastObserveMs < 0) _energy = e;
      _lastObserveMs = nowMs;
      return;
    }
    final dt = math.min(250, nowMs - _lastObserveMs);
    _lastObserveMs = nowMs;
    _energy += (e - _energy) * (1 - math.exp(-dt / _tauMs));
  }

  static double _sectionLevel(DynRate s) => switch (s) {
        DynRate.quiet => 0.0,
        DynRate.normal => 0.5,
        DynRate.drop => 1.0,
      };

  /// Beats between rings: 1, or 2 when one beat is under the spawn floor.
  static int strideFor(double bpm) {
    final beatMs = bpm > 0 && bpm.isFinite ? 60000 / bpm : 500.0;
    return beatMs >= minSpawnGapMs ? 1 : 2;
  }

  /// Rings on screen at once for [bpm] in [section].
  double ringsFor(double bpm, DynRate section) {
    final b = bpm.isFinite && bpm > 0 ? bpm : 120.0;
    final f = ((b - 80) / 60).clamp(0.0, 1.0);
    final n = _ringsSlow +
        (_ringsFast - _ringsSlow) * f +
        (_sectionLevel(section) - 0.5);
    return n.clamp(minRingsOnScreen, maxRingsOnScreen);
  }

  /// A beat (or drop) edge. Returns the ring to spawn, or null.
  PulseRingPlan? onBeat(int nowMs,
      {required double bpm,
      required bool downbeat,
      required bool drop,
      DynRate section = DynRate.normal}) {
    if (drop) _dropLeft = 4;
    if (downbeat) {
      _beatInBar = 0;
    } else if (_beatInBar >= 0) {
      _beatInBar = (_beatInBar + 1) % 4;
    }
    final pos = _beatInBar >= 0 ? _beatInBar : _beatCount;
    _beatCount++;
    // Density is re-chosen only at the bar line (or every 4 beats while no
    // downbeat is known), never mid-bar. A drop re-chooses at once.
    if (!_barSet || pos % 4 == 0 || drop) {
      _stride = strideFor(bpm);
      _barRings = ringsFor(bpm, section);
      _barSet = true;
    }
    final inDrop = _dropLeft > 0;
    if (inDrop) _dropLeft--;
    if (pos % _stride != 0 && !drop) return null;
    if (nowMs >= _lastSpawnMs && nowMs - _lastSpawnMs < minSpawnGapMs) {
      return null;
    }
    _lastSpawnMs = nowMs;

    final beatMs = bpm > 0 && bpm.isFinite ? 60000 / bpm : 500.0;
    final spacing = beatMs * _stride;
    final lifeMs = (spacing * _barRings).round().clamp(minLifeMs, maxLifeMs);
    final accent = downbeat || inDrop;
    final sec = _sectionLevel(section);
    final e = _energy;
    final band = (2.2 / _barRings) * (0.8 + 0.4 * e) * (accent ? 1.25 : 1.0);
    return PulseRingPlan(
      lifeMs: lifeMs,
      ease: 1.0 + 0.5 * sec,
      intensity: accent ? 1.0 : 0.7 + 0.3 * e,
      bandScale: band.clamp(0.4, 1.6),
      accent: accent,
    );
  }

  void reset() {
    _energy = 0.5;
    _lastObserveMs = -1;
    _stride = 1;
    _barRings = 2.0;
    _barSet = false;
    _beatInBar = -1;
    _beatCount = 0;
    _dropLeft = 0;
    _lastSpawnMs = -100000;
  }
}
