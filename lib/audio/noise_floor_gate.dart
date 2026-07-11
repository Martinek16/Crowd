/// Adaptive RMS gate: tracks the running noise floor (slow rise, fast fall)
/// and opens only when the signal rises clearly above it, with hysteresis
/// and a hold ("hangover") so inter-beat troughs cannot flap it shut.
///
/// Discriminates music from steady ambient noise by DYNAMICS: a constant
/// hum raises the floor until it can never exceed `openK x floor`, while
/// music at a distance (rms swinging e.g. 0.003–0.008) keeps the floor near
/// the troughs and re-opens on every peak. Because the floor converges to
/// the trough level itself, any closeK > 1 would close the gate between
/// beats — [holdMs] keeps it open as long as peaks keep arriving (beats at
/// >= 60 BPM are <= 1000 ms apart, well inside the default 1500 ms hold);
/// true silence has no peaks, so the gate closes one hold after the music
/// stops.
class NoiseFloorGate {
  NoiseFloorGate({
    this.absFloor = 0.0012,
    this.openK = 2.2,
    this.closeK = 1.3,
    this.riseTauMs = 10000,
    this.fallAlpha = 0.5,
    this.floorMin = 0.0003,
    this.floorMax = 0.05,
    this.holdMs = 1500,
  });

  double absFloor;
  double openK;
  double closeK;
  double riseTauMs;
  double fallAlpha;
  double floorMin;
  double floorMax;
  double holdMs;

  double _floor = -1;
  double _lastMs = -1;
  double _lastStrongMs = -1;
  bool _open = false;

  double get floor => _floor < 0 ? floorMin : _floor;
  bool get isOpen => _open;

  /// Feed one rms sample; returns whether the gate is open after the update.
  bool update(double rms, double nowMs) {
    if (_floor < 0) {
      _floor = rms.clamp(floorMin, floorMax);
      _lastMs = nowMs;
      return _open;
    }
    final dt = (nowMs - _lastMs).clamp(1.0, 200.0);
    _lastMs = nowMs;
    if (rms < _floor) {
      _floor += (rms - _floor) * fallAlpha;
    } else {
      final alpha = dt / riseTauMs;
      _floor += (rms - _floor) * alpha;
    }
    _floor = _floor.clamp(floorMin, floorMax);

    final openThresh = absFloor > (_floor * openK) ? absFloor : _floor * openK;
    if (rms >= openThresh) {
      _open = true;
      _lastStrongMs = nowMs;
    } else if (_open) {
      final closeThresh = (absFloor * 0.8) > (_floor * closeK)
          ? absFloor * 0.8
          : _floor * closeK;
      final heldOver = _lastStrongMs >= 0 && nowMs - _lastStrongMs < holdMs;
      if (rms < closeThresh && !heldOver) _open = false;
    }
    return _open;
  }

  void reset() {
    _floor = -1;
    _lastMs = -1;
    _lastStrongMs = -1;
    _open = false;
  }
}
