/// No heard onset, no colour swap (`bl_heard`, 2026-09-28). Dark: off.
///
/// Owner, field test on +93: the Highway to Hell intro — a chord, silence, a
/// chord — swaps on the chord (right) and then keeps swapping in the silence
/// on the predicted tempo (wrong). "What we hear decides whether a swap
/// happens; prediction only decides exactly when."
///
/// WHY NOT A PER-BEAT ±W TEST. Measured on the replays with `bl_phase_live`
/// on: "an onset within ±60 ms of the beat" is 52–53 % on the field traces
/// against a chance level of 35–53 % — a per-beat rule would halve the swaps
/// in pop and rock. What does separate is whether ANYTHING was heard lately:
/// "at least one onset in the last 1.5 beats" blocks 2–3 % of swaps in bars
/// with a regular beat (`bp` ≥ 0.4), 5–16 % in bars without one, 37–50 % in
/// the calm part of golden d2, and 0 % on a3_128_plain.
///
/// RULE.
/// * A BarCadence swap (grid, free flywheel or coast) may happen only if an
///   onset — a native OSF edge or a native isBeat edge — was heard within the
///   last [windowBeats] beats. The approved envelope was [beat − 1.5 beats,
///   beat + 80 ms], but a swap commits one fire lead BEFORE its beat, so the
///   last ~165 ms of that window are the future. Counted back from the commit
///   instead, 2.0 beats is the same length and measured the same: blocked
///   1–3 % of swaps in bars with a regular beat, 4–14 % without, 41 % in d2's
///   calm part, 0 % on a3 (1.5 beats counted back from the commit blocked
///   5–7 % in bars WITH a beat on field_2def / c32).
/// * An onset after a GAP swaps AT ONCE ([takeHit]) — the caller then snaps
///   the grid onto it. A gap is a blocked grid swap, or [windowBeats] beats
///   with nothing heard before this onset: the second is what makes a sparse
///   intro work when the clock never locks at all (spliced s1_chords_room:
///   `searching` for all 90 s, so BarCadence never led and every swap in the
///   silence was the WATCHDOG). The next grid swap is held off for
///   [hitHoldBeats] so the two do not double.
/// * The caller lets the watchdog fire only on a frame with a heard onset:
///   never-freeze keeps working in music, and a silent room gets nothing.
/// * Brightness: scaled by [dim] once nothing has been heard for
///   [windowBeats] beats — not on every blocked swap, or a detector that
///   misses a beat now and then would make the brightness flicker. The
///   caller's brightness layer smooths the step.
/// * [quietMs]: how long nothing has been heard (telemetry / tests).
///
/// Pure Dart, injected time.
class HeardGate {
  /// `bl_heard`.
  bool enabled = false;

  /// `bl_heard_beats`: how far back an onset still counts.
  double windowBeats = 2.0;

  /// `bl_heard_dim`: brightness scale while in a gap.
  double dim = 0.7;

  static const double hitHoldBeats = 0.6;

  double _lastOnsetMs = -1;
  double _gapBeforeMs = 0;
  bool _gap = false;
  double _hitMs = -1;

  /// Swaps blocked / onsets that ended a gap (telemetry).
  int blocked = 0;
  int hits = 0;

  bool get inGap => enabled && _gap;

  double brightnessScale({required double nowMs, required double bpm}) {
    if (!enabled) return 1.0;
    final beatMs = bpm > 0 && bpm.isFinite ? 60000.0 / bpm : 500.0;
    return quietMs(nowMs) > windowBeats * beatMs ? dim : 1.0;
  }

  /// Milliseconds since the last heard onset; infinite before the first.
  double quietMs(double nowMs) =>
      _lastOnsetMs < 0 ? double.infinity : nowMs - _lastOnsetMs;

  /// Quiet duration (ms) immediately preceding the most recent heard onset.
  double get gapBeforeMs => _gapBeforeMs;

  /// Every frame, before any decision.
  void onFrame({required double nowMs, required bool onset}) {
    if (!onset) return;
    _gapBeforeMs =
        _lastOnsetMs < 0 ? double.infinity : nowMs - _lastOnsetMs;
    _lastOnsetMs = nowMs;
  }

  /// Was anything heard in the last [windowBeats] beats? No state change —
  /// for swap paths that are not BarCadence's (the beat-less textural one).
  bool heardRecently({required double nowMs, required double bpm}) {
    if (!enabled) return true;
    final beatMs = bpm > 0 && bpm.isFinite ? 60000.0 / bpm : 500.0;
    return quietMs(nowMs) <= windowBeats * beatMs;
  }

  /// May a swap committed at [nowMs] happen?
  bool allowEdge({required double nowMs, required double bpm}) {
    if (!enabled) return true;
    final beatMs = bpm > 0 && bpm.isFinite ? 60000.0 / bpm : 500.0;
    if (_hitMs >= 0 && nowMs - _hitMs < hitHoldBeats * beatMs) return false;
    final ok = _lastOnsetMs >= 0 && nowMs - _lastOnsetMs <= windowBeats * beatMs;
    if (ok) {
      _gap = false;
    } else {
      _gap = true;
      blocked++;
    }
    return ok;
  }

  /// True when this frame's onset ends a gap: swap now. Call after
  /// [onFrame] of the same frame.
  bool takeHit({
    required double nowMs,
    required bool onset,
    required double bpm,
  }) {
    if (!enabled || !onset) return false;
    final beatMs = bpm > 0 && bpm.isFinite ? 60000.0 / bpm : 500.0;
    if (!_gap && _gapBeforeMs <= windowBeats * beatMs) return false;
    _gap = false;
    _hitMs = nowMs;
    hits++;
    return true;
  }

  void reset() {
    _lastOnsetMs = -1;
    _gapBeforeMs = 0;
    _gap = false;
    _hitMs = -1;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bl_heard'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final w = (cfg['bl_heard_beats'] as num?)?.toDouble();
    if (w != null) windowBeats = w.clamp(0.5, 4.0);
    final d = (cfg['bl_heard_dim'] as num?)?.toDouble();
    if (d != null) dim = d.clamp(0.3, 1.0);
  }
}
