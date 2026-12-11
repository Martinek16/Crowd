/// Dip cadence for the Flash effect (issue-104, dark `fe_blink`).
///
/// Motivation: the legacy Flash toggles the torch ON for a whole stride and
/// OFF for the next one (50 % duty). In the field that reads as someone
/// switching a flashlight on and off. Owner direction 2026-12-11 (thread
/// "Izboljšaj svetlobne efekte", after reviewing a short-blink version): the
/// light should be ON most of the time, like a lit stage, with only short OFF
/// dips as accents — "da ni preveč ugašanja". So with `fe_blink` on:
///
/// - confident pulse: torch ON, a short OFF dip ([offMs]) on chosen beats:
///   every 2nd beat below 100 BPM, every 4th (once a bar, on the downbeat)
///   from 100 BPM up; energy < 0.3 doubles the stride (cap 8). A drop dips
///   every 2nd beat for [dropBeats] beats, then the ON returns brighter.
/// - no pulse: torch ON with a slow dip (the caller's timer), never frozen.
/// - silence: OFF.
///
/// Safety: this class only decides WHICH beats dip. Both edges of a dip go
/// through `VisualSafetySeam.admitTorchToggle` (hard 334 ms floor between any
/// two torch toggles), and [offMs] is clamped to at least that floor, so a dip
/// is one flash and two dips are >= 2 beats apart: at most ~1.5 dips per second
/// at 180 BPM, under WCAG 2.3.1's 3.
///
/// Pure Dart, injected time, deterministic.
class FlashBlink {
  /// Shortest dip: the seam's hard torch-toggle floor.
  static const int minOffMs = 334;

  bool _enabled = false;
  int _offMs = 350;
  int _dropBeats = 4;

  /// Beats since the last downbeat; -1 until the first downbeat is seen, then
  /// the stride is counted from [_beatCount] instead.
  int _beatInBar = -1;
  int _beatCount = 0;
  int _dropLeft = 0;
  int? _scheduledAtMs;

  bool get enabled => _enabled;
  int get offMs => _offMs;
  int? get scheduledAtMs => _scheduledAtMs;

  /// Keys: `fe_blink` (>= 0.5 on), `fe_blink_off_ms` (334–800),
  /// `fe_blink_drop_beats` (0–8).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['fe_blink'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    final off = (cfg['fe_blink_off_ms'] as num?)?.toInt();
    if (off != null) _offMs = off.clamp(minOffMs, 800);
    final drop = (cfg['fe_blink_drop_beats'] as num?)?.toInt();
    if (drop != null) _dropBeats = drop.clamp(0, 8);
  }

  /// Beats between dips for a tempo and a 0–1 energy. Unknown tempo = 4.
  static int strideFor(double bpm, double energy) {
    var stride = bpm > 0 && bpm < 100 ? 2 : 4;
    if (energy < 0.3) stride *= 2;
    return stride > 8 ? 8 : stride;
  }

  /// Call once per beat (or drop) edge. True when this beat should dip.
  bool onBeat({
    required double bpm,
    required double energy,
    required bool downbeat,
    required bool drop,
  }) {
    if (drop) _dropLeft = _dropBeats;
    if (downbeat) {
      _beatInBar = 0;
    } else if (_beatInBar >= 0) {
      _beatInBar++;
    }
    final pos = _beatInBar >= 0 ? _beatInBar : _beatCount;
    _beatCount++;
    if (_dropLeft > 0) {
      final k = _dropBeats - _dropLeft;
      _dropLeft--;
      return k.isEven;
    }
    return pos % strideFor(bpm, energy) == 0;
  }

  /// Delayed dip for the inverted half of a group: the follower dips
  /// [atMs], halfway between two host dips.
  void schedule(int atMs) => _scheduledAtMs = atMs;

  /// True once, when a scheduled dip is due.
  bool takeDue(int nowMs) {
    final at = _scheduledAtMs;
    if (at == null || nowMs < at) return false;
    _scheduledAtMs = null;
    return true;
  }

  void clearSchedule() => _scheduledAtMs = null;

  /// Half of the dip period at this tempo: where the other half of a group
  /// dips. 0 when the tempo is unknown (then no delayed dip is scheduled).
  static int halfPeriodMs(double bpm, double energy) {
    if (bpm <= 0) return 0;
    return (strideFor(bpm, energy) * 60000 / bpm / 2).round();
  }

  void reset() {
    _beatInBar = -1;
    _beatCount = 0;
    _dropLeft = 0;
    _scheduledAtMs = null;
  }
}
