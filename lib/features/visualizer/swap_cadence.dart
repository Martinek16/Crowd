// Swap cadence regulator.
//
// The visualizer can receive many trigger candidates per musical beat: the
// kick, the snare, the hat on the "and", pulse-detector anticipations, etc.
// When we react to every one of them the screen flashes faster than the
// user's sense of the song — annoying at best, nausea-inducing at worst.
//
// This class watches the recent **swap rate** and decides which beats the
// [SwapEffect] is allowed to act on:
//
//   • full     — every beat may swap        (≤ ~1.5 swaps/s sustained)
//   • halfTime — only beats 1 and 3 in a 4-beat bar (~1.5–3.0 swaps/s)
//   • barOnly  — only the downbeat           (> 3.0 swaps/s)
//
// Hysteresis keeps the mode stable: we only downgrade when we are clearly
// above the ceiling, and only upgrade after sustained calm.  The resulting
// behaviour matches professional VJ software: dense / fast music lands one
// decisive swap per bar instead of a stroboscopic smear.
//
// The regulator has no notion of audio — it is driven by (1) records of
// past swaps and (2) the current [beatInBar] index supplied by [BeatClock].
// All hot-path operations are O(1): record() amortises to a ring append,
// [allow] is three integer compares, and [density] is a single loop over
// the fixed-size ring.
library;

/// Integer cadence levels.  Values are the number of swaps the regulator
/// permits per 4-beat bar and are used directly as divisors by SwapEffect.
enum SwapCadence {
  full(4),
  halfTime(2),
  barOnly(1);

  const SwapCadence(this.beatsPerBar);

  /// How many swap permissions this cadence grants per 4-beat bar.
  final int beatsPerBar;
}

class SwapCadenceRegulator {
  /// Max number of timestamps kept for density analysis.  16 covers ~8 s at
  /// 2 Hz swap rate, plenty to decide a cadence mode without allocating.
  static const int _ringSize = 16;
  static const int _densityWindowMs = 4000;
  static const int _evalIntervalMs = 500;

  // Thresholds expressed in "swaps per second", evaluated over the density
  // window.  The halfTime → barOnly jump has a higher raise-threshold than
  // the full → halfTime jump because bar-only is a much bigger visual
  // change and we don't want to engage it casually.
  double _raiseToHalfTime = 1.8;
  double _raiseToBarOnly = 3.0;
  // Lowering thresholds must be strictly below their raise counterparts —
  // that gap is the hysteresis that prevents oscillation.
  double _lowerToHalfTime = 2.2;
  double _lowerToFull = 1.2;

  // Minimum time at a cadence mode before we allow further downgrades.
  // Lowered 1500→800 — at 1500ms, two early claps could put us in halfTime
  // for ~2 s before the regulator considered upgrading, which read to users
  // as "the app stopped reacting". 800 ms still smooths single-song spikes
  // but lets the cadence breathe with the actual rhythm.
  static const int _minHoldMs = 800;

  // Hard BPM ceiling on per-beat swaps: 4 swaps/second (= 240 BPM).
  // Above this, force half-time regardless of density — real music
  // rarely exceeds 200 BPM but DJ pitch-up / drum'n'bass can.
  static const double _bpmCapHalfTime = 240.0;

  final List<int> _timestamps = <int>[];
  SwapCadence _cadence = SwapCadence.full;
  int _enteredCadenceAtMs = 0;
  int _lastEvalMs = 0;

  // Beat-confidence floor.  Below this, the regulator refuses to escalate
  // into [barOnly] and demotes any existing barOnly back to halfTime.
  // Rationale: in ambient / jazz / acoustic passages BeatClock confidence
  // sinks; staying in barOnly there *freezes* the visual on what is often a
  // wrong barline.  Better to keep firing — halfTime is the lowest safe
  // floor that still respects density / BPM ceiling.
  static const double _lowConfidenceThreshold = 0.30;
  double _lastConfidence = 1.0;

  /// Current cadence mode.  Exposed for telemetry / debug overlays.
  SwapCadence get cadence => _cadence;

  /// Current density expressed as swaps / second over the last 4 s.  Cheap
  /// to call — a single loop over [_ringSize] ints.
  double density(int nowMs) {
    if (_timestamps.isEmpty) return 0.0;
    var count = 0;
    for (final t in _timestamps) {
      if (nowMs - t <= _densityWindowMs) count++;
    }
    return count / (_densityWindowMs / 1000.0);
  }

  /// Allow a candidate swap at the given musical position?  The regulator
  /// only *refuses* — it never manufactures swaps.  So a false return means
  /// "this candidate is musically valid but too rapid for the current
  /// density; skip it this beat".
  ///
  /// [beatInBar] is 0..3 from BeatClock; [hasBarInfo] tells us whether bar
  /// counting is currently meaningful (locked / drifting) so we can fall
  /// back to a pure density cap when BeatClock is still searching.
  bool allow({
    required int beatInBar,
    required bool hasBarInfo,
    required bool isDownbeat,
    required int nowMs,
  }) {
    if (_cadence == SwapCadence.full) return true;

    // When bar info is unreliable we can't use musical position as a filter,
    // so the density cap takes over: approve roughly every (beatsPerBar)th
    // candidate by spacing based on the measured density.  This is a safe
    // fallback that still reduces visual rate proportionally.
    if (!hasBarInfo) {
      final d = density(nowMs);
      if (_cadence == SwapCadence.barOnly && d > 1.5) return false;
      if (_cadence == SwapCadence.halfTime && d > 2.5) return false;
      return true;
    }

    switch (_cadence) {
      case SwapCadence.halfTime:
        return isDownbeat || beatInBar == 2;
      case SwapCadence.barOnly:
        return isDownbeat;
      case SwapCadence.full:
        return true;
    }
  }

  /// Record that a swap just happened at [nowMs] and re-evaluate the cadence
  /// mode.  Must be called after every successful swap (not before — we
  /// want the record to reflect reality, not intent).
  ///
  /// Optional [bpm] lets the regulator apply the 4 Hz hard cap (≥240 BPM
  /// forces half-time) without waiting for density to climb.  Pass `0` /
  /// omit when BPM is unknown (searching state) — density rules still apply.
  void record(int nowMs, {double bpm = 0, double confidence = 1.0}) {
    _lastConfidence = confidence;
    _timestamps.add(nowMs);
    if (_timestamps.length > _ringSize) {
      _timestamps.removeAt(0);
    }
    _maybeEvaluate(nowMs, bpm: bpm);
  }

  /// Signal that BeatClock just lost lock (entered `searching`).  Resets the
  /// cadence to `full` so the next lock starts from a clean slate — without
  /// this, a halfTime/barOnly state from the previous song's tail would carry
  /// across into the new groove and feel "stuck" for ~2 s before the
  /// regulator caught up.  Cheap (one assignment + timestamp).
  void notifyLockLost(int nowMs) {
    if (_cadence != SwapCadence.full) {
      _cadence = SwapCadence.full;
      _enteredCadenceAtMs = nowMs;
    }
  }

  /// Apply remote DSP-config overrides.  Keys are read lazily so missing
  /// fields retain the defaults above.  Raise/lower pairs are clamped so
  /// the invariant `lower < raise` always holds — avoids deadlocked
  /// hysteresis when config is hand-edited.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _raiseToHalfTime = (cfg['sc_raise_half'] as num?)?.toDouble() ?? _raiseToHalfTime;
    _raiseToBarOnly  = (cfg['sc_raise_bar']  as num?)?.toDouble() ?? _raiseToBarOnly;
    _lowerToHalfTime = (cfg['sc_lower_half'] as num?)?.toDouble() ?? _lowerToHalfTime;
    _lowerToFull     = (cfg['sc_lower_full'] as num?)?.toDouble() ?? _lowerToFull;
    // Enforce ordering: raise must exceed lower in each pair.
    if (_raiseToHalfTime <= _lowerToFull) {
      _raiseToHalfTime = _lowerToFull + 0.3;
    }
    if (_raiseToBarOnly <= _lowerToHalfTime) {
      _raiseToBarOnly = _lowerToHalfTime + 0.3;
    }
  }

  void reset() {
    _timestamps.clear();
    _cadence = SwapCadence.full;
    _enteredCadenceAtMs = 0;
    _lastEvalMs = 0;
  }

  void _maybeEvaluate(int nowMs, {double bpm = 0}) {
    if (nowMs - _lastEvalMs < _evalIntervalMs) return;
    _lastEvalMs = nowMs;
    final d = density(nowMs);
    final heldMs = nowMs - _enteredCadenceAtMs;
    // BPM-aware ceiling: above 240 BPM (4 swaps/s) per-beat would cross the
    // photosensitivity floor — force half-time regardless of density.
    final bpmForcesHalfTime = bpm >= _bpmCapHalfTime;

    // When BPM is known, scale the halfTime/barOnly thresholds so that firing
    // on every beat (density ≈ bpm/60) never triggers a cadence downgrade.
    // Fixed thresholds of 1.8/3.0 cause constant halfTime at 120+ BPM because
    // 120 BPM = 2.0 swaps/s > 1.8.  Only downgrade when density is meaningfully
    // above the expected beat rate (≥20% extra = subdivisions leaking through).
    final beatRate = bpm > 0 ? bpm / 60.0 : 2.0;
    final effectiveRaiseHalf = bpm > 0 ? _raiseToHalfTime.clamp(beatRate * 1.2, 6.0) : _raiseToHalfTime;
    final effectiveRaiseBar  = bpm > 0 ? _raiseToBarOnly.clamp(beatRate * 2.0, 8.0)  : _raiseToBarOnly;
    final effectiveLowerFull = bpm > 0 ? _lowerToFull.clamp(beatRate * 0.80, 3.0)    : _lowerToFull;

    // Confidence floor: at low BeatClock confidence we never want barOnly.
    // Bar position is unreliable there, so locking to the (probably wrong)
    // downbeat reads as "frozen". HalfTime is the lowest cadence allowed.
    final lowConf = _lastConfidence < _lowConfidenceThreshold;

    SwapCadence next = _cadence;
    switch (_cadence) {
      case SwapCadence.full:
        if (d > effectiveRaiseBar && !lowConf) {
          next = SwapCadence.barOnly;
        } else if (d > effectiveRaiseHalf || bpmForcesHalfTime) {
          next = SwapCadence.halfTime;
        }
        break;
      case SwapCadence.halfTime:
        if (d > effectiveRaiseBar && heldMs > _minHoldMs && !lowConf) {
          next = SwapCadence.barOnly;
        } else if (d < effectiveLowerFull && heldMs > _minHoldMs && !bpmForcesHalfTime) {
          next = SwapCadence.full;
        }
        break;
      case SwapCadence.barOnly:
        if (lowConf) {
          // Confidence collapsed — escape barOnly immediately, ignore minHold.
          next = SwapCadence.halfTime;
        } else if (d < _lowerToHalfTime && heldMs > _minHoldMs) {
          next = SwapCadence.halfTime;
        }
        break;
    }

    if (next != _cadence) {
      _cadence = next;
      _enteredCadenceAtMs = nowMs;
    }
  }
}
