/// Half-beat phase guard — the missing correction for a grid that locked onto
/// the off-beat.
///
/// MOTIVATION. BeatClock has three octave defences (TempoOctaveArbiter,
/// HalfTempoGuard, NativeOctaveGuard) and all three answer the same question:
/// is the PERIOD wrong. None of them answers the other one: is the period right
/// and the PHASE half a beat out. That case is stable by construction — on a
/// half-beat lock every second onset still lands on a grid beat, so the miss
/// counter climbs at half rate and `bc_miss_drifting` (10) is never reached.
/// The clock stays locked on the wrong half forever.
///
/// MEASURED (offline harness, 128 BPM, 16 start-phase offsets, 120 s each,
/// live 1.6.3 config): with an open hi-hat on the "and" louder than the kick,
/// the grid sits on the hat at 10 of 16 offsets and never recovers.
///
/// EVIDENCE. Two accumulators fed with the bass-weighted onset the clock
/// already computes (`onsetStrength * spectralKickWeight`): one for the window
/// around the grid beat, one for the window around grid + half a beat. Over a
/// sliding 4-bar window the kick has to win the on-grid bucket. If the off-grid
/// bucket wins by [_ratio] for [_windowsNeeded] consecutive windows, the phase
/// is shifted by half a beat.
///
/// WHY IT CANNOT OSCILLATE. A flip only happens after two full windows of
/// consistent evidence, the accumulators are cleared on every flip, and a
/// refractory period blocks the next flip. A flip that was correct removes its
/// own evidence: the buckets swap roles, so the next window sees the kick
/// on-grid and the counter never re-arms.
///
/// Dark launch: `bc_half_phase_guard` < 0.5 (Dart default) = never fires.
class HalfPhaseGuard {
  bool _enabled = false;

  /// How much stronger the off-grid bucket must be to count as evidence.
  static const double _ratio = 1.5;

  /// Consecutive windows of evidence required before shifting.
  static const int _windowsNeeded = 2;

  /// Window length in beats — four 4/4 bars.
  static const int _windowBeats = 16;

  /// Half-width of each bucket, as a fraction of a beat.
  static const double _bucketHalfWidth = 0.125;

  /// Minimum total energy in a window before it is allowed to vote. A silent
  /// window must not produce a 0-vs-0 verdict.
  static const double _minWindowEnergy = 1.0;

  /// No second flip within this many milliseconds of the last one.
  static const double _refractoryMs = 8000;

  double _onGrid = 0.0;
  double _offGrid = 0.0;
  double _windowEndMs = -1;
  int _consecutive = 0;
  double _lastFlipMs = -1;
  int _flips = 0;

  bool get enabled => _enabled;

  /// Number of half-beat shifts performed since the last [reset].
  int get flips => _flips;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final v = (cfg['bc_half_phase_guard'] as num?)?.toDouble();
    if (v != null) _enabled = v >= 0.5;
  }

  void reset() {
    _onGrid = 0.0;
    _offGrid = 0.0;
    _windowEndMs = -1;
    _consecutive = 0;
    _lastFlipMs = -1;
    _flips = 0;
  }

  /// Feed one frame. Returns true when the caller must shift its grid phase by
  /// half a beat.
  ///
  /// [kickOnset] is the bass-weighted onset — a treble transient must not vote.
  /// [phase] is the grid phase in [0, 1). Only called while locked; any other
  /// state clears the evidence, because a grid that is still moving cannot
  /// tell the two buckets apart.
  bool update({
    required bool locked,
    required double phase,
    required double kickOnset,
    required double periodMs,
    required double nowMs,
  }) {
    if (!_enabled || !locked || !periodMs.isFinite || periodMs <= 0) {
      if (!locked) reset();
      return false;
    }

    if (_windowEndMs < 0) {
      _windowEndMs = nowMs + periodMs * _windowBeats;
      return false;
    }

    if (kickOnset > 0) {
      final distToGrid = phase > 0.5 ? 1.0 - phase : phase;
      if (distToGrid <= _bucketHalfWidth) {
        _onGrid += kickOnset;
      } else if ((phase - 0.5).abs() <= _bucketHalfWidth) {
        _offGrid += kickOnset;
      }
    }

    if (nowMs < _windowEndMs) return false;
    _windowEndMs = nowMs + periodMs * _windowBeats;

    final total = _onGrid + _offGrid;
    final offWins = total >= _minWindowEnergy && _offGrid >= _onGrid * _ratio;
    _onGrid = 0.0;
    _offGrid = 0.0;
    if (!offWins) {
      _consecutive = 0;
      return false;
    }

    _consecutive++;
    if (_consecutive < _windowsNeeded) return false;
    if (_lastFlipMs >= 0 && nowMs - _lastFlipMs < _refractoryMs) return false;

    _consecutive = 0;
    _lastFlipMs = nowMs;
    _flips++;
    return true;
  }
}
