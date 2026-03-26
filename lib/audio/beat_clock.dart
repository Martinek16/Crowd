/// Continuous flywheel BPM clock with hysteresis-based confidence states.
///
/// Runs independently of onset detection — phase advances every frame
/// so beat events fire even during musical breakdowns with no transients.
///
/// Three confidence states with asymmetric hysteresis:
/// - [BeatConfidence.locked]:    tight phase lock (3 missed → drifting)
/// - [BeatConfidence.drifting]:  loose tracking  (5 confirmed → locked, 8 missed → searching)
/// - [BeatConfidence.searching]: lost tempo      (4 confirmed → drifting)

/// Confidence level of the [BeatClock]'s tempo lock.
enum BeatConfidence {
  /// Strongly phase-locked: 5+ consecutive confirmed beats, low phase error.
  /// Use tightest filtering — pre/post-beat transients blocked.
  locked,

  /// Tracking but uncertain: some missed beats or phase drift detected.
  /// Use medium filtering — near-beat pulses only.
  drifting,

  /// Lost tracking: 8+ consecutive missed beats. Resetting aggressively.
  /// Use widest filtering — all trigger sources active.
  searching,
}

/// Continuous flywheel BPM clock.
///
/// Call [update] once per audio analysis frame. Returns true when a beat fires.
/// Exposes [confidence], [phase], and [bpm] for downstream consumers.
class BeatClock {
  BeatConfidence _confidence = BeatConfidence.searching;
  double _phase = 0.0;   // 0–1, 0.0 = on the beat
  double _bpm = 120.0;

  int _missedBeats = 0;
  int _confirmedBeats = 0;

  int _lastBeatMs = 0;
  double _prevPhase = 0.0;

  BeatConfidence get confidence => _confidence;
  double get phase => _phase;
  double get bpm => _bpm;

  /// Update the flywheel clock. Call once per audio analysis frame.
  ///
  /// Returns `true` if a beat fired this frame.
  ///
  /// [dtMs]            — elapsed ms since last call (clamped 1–200ms internally).
  /// [onsetStrength]   — mel-weighted OSF 0–1 ([AudioFeatures.nativeOsf] preferred).
  /// [nativePhaseHint] — PLL phase from native layer (null when unavailable).
  /// [nativeIsBeat]    — whether the native PLL fired a beat this frame.
  /// [ioiBpm]          — Dart IOI histogram BPM (0 = not yet detected).
  /// [ioisConf]        — IOI confidence 0–1.
  /// [nowMs]           — current timestamp in milliseconds.
  bool update({
    required double dtMs,
    required double onsetStrength,
    double? nativePhaseHint,
    bool nativeIsBeat = false,
    required double ioiBpm,
    required double ioisConf,
    required int nowMs,
  }) {
    final dt = dtMs.clamp(1.0, 200.0);

    // ── BPM tracking ─────────────────────────────────────────────────────────
    // Searching: aggressively adopt IOI BPM.
    // Locked/drifting: gentle blend only when IOI is confident.
    if (_confidence == BeatConfidence.searching) {
      if (ioiBpm > 0 && ioisConf > 0.1) {
        _bpm = _bpm * 0.7 + ioiBpm * 0.3;
      }
    } else if (ioiBpm > 0 && ioisConf > 0.4) {
      final blend = _confidence == BeatConfidence.locked ? 0.03 : 0.08;
      _bpm = _bpm * (1.0 - blend) + ioiBpm * blend;
    }
    _bpm = _bpm.clamp(60.0, 200.0);

    // ── Phase advance ─────────────────────────────────────────────────────────
    final periodMs = 60000.0 / _bpm;
    _prevPhase = _phase;
    _phase += dt / periodMs;

    // ── Native PLL phase steering ─────────────────────────────────────────────
    // Gently steer flywheel phase toward the native PLL to stay in sync.
    // Steering strength increases as confidence decreases.
    if (nativePhaseHint != null) {
      double err = nativePhaseHint - _phase;
      if (err > 0.5) err -= 1.0;   // wrap to [-0.5, 0.5]
      if (err < -0.5) err += 1.0;
      final steer = _confidence == BeatConfidence.locked ? 0.05
          : _confidence == BeatConfidence.drifting ? 0.15
          : 0.30;
      _phase += err * steer;
    }

    // ── Onset-based phase correction ──────────────────────────────────────────
    // On strong kicks/beats: pull phase toward the nearest beat boundary.
    final onsetThresh = _confidence == BeatConfidence.locked ? 0.55
        : _confidence == BeatConfidence.drifting ? 0.45
        : 0.35;
    if (onsetStrength > onsetThresh) {
      final distToCurrent = _phase;          // distance to 0.0 (current beat)
      final distToNext = 1.0 - _phase;       // distance to 1.0→0.0 (next beat)
      final phaseError = distToCurrent <= distToNext
          ? -distToCurrent   // pull toward current beat
          : distToNext;      // push forward toward next beat
      final corrStrength = _confidence == BeatConfidence.locked ? 0.08
          : _confidence == BeatConfidence.drifting ? 0.25
          : 0.50;
      _phase += phaseError * corrStrength;
    }

    // ── Phase wrap ────────────────────────────────────────────────────────────
    if (_phase >= 1.0) _phase -= 1.0;
    if (_phase < 0.0) _phase += 1.0;

    // ── Beat detection ────────────────────────────────────────────────────────
    // A beat fires when phase wraps (0.9 → <0.15) or the native PLL fires.
    // Both paths share the same refractory window.
    final refractory = (periodMs * 0.55).clamp(280.0, 900.0);
    final msSinceLast = nowMs - _lastBeatMs;
    final refractoryOk = msSinceLast > refractory;
    final phaseCrossed = _prevPhase >= 0.90 && _phase < 0.15;

    bool beatFired = false;
    if (refractoryOk && (phaseCrossed || nativeIsBeat)) {
      beatFired = true;
      _lastBeatMs = nowMs;
    }

    // ── Confidence state machine ──────────────────────────────────────────────
    // Confirmed: phase crossed AND (native beat OR strong onset corroborates).
    // Missed:    phase crossed AND neither native beat NOR strong onset.
    if (phaseCrossed) {
      final confirmed = nativeIsBeat || onsetStrength > 0.45;
      if (confirmed) {
        _confirmedBeats++;
        _missedBeats = 0;
      } else {
        _missedBeats++;
        _confirmedBeats = 0;
      }
    } else if (nativeIsBeat) {
      // Native fired between crossings (phase slightly off) — still a confirmation.
      _confirmedBeats++;
      _missedBeats = 0;
    }

    switch (_confidence) {
      case BeatConfidence.locked:
        if (_missedBeats >= 3) {
          _confidence = BeatConfidence.drifting;
          _missedBeats = 0;
          _confirmedBeats = 0;
        }
        break;
      case BeatConfidence.drifting:
        if (_confirmedBeats >= 5) {
          _confidence = BeatConfidence.locked;
          _missedBeats = 0;
          _confirmedBeats = 0;
        } else if (_missedBeats >= 8) {
          _confidence = BeatConfidence.searching;
          _missedBeats = 0;
          _confirmedBeats = 0;
        }
        break;
      case BeatConfidence.searching:
        if (_confirmedBeats >= 4) {
          _confidence = BeatConfidence.drifting;
          _missedBeats = 0;
          _confirmedBeats = 0;
        }
        break;
    }

    return beatFired;
  }

  /// Reset all state (call when audio restarts).
  void reset() {
    _confidence = BeatConfidence.searching;
    _phase = 0.0;
    _bpm = 120.0;
    _missedBeats = 0;
    _confirmedBeats = 0;
    _lastBeatMs = 0;
    _prevPhase = 0.0;
  }
}
