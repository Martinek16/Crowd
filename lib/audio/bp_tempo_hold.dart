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
/// ## `bph_alias_release` (2026-09-28, dark)
///
/// A hold on a METRICAL ALIAS of what the two independent detectors both hear
/// is dropped. d85b01ad (+94) held 89.8 while the native bank and the Dart IOI
/// tracker heard 125–152 (≈ 3:2); 2b6e9cd5 held 208.3 against ~104 (2:1). If
/// the bank and IOI agree within 5 % for [aliasBars] closed bars in a row, and
/// the held tempo is 2×, ½×, 3:2 or 2:3 of their mean within 5 %, the hold
/// releases and FORGETS the value — otherwise the analyzer's post-hold
/// harmonic keeper would put the alias straight back.
///
/// Any OTHER disagreement keeps the hold: af825476 held 126.8 while bank and
/// IOI agreed on ~104 (1.22) with no regular beat — a breakdown, which is what
/// the hold is for.
///
/// REPLAY (2026-09-28, the `bph_v2` metric: a 10 s window is wrong when its
/// tempo is not 1 / 2 / ½ of the ±60 s local mode): field_63f 12 → 18 wrong
/// windows (longest run 30 → 70 s), field_c32 21 → 20, field_2def and every
/// synthetic trace unchanged. After a release the arbiter published 142 / 130
/// / 76 / 71 where the hold had 202 / 189 / 174 / 124. Moving the hold onto
/// the bank + IOI mean instead of releasing was worse (63f: 30). Bank + IOI
/// agreeing is not a reliable reference on its own. Not for the field until
/// that is understood.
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

  /// `bph_alias_release`: drop a hold on an alias of bank + IOI. Off ⇒
  /// byte-identical.
  bool aliasRelease = false;

  /// `bph_no_stale_jump` (issue-71): forget remembered `_goodBpm` when not
  /// holding and `presence >= lowPresence` diverges >10% for 2+ bars, preventing
  /// dead-zone `[lowPresence, goodPresence)` stale-BPM teleports on new songs.
  bool noStaleJump = false;
  int _mismatchBars = 0;

  /// Closed bars in a row the alias must be seen before the hold goes.
  static const int aliasBars = 2;
  int _aliasRun = 0;
  int _aliasReleases = 0;

  /// Holds dropped because bank + IOI agreed on an alias of them (telemetry).
  int get aliasReleases => _aliasReleases;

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
    _aliasRun = 0;
    _mismatchBars = 0;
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

    if (noStaleJump && !wasHolding) {
      if (presence >= lowPresence && _goodBpm > 0 && publishedBpm > 0) {
        if ((publishedBpm / _goodBpm - 1).abs() > 0.10 &&
            !_isHarmonic(publishedBpm / _goodBpm)) {
          _mismatchBars++;
          if (_mismatchBars >= 2) {
            _forget();
          }
        } else {
          _mismatchBars = 0;
        }
      } else if (presence < lowPresence) {
        _mismatchBars = 0;
      }
    }

    if (v2) _trackStability(publishedBpm);

    // ── Entry ───────────────────────────────────────────────────────────────
    if (presence >= goodPresence && publishedBpm > 0 && !wasHolding) {
      if (!v2 ||
          (_stable >= stableBars &&
              _agreeing(publishedBpm, bankBpm, ioiBpm, bexBpm) >= 2)) {
        _goodBpm = publishedBpm;
      }
    }

    // ── Alias release: bank + IOI agree, and the held tempo is an alias of
    // them. Before every other rule, like the v2 release.
    if (aliasRelease && wasHolding) {
      if (bpHoldAlias(held: _goodBpm, bank: bankBpm, ioi: ioiBpm) != null) {
        _aliasRun++;
        if (_aliasRun >= aliasBars) {
          _aliasReleases++;
          _aliasRun = 0;
          _forget();
          return;
        }
      } else {
        _aliasRun = 0;
      }
    } else {
      _aliasRun = 0;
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

  /// Update the remembered tempo when a downstream authority (octave release,
  /// bank veto, or tempo consensus) overrules the chain.
  void adopt(double bpm) {
    if (bpm <= 0) return;
    _mismatchBars = 0;
    if (_goodBpm > 0) _goodBpm = bpm;
    if (_stableBpm <= 0 || (bpm / _stableBpm - 1).abs() > stableTol) {
      _stable = 0;
    }
    _stableBpm = bpm;
  }

  /// Drop the hold AND the value behind it, so the analyzer's post-hold
  /// harmonic keeper (`held > 0`) cannot put the wrong tempo back.
  void _forget() {
    _mismatchBars = 0;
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
    final ar = (cfg['bph_alias_release'] as num?)?.toDouble();
    if (ar != null) aliasRelease = ar >= 0.5;
    final nsj = (cfg['bph_no_stale_jump'] as num?)?.toDouble();
    if (nsj != null) noStaleJump = nsj >= 0.5;
  }
}

/// Is a held tempo a METRICAL ALIAS of what the native bank and the Dart IOI
/// detector both hear right now? Returns the alias ratio held / their mean
/// (2, ½, 3/2 or 2/3), or null. Null too unless the two agree within 5 % with
/// each other — one wandering detector accuses nobody. Used by
/// `bph_alias_release` and by the `bp_hold` telemetry (`oct`, `alias`).
double? bpHoldAlias({
  required double held,
  required double bank,
  required double ioi,
}) {
  if (!(held > 0) || !(bank > 0) || !(ioi > 0)) return null;
  if (!held.isFinite || !bank.isFinite || !ioi.isFinite) return null;
  if ((bank / ioi - 1).abs() > 0.05) return null;
  final r = held / ((bank + ioi) / 2);
  for (final m in const [2.0, 0.5, 1.5, 2 / 3]) {
    if ((r / m - 1).abs() <= 0.05) return m;
  }
  return null;
}
