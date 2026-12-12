/// Folds a published tempo that left the tempo rails back inside them by
/// octaves (`trf_enabled`, issue-110, 2026-12-12). Dark: off.
///
/// FIELD. 1.0.0+154, iPhone 12, session 25996a56 (32 min): the published tempo
/// sat at 44.0 BPM from 25:13 to 28:00 (adopted from the bex voter, voters
/// [88, 88.8, 44, 176.5]) and once reached 211.3 BPM (26:50), while the
/// detector rails are 80-192 (`bpm_range_min` / `bpm_range_max`). The rails
/// bound only the IOI detector; every later stage (bex, consensus, bank veto,
/// octave release, jump hold) can publish outside them. At 44 BPM the colour
/// changed at half the music's rate for almost three minutes.
///
/// DESIGN. Fold, do not clamp: 44 is a metrical reading of 88, so doubling it
/// keeps every beat of the published grid on a beat of the music, where a clamp
/// to 80 would put the grid on no beat at all. Halve while above the upper
/// rail, double while below the lower one. When the rails are narrower than an
/// octave a value can jump over the band; it is then clamped to the nearer
/// rail as a last resort (a grid must never run outside the range the rest of
/// the pipeline was tuned for). Stateless apart from the counter, so it cannot
/// lurch: in range the tempo passes through bit-exactly.
///
/// Pure Dart, no clock.
library;

import 'dart:math' as math;

class TempoRangeFold {
  bool enabled = false;

  /// Frames on which the fold changed the tempo (telemetry only).
  int folds = 0;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['trf_enabled'] as num?)?.toDouble();
    if (en != null) enabled = en >= 0.5;
  }

  /// No evidence to clear: the fold decides from the current frame alone.
  /// [folds] is a session counter for telemetry and survives clock regressions.
  void reset() {}

  /// The tempo to publish for [bpm] given the rails [minBpm]..[maxBpm].
  /// 0 / negative / non-finite (no tempo) passes through unchanged.
  double fold(double bpm, {required double minBpm, required double maxBpm}) {
    if (!enabled || !bpm.isFinite || bpm <= 0) return bpm;
    if (!(minBpm > 0) || !(maxBpm > minBpm)) return bpm;
    if (bpm >= minBpm && bpm <= maxBpm) return bpm;
    var b = bpm;
    // Octave count from logs, not a bounded loop: a loop with a fixed bound
    // left 1e-6 BPM far below the rail (the test caught it).
    if (b > maxBpm) {
      b /= math.pow(2, (math.log(b / maxBpm) / math.ln2).ceil());
    } else {
      b *= math.pow(2, (math.log(minBpm / b) / math.ln2).ceil());
    }
    if (!b.isFinite) {
      // A value so extreme the power overflowed: the rail on its side.
      b = bpm < minBpm ? minBpm : maxBpm;
    } else if (b < minBpm || b > maxBpm) {
      // Band narrower than an octave: the fold jumped over it. Last resort,
      // the rail nearer in octaves (b is above max, b / 2 below min, or the
      // mirror case after halving).
      final hi = b > maxBpm ? b : b * 2;
      final lo = hi / 2;
      b = math.log(hi / maxBpm) < math.log(minBpm / lo) ? maxBpm : minBpm;
    }
    folds++;
    return b;
  }
}
