/// Takes the published tempo off a native-bank 3:2 alias when the OSF pulse
/// periodicity keeps reading the beat under it (`bfg_enabled`, issue-27).
/// Dark: off by default.
///
/// Motivation (phone traces, 2026-10-06, `eval/device_matrix/ab_oct_rooms` +
/// `base_n`): in the FAR room (hall RT60 1.8 s, −10 dB) the v2 resonator bank
/// sits on 138 for Entertainer (truth 92) in 5 of 5 cells, 57–58 of 59 pulse
/// seconds each, while the same track dry (near / loud / quiet) has the bank
/// right on 77–90 % of seconds. The alias is in the native bank, not in the
/// Dart chain: the JVM harness on the far-rendered WAV gives a wrong bank
/// (148 / 144) and on the dry WAV 92. The Dart chain then publishes the bank's
/// value (published == bank on 85 / 23 / 10 / 56 / 93 % of the far cells'
/// seconds), real tempo strict 0 % in every far cell. The OSF periodicity
/// (`pulse_periodicity.dart`, folded 90–180) is the one detector still on the
/// beat there: 44–53 % of seconds at 90.9, clarity ~0.2 right or wrong — too
/// low for `tc_period` (0.5) and with no partner at the truth, so
/// `tc_consensus` cannot use it.
///
/// Rule: sample once a second whether the periodicity sits at bank × 2/3
/// (±4 %). The hit history restarts whenever the bank moves (±1.5 %). With at
/// least [minHits] of the last [windowS] samples and the published tempo equal
/// to the bank (±2 %), latch the bank value; while latched — same bank and at
/// least one hit in the window — a published tempo equal to the latched bank
/// is replaced by bank × 2/3. The bank must stand ALONE: while the Dart IOI
/// or BEX (live) is within ±4 % of it, the guard neither latches nor stays
/// latched — on the corpus a periodicity at 2/3 of a RIGHT bank backed by them
/// cost synth_song_4 −4.2 (drop at 145, periodicity 95) and
/// synth_gs_x3_96_rolls −4.0 (bank + BEX 192, periodicity 128), and fought
/// `tc_consensus` frame by frame. Only 3:2 (published / truth = 1.5): the 4:3
/// direction has no case on the traces, and ×2 belongs to `bank_veto_down`.
///
/// Counterfactual before code (1 Hz rows, 7 phone sets, 275 cells): 85
/// seconds moved wrong → right, all Entertainer far; 0 right → wrong; 21
/// wrong → still wrong (mountain_king crowd, accelerando). Paired replay vs
/// L4 (`bank_veto` + `_oct` + `_down`): ab_oct_rooms 35.25 → 35.96, base_n
/// 46.84 → 47.12 (Entertainer far 027 strict 0 → 79 %), ab_oct / base /
/// collect1 / collect_real_l / devreal_P identical, corpus 64.28 → 64.29 with
/// no track below −2 (work/issue-27.md).
///
/// Pure Dart, injected time. Reads the periodicity; never feeds it.
class BankFifthGuard {
  bool enabled = false;

  /// `nb_v2` is on: only the v2 bank was measured.
  bool bankV2 = false;

  /// Hits (periodicity at bank × 2/3) needed in the window to latch.
  int minHits = 4;

  static const int windowS = 8;
  static const double _factor = 2 / 3;
  static const double _bankTol = 0.015;
  static const double _pubTol = 0.02;
  static const double _perTol = 0.04;

  final List<bool> _hits = [];
  double _bankRef = 0;
  double _nextSampleMs = -1;
  double _latched = 0;
  int _overrides = 0;

  /// Frames on which the published tempo was replaced.
  int get overrides => _overrides;

  /// The latched bank tempo (0 = not latched).
  double get latchedBank => _latched;

  void reset() {
    _hits.clear();
    _bankRef = 0;
    _nextSampleMs = -1;
    _latched = 0;
  }

  /// Feed one frame. Returns the tempo to publish, or null.
  double? onFrame({
    required double nowMs,
    required double publishedBpm,
    required double bankBpm,
    required double periodBpm,
    double ioiBpm = 0,
    double bexBpm = 0,
  }) {
    if (!enabled || !bankV2) return null;
    if (!(bankBpm > 0)) {
      reset();
      return null;
    }
    if (!(_bankRef > 0 && (bankBpm / _bankRef - 1).abs() <= _bankTol)) {
      _bankRef = bankBpm;
      _hits.clear();
      _latched = 0;
    }
    if (_nextSampleMs < 0 || nowMs >= _nextSampleMs) {
      _nextSampleMs = nowMs + 1000;
      final target = _bankRef * _factor;
      _hits.add(periodBpm > 0 && (periodBpm / target - 1).abs() <= _perTol);
      if (_hits.length > windowS) _hits.removeAt(0);
    }
    final n = _hits.where((h) => h).length;
    bool backs(double v) => v > 0 && (v / _bankRef - 1).abs() <= _perTol;
    final backed = backs(ioiBpm) || backs(bexBpm);
    if (_latched > 0 && (n < 1 || backed)) _latched = 0;
    final onBank =
        publishedBpm > 0 && (publishedBpm / _bankRef - 1).abs() <= _pubTol;
    if (_latched == 0 && onBank && !backed && n >= minHits) _latched = _bankRef;
    if (_latched == 0 || !onBank) return null;
    _overrides++;
    return _latched * _factor;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bfg_enabled'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final v2 = (cfg['nb_v2'] as num?)?.toDouble();
    if (v2 != null) bankV2 = v2 >= 0.5;
    final k = (cfg['bfg_min_hits'] as num?)?.toDouble();
    if (k != null && k.isFinite) minHits = k.round().clamp(2, windowS);
  }
}
