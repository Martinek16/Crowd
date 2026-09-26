/// Holds the published tempo while the drums are out (`bp_tempo_hold`,
/// 2026-09-27). Dark: off by default.
///
/// 2def916a, One More Time 9.5–12.2 min: the drums stop (beat presence ~0
/// from 8.5 min), and with nothing regular to measure BEX took 79.9 (2/3 of
/// 123) and the dwell guard held it for 2.7 min. A tempo measured on a
/// breakdown is a guess; the last tempo measured WITH drums is the better
/// one.
///
/// Rule: remember the published tempo of every bar whose beat presence is at
/// least [goodPresence]. After [lowBars] bars in a row below [lowPresence],
/// publish that remembered tempo until a bar comes back at or above
/// [lowPresence]; then the normal path (dwell, BEX, octave release) decides
/// again. Nothing is smoothed — one value, the last good one.
///
/// Pure Dart, injected time.
class BpTempoHold {
  bool enabled = false;
  double lowPresence = 0.25;
  double goodPresence = 0.5;
  int lowBars = 2;

  double _goodBpm = 0;
  int _low = 0;
  int _holds = 0;

  /// Bars that started a hold (telemetry).
  int get holds => _holds;

  /// True while the tempo is held.
  bool get holding => enabled && _low >= lowBars && _goodBpm > 0;

  double get heldBpm => _goodBpm;

  void reset() {
    _goodBpm = 0;
    _low = 0;
  }

  /// One closed bar of beat presence, with the tempo published over it.
  void onBar(double presence, double publishedBpm) {
    if (presence >= goodPresence && publishedBpm > 0 && !holding) {
      _goodBpm = publishedBpm;
    }
    if (presence < lowPresence) {
      _low++;
      if (enabled && _low == lowBars && _goodBpm > 0) _holds++;
    } else {
      _low = 0;
    }
  }

  /// The tempo to publish this frame: the held one, or [bpm] as it is.
  double apply(double bpm) => holding ? _goodBpm : bpm;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bp_tempo_hold'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final lo = (cfg['bp_hold_low'] as num?)?.toDouble();
    if (lo != null) lowPresence = lo.clamp(0.05, 0.6);
    final bars = (cfg['bp_hold_bars'] as num?)?.toDouble();
    if (bars != null) lowBars = bars.clamp(1.0, 8.0).round();
  }
}
