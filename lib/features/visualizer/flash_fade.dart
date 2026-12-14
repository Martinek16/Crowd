import 'dart:math' as math;

/// Beat flash with a slow fade for the Flash effect (issue-119, dark
/// `fe_fade`).
///
/// Motivation: owner 2026-12-13 (thread "Izboljšaj prikaz in delovanje
/// efektov"): the tempo hold (`fe_tempo_stride`, issue-104) "is odd — it
/// depends on the music again"; better "on every main beat the light comes on
/// and then slowly goes out". First field scores of Flash: 7,7/10 (session
/// 5df6b18a), uneven rhythm in most windows.
///
/// It keeps the point of the 2026-12-11 "no momentary blinks" rule — the
/// light never blinks short. Each attack decays over
/// [fadeBeats] beats (default 1.5, 450–1600 ms), so at most tempos the torch
/// is still glowing when the next main beat lands — it breathes with the
/// beat instead of switching.
///
/// Rule:
///   - main beat = every beat up to ~133 BPM, every 2nd beat above (the
///     stride counts from the downbeat, so the 2nd-beat pattern sits on the
///     bar);
///   - attack level = 0.55 + 0.45 · energy (downbeat +0.15, drop = 1.0);
///     fade × 1.3 (quiet) … × 0.8 (loud), mid = 1.5 beats (issue-125);
///     energy is scaled around mid by `fe_fade_energy_gain` (0–2);
///   - level after the attack: peak · (1 − age / fade)², i.e. quick at first
///     then slow — reads like a lamp cooling down;
///   - attacks at least [minGapMs] (400 ms) apart ⇒ ≤ 2.5 rises per second,
///     under WCAG 2.3.1's 3 flashes/s. A fade is not a flash (gradual).
///
/// Needs a dimmable torch (iOS any; Android 13+ with a strength level > 1).
/// Without one Flash keeps its on/off behaviour — the effect decides, this
/// class only computes the level. Pure Dart, injected time, deterministic.
class FlashFade {
  bool _enabled = false;
  double _fadeBeats = 1.5;
  int _minFadeMs = 450;
  int _maxFadeMs = 1600;
  int _minGapMs = 400;
  double _energyGain = 1.0;

  int _attackMs = -1;
  int _fadeMs = 0;
  double _peak = 0;
  int _beatInBar = -1;
  int _beatCount = 0;

  bool get enabled => _enabled;
  int get minGapMs => _minGapMs;
  double get fadeBeats => _fadeBeats;

  /// Keys: `fe_fade` (>= 0.5 on), `fe_fade_beats` (0.75–3),
  /// `fe_fade_min_ms` (300–1000), `fe_fade_max_ms` (800–3000),
  /// `fe_fade_gap_ms` (334–1000; the seam's hard floor is 334).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['fe_fade'] as num?)?.toDouble();
    if (en != null && !en.isNaN) _enabled = en >= 0.5;
    final beats = (cfg['fe_fade_beats'] as num?)?.toDouble();
    if (beats != null && beats.isFinite) _fadeBeats = beats.clamp(0.75, 3.0);
    final minMs = (cfg['fe_fade_min_ms'] as num?)?.toDouble();
    if (minMs != null && minMs.isFinite) {
      _minFadeMs = minMs.round().clamp(300, 1000);
    }
    final maxMs = (cfg['fe_fade_max_ms'] as num?)?.toDouble();
    if (maxMs != null && maxMs.isFinite) {
      _maxFadeMs = maxMs.round().clamp(800, 3000);
    }
    // issue-125: Flash's sensitivity — how strongly loudness moves the
    // flash brightness and the fade length (0 = same flash always).
    final g = (cfg['fe_fade_energy_gain'] as num?)?.toDouble();
    if (g != null && g.isFinite) _energyGain = g.clamp(0.0, 2.0);
    final gap = (cfg['fe_fade_gap_ms'] as num?)?.toDouble();
    if (gap != null && gap.isFinite) _minGapMs = gap.round().clamp(334, 1000);
  }

  /// Beats between main-beat flashes at [bpm]: 1 while a beat is at least
  /// [minGapMs] + 50 ms long (≈ 133 BPM at the default 400 ms), else 2 — so
  /// beat jitter never lets the gap drop single beats.
  int strideFor(double bpm) =>
      bpm > 0 && 60000 / bpm < _minGapMs + 50 ? 2 : 1;

  /// Energy after the sensitivity gain, around mid (0.5).
  double lookEnergy(double energy) {
    final e = energy.isFinite ? energy.clamp(0.0, 1.0) : 0.5;
    return (0.5 + (e - 0.5) * _energyGain).clamp(0.0, 1.0);
  }

  /// Fade length for one attack at [bpm] with [stride]. [energy] (after the
  /// gain) stretches quiet fades (× 1.3) and shortens loud ones (× 0.8).
  int fadeMsFor(double bpm, int stride, {double energy = 0.5}) {
    final beatMs = bpm > 0 ? 60000 / bpm : 600.0;
    final k = 1.3 - 0.5 * lookEnergy(energy);
    return (beatMs * stride * _fadeBeats * k / 1.05)
        .round()
        .clamp(_minFadeMs, math.max(_minFadeMs, _maxFadeMs));
  }

  /// Whether this beat is a main beat. Call once per beat (or drop) edge,
  /// before [attack]. Counts the bar position like FlashStride.
  bool isMainBeat({required double bpm, required bool downbeat}) {
    if (downbeat) {
      _beatInBar = 0;
    } else if (_beatInBar >= 0) {
      _beatInBar = (_beatInBar + 1) % 4;
    }
    final pos = _beatInBar >= 0 ? _beatInBar : _beatCount;
    _beatCount++;
    return pos % strideFor(bpm) == 0;
  }

  /// True when an attack at [nowMs] keeps the [minGapMs] spacing.
  bool gapOk(int nowMs) =>
      _attackMs < 0 || nowMs < _attackMs || nowMs - _attackMs >= _minGapMs;

  /// Start a flash at [nowMs]. [energy] 0–1. The caller has already checked
  /// [gapOk] and the safety seam.
  void attack(int nowMs,
      {required double bpm,
      double energy = 0.5,
      bool downbeat = false,
      bool drop = false,
      double? peak}) {
    final e = lookEnergy(energy);
    _peak = peak ??
        (drop ? 1.0 : (0.55 + 0.45 * e + (downbeat ? 0.15 : 0.0)).clamp(0.0, 1.0));
    _fadeMs = fadeMsFor(bpm, strideFor(bpm), energy: energy);
    _attackMs = nowMs;
  }

  /// Torch level 0–1 at [nowMs].
  double level(int nowMs) {
    if (_attackMs < 0 || _fadeMs <= 0) return 0;
    final age = nowMs - _attackMs;
    if (age < 0) return _peak; // clock stepped back: hold, never jump dark
    if (age >= _fadeMs) return 0;
    final x = 1.0 - age / _fadeMs;
    final l = _peak * x * x;
    // Below half of an 8-step driver level the torch is off anyway; report 0
    // so the effect's on/off state matches the light (show log, sync).
    return l < 1 / 16 ? 0 : l;
  }

  /// Off now (silence, no pulse).
  void off() {
    _attackMs = -1;
    _peak = 0;
  }

  void reset() {
    off();
    _beatInBar = -1;
    _beatCount = 0;
  }
}

/// Quantises a 0–1 torch level to [steps] driver levels (Android strength
/// levels; iOS uses 8 so a fade is ~8 native calls). Returns 0 below half a
/// step, so a fade ends cleanly off.
double quantiseTorchLevel(double level, int steps) {
  if (!level.isFinite || level <= 0 || steps < 1) return 0;
  final n = math.min(steps, 8);
  final q = (level.clamp(0.0, 1.0) * n).round();
  return q / n;
}
