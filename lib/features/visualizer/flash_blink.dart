/// Short-blink cadence for the Flash effect (issue-104, dark `fe_blink`).
///
/// Motivation: the legacy Flash toggles the torch ON for a whole stride and
/// OFF for the next one (50 % duty). In the field that reads as someone
/// switching a flashlight on and off, not as a concert light. Concert practice
/// (blinder hits) is "snap on, then dark": a short hit on the beat with dark
/// gaps between hits, and the big hits saved for the downbeat after a drop.
/// Owner direction 2026-12-11 (thread "Izboljšaj svetlobne efekte"): ~0.1 s
/// blink, every beat below 100 BPM, every 2nd beat at 100–140, every 4th above
/// 140; quieter music blinks half as often; a drop blinks every beat for one
/// bar; no pulse = dark.
///
/// Safety: this class only decides WHICH beats blink. The ON edge still goes
/// through `VisualSafetySeam.admitTorchToggle` (hard 334 ms floor measured
/// from the previous OFF), so ON-to-ON is at least 334 ms + [onMs]: at the
/// default 120 ms that is <= 2.2 flashes per second, under WCAG 2.3.1's 3.
///
/// Pure Dart, injected time, deterministic.
class FlashBlink {
  bool _enabled = false;
  int _onMs = 120;
  int _dropBeats = 4;

  /// Beats since the last downbeat; -1 until the first downbeat is seen, then
  /// the stride is counted from [_beatCount] instead.
  int _beatInBar = -1;
  int _beatCount = 0;
  int _dropLeft = 0;
  int? _scheduledAtMs;

  bool get enabled => _enabled;
  int get onMs => _onMs;
  int? get scheduledAtMs => _scheduledAtMs;

  /// Keys: `fe_blink` (>= 0.5 on), `fe_blink_on_ms` (60–300),
  /// `fe_blink_drop_beats` (0–8).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['fe_blink'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    final on = (cfg['fe_blink_on_ms'] as num?)?.toInt();
    if (on != null) _onMs = on.clamp(60, 300);
    final drop = (cfg['fe_blink_drop_beats'] as num?)?.toInt();
    if (drop != null) _dropBeats = drop.clamp(0, 8);
  }

  /// Beats between blinks for a tempo and a 0–1 energy. Unknown tempo = 2.
  static int strideFor(double bpm, double energy) {
    var stride = bpm <= 0
        ? 2
        : bpm < 100
            ? 1
            : bpm <= 140
                ? 2
                : 4;
    if (energy < 0.3 && stride < 4) stride *= 2;
    return stride;
  }

  /// Call once per beat (or drop) edge. True when this beat should blink.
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
      _dropLeft--;
      return true;
    }
    return pos % strideFor(bpm, energy) == 0;
  }

  /// Delayed blink for the inverted half of a group: the follower blinks
  /// [delayMs] after the host's blink, halfway between two host blinks.
  void schedule(int atMs) => _scheduledAtMs = atMs;

  /// True once, when a scheduled blink is due.
  bool takeDue(int nowMs) {
    final at = _scheduledAtMs;
    if (at == null || nowMs < at) return false;
    _scheduledAtMs = null;
    return true;
  }

  /// Half of the blink period at this tempo: where the other half of a group
  /// blinks. 0 when the tempo is unknown (then no delayed blink is scheduled).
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
