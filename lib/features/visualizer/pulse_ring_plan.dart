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

/// Why a fill ring is drawn.
enum PulseFill {
  /// A beat is overdue (missed edge) while the pulse is confident.
  beat,

  /// NO PULSE: no trusted beat, music still plays.
  noPulse,

  /// Silence.
  silent,
}

/// Two rings, always, for sharp Pulse (issue-120 / issue-125, dark
/// `pe_adapt`, needs `pe_sharp`).
///
/// Owner 2026-12-13 (16:20): "the screen must never be empty; the beat
/// spacing / tempo sets the speed; always about two visible — one closing
/// while the next opens." The first version (energy picked 1/2/4-beat
/// spacing, 1.4–2.2 rings) left gaps on quiet music and in NO PULSE, where
/// sharp mode drew one dim ring every 4.8 s.
///
/// Rule:
///   - a ring on every beat; every 2nd beat when a beat is under 400 ms
///     (> 150 BPM) — chosen on the bar line, so it never changes mid-bar;
///   - life = 2 × spacing (600–3000 ms): a ring reaches the edge as the ring
///     after next starts, so two are always on screen and their speed is
///     the tempo;
///   - energy (smoothed ~2 s, × `pe_adapt_energy_gain` around mid) shapes
///     only the look: alpha 0.6 … 1.0,
///     thickness 0.6 … 1.0 (× 1.3 downbeat / drop), ease 2.2 … 1.4;
///   - never empty: when no ring was spawned for 1.25 × spacing (missed
///     beat), or in NO PULSE at the last spacing, or in silence every 2 s,
///     [fill] gives a ring with the same 2 × spacing life, dimmer
///     (NO PULSE 0.5, silence 0.3);
///   - spawns ≥ 400 ms apart.
/// Pure Dart, injected time, deterministic.
class PulseRingPlanner {
  bool _enabled = false;
  double _energyGain = 1.0;

  double _energy = 0.5;
  int _lastObserveMs = -1;
  int _stride = 1;
  int _beatInBar = -1;
  int _beatCount = 0;
  int _dropLeft = 0;
  int _lastSpawnMs = -100000;
  bool _strideSet = false;
  double _spacingMs = 1000;

  static const int minSpawnGapMs = 400;
  static const int maxRings = 3;
  static const int silentSpacingMs = 2000;
  static const double _tauMs = 2000;

  /// At the ring cap, the oldest ring may make room only from 70 % of its
  /// life — a drop's rings must not pop a ring mid-screen.
  static bool mayEvict(double ageMs, int lifeMs) => ageMs >= 0.7 * lifeMs;

  bool get enabled => _enabled;
  double get energy => _energy;
  int get stride => _stride;
  double get spacingMs => _spacingMs;

  /// Keys: `pe_adapt` (>= 0.5 on); `pe_adapt_energy_gain` (0–2, default 1):
  /// how strongly loudness changes the rings' look — the effect's
  /// sensitivity (0 = same look always, 2 = twice the swing around mid).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['pe_adapt'] as num?)?.toDouble();
    if (en != null && !en.isNaN) _enabled = en >= 0.5;
    final g = (cfg['pe_adapt_energy_gain'] as num?)?.toDouble();
    if (g != null && g.isFinite) _energyGain = g.clamp(0.0, 2.0);
  }

  /// Energy as the look uses it, after the sensitivity gain.
  double get lookEnergy =>
      (0.5 + (_energy - 0.5) * _energyGain).clamp(0.0, 1.0);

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

  /// Beats between rings at [bpm]: 1, or 2 when a beat is under the spawn
  /// floor.
  static int strideFor(double bpm) {
    final beatMs = bpm > 0 ? 60000 / bpm : 600.0;
    return beatMs < minSpawnGapMs ? 2 : 1;
  }

  /// Ring life for [spacingMs].
  static int lifeFor(double spacingMs) =>
      (2 * spacingMs).round().clamp(600, 3000);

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
    // Re-chosen only at the bar line (or every 4 beats with no downbeat).
    if (!_strideSet || pos % 4 == 0) {
      final want = strideFor(bpm);
      // Hysteresis: back to every beat only below ~140 BPM, so a song near
      // 150 BPM does not flip the density every bar.
      final beatMs = bpm > 0 ? 60000 / bpm : 600.0;
      if (!_strideSet || want == 2 || beatMs >= minSpawnGapMs + 30) {
        _stride = want;
      }
      _strideSet = true;
    }
    final inDrop = _dropLeft > 0;
    if (inDrop) _dropLeft--;
    // A drop rings on every beat it can (still bounded by the 400 ms floor).
    if (pos % _stride != 0 && !drop) return null;
    if (nowMs < _lastSpawnMs) _lastSpawnMs = nowMs - minSpawnGapMs; // clock back
    if (nowMs - _lastSpawnMs < minSpawnGapMs) return null;
    _lastSpawnMs = nowMs;
    final beatMs = bpm > 0 ? 60000 / bpm : 600.0;
    _spacingMs = math.max(minSpawnGapMs.toDouble(), beatMs * _stride);
    return _ring(accent: downbeat || inDrop, dim: 1.0);
  }

  /// Once per frame without a beat edge: a ring if the screen would
  /// otherwise run empty. [mode] says why. Null = nothing needed.
  /// [screenEmpty]: the screen is (about to be) empty (e.g. a short NO PULSE
  /// ring runs out as silence begins) — then only the 400 ms floor applies.
  PulseRingPlan? fill(int nowMs, PulseFill mode, {bool screenEmpty = false}) {
    final spacing = switch (mode) {
      PulseFill.silent => silentSpacingMs.toDouble(),
      PulseFill.noPulse => _spacingMs.clamp(500.0, 1500.0),
      PulseFill.beat => _spacingMs * 1.25,
    };
    if (nowMs < _lastSpawnMs) _lastSpawnMs = nowMs; // clock stepped back
    final wait = screenEmpty ? minSpawnGapMs.toDouble() : spacing;
    if (nowMs - _lastSpawnMs < wait) return null;
    _lastSpawnMs = nowMs;
    final dim = switch (mode) {
      PulseFill.silent => 0.3,
      PulseFill.noPulse => 0.5,
      PulseFill.beat => 1.0,
    };
    return _ring(
      accent: false,
      dim: dim,
      lifeMs: lifeFor(mode == PulseFill.beat ? _spacingMs : spacing),
    );
  }

  PulseRingPlan _ring(
      {required bool accent, required double dim, int? lifeMs}) {
    final e = lookEnergy;
    return PulseRingPlan(
      lifeMs: lifeMs ?? lifeFor(_spacingMs),
      ease: 2.2 - 0.8 * e,
      intensity: (accent ? 1.0 : 0.6 + 0.4 * e) * dim,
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
    _spacingMs = 1000;
  }
}
