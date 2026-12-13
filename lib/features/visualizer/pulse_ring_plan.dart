import 'dart:math' as math;

/// One ring as [PulseRingPlanner] wants it drawn.
class PulseRingPlan {
  const PulseRingPlan({
    required this.lifeMs,
    required this.ease,
    required this.intensity,
    required this.bandScale,
    required this.accent,
  });

  /// Time from the centre to past the screen edge.
  final int lifeMs;

  /// 1.0 = constant speed; > 1 = opens fast, then glides.
  final double ease;

  /// Ring alpha 0–1.
  final double intensity;

  /// Half-thickness multiplier (units of 1/8 of the short side).
  final double bandScale;

  /// Downbeat or drop ring.
  final bool accent;
}

/// Tempo- and energy-shaped rings for sharp Pulse (issue-120, dark
/// `pe_adapt`, needs `pe_sharp`).
///
/// Motivation: owner 2026-12-13 — Pulse looks "wooden on the beat" and jumpy;
/// ring opening speed, time on screen and number of rings should follow the
/// music. First Pulse scores 7,3–7,6/10 (sessions 3d92231d, e9a6b5b0,
/// 5a4a69c0). Sharp mode today: a ring lives exactly one beat (capped at
/// 800 ms), at most 2 rings, full alpha, one fixed ease — at 70 BPM a ring
/// darts out in 800 ms and the screen then sits empty; at 128 BPM every ring
/// is a 470 ms dart.
///
/// Rule (energy = section energy, smoothed over ~2 s on the injected clock):
///   - spacing: the fewest of 1, 2, 4 beats lasting ≥ 0.9 · target, target
///     1100 ms (quiet) … 380 ms (loud). Chosen on the downbeat and held for
///     the bar, so the density never changes mid-bar. A drop forces every
///     beat for 4 beats;
///   - life = spacing · (2.2 quiet … 1.4 loud), 600–2600 ms ⇒ 2–3 rings on
///     screen at once, moving with the tempo instead of darting;
///   - ease 2.6 (quiet: opens fast then glides) … 1.4 (loud: even push);
///   - alpha 0.6 … 1.0, thickness 0.6 … 1.0 (× 1.3 on the downbeat).
///   - spawns ≥ 400 ms apart (as today).
/// Pure Dart, injected time, deterministic.
class PulseRingPlanner {
  bool _enabled = false;
  double _quietGapMs = 1100;
  double _loudGapMs = 380;

  double _energy = 0.5;
  int _lastObserveMs = -1;
  int _stride = 1;
  int _beatInBar = -1;
  int _beatCount = 0;
  int _dropLeft = 0;
  int _lastSpawnMs = -100000;
  bool _strideSet = false;

  static const int minSpawnGapMs = 400;
  static const int maxRings = 3;
  static const double _tauMs = 2000;

  /// At the ring cap, the oldest ring may make room only from 70 % of its
  /// life — a drop's every-beat rings must not pop a long ring mid-screen.
  static bool mayEvict(double ageMs, int lifeMs) => ageMs >= 0.7 * lifeMs;

  bool get enabled => _enabled;
  double get energy => _energy;
  int get stride => _stride;

  /// Keys: `pe_adapt` (>= 0.5 on), `pe_adapt_quiet_gap_ms` (700–2000),
  /// `pe_adapt_loud_gap_ms` (400–700).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['pe_adapt'] as num?)?.toDouble();
    if (en != null && !en.isNaN) _enabled = en >= 0.5;
    final q = (cfg['pe_adapt_quiet_gap_ms'] as num?)?.toDouble();
    if (q != null && q.isFinite) _quietGapMs = q.clamp(700, 2000);
    final l = (cfg['pe_adapt_loud_gap_ms'] as num?)?.toDouble();
    if (l != null && l.isFinite) _loudGapMs = l.clamp(400, 700);
  }

  /// Once per frame: smooth [energy] (0–1) on the injected clock.
  void observe(int nowMs, double energy) {
    final e = energy.isFinite ? energy.clamp(0.0, 1.0) : _energy;
    if (_lastObserveMs < 0 || nowMs <= _lastObserveMs) {
      if (_lastObserveMs < 0) _energy = e;
      _lastObserveMs = nowMs;
      return;
    }
    final dt = math.min(250, nowMs - _lastObserveMs);
    _lastObserveMs = nowMs;
    _energy += (e - _energy) * (1 - math.exp(-dt / _tauMs));
  }

  /// Beats between rings for [bpm] at energy [e].
  int strideFor(double bpm, double e) {
    final beatMs = bpm > 0 ? 60000 / bpm : 500.0;
    final target = _quietGapMs + (_loudGapMs - _quietGapMs) * e.clamp(0.0, 1.0);
    for (final n in const [1, 2, 4]) {
      // Never a stride the spawn floor would cut in half (uneven rings).
      if (n * beatMs >= 0.9 * target && n * beatMs >= minSpawnGapMs) return n;
    }
    return 4;
  }

  /// A beat (or drop) edge. Returns the ring to spawn, or null.
  PulseRingPlan? onBeat(int nowMs,
      {required double bpm, required bool downbeat, required bool drop}) {
    if (drop) _dropLeft = 4;
    if (downbeat) {
      _beatInBar = 0;
    } else if (_beatInBar >= 0) {
      _beatInBar = (_beatInBar + 1) % 4;
    }
    final pos = _beatInBar >= 0 ? _beatInBar : _beatCount;
    _beatCount++;
    // Density is re-chosen only at the bar line (or every 4 beats while no
    // downbeat is known), never mid-bar.
    if (!_strideSet || pos % 4 == 0) {
      _stride = strideFor(bpm, _energy);
      _strideSet = true;
    }
    final inDrop = _dropLeft > 0;
    if (inDrop) _dropLeft--;
    final stride = inDrop ? 1 : _stride;
    if (pos % stride != 0) return null;
    if (nowMs >= _lastSpawnMs && nowMs - _lastSpawnMs < minSpawnGapMs) {
      return null;
    }
    _lastSpawnMs = nowMs;

    final e = _energy;
    final beatMs = bpm > 0 ? 60000 / bpm : 500.0;
    final spacing = beatMs * stride;
    final lifeMs = (spacing * (2.2 - 0.8 * e)).round().clamp(600, 2600);
    final accent = downbeat || inDrop;
    return PulseRingPlan(
      lifeMs: lifeMs,
      ease: 2.6 - 1.2 * e,
      intensity: accent ? 1.0 : 0.6 + 0.4 * e,
      bandScale: (0.6 + 0.4 * e) * (accent ? 1.3 : 1.0),
      accent: accent,
    );
  }

  void reset() {
    _energy = 0.5;
    _lastObserveMs = -1;
    _stride = 1;
    _strideSet = false;
    _beatInBar = -1;
    _beatCount = 0;
    _dropLeft = 0;
    _lastSpawnMs = -100000;
  }
}
