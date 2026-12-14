import 'dart:math';

import '../core/dsp_params.dart';

/// Colour-change contrast chosen by [SectionLevel].
enum JumpSize { small, medium, large }

/// `sl_dyn`: the colour RATE level of a section.
enum DynRate { normal, quiet, drop }

/// Section intensity → how big a colour change should look (`sl_jump`,
/// 2026-09-26). Step 1 of the dynamics work: INTENSITY ONLY — it never
/// changes WHEN the colour changes, only how the change looks (contrast and
/// hard cut vs crossfade).
///
/// Why these inputs. `energyLevel` is post-AutoGain and flat (0.42–0.55 on
/// every golden trace and on field_0926), and MusicalSectionDetector built on
/// it has never reported a buildup and reports "drops" only when sound returns
/// after silence. The level the room actually hears is the raw RMS, before
/// Dart's AutoGain (the brief said "raw_rms × gain"; `a.raw.rms` is already
/// the pre-gain value, multiplying by the gain would re-flatten it).
///
/// Per bar: L = mean raw RMS, B = mean bands[0]+bands[1], D = onset rising
/// edges per beat. Each is compared with a ~30 s baseline (EMA per bar); the
/// log-ratios are weighted into a score, squashed to `intensity` in 0..1
/// (0.5 = as usual). `trend` is the least-squares slope of intensity over the
/// last 6 bars. Everything is decided on a bar boundary only.
///
/// Hysteresis, so steady music does not flap (target ≤ 1 size change/min):
/// the size follows a SLOW intensity (EMA 0.3/bar over the fast one), any
/// change needs 2 bars over the threshold, and a DOWN move also needs the
/// last step UP to be [minHoldBars] bars old (16 ≈ 30 s at 128).
/// field_0926 with the fast intensity, 1-bar up and an 8-bar hold flapped
/// M↔L 3.2×/min on a steady set. Only down waits for the hold: on the golden dynamics signals
/// (d2 calm→loud, d3 quiet→loud) a hold on UP kept the size at medium for 8
/// bars after the loud part had begun; a flap needs a down move, so the down
/// hold alone caps it. A drop (level ×1.5 or bass ×2 against the last 4
/// bars, on a loud bar) goes large on its first bar, bypassing both. The fast intensity rises
/// quicker (0.8/bar) than it falls (0.5/bar): at a symmetric 0.6 the drop
/// after a filtered build-up (d1) was one bar late. Silent bars are skipped.
///
/// Pure Dart, injected time.
class SectionLevel {
  /// `sl_jump`: the effect renders [size] / [hardCut]. Off = the classic A/B
  /// swap; the module still runs for telemetry.
  bool enabled = false;

  /// Bars after the last step up before the jump size may step down
  /// (`sl_hold_bars`).
  int get minHoldBars => _jump.holdBars;
  set minHoldBars(int v) => _jump.holdBars = v;

  static const double _baselineMs = 30000;
  static const double _silentRms = 0.004;

  // Current bar accumulators.
  double _sumL = 0, _sumB = 0;
  int _n = 0;
  int _onsets = 0;
  bool _prevOnsetHigh = false;
  int _prevBeatInBar = -1;
  double _barStartMs = -1;

  // Baselines and state.
  double _baseL = 0, _baseB = 0, _baseD = 0;
  double _shortI = 0.5;
  double _slowI = 0.5;
  bool _seeded = false;
  final List<double> _hist = <double>[];
  final List<double> _recentL = <double>[];
  final List<double> _recentB = <double>[];
  bool _drop = false;
  double _intensity = 0.5;
  double _trend = 0;
  final _LevelTrack _jump = _LevelTrack(upBars: 2, downBars: 2, holdBars: 16);
  final _LevelTrack _stride = _LevelTrack(upBars: 4, downBars: 8, holdBars: 16);
  bool _hardCut = false;
  int _bars = 0;

  double get intensity => _intensity;
  double get trend => _trend;
  JumpSize get size => _jump.size;

  /// `sl_stride`: the level the colour RATE follows. Stricter than [size]
  /// (owner, 2026-09-26): up needs 4 bars (a drop: 1), down 8 bars and 16
  /// bars after the last step up (down 4: 2def916a flipped to once-a-bar and
  /// back for 10–30 s breakdowns, 0.71 visible rate changes/min; 8: 0.34) — a rate change is far more visible than a
  /// change of transition style.
  JumpSize get strideLevel {
    if (strideLMode != 1) return _stride.size;
    if (_stride.size == JumpSize.small) return JumpSize.small;
    return _peakL ? JumpSize.large : JumpSize.medium;
  }

  /// `sl_stride_l` (2026-09-26, variant, dark): 0 = the level track above;
  /// 1 = LOUD only for a drop and the 12 bars after it, or a peak — the fast
  /// intensity above the p90 of the last ~60 s (and ≥ 0.55) for 4 bars in a
  /// row — otherwise MEDIUM (the tempo rule); QUIET still from the track.
  /// Why: on 2def916a the track said L for 66–74 % of Levels / Animals /
  /// Bohemian — the fast intensity rises at 0.8/bar and falls at 0.5, so it
  /// sits ~0.6 in any steady loud song, and L is only left below 0.60 for
  /// 8 bars.
  int strideLMode = 0;
  bool _peakL = false;
  int _peakBars = 0;
  int _coolBars = 0;
  int _lBars = 0;
  int _barsSinceDrop = 1 << 30;
  double _lastBarMs = 2000;
  final List<double> _recentI = <double>[];

  /// This bar was a drop (telemetry / diagnosis).
  bool get drop => _drop;

  // ── sl_dyn (2026-10-01, dark): the rate level, QUIET / NORMAL / DROP ──────
  // Owner: "on-beat works; make it dynamic — slow down in calm parts, intense
  // in drops, like a show prepared for a concert; in quiet parts follow the
  // tempo, not whatever is loudest". The level moves only on a STEP against
  // the session's own baseline, so steady music never changes rate (sl_stride,
  // retired 2026-09-27, thresholded a smoothed intensity that sits ~0.6 in any
  // loud song and flapped 1.3–1.6×/min). QUIET = raw rms AND bass both well
  // under a baseline that rises fast (0.5/bar) and falls slowly (~30 s), for
  // [dynInBars] (3) bars: a quiet intro does not become the reference, a filtered build
  // (bass gone, level kept) is not QUIET. Out after [dynOutBars] bars back
  // above the entry + [dynGap], on a drop, or after [dynMaxBars] (the baseline
  // re-seeds, so a quiet song does not sit in QUIET). The baseline is frozen
  // while QUIET. DROP = [drop] out of a quiet part of ≥ 4 bars, for [dynDropBars] bars
  // (field: 1–2-bar dips were fills, and calling the return a drop flapped). Onset density is not
  // used: through a phone mic it is chance (81–224 edges/min either way).
  // Signal check (2026-10-01, 24 generated songs + 3 field traces): drop /
  // verse QUIET ≤ 2 %, breakdowns ~50 %, real sets QUIET 5–15 % in 6–50 s runs.
  bool dynEnabled = false;
  double dynLvl = 0.5;
  double dynBass = 0.4;
  double dynGap = 0.2;
  int dynOutBars = 2;
  int dynInBars = 3;
  int dynMaxBars = 32;
  int dynDropBars = 8; // 0 = no DROP rate
  DynRate _dyn = DynRate.normal;
  double _dynBaseL = 0, _dynBaseB = 0;
  bool _dynSeeded = false;
  int _dynLow = 0, _dynHigh = 0, _dynQuietBars = 0, _dynDropLeft = 0;
  int _dynBarsSinceQuiet = 1 << 30;
  int _dynLastQuietBars = 0;

  /// `sl_dyn_decrescendo` (Issue 51): when true, moderate volume drop / decrescendo
  /// requests stride 2 before or alongside full quiet (stride 4).
  bool dynDecrescendoEnabled = false;
  double dynDecrescendoLvl = 0.70;
  int dynDecrescendoBars = 1;
  bool _isDecrescendo = false;

  /// Whether current musical section is in a decrescendo / moderate quiet part.
  bool get isDecrescendo => dynDecrescendoEnabled && _isDecrescendo;

  /// The rate level; always [DynRate.normal] while `sl_dyn` is off.
  DynRate get dynRate => dynEnabled ? _dyn : DynRate.normal;

  /// Raw bar-level section rate (`quiet / normal / drop`) regardless of
  /// `sl_dyn`. Used by [MusicalConductor] for `pe_v2` while keeping Basic
  /// (`SwapEffect`) bit-identical when `sl_dyn` is off.
  DynRate get rawDynRate => _dyn;

  void _stepDyn(double l, double b, double barMs, bool drop) {
    if (!_dynSeeded) {
      _dynBaseL = l;
      _dynBaseB = b;
      _dynSeeded = true;
    }
    final rl = l / max(_dynBaseL, 1e-9);
    final rb = b / max(_dynBaseB, 1e-9);
    // A drop counts only out of a quiet part (or within 4 bars of leaving
    // one): breakdown -> drop is the musical drop. Any loud step (field: 9–30 %
    // of real sets) made every-beat bursts and 1.7–2.5 rate changes/min.
    if (drop && dynDropBars > 0 && _dynLastQuietBars >= 4 &&
        (_dyn == DynRate.quiet || _dynBarsSinceQuiet <= 4)) {
      _dyn = DynRate.drop;
      _dynDropLeft = dynDropBars;
      _dynLow = _dynHigh = _dynQuietBars = 0;
    } else if (_dyn == DynRate.quiet) {
      _dynQuietBars++;
      _dynLastQuietBars = _dynQuietBars;
      _dynHigh = (rl > dynLvl + dynGap || rb > dynBass + dynGap) ? _dynHigh + 1 : 0;
      if (_dynHigh >= dynOutBars) {
        _dyn = DynRate.normal;
        _dynLow = 0;
      } else if (_dynQuietBars >= dynMaxBars) {
        // A long quiet stretch is the new normal: re-seed and leave.
        _dyn = DynRate.normal;
        _dynBaseL = l;
        _dynBaseB = b;
        _dynLow = 0;
      }
    } else {
      if (_dyn == DynRate.drop && --_dynDropLeft <= 0) _dyn = DynRate.normal;
      _dynLow = (rl <= dynLvl && rb <= dynBass) ? _dynLow + 1 : 0;
      if (_dynLow >= dynInBars) {
        _dyn = DynRate.quiet;
        _dynQuietBars = 0;
        _dynLastQuietBars = 0;
        _dynHigh = 0;
      }
    }
    _dynBarsSinceQuiet = _dyn == DynRate.quiet ? 0 : _dynBarsSinceQuiet + 1;
    final decrescendoCondition = (rl <= dynDecrescendoLvl && rb <= dynBass * 1.5) ||
        (_trend < -0.02 && rl <= 0.85) ||
        _dynLow >= dynDecrescendoBars;
    _isDecrescendo = _dyn != DynRate.drop && _dyn != DynRate.quiet && decrescendoCondition;
    if (_dyn != DynRate.quiet) {
      final down = (barMs / _baselineMs).clamp(0.01, 0.5);
      _dynBaseL += (l > _dynBaseL ? 0.5 : down) * (l - _dynBaseL);
      _dynBaseB += (b > _dynBaseB ? 0.5 : down) * (b - _dynBaseB);
    }
  }

  /// The slow intensity the level tracks decide on.
  double get slowIntensity => _slowI;

  /// `sl_stride` on: the effect's BarCadence follows [strideFor].
  bool strideEnabled = false;

  /// Beats per swap the level asks for, or null = the tempo rule (medium).
  /// Large → every beat, but never faster than ~2.8 swaps/s (> 170 BPM →
  /// every 2nd: the photosensitivity floor is 3 Hz). Small → once a bar
  /// (4/4 only), unless a bar is longer than 4.5 s (never-freeze).
  static int? strideFor(JumpSize level, double bpm, int beatsPerBar) {
    if (!(bpm > 0)) return null;
    switch (level) {
      case JumpSize.large:
        return bpm <= 170 ? 1 : 2;
      case JumpSize.medium:
        return null;
      case JumpSize.small:
        final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
        return bpb == 4 && 4 * 60000 / bpm <= 4500 ? 4 : 2;
    }
  }

  bool get hardCut => _hardCut;

  /// Bars completed so far (the owner logs one sample per bar).
  int get bars => _bars;

  void reset() {
    _sumL = _sumB = 0;
    _n = _onsets = 0;
    _prevOnsetHigh = false;
    _prevBeatInBar = -1;
    _barStartMs = -1;
    _baseL = _baseB = _baseD = 0;
    _shortI = 0.5;
    _slowI = 0.5;
    _peakL = false;
    _peakBars = 0;
    _coolBars = 0;
    _lBars = 0;
    _barsSinceDrop = 1 << 30;
    _recentI.clear();
    _seeded = false;
    _hist.clear();
    _recentL.clear();
    _recentB.clear();
    _drop = false;
    _intensity = 0.5;
    _trend = 0;
    _jump.reset();
    _stride.reset();
    _hardCut = false;
    _bars = 0;
    _dyn = DynRate.normal;
    _dynBaseL = _dynBaseB = 0;
    _dynSeeded = false;
    _dynLow = _dynHigh = _dynQuietBars = _dynDropLeft = 0;
    _dynBarsSinceQuiet = 1 << 30;
    _dynLastQuietBars = 0;
    _isDecrescendo = false;
  }

  /// Feed one frame. Returns true when a bar just closed (outputs updated).
  bool onFrame({
    required double nowMs,
    required double rawRms,
    required double bassEnergy,
    required double onset,
    required int beatInBar,
    required int beatsPerBar,
    required double bpm,
  }) {
    if (!rawRms.isFinite || !bassEnergy.isFinite) return false;
    _sumL += rawRms;
    _sumB += bassEnergy;
    _n++;
    final high = onset >= 0.5;
    if (high && !_prevOnsetHigh) _onsets++;
    _prevOnsetHigh = high;
    if (_barStartMs < 0) _barStartMs = nowMs;

    // A bar closes on the grid's beat 1, or — when the grid has no bar
    // labels — every beatsPerBar beats of the tempo.
    final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
    final barMs = bpm > 0 ? bpb * 60000.0 / bpm : 2000.0;
    final gridBar = beatInBar == 0 && _prevBeatInBar > 0;
    _prevBeatInBar = beatInBar;
    final timeBar = nowMs - _barStartMs >= barMs * 1.5;
    if (!gridBar && !timeBar) return false;
    _closeBar(nowMs, barMs, bpb);
    return true;
  }

  void _closeBar(double nowMs, double barMs, int bpb) {
    final l = _n > 0 ? _sumL / _n : 0.0;
    final b = _n > 0 ? _sumB / _n : 0.0;
    final d = _onsets / bpb;
    _sumL = _sumB = 0;
    _n = _onsets = 0;
    _barStartMs = nowMs;
    if (l < _silentRms) return; // silence: keep everything as it is
    _bars++;

    if (!_seeded) {
      _baseL = l;
      _baseB = b;
      _baseD = d;
      _seeded = true;
    }
    double lr(double x, double base) =>
        log(max(x, 1e-6) / max(base, 1e-6)) / ln2;
    final score =
        0.45 * lr(l, _baseL) +
        0.35 * lr(b, _baseB) +
        0.20 * ((d - _baseD) / max(_baseD, 0.25)).clamp(-1.0, 1.0);
    final raw = 0.5 + 0.5 * _tanh(score / 0.5);
    _shortI = _shortI + (raw > _shortI ? 0.8 : 0.5) * (raw - _shortI);
    _intensity = _shortI;
    _slowI += 0.3 * (_shortI - _slowI);
    _lastBarMs = barMs;

    // Baselines move slowly (~30 s) and after the comparison, so a change
    // is measured against what came before it.
    final a = (barMs / _baselineMs).clamp(0.01, 0.5);
    _baseL += a * (l - _baseL);
    _baseB += a * (b - _baseB);
    _baseD += a * (d - _baseD);

    // A drop is a STEP against the last 4 bars, on a loud bar: the level
    // ×1.5, or the bass ×2 and back at the song's usual low end. d1 (roll +
    // high-pass build-up): the claps make the build-up as loud as the drop,
    // so level alone saw it 2.5 bars late; the bass returns ×3.6 in one bar.
    // A step in the fast intensity instead (rise ≥ 0.25) fired on single
    // bars of steady field music (field_0926 at 414/455/765/973 s, raw rms
    // flat) and turned them into M→L→M flaps.
    double mean(List<double> v) => v.reduce((x, y) => x + y) / v.length;
    _drop =
        _recentL.length == 4 &&
        _shortI >= 0.6 &&
        (l >= 1.5 * mean(_recentL) ||
            (b >= 2 * mean(_recentB) && b >= 0.8 * _baseB));
    _recentL.add(l);
    _recentB.add(b);
    if (_recentL.length > 4) {
      _recentL.removeAt(0);
      _recentB.removeAt(0);
    }

    _hist.add(_intensity);
    if (_hist.length > 6) _hist.removeAt(0);
    _trend = _slope(_hist);
    _stepDyn(l, b, barMs, _drop);

    _decide();
  }

  void _decide() {
    final drop = _drop;
    _jump.step(_slowI, drop);
    _stride.step(_slowI, drop);
    _stepPeakL(drop);
    // Hard cut on a drop and while large; every other change crossfades.
    _hardCut = drop || _jump.size == JumpSize.large;
  }

  void _stepPeakL(bool drop) {
    _barsSinceDrop = drop ? 0 : _barsSinceDrop + 1;
    final window = (60000 / _lastBarMs).round().clamp(8, 64);
    var peak = false;
    if (_recentI.length >= 8) {
      final v = List<double>.of(_recentI)..sort();
      final p90 = v[((v.length - 1) * 0.9).round()];
      peak = _shortI >= p90 && _shortI >= 0.55;
    }
    _recentI.add(_shortI);
    while (_recentI.length > window) {
      _recentI.removeAt(0);
    }
    _peakBars = peak ? _peakBars + 1 : 0;
    final hot = _barsSinceDrop < 12 || peak;
    if (!_peakL) {
      if (drop || _peakBars >= 4) {
        _peakL = true;
        _lBars = 0;
        _coolBars = 0;
      }
    } else {
      _lBars++;
      _coolBars = hot ? 0 : _coolBars + 1;
      if (_lBars >= 12 && _coolBars >= 4) _peakL = false;
    }
  }

  static double _tanh(double x) {
    final e = exp(2 * x.clamp(-10.0, 10.0));
    return (e - 1) / (e + 1);
  }

  static double _slope(List<double> y) {
    final n = y.length;
    if (n < 2) return 0;
    final mx = (n - 1) / 2;
    final my = y.reduce((a, b) => a + b) / n;
    var num = 0.0, den = 0.0;
    for (var i = 0; i < n; i++) {
      num += (i - mx) * (y[i] - my);
      den += (i - mx) * (i - mx);
    }
    return num / den;
  }

  /// One wire byte for group clients: bits 0–1 size (0 = not carried,
  /// 1 small, 2 medium, 3 large), bit 2 hard cut, bit 3 enabled on the host.
  int toWire() =>
      (_jump.size.index + 1) | (_hardCut ? 0x04 : 0) | (enabled ? 0x08 : 0);

  /// Decode a host byte; null when the host did not carry one.
  static ({JumpSize size, bool hard, bool enabled})? fromWire(int b) {
    final s = b & 0x03;
    if (s == 0) return null;
    return (
      size: JumpSize.values[s - 1],
      hard: (b & 0x04) != 0,
      enabled: (b & 0x08) != 0,
    );
  }

  /// Encode [rawDynRate] into bits 4..5 of syncTick byte 99 (0 = none,
  /// 1 = normal, 2 = quiet, 3 = drop). Leaves bits 0..3 ([toWire]) untouched.
  static int encodeDynRateBits(DynRate rate) => ((rate.index + 1) & 0x03) << 4;

  /// Decode [DynRate] from bits 4..5 of syncTick byte 99; null if absent (0).
  static DynRate? decodeDynRateBits(int byte99) {
    final v = (byte99 >> 4) & 0x03;
    if (v == 0 || v > DynRate.values.length) return null;
    return DynRate.values[v - 1];
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['sl_jump'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final h = (cfg['sl_hold_bars'] as num?)?.toDouble();
    if (h != null) _jump.holdBars = h.clamp(2.0, 32.0).round();
    final st = (cfg['sl_stride'] as num?)?.toDouble();
    if (st != null) strideEnabled = st >= 0.5;
    final stl = (cfg['sl_stride_l'] as num?)?.toDouble();
    if (stl != null) strideLMode = stl >= 0.5 ? 1 : 0;
    dynEnabled = cfgBool(cfg, 'sl_dyn') ?? dynEnabled;
    double? d(String k) {
      final v = cfgDouble(cfg, k);
      return v != null && v.isFinite ? v : null;
    }
    dynLvl = (d('sl_dyn_lvl') ?? dynLvl).clamp(0.2, 0.9);
    dynBass = (d('sl_dyn_bass') ?? dynBass).clamp(0.1, 0.9);
    dynGap = (d('sl_dyn_gap') ?? dynGap).clamp(0.05, 0.6);
    dynOutBars = (d('sl_dyn_out_bars') ?? dynOutBars.toDouble()).clamp(1.0, 8.0).round();
    dynInBars = (d('sl_dyn_in_bars') ?? dynInBars.toDouble()).clamp(1.0, 8.0).round();
    dynMaxBars = (d('sl_dyn_max_bars') ?? dynMaxBars.toDouble()).clamp(8.0, 64.0).round();
    dynDropBars = (d('sl_dyn_drop_bars') ?? dynDropBars.toDouble()).clamp(0.0, 32.0).round();
    final decEn = cfgBool(cfg, 'sl_dyn_decrescendo');
    if (decEn != null) dynDecrescendoEnabled = decEn;
    final decLvl = cfgDouble(cfg, 'sl_dyn_decrescendo_lvl');
    if (decLvl != null && decLvl.isFinite) {
      dynDecrescendoLvl = decLvl.clamp(0.3, 0.95);
    }
    final decBars = cfgDouble(cfg, 'sl_dyn_decrescendo_bars');
    if (decBars != null && decBars.isFinite) {
      dynDecrescendoBars = decBars.clamp(1.0, 8.0).round();
    }
  }
}

/// One S/M/L level with hysteresis, decided once per bar on the slow
/// intensity. Up needs [upBars] bars over the threshold (a drop: 1), down
/// [downBars] bars under it AND the last step UP [holdBars] bars old. Only
/// down waits for the hold: a flap needs an up step, which restarts it.
class _LevelTrack {
  _LevelTrack({
    required this.upBars,
    required this.downBars,
    required this.holdBars,
  });

  int upBars, downBars, holdBars;
  static const double _largeIn = 0.68, _largeOut = 0.60;
  static const double _smallIn = 0.32, _smallOut = 0.40;

  JumpSize size = JumpSize.medium;
  JumpSize? _candidate;
  int _candidateBars = 0;
  int _heldBars = 0;

  void reset() {
    size = JumpSize.medium;
    _candidate = null;
    _candidateBars = 0;
    _heldBars = 0;
  }

  void step(double i, bool drop) {
    _heldBars++;
    final JumpSize want;
    if (drop) {
      want = JumpSize.large;
    } else {
      switch (size) {
        case JumpSize.large:
          want = i < _largeOut
              ? (i <= _smallIn ? JumpSize.small : JumpSize.medium)
              : JumpSize.large;
        case JumpSize.small:
          want = i > _smallOut
              ? (i >= _largeIn ? JumpSize.large : JumpSize.medium)
              : JumpSize.small;
        case JumpSize.medium:
          want = i >= _largeIn
              ? JumpSize.large
              : (i <= _smallIn ? JumpSize.small : JumpSize.medium);
      }
    }
    if (want == size) {
      _candidate = null;
      _candidateBars = 0;
      return;
    }
    if (want != _candidate) {
      _candidate = want;
      _candidateBars = 0;
    }
    _candidateBars++;
    final up = want.index > size.index;
    final needed = drop ? 1 : (up ? upBars : downBars);
    final holdOk = up || _heldBars >= holdBars;
    if (_candidateBars >= needed && holdOk) {
      size = want;
      // The hold counts from the last step UP only: L→M→S into a quiet part
      // continues (d3 stayed medium for its whole 15 s quiet part otherwise).
      if (up) _heldBars = 0;
      _candidate = null;
      _candidateBars = 0;
    }
  }
}
