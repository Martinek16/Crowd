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
/// ## `bph_v2` (2026-09-28, dark)
///
/// v1 has no opinion about WHETHER the tempo it remembers is right. It takes
/// the published value off the first bar whose presence clears 0.5 and then
/// republishes it for as long as the presence stays down — and the presence
/// stays down through material with strong but irregular onsets, so the hold
/// outlives the breakdown it was written for. Field sessions a9d89c8a and
/// c0136f4a held 160, 174, 103, 171 and 188 BPM (~15 % of the session;
/// c0136f4a holds 188 from t=1767 s to the end against music at ~125). 188/125
/// is 3:2 — the classic metrical alias, remembered and then protected.
///
/// v2 adds three conditions and changes nothing when off:
///
/// 1. **Entry needs corroboration.** The published tempo must have stood still
///    (±[stableTol]) for [stableBars] closed bars AND at least two of the three
///    independent sources — the native bank, the Dart IOI tracker, BEX — must
///    agree with it at a ratio of 1, 2 or ½. 3:2 and 2:3 are deliberately NOT
///    in that set: those are the errors being caught, not evidence.
/// 2. **A hold has a ceiling.** [maxBars] closed bars and it releases,
///    whatever the presence says.
/// 3. **Disagreement releases it.** BeatPresence measures an onset period
///    without any grid or tempo. If for [missBars] bars in a row that period
///    is not a 1/2/½ harmonic of the held tempo — on bars that actually had
///    regular onsets to measure — the held tempo is wrong and it goes.
///
/// Confidence is not a condition anywhere in v2: field `bankConf` runs
/// 0.10–0.15, so any gate keyed on it would never open.
///
/// A v2 release also FORGETS the held tempo, which is what lets the analyzer's
/// post-hold harmonic keeper fall through to the measured value. The ordinary
/// presence-returns release keeps it, so the breakdown behaviour the goldens
/// cover is untouched.
///
/// Pure Dart, injected time.
class BpTempoHold {
  bool enabled = false;
  double lowPresence = 0.25;
  double goodPresence = 0.5;
  int lowBars = 2;

  /// `bph_v2`: entry corroboration, a hold ceiling, and release on
  /// disagreement. Off ⇒ byte-identical to v1.
  bool v2 = false;

  /// `bph_max_bars`: closed bars a hold may last before it releases anyway.
  int maxBars = 32;

  /// `bph_miss_bars`: consecutive bars whose measured onset period disagrees
  /// with the held tempo before the hold is dropped.
  int missBars = 4;

  /// Closed bars the published tempo must stay within [stableTol] of itself
  /// before it may be remembered.
  int stableBars = 4;
  double stableTol = 0.02;

  /// Ratio tolerance for "this source agrees" and for the period harmonic.
  static const double _ratioTol = 0.05;

  /// The only ratios that count as the same song. 1.5 and 2/3 are the aliases
  /// v2 exists to catch, so they are absent on purpose.
  static const List<double> _harmonics = [1.0, 2.0, 0.5];

  double _goodBpm = 0;
  int _low = 0;
  int _holds = 0;

  // v2 entry: how long the published tempo has stood still.
  double _stableBpm = 0;
  int _stable = 0;

  // v2 release.
  int _heldBars = 0;
  int _miss = 0;
  int _capReleases = 0;
  int _missReleases = 0;

  /// Bars that started a hold (telemetry).
  int get holds => _holds;

  /// Holds dropped by [maxBars] (telemetry).
  int get capReleases => _capReleases;

  /// Holds dropped because the measured period disagreed (telemetry).
  int get missReleases => _missReleases;

  /// True while the tempo is held.
  bool get holding => enabled && _low >= lowBars && _goodBpm > 0;

  double get heldBpm => _goodBpm;

  void reset() {
    _goodBpm = 0;
    _low = 0;
    _stableBpm = 0;
    _stable = 0;
    _heldBars = 0;
    _miss = 0;
  }

  /// One closed bar of beat presence, with the tempo published over it.
  ///
  /// The v2 arguments are the three independent tempo sources and what
  /// BeatPresence heard over the bar. All optional: v1 ignores them, and a
  /// caller that cannot supply them gets v1 behaviour even with [v2] on,
  /// because an unsupplied source simply never agrees.
  void onBar(
    double presence,
    double publishedBpm, {
    double bankBpm = 0,
    double ioiBpm = 0,
    double bexBpm = 0,
    double measuredPeriodMs = 0,
    int regularInBar = 0,
  }) {
    final wasHolding = holding;

    if (v2) _trackStability(publishedBpm);

    // ── Entry ───────────────────────────────────────────────────────────────
    if (presence >= goodPresence && publishedBpm > 0 && !wasHolding) {
      if (!v2 ||
          (_stable >= stableBars &&
              _agreeing(publishedBpm, bankBpm, ioiBpm, bexBpm) >= 2)) {
        _goodBpm = publishedBpm;
      }
    }

    // ── v2 release, before the presence rule: a hold that has been proven
    // wrong must not survive one more bar of low presence.
    if (v2 && wasHolding) {
      _heldBars++;
      if (_heldBars >= maxBars) {
        _capReleases++;
        _forget();
        return;
      }
      if (_disagrees(measuredPeriodMs, regularInBar)) {
        _miss++;
        if (_miss >= missBars) {
          _missReleases++;
          _forget();
          return;
        }
      } else {
        _miss = 0;
      }
    }

    // ── The presence rule (v1, unchanged) ───────────────────────────────────
    if (presence < lowPresence) {
      _low++;
      if (enabled && _low == lowBars && _goodBpm > 0) _holds++;
    } else {
      _low = 0;
      _heldBars = 0;
      _miss = 0;
    }
  }

  /// The tempo to publish this frame: the held one, or [bpm] as it is.
  double apply(double bpm) => holding ? _goodBpm : bpm;

  /// Drop the hold AND the value behind it, so the analyzer's post-hold
  /// harmonic keeper (`held > 0`) cannot put the wrong tempo back.
  void _forget() {
    _goodBpm = 0;
    _low = 0;
    _heldBars = 0;
    _miss = 0;
  }

  void _trackStability(double publishedBpm) {
    if (publishedBpm <= 0) {
      _stable = 0;
      _stableBpm = 0;
      return;
    }
    if (_stableBpm > 0 && (publishedBpm / _stableBpm - 1).abs() <= stableTol) {
      _stable++;
    } else {
      _stable = 1;
      _stableBpm = publishedBpm;
    }
  }

  /// How many of the three independent sources sit on a 1/2/½ harmonic of
  /// [publishedBpm]. A source at 0 is absent, not agreeing.
  int _agreeing(double publishedBpm, double bank, double ioi, double bex) {
    var n = 0;
    for (final src in [bank, ioi, bex]) {
      if (src > 0 && _isHarmonic(src / publishedBpm)) n++;
    }
    return n;
  }

  /// True when the bar had regular onsets to measure and their period is not a
  /// harmonic of the held tempo. No evidence ⇒ false: a colour that stands
  /// still beats one that changes at the wrong moment.
  bool _disagrees(double measuredPeriodMs, int regularInBar) {
    if (_goodBpm <= 0 || measuredPeriodMs <= 0 || regularInBar < 2) {
      return false;
    }
    final heldPeriodMs = 60000.0 / _goodBpm;
    return !_isHarmonic(measuredPeriodMs / heldPeriodMs);
  }

  static bool _isHarmonic(double r) {
    if (!r.isFinite || r <= 0) return false;
    return _harmonics.any((m) => (r / m - 1).abs() <= _ratioTol);
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bp_tempo_hold'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final lo = (cfg['bp_hold_low'] as num?)?.toDouble();
    if (lo != null) lowPresence = lo.clamp(0.05, 0.6);
    final bars = (cfg['bp_hold_bars'] as num?)?.toDouble();
    if (bars != null) lowBars = bars.clamp(1.0, 8.0).round();
    // bph_max_bars / bph_miss_bars live in the central registry (DspParams) so
    // `remote_cfg n` moves when they arrive; the flag itself is parsed here and
    // logged explicitly by visualizer_screen.
    final v = (cfg['bph_v2'] as num?)?.toDouble();
    if (v != null) v2 = v >= 0.5;
    final mx = (cfg['bph_max_bars'] as num?)?.toDouble();
    if (mx != null) maxBars = mx.clamp(4.0, 128.0).round();
    final ms = (cfg['bph_miss_bars'] as num?)?.toDouble();
    if (ms != null) missBars = ms.clamp(1.0, 16.0).round();
    final sb = (cfg['bph_stable_bars'] as num?)?.toDouble();
    if (sb != null) stableBars = sb.clamp(1.0, 16.0).round();
  }
}

/// Telemetry (`bp_hold.oct`, 2026-09-28): is a held tempo an OCTAVE away from
/// what the native bank and the Dart IOI detector both hear right now?
/// 2b6e9cd5 held 208.3 BPM in 48 of 136 holds — a bex double of ~104 — and
/// the fleet cannot tell that from a correct hold without the two references
/// side by side. True only when the two agree within 6 % with each other and
/// the held tempo is 2× or ½× their mean, within 6 %.
bool bpHoldIsOctave({
  required double held,
  required double bank,
  required double ioi,
}) {
  if (!(held > 0) || !(bank > 0) || !(ioi > 0)) return false;
  if ((bank / ioi - 1).abs() > 0.06) return false;
  final r = held / ((bank + ioi) / 2);
  return (r / 2 - 1).abs() <= 0.06 || (r * 2 - 1).abs() <= 0.06;
}
