/// Photosensitivity floor for the SHARED-GRID colour path
/// (`gs_flip_floor_enabled`, dark launch, default OFF).
///
/// **Why.** Every reactive colour commit in `SwapEffect` passes the code-level
/// 334 ms floor (`VisualStateMachine.kPhotosensitivityFloorMs`). The shared
/// grid path does not: `applyHostSwap` writes the colour straight through, and
/// in group mode — host included, since the host follows its own grid — that
/// path is the ONLY thing that flips the colour. Field session 1471a26a
/// (2026-10-20, SM-G780G, 1.6.8, role host, 21 min, Basic): 1549 visible flips,
/// 21 of them under 334 ms, the shortest 42 ms. Every one sits on a grid index
/// jump inside one epoch (143 -> 122, 241 -> 304, 80 -> 85): the legacy
/// HostGridSteer keeps the anchor fixed and feeds the live BPM, so a tempo
/// change moves boundary k by k * delta-swapMs (see host_grid_steer.dart).
///
/// **Design: track the target, never skip it.** A flip that arrives inside the
/// floor is not dropped — the newest TARGET colour is remembered and shown as
/// soon as the floor has elapsed. Dropping would leave this device on the
/// opposite parity from every other device for a whole interval; deferring
/// converges on the same colour at most [minGapMs] later. A target that returns
/// to the colour already shown (A -> B -> A inside the floor, the 42 + 67 ms
/// pair in 1471a26a) cancels and draws nothing — which is the right answer.
///
/// The floor value is NOT remote-tunable (same rule as the reactive floor);
/// only the switch is. Pure Dart, injected time, deterministic.
class GridFlipFloor {
  GridFlipFloor({this.minGapMs = 334});

  /// Must equal `VisualStateMachine.kPhotosensitivityFloorMs` (pinned by test).
  final int minGapMs;

  bool _enabled = false;
  bool get enabled => _enabled;

  bool? _target;
  int _lastFlipMs = 0; // 0 = nothing shown through the floor yet
  int _deferred = 0;
  int _cancelled = 0;

  /// Flips that had to wait for the floor (telemetry / tests).
  int get deferred => _deferred;

  /// Targets that returned to the shown colour before the floor elapsed.
  int get cancelled => _cancelled;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final v = cfg['gs_flip_floor_enabled'];
    if (v is num && v.isFinite) {
      final was = _enabled;
      _enabled = v >= 0.5;
      if (was && !_enabled) _target = null;
    }
  }

  /// A new target colour from the grid. Returns the colour to show NOW, or
  /// null when nothing should change this frame. [current] is what is shown.
  bool? offer({required bool target, required bool current, required int nowMs}) {
    if (!_enabled) return target == current ? null : _commit(target, nowMs);
    final wasPending = _target != null;
    if (wasPending && _target != target && target == current) {
      _cancelled++;
    }
    _target = target;
    final shown = tick(current: current, nowMs: nowMs);
    if (shown == null && _target != null && !wasPending) _deferred++;
    return shown;
  }

  /// Call every frame. Releases a deferred target once the floor has elapsed.
  bool? tick({required bool current, required int nowMs}) {
    final t = _target;
    if (t == null) return null;
    if (t == current) {
      _target = null;
      return null;
    }
    if (_lastFlipMs != 0 && nowMs - _lastFlipMs < minGapMs) {
      return null;
    }
    _target = null;
    return _commit(t, nowMs);
  }

  bool _commit(bool t, int nowMs) {
    _lastFlipMs = nowMs;
    return t;
  }

  /// Clears pending state. The enable switch is config, not evidence, and is
  /// kept.
  void reset() {
    _target = null;
    _lastFlipMs = 0;
    _deferred = 0;
    _cancelled = 0;
  }
}
