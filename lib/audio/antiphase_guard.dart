/// Anti-phase test for the grid BarCadence follows (`bc_antiphase`,
/// 2026-09-26). Dark: off by default.
///
/// After a transition the published grid often settles half a beat off the
/// music. Golden transition traces, grid vs the true beat 10–35 s after the
/// cut: t2 (124→128) +0.48 beat, t5 (break → 100 BPM) +0.48 beat, and the
/// swaps on t1 (crossfade into house) and t4 (break, same grid) land ~0.5 beat
/// off in both the base and the coasting arm — while the same grid was right
/// before the transition. The kick is on the beat, the off-beat bass on the
/// "and" (strong-kick histograms: 50 vs 3), so the RISE of bands 0+1 at the
/// grid's beat versus half a beat later says which half the grid is on.
///
/// Rise, not level: the brief said energy, but on the house pattern the
/// 200 ms off-beat bass holds more band energy than the short kick and the
/// level test flipped a correct grid onto the "and" (m0 0.28 vs m5 0.40 on
/// golden t4). The onset — half-wave rectified frame-to-frame increase — is
/// where the kick dominates.
///
/// WHERE IT LIVES. The brief asked for BeatClock, but with
/// `aa_unified_clock` = 0 (the live value) the phase AudioAnalyzer publishes
/// is the native PLL's, not BeatClock's, so a BeatClock-side flip would change
/// nothing anyone reads. The test therefore sits at BarCadence's input: it
/// adds a 0 / 0.5 offset to the grid phase BarCadence is fed, and it has the
/// coasted flywheel phase to break a tie with — the brief's tie rule.
///
/// Armed on every (re)entry into BarCadence's scope — a (re)lock or the end of
/// a coast. Collects [beats] beats of energy in ±[winMs] around the grid beat
/// and around the "and", decides once, disarms. Sign convention: `phase` 0 =
/// the grid's beat; the returned phase is the corrected one.
class AntiphaseGuard {
  /// `bc_antiphase`.
  bool enabled = false;

  /// `bc_antiphase_ratio`: the "and" must carry this much more energy than
  /// the beat before the grid is flipped (and vice versa to keep it).
  double ratio = 1.3;

  static const int beats = 8;
  static const double winMs = 40;

  /// `bc_antiphase_rolling`: also test continuously while in scope, on
  /// back-to-back windows of [beats] beats, and flip only when TWO windows in
  /// a row (16 beats) both reach the ratio and 6/8. For a hard cut that never
  /// loses the lock (golden t1 crossfade, t2 124→128): nothing re-arms the
  /// one-shot test there. No tie-break — undecided keeps the grid.
  bool rolling = false;

  /// Telemetry of the last flip: `and`/`beat` onset ratio and the beats that
  /// voted for the "and", out of [beats]. [flips] counts them.
  double lastRatio = 0;
  int lastVotes = 0;
  int flips = 0;
  bool lastWasRolling = false;

  int _rollPrev = 0; // verdict of the previous rolling window

  double _offset = 0;
  bool _armed = false;
  double _s0 = 0, _n0 = 0, _s5 = 0, _n5 = 0;
  double _prev = -1;
  int _wraps = 0;
  double _prevEnergy = -1;
  // Per-beat rise sums, to require that the verdict holds beat by beat and
  // not only on the total: random onsets (golden n3_speech.dev0) reached a
  // 1.3 total ratio by chance and a flip cost 14 points of cadence.
  double _b0 = 0, _b5 = 0;
  int _beatsFor5 = 0, _beatsFor0 = 0;

  /// 0 or 0.5 — what is added to the grid phase.
  double get offset => _offset;

  /// True while a test is collecting.
  bool get armed => _armed;

  void arm() {
    if (!enabled) return;
    _armed = true;
    _rollPrev = 0;
    _b0 = _b5 = 0;
    _beatsFor0 = _beatsFor5 = 0;
    _s0 = _n0 = _s5 = _n5 = 0;
    _prev = -1;
    _wraps = 0;
  }

  /// Clear everything, the offset included (new song from scratch).
  void reset() {
    _offset = 0;
    _armed = false;
    _rollPrev = 0;
    _prevEnergy = -1;
    _b0 = _b5 = 0;
    _beatsFor0 = _beatsFor5 = 0;
    _s0 = _n0 = _s5 = _n5 = 0;
    _prev = -1;
    _wraps = 0;
  }

  /// Feed one frame. Returns the corrected grid phase.
  ///
  /// [energy] is bands[0] + bands[1]. [flywheelPhase] is where BarCadence's
  /// coasted flywheel says the beat is, in the same phase frame, or null.
  double onFrame({
    required double phase,
    required double bpm,
    required double energy,
    double? flywheelPhase,
  }) {
    if (!enabled || !phase.isFinite) return phase;
    var p = (phase + _offset) % 1.0;
    if (p < 0) p += 1.0;
    final rise = _prevEnergy < 0 || !energy.isFinite
        ? 0.0
        : (energy - _prevEnergy).clamp(0.0, double.infinity);
    if (energy.isFinite) _prevEnergy = energy;
    final collecting = _armed || rolling;
    if (!collecting || !bpm.isFinite || bpm <= 0) return p;

    final w = winMs / (60000.0 / bpm);
    final d0 = p < 0.5 ? p : 1 - p;
    if (d0 <= w) {
      _s0 += rise;
      _n0++;
      _b0 += rise;
    }
    if ((p - 0.5).abs() <= w) {
      _s5 += rise;
      _n5++;
      _b5 += rise;
    }
    // Close a beat in the middle of it (0.25), where neither window is open.
    if (_prev < 0.25 && p >= 0.25 && (_b0 > 0 || _b5 > 0)) {
      if (_b5 > _b0) {
        _beatsFor5++;
      } else if (_b0 > _b5) {
        _beatsFor0++;
      }
      _b0 = _b5 = 0;
    }
    if (_prev > 0.75 && p < 0.25) _wraps++;
    _prev = p;
    if (_wraps < beats || _n0 == 0 || _n5 == 0) return p;

    final m0 = _s0 / _n0;
    final m5 = _s5 / _n5;
    final need = (beats * 3 / 4).ceil();
    final r = m0 > 0 ? m5 / m0 : (m5 > 0 ? 99.0 : 1.0);
    final votes = _beatsFor5;
    final verdict = m5 > m0 * ratio && _beatsFor5 >= need
        ? -1 // the "and"
        : (m0 > m5 * ratio && _beatsFor0 >= need ? 1 : 0);
    if (_armed) {
      _armed = false;
      _rollPrev = 0;
      if (verdict == -1) {
        _flip(r, votes, rollingFlip: false);
      } else if (verdict == 0 &&
          flywheelPhase != null &&
          flywheelPhase.isFinite) {
        // Undecided: side with the coasted flywheel.
        final keep = _circ(p - flywheelPhase).abs();
        final flip = _circ(p + 0.5 - flywheelPhase).abs();
        if (flip < keep) _flip(r, votes, rollingFlip: false);
      }
    } else {
      // Rolling: two windows in a row must both point at the "and".
      if (verdict == -1 && _rollPrev == -1) {
        _flip(r, votes, rollingFlip: true);
        _rollPrev = 0;
      } else {
        _rollPrev = verdict;
      }
    }
    _s0 = _n0 = _s5 = _n5 = 0;
    _beatsFor0 = _beatsFor5 = 0;
    _wraps = 0;
    p = (phase + _offset) % 1.0;
    return p < 0 ? p + 1.0 : p;
  }

  void _flip(double r, int votes, {required bool rollingFlip}) {
    _offset = _offset == 0 ? 0.5 : 0;
    lastRatio = r;
    lastVotes = votes;
    lastWasRolling = rollingFlip;
    flips++;
  }

  static double _circ(double x) => x - x.roundToDouble();

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bc_antiphase'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final r = (cfg['bc_antiphase_ratio'] as num?)?.toDouble();
    if (r != null) ratio = r.clamp(1.05, 3.0);
    final roll = (cfg['bc_antiphase_rolling'] as num?)?.toDouble();
    if (roll != null) rolling = roll >= 0.5;
  }
}
