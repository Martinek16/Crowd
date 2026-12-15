/// Tempo-adaptive ON/OFF hold for the Flash effect (issue-104, dark
/// `fe_tempo_stride`).
///
/// Motivation: the legacy Flash toggles every 2nd qualifying beat with a
/// 700 ms floor. At slow tempos that holds each state for up to ~1.7 s, and
/// above ~170 BPM the 2-beat hold (< 700 ms) is blocked by the floor, so the
/// toggle slips onto the next beat and the pattern goes irregular. Owner
/// direction 2026-12-11 (thread "Izboljšaj svetlobne efekte", after rejecting
/// both short blinks and short dips): no momentary ON or OFF at all — the
/// light changes state on the beat and HOLDS it, like a stage light chase,
/// and it must suit both slow and fast music.
///
/// Rule: hold each state for the fewest beats (1, 2 or 4) that last at least
/// [minHoldMs] (default 800 ms):
///   - below 75 BPM: every beat (0.8–1.2 s holds),
///   - 75–150 BPM: every 2nd beat (0.8–1.6 s),
///   - above 150 BPM: every 4th beat, i.e. one bar ON, one bar OFF (≥ 1.2 s).
/// The state is a pure function of the beat position since the downbeat
/// (ON from the downbeat), so the pattern sits on the bar, a missed beat
/// cannot invert it for good, and two phones on one grid agree. A drop on a
/// downbeat restarts the pattern ON. Bars are assumed 4/4 (3/4 stays safe,
/// with uneven holds).
///
/// Safety: every toggle still goes through `VisualSafetySeam.admitTorchToggle`
/// and holds are >= 700 ms, so at most ~1.4 changes per second (WCAG 2.3.1
/// allows 3 flashes per second).
///
/// Pure Dart, injected beats, deterministic.
class FlashStride {
  bool _enabled = false;
  int _minHoldMs = 800;

  /// `fe_stride_bar_lock` (issue-126, dark): lock the stride per bar and
  /// require [holdMs] of steady tempo outside a 4 % hysteresis band before
  /// switching at the next downbeat. Eliminates 3- and 5-beat gaps when BPM
  /// wobbles or jumps mid-bar.
  bool _barLock = false;
  int _holdMs = 4000;
  int _activeStride = 0;
  int _candStride = 0;
  int _candSinceMs = -1;
  int _holdBeats = 0;
  bool _state = true;

  /// Beat in the current bar; -1 until the first downbeat is seen, then the
  /// position is counted from [_beatCount] instead.
  int _beatInBar = -1;
  int _bar = 0;
  int _beatCount = 0;

  /// `fe_kick_anchor` (issue-132, dark): put the ON edge on the bar position
  /// that carries the kick (learned by the shared AccentSelector) instead of
  /// the guessed bar downbeat. Owner 2026-12-15: Flash switched on the clap
  /// (2 & 4) instead of the kick, worst on fast EDM. Only used when the frame
  /// carries a ShowClock beat index and a known anchor; otherwise the legacy
  /// downbeat counting below runs unchanged.
  bool _kickAnchor = false;

  /// Last anchor actually used (-1 = none); telemetry/tests.
  int _lastAnchor = -1;

  bool get enabled => _enabled;
  bool get kickAnchor => _kickAnchor;
  int get lastAnchor => _lastAnchor;
  int get minHoldMs => _minHoldMs;
  bool get barLock => _barLock;
  int get holdMs => _holdMs;
  int get activeStride => _activeStride;

  /// Keys: `fe_tempo_stride` (>= 0.5 on), `fe_tempo_min_hold_ms` (700–1500),
  /// `fe_stride_bar_lock` (>= 0.5 on), `fe_stride_hold_ms` (0–20000).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['fe_tempo_stride'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    final hold = (cfg['fe_tempo_min_hold_ms'] as num?)?.toInt();
    if (hold != null) _minHoldMs = hold.clamp(700, 1500);
    final bl = (cfg['fe_stride_bar_lock'] as num?)?.toDouble();
    if (bl != null && bl.isFinite) {
      final on = bl >= 0.5;
      if (on != _barLock) {
        _activeStride = 0;
        _candStride = 0;
        _candSinceMs = -1;
        _holdBeats = 0;
        _state = true;
      }
      _barLock = on;
    }
    final ka = (cfg['fe_kick_anchor'] as num?)?.toDouble();
    if (ka != null && ka.isFinite) _kickAnchor = ka >= 0.5;
    final shm = (cfg['fe_stride_hold_ms'] as num?)?.toDouble();
    if (shm != null && shm.isFinite) {
      _holdMs = shm.round().clamp(0, 20000);
    }
  }

  /// Beats per held state at [bpm]: the fewest of 1, 2, 4 lasting at least
  /// [minHoldMs]. Unknown tempo = 2.
  static int strideFor(double bpm, int minHoldMs) {
    if (bpm <= 0) return 2;
    final beatMs = 60000 / bpm;
    for (final n in const [1, 2, 4]) {
      if (n * beatMs >= minHoldMs) return n;
    }
    return 4;
  }

  /// Stride with ±4 % hysteresis around the 1↔2 and 2↔4 BPM thresholds.
  static int _hysteresisStride(double bpm, int minHoldMs, int current) {
    if (bpm <= 0 || !bpm.isFinite) return current > 0 ? current : 2;
    if (current <= 0) return strideFor(bpm, minHoldMs);
    final t12 = 60000.0 / minHoldMs; // 75 BPM at 800 ms
    final t24 = 120000.0 / minHoldMs; // 150 BPM at 800 ms
    if (current == 1) return bpm > t12 * 1.04 ? (bpm > t24 * 1.04 ? 4 : 2) : 1;
    if (current == 2) {
      if (bpm < t12 * 0.96) return 1;
      if (bpm > t24 * 1.04) return 4;
      return 2;
    }
    return bpm < t24 * 0.96 ? (bpm < t12 * 0.96 ? 1 : 2) : 4;
  }

  /// Call once per beat (or drop) edge. Returns the state the light should
  /// hold from this beat: true = ON.
  ///
  /// With `fe_kick_anchor` on, [beatIdx] (ShowClock position, >= 0) and the
  /// shared kick anchor ([kickParity] for 1/2-beat holds, [kickPos] for
  /// 4-beat holds) place the ON edge on the kick: the state is a pure
  /// function of `beatIdx - anchor`, so every ON lands on a kick slot and two
  /// phones on one grid still agree.
  bool onBeat({
    required double bpm,
    required bool downbeat,
    required bool drop,
    int nowMs = 0,
    int beatIdx = -1,
    int kickParity = -1,
    int kickPos = -1,
  }) {
    if (_kickAnchor && !_barLock && beatIdx >= 0) {
      final stride = strideFor(bpm, _minHoldMs);
      final anchor = stride >= 4 ? kickPos : kickParity;
      if (anchor >= 0) {
        _lastAnchor = anchor;
        // Keep the legacy counters moving so switching back is seamless.
        _advanceLegacy(downbeat: downbeat, drop: drop);
        _beatCount++;
        // A drop is the strongest hit there is: it lights wherever it lands
        // (the 700 ms seam in the effect still guards the next change).
        if (drop) return true;
        return ((beatIdx - anchor) / stride).floor().isEven;
      }
    }
    _lastAnchor = -1;
    return _onBeatLegacy(bpm: bpm, downbeat: downbeat, drop: drop, nowMs: nowMs);
  }

  void _advanceLegacy({required bool downbeat, required bool drop}) {
    if ((drop && downbeat) || (downbeat && _beatInBar < 0)) {
      _beatInBar = 0;
      _bar = 0;
    } else if (downbeat) {
      _beatInBar = 0;
      _bar++;
    } else if (_beatInBar >= 0) {
      _beatInBar++;
      if (_beatInBar >= 4) {
        _beatInBar = 0;
        _bar++;
      }
    }
  }

  bool _onBeatLegacy({
    required double bpm,
    required bool downbeat,
    required bool drop,
    required int nowMs,
  }) {
    // A drop restarts the pattern only when it lands on a downbeat: a drop
    // mid-bar reset to 0 would make the next real downbeat flip early.
    if ((drop && downbeat) || (downbeat && _beatInBar < 0)) {
      _beatInBar = 0;
      _bar = 0;
    } else if (downbeat) {
      _beatInBar = 0;
      _bar++;
    } else if (_beatInBar >= 0) {
      _beatInBar++;
      // A missed downbeat: roll over as 4/4 rather than count forever.
      if (_beatInBar >= 4) {
        _beatInBar = 0;
        _bar++;
      }
    }
    if (_barLock) {
      return _onBeatBarLocked(bpm: bpm, downbeat: downbeat, drop: drop, nowMs: nowMs);
    }
    final pos = _beatInBar >= 0 ? _bar * 4 + _beatInBar : _beatCount;
    _beatCount++;
    return (pos ~/ strideFor(bpm, _minHoldMs)).isEven;
  }

  bool _onBeatBarLocked({
    required double bpm,
    required bool downbeat,
    required bool drop,
    required int nowMs,
  }) {
    if (_activeStride <= 0) {
      _activeStride = strideFor(bpm, _minHoldMs);
      _candStride = _activeStride;
      _candSinceMs = nowMs;
      _holdBeats = 1;
      _state = true;
      return _state;
    }
    final want = _hysteresisStride(bpm, _minHoldMs, _activeStride);
    if (want != _candStride) {
      _candStride = want;
      _candSinceMs = nowMs;
    }
    final heldEnough = _candSinceMs < 0 ||
        nowMs < _candSinceMs ||
        (nowMs - _candSinceMs >= _holdMs);

    if (drop && downbeat) {
      if (want != _activeStride && heldEnough) _activeStride = want;
      _state = true;
      _holdBeats = 1;
      return _state;
    }

    // Only adopt a new stride on a downbeat after it has held for holdMs.
    // Toggle state rather than forcing true so a 4->2 step-down after 4 ON
    // beats transitions cleanly to 2 OFF instead of a 6-beat ON hold.
    if (downbeat && _candStride != _activeStride && heldEnough) {
      _activeStride = _candStride;
      _state = !_state;
      _holdBeats = 1;
      return _state;
    }

    if (_holdBeats >= _activeStride) {
      _state = !_state;
      _holdBeats = 1;
    } else {
      _holdBeats++;
    }
    return _state;
  }

  void reset() {
    _beatInBar = -1;
    _bar = 0;
    _beatCount = 0;
    _activeStride = 0;
    _candStride = 0;
    _candSinceMs = -1;
    _holdBeats = 0;
    _state = true;
    _lastAnchor = -1;
  }
}
