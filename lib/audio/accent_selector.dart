import 'dart:math' as math;

/// Data-driven dual-band 4-beat accent selector shared by Flash (`fe_punch`)
/// and Pulse v2 (`pe_v2`) via [MusicalConductor] (issue-128 / issue-129).
///
/// Learns which position(s) in the 4-beat bar (`beatIdx % 4`) stand out from
/// the others across the last ~8 bars — separately in the **low** band (kick)
/// and **mid-high** band (clap/snare). The band with sharper contrast wins
/// (with hysteresis), so:
/// - *We Will Rock You* (`bum bum CLAP rest`): high-band contrast on CLAP
///   beats low-band contrast → selects only pos 2 (`0b0100`).
/// - *Rock 4/4* (kick 1&3, snare 2&4): snare positions stand out in mid-high
///   → selects pos 1 & 3 (`0b1010`).
/// - *House four-on-the-floor*: neither band exceeds threshold → mask `0`
///   (fallback to section-based stride / downbeat).
/// - *Ballad* (strong downbeat): low band stands out → pos 0 (`0b0001`).
///
/// Mask changes are committed ONLY on bar boundaries (`pos == 0`) with
/// enter/exit hysteresis so the selected positions never flap mid-bar.
///
/// Pure Dart, deterministic, zero Flutter imports, zero genre rules.
class AccentSelector {
  /// EMA smoothing rate (~8 bars to settle: `2 / (8 + 1) ≈ 0.22`).
  static const double _kAlpha = 0.22;

  /// Minimum beats observed before committing any accent mask (2 bars).
  static const int _kMinBeats = 8;

  /// Hysteresis factor for exiting a selected position (`exit = enter * 0.88`).
  static const double _kExitFactor = 0.88;

  /// Challenger band must beat incumbent band peak contrast by 10 % to switch.
  static const double _kBandSwitchMargin = 1.10;

  double _thresh = 1.30;

  final List<double> _low = List<double>.filled(4, 0.0);
  final List<double> _high = List<double>.filled(4, 0.0);
  final List<bool> _seen = List<bool>.filled(4, false);
  int _beatsObserved = 0;

  /// 4-bit mask of selected positions (bit `p` = position `p` in `0..3`).
  /// `0` means no standout (fallback to section stride / downbeat).
  int _mask = 0;

  /// Active winning band: `0` = none, `1` = low, `2` = high.
  int _activeBand = 0;

  // Kick anchor (issue-132, read by Flash `fe_kick_anchor`): which bar
  // position(s) carry the kick rather than the clap/snare. Learned from the
  // same per-position EMAs, independent of [mask] (a flat four-on-the-floor
  // kick still has a clap on 2 & 4, so the kick parity is 1 & 3 even when no
  // single position stands out). -1 = not known yet.
  double _kickMargin = 0.12;
  int _kickParity = -1;
  int _kickPos = -1;
  int _parityCand = -1;
  int _parityCandBars = 0;
  int _posCand = -1;
  int _posCandBars = 0;

  /// Bars a new kick anchor must win in a row before it is adopted.
  static const int _kKickConfirmBars = 2;

  double get threshold => _thresh;

  /// Kick parity for 1- and 2-beat strides: 0 = kicks on positions 0 & 2,
  /// 1 = kicks on 1 & 3, -1 = unknown.
  int get kickParity => _kickParity;

  /// Single strongest kick position (`0..3`) for a 4-beat stride, -1 = unknown.
  int get kickPos => _kickPos;

  /// Kick anchor for a hold of [stride] beats: the bar position the ON edge
  /// belongs on (`0..stride-1`), or -1 when not known.
  int kickAnchorFor(int stride) {
    if (stride >= 4) return _kickPos;
    if (stride == 2 || stride == 1) return _kickParity;
    return -1;
  }
  int get mask => _mask;
  int get activeBand => _activeBand;
  int get beatsObserved => _beatsObserved;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final th = (cfg['fe_accent_thresh'] as num?)?.toDouble();
    if (th != null && th.isFinite) {
      _thresh = th.clamp(1.05, 2.50);
    }
    final km = (cfg['fe_kick_margin'] as num?)?.toDouble();
    if (km != null && km.isFinite) {
      _kickMargin = km.clamp(0.03, 0.60);
    }
  }

  /// Record one beat at cycle position [pos] (`0..3`) with its [lowEnergy]
  /// (kick/sub-bass) and [highEnergy] (clap/snare mid-high). Re-evaluates the
  /// 4-bit accent mask only on bar boundaries (`pos == 0`).
  int onBeat({
    required int pos,
    required double lowEnergy,
    required double highEnergy,
  }) {
    final p = ((pos % 4) + 4) % 4;
    final lo = lowEnergy.isFinite && lowEnergy > 0 ? lowEnergy : 0.0;
    final hi = highEnergy.isFinite && highEnergy > 0 ? highEnergy : 0.0;

    if (!_seen[p]) {
      _low[p] = lo;
      _high[p] = hi;
      _seen[p] = true;
    } else {
      _low[p] += (lo - _low[p]) * _kAlpha;
      _high[p] += (hi - _high[p]) * _kAlpha;
    }
    _beatsObserved++;

    if (p == 0 && _beatsObserved >= _kMinBeats) {
      _evaluateOnBarBoundary();
    }
    return _mask;
  }

  void _evaluateOnBarBoundary() {
    _evaluateKick();
    final lowRatios = _ratios(_low);
    final highRatios = _ratios(_high);
    final lowPeak = lowRatios.reduce(math.max);
    final highPeak = highRatios.reduce(math.max);

    final exitThresh = math.max(1.02, _thresh * _kExitFactor);
    final lowQualifies =
        lowPeak >= (_activeBand == 1 ? exitThresh : _thresh);
    final highQualifies =
        highPeak >= (_activeBand == 2 ? exitThresh : _thresh);

    if (!lowQualifies && !highQualifies) {
      _activeBand = 0;
      _mask = 0;
      return;
    }

    // Compare band sharpness via peak / mean(lowest 2 slots) so a crisp 2-hit
    // backbeat (snare 2 & 4) is not penalized against a 1-hit pattern whose
    // denominator doesn't include a second loud slot.
    final lowSharp = _bandSharpness(_low);
    final highSharp = _bandSharpness(_high);

    int chosenBand;
    if (lowQualifies && highQualifies) {
      if (_activeBand == 1 && highSharp < lowSharp * _kBandSwitchMargin) {
        chosenBand = 1;
      } else if (_activeBand == 2 && lowSharp < highSharp * _kBandSwitchMargin) {
        chosenBand = 2;
      } else {
        chosenBand = highSharp >= lowSharp ? 2 : 1;
      }
    } else {
      chosenBand = highQualifies ? 2 : 1;
    }

    final ratios = chosenBand == 2 ? highRatios : lowRatios;
    final sameBand = chosenBand == _activeBand;
    var nextMask = 0;
    for (var p = 0; p < 4; p++) {
      final wasOn = sameBand && ((_mask & (1 << p)) != 0);
      final gate = wasOn ? exitThresh : _thresh;
      if (ratios[p] >= gate) {
        nextMask |= (1 << p);
      }
    }

    // All 4 positions selected = flat; treat as no standout.
    if (nextMask == 0x0F) {
      nextMask = 0;
      chosenBand = 0;
    }
    _activeBand = nextMask == 0 ? 0 : chosenBand;
    _mask = nextMask;
  }

  /// Kick score per position: how much more bass than clap/snare it carries,
  /// each band normalised by its own bar mean so loudness and AGC cancel.
  /// A kick-only slot scores > 0, a clap/snare slot < 0.
  List<double> kickScores() {
    final lowMean = (_low[0] + _low[1] + _low[2] + _low[3]) / 4.0;
    final highMean = (_high[0] + _high[1] + _high[2] + _high[3]) / 4.0;
    return List<double>.generate(4, (p) {
      final l = lowMean > 1e-6 ? _low[p] / lowMean : 1.0;
      final h = highMean > 1e-6 ? _high[p] / highMean : 1.0;
      return l - h;
    });
  }

  void _evaluateKick() {
    final s = kickScores();
    // Parity (strides 1 and 2): kicks on 0 & 2 vs 1 & 3.
    final even = (s[0] + s[2]) * 0.5;
    final odd = (s[1] + s[3]) * 0.5;
    final diff = even - odd;
    final parityNow = diff.abs() >= _kickMargin ? (diff > 0 ? 0 : 1) : -1;
    if (parityNow >= 0 && parityNow != _kickParity) {
      if (parityNow == _parityCand) {
        _parityCandBars++;
      } else {
        _parityCand = parityNow;
        _parityCandBars = 1;
      }
      if (_parityCandBars >= _kKickConfirmBars) {
        _kickParity = parityNow;
        _parityCandBars = 0;
      }
    } else {
      _parityCand = -1;
      _parityCandBars = 0;
    }
    // Single position (stride 4): the best slot must beat the runner-up.
    var best = 0;
    for (var p = 1; p < 4; p++) {
      if (s[p] > s[best]) best = p;
    }
    var second = double.negativeInfinity;
    for (var p = 0; p < 4; p++) {
      if (p != best && s[p] > second) second = s[p];
    }
    final posNow = s[best] - second >= _kickMargin ? best : -1;
    if (posNow >= 0 && posNow != _kickPos) {
      if (posNow == _posCand) {
        _posCandBars++;
      } else {
        _posCand = posNow;
        _posCandBars = 1;
      }
      if (_posCandBars >= _kKickConfirmBars) {
        _kickPos = posNow;
        _posCandBars = 0;
      }
    } else {
      _posCand = -1;
      _posCandBars = 0;
    }
  }

  static double _bandSharpness(List<double> slots) {
    final sorted = List<double>.of(slots)..sort();
    final quietMean = (sorted[0] + sorted[1]) * 0.5;
    final peak = sorted[3];
    if (quietMean > 1e-6) return peak / quietMean;
    return peak > 1e-6 ? 10.0 : 1.0;
  }

  static List<double> _ratios(List<double> slots) {
    final out = List<double>.filled(4, 1.0);
    for (var p = 0; p < 4; p++) {
      final others = (slots[(p + 1) % 4] +
              slots[(p + 2) % 4] +
              slots[(p + 3) % 4]) /
          3.0;
      if (others > 1e-6) {
        out[p] = slots[p] / others;
      } else if (slots[p] > 1e-6) {
        // Only this slot has energy while the other 3 are silent.
        out[p] = 10.0;
      } else {
        out[p] = 1.0;
      }
    }
    return out;
  }

  /// Beats from [pos] (`0..3`) until the next selected position in [mask]
  /// (`1..4`), or `null` if [mask] is 0.
  static int? beatsToNextInMask(int pos, int mask) {
    final m = mask & 0x0F;
    if (m == 0) return null;
    final p = ((pos % 4) + 4) % 4;
    for (var d = 1; d <= 4; d++) {
      if ((m & (1 << ((p + d) % 4))) != 0) return d;
    }
    return 4;
  }

  void reset() {
    for (var i = 0; i < 4; i++) {
      _low[i] = 0.0;
      _high[i] = 0.0;
      _seen[i] = false;
    }
    _beatsObserved = 0;
    _mask = 0;
    _activeBand = 0;
    _kickParity = -1;
    _kickPos = -1;
    _parityCand = -1;
    _parityCandBars = 0;
    _posCand = -1;
    _posCandBars = 0;
  }
}
