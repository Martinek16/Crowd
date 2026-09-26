/// Blocks the BPM-source arbiter from running on a native tempo that is an
/// octave BELOW the music.
///
/// Motivation — session d3c08138 (1.4.6, 2026-08-13, exactly 4 h, 1439
/// beat_sample windows). Split by which source the arbiter was on:
///
///   source              windows  dbpm   grid_bpm  grid<80  swaps/beat  wd/min
///   Dart  (src_nat<0.2)     349  122.9     122.8        6       0.612    0.67
///   native(src_nat>0.8)     949  121.1      84.6      458       0.419    1.90
///
/// The Dart IOI detector was right all night (121-123 BPM). The GRID was at
/// half: `avg_bpm < 80` in 500 of 1439 windows (35 %) while `dbpm < 80` in only
/// 123 (8.5 %). 375 windows sit at `dbpm / avg_bpm` between 1.7 and 2.3, and in
/// those windows `src_nat` averages 0.992 — the halving is the native PLL, not
/// the histogram. Field symptom is the same one the owner reports for any low
/// lock: "it does not move on the bigger beats, it is too shy". The watchdog
/// carried the show instead (1.90 vs 0.67 rescues per minute).
///
/// Why the arbiter could not recover on its own: entry needs `_nativeConfEma`
/// above 0.12, exit needs it below 0.08, and the limbo escape additionally
/// needs the native estimate to be STALE. A halved native tempo is none of
/// those things — it is confident (nconf 0.25-0.29 all session) and live. So
/// `src_nat` climbed 0.021 -> 0.967 monotonically and never came back.
///
/// What this guard adds: an independent octave check that does not look at
/// confidence at all. When the Dart IOI tempo is a credible reference (not
/// railed, conf above [minDartConf]) and reports ~2x the native tempo for
/// [minFrames] consecutive frames, native is declared octave-suspect. While
/// suspect, the arbiter must not enter native and must leave it. The latch
/// clears on the same amount of evidence in the other direction, so a genuine
/// double-time section does not pin it forever.
///
/// Deliberately one-sided: only native-LOW is caught. Native running an octave
/// HIGH is already handled by HalfTempoGuard (htg_*), and catching both here
/// would fight it.
///
/// The 3:2 level (`noct_ratio_15`, 2026-08-15). Session 1f70aeed logged a full
/// minute at `src_nat = 1.0` with the grid on 92.6 BPM against a Dart estimate
/// of 145.7 — ratio 1.57, a dotted/triplet reading, not an octave. The 2.0 test
/// does not see it, so the arbiter stayed on native and the grid landed between
/// the beats for the whole passage (frames measured there: 1.573, 1.624, 1.448,
/// 1.387 — all inside 1.5 ± 0.15). Same failure, one subdivision over.
///
/// The general disagreement level (`noct_ratio_any`, 2026-08-16). Session
/// 157867e8 (1.4.8) ran the first 20 minutes on Dart (`src_nat` 0.00, dbpm ==
/// avg_bpm) and the last 18 on native. From minute 26 the native estimate was
/// pinned at exactly 78.8 BPM while Dart read 88-103 — ratio 1.12-1.31, no
/// subdivision at all, so neither the 2.0 nor the 1.5 test sees it. `goff`
/// degraded from ~-50 ms to -75..-138 ms (grid EARLY = grid too slow) and the
/// owner's report was "when the beat is not good it goes a bit its own way".
/// The three arbiter exits could not help either: the native value was
/// confident (avg_conf 0.85) and live, so `weak` and `limbo` are out.
///
/// `noct_ratio_any` sets a minimum FRACTIONAL disagreement above which native
/// is suspect regardless of which subdivision it lands on. Still one-sided —
/// only native-LOW — so it cannot fight HalfTempoGuard. 0 disables it.
///
/// The native-HIGH level (`noct_high_ratio`, 2026-09-12). Session 8509c4eb
/// (1.4.9, 16 min) disagreed by more than 15 % in 16 of its 119 locked windows,
/// and in ALL 14 that were tempo disagreements the native tempo was the HIGH
/// one — the direction none of the tests above can see. Worst episode: from
/// t=880 s the Dart histogram moved to 82-84 BPM and held it for six
/// consecutive windows while the grid stayed pinned at exactly 128.7 BPM with
/// `src_nat` = 1.0, i.e. the native PLL kept the previous song's tempo across a
/// track change for about a minute (ratio 0.65). HalfTempoGuard cannot help:
/// it only looks above `htg_min_bpm` (160 live) and only folds by ×0.5, while
/// this is ×0.65 at 129 BPM. The arbiter's own exits cannot help either — the
/// native value was confident (avg_conf 0.85) and live, not weak or stale.
///
/// So the high side is its own knob, defaulting OFF, and it is bounded BELOW
/// the octave: it fires for `nativeBpm / dartBpm` in `[1 + highRatio, 2 - tol)`
/// and never at or past 2.0.
///
/// That upper bound is not cosmetic. Halving is the Dart IOI histogram's own
/// classic failure, and an unbounded high-side test would answer "native 128,
/// Dart 64" by forcing the grid onto 64 — below `htg_min_bpm` (160 live),
/// where HalfTempoGuard cannot correct it either. That is precisely the
/// half-tempo static visual this whole guard family exists to prevent, so the
/// knob must not be able to cause it. The measured band needs no more reach:
/// across every 1.4.9 session of 2026-09-12, all 32 windows with
/// `avg_bpm / dbpm >= 1.2` sit between 1.21 and 1.58, and none is near 2.0.
///
/// ## The direction-agnostic case (`noct_jitter`, 2026-09-12)
///
/// Every test above asks "is native wrong in THIS direction", and the evidence
/// counter resets the moment a frame is not. That cannot latch on a source
/// that is wrong in random directions — which is what a bad native lock
/// actually looks like. Session 7c4e729b (1.5.1, Chainsmokers "Paris", true
/// tempo ~100 BPM) is the clean example. Per 10 s window:
///
///     t/s    dbpm    nbpm    grid    nbpm/dbpm
///      40   101.7    85.9    70.0      0.84
///      50    99.3    95.6    93.0      0.96
///      70    98.8    97.8    98.4      0.99
///      80    99.5   117.3   111.2      1.18
///      90    99.6   129.8   115.8      1.30
///     100    99.6    88.6    89.6      0.89
///     110   104.4    95.5   107.6      0.91
///
/// The Dart histogram held 98.8-104.4 for eighty seconds — it had the tempo.
/// The native PLL swung 85.9-129.8 and the grid followed it, because the ratio
/// crossed back through ~1.0 every few seconds and `_halvedFrames` never
/// reached [_minFrames]. Nothing in this guard, HalfTempoGuard or the arbiter's
/// own weak/limbo/stale exits can see that: native was confident and live, it
/// was simply not measuring a tempo.
///
/// So [_jitter] tests the native estimate against ITSELF: the relative spread
/// of `nativeBpm` over [_jitterMs]. Over the window above native spreads 0.46
/// while Dart spreads 0.057 — an order of magnitude apart, so the threshold is
/// not delicate. Being direction-free, it latches exactly where the ratio tests
/// cannot. 0 disables.
///
/// Dark-launched: [_enabled] is false until `noct_enabled = 1` ships.
class NativeOctaveGuard {
  bool _enabled = false;
  double _ratioTol = 0.15; // accept dartBpm/nativeBpm in [1.85, 2.15]
  int _minFrames = 30;
  double _minDartConf = 0.25;
  bool _ratio15 = false;
  double _ratioAny = 0.0;
  double _highRatio = 0.0;

  /// noct_jitter — relative spread of nativeBpm over [_jitterMs] at or above
  /// which the native source is not a tempo at all. 0 disables.
  double _jitter = 0.0;
  double _jitterMs = 8000.0;

  /// One sample per this many ms keeps the window at ~32 entries.
  static const double _jitterStepMs = 250.0;

  /// Evidence floor: ~4 s of the window before a spread may latch anything.
  static const int _jitterMinSamples = 16;

  final List<double> _jitterBpm = <double>[];
  final List<double> _jitterAtMs = <double>[];
  double _lastJitterSampleMs = -1;
  double _jitterSpread = 0.0;

  int _halvedFrames = 0;
  int _agreeFrames = 0;
  bool _suspect = false;
  String _reason = '';

  bool get enabled => _enabled;

  /// True while the native tempo is believed to be an octave below the music.
  bool get suspect => _suspect;

  /// Which test latched the current suspect state: `jit`, `x2`, `x15`, `any`
  /// or `high`. Empty while it has never latched.
  String get suspectReason => _reason;

  /// Consecutive frames of ~2x disagreement (diagnostics).
  int get halvedFrames => _halvedFrames;

  /// Relative spread of the native tempo over the jitter window (diagnostics).
  double get jitterSpread => _jitterSpread;

  /// Feed one analysis frame. [dartRailed] means the IOI histogram is pinned at
  /// its clamp — its BPM is then an artifact and cannot serve as the reference.
  void update({
    required double nativeBpm,
    required double dartBpm,
    required double dartConf,
    required bool dartRailed,
    required double nowMs,
  }) {
    if (!_enabled) {
      _suspect = false;
      return;
    }
    // No credible reference this frame: hold the latch, accumulate neither way.
    if (nativeBpm <= 0 ||
        dartBpm <= 0 ||
        dartRailed ||
        dartConf < _minDartConf) {
      return;
    }
    _updateJitter(nativeBpm, nowMs);
    final ratio = dartBpm / nativeBpm;
    final jit = _jitter > 0 && _jitterSpread >= _jitter;
    final x2 = (ratio - 2.0).abs() <= _ratioTol;
    final x15 = _ratio15 && (ratio - 1.5).abs() <= _ratioTol;
    final any = _ratioAny > 0 && ratio >= 1.0 + _ratioAny;
    // Native persistently FASTER than the Dart reference. Expressed on the
    // inverted ratio so the knob reads the same way round as the others,
    // and bounded BELOW the octave: see [_highRatio].
    final high = _highRatio > 0 &&
        ratio > 0 &&
        1.0 / ratio >= 1.0 + _highRatio &&
        1.0 / ratio < 2.0 - _ratioTol;
    final low = jit || x2 || x15 || any || high;
    if (low) {
      _agreeFrames = 0;
      _halvedFrames++;
      if (_halvedFrames >= _minFrames) {
        // Record the test only on the rising edge: the reason that LATCHED is
        // the diagnostic, not whichever tests keep firing afterwards.
        if (!_suspect) {
          _reason = jit
              ? 'jit'
              : x2
                  ? 'x2'
                  : x15
                      ? 'x15'
                      : any
                          ? 'any'
                          : 'high';
        }
        _suspect = true;
      }
    } else {
      _halvedFrames = 0;
      _agreeFrames++;
      if (_agreeFrames >= _minFrames) _suspect = false;
    }
  }

  /// Rolling relative spread of the native tempo. Downsampled to one sample per
  /// [_jitterStepMs] so the window stays ~32 entries.
  // ponytail: linear min/max over the window; fine at this size, switch to a
  // monotonic deque only if the window ever grows past a few hundred samples.
  void _updateJitter(double nativeBpm, double nowMs) {
    if (_jitter <= 0) {
      _jitterSpread = 0.0;
      return;
    }
    if (_lastJitterSampleMs < 0 ||
        nowMs - _lastJitterSampleMs >= _jitterStepMs) {
      _lastJitterSampleMs = nowMs;
      _jitterBpm.add(nativeBpm);
      _jitterAtMs.add(nowMs);
    }
    while (_jitterAtMs.isNotEmpty && nowMs - _jitterAtMs.first > _jitterMs) {
      _jitterAtMs.removeAt(0);
      _jitterBpm.removeAt(0);
    }
    if (_jitterBpm.length < _jitterMinSamples) {
      _jitterSpread = 0.0;
      return;
    }
    var lo = _jitterBpm.first;
    var hi = _jitterBpm.first;
    for (final v in _jitterBpm) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    _jitterSpread = lo > 0 ? hi / lo - 1.0 : 0.0;
  }

  void reset() {
    _halvedFrames = 0;
    _agreeFrames = 0;
    _suspect = false;
    _reason = '';
    _jitterBpm.clear();
    _jitterAtMs.clear();
    _lastJitterSampleMs = -1;
    _jitterSpread = 0.0;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['noct_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    final tol = (cfg['noct_ratio_tol'] as num?)?.toDouble();
    if (tol != null) _ratioTol = tol.clamp(0.05, 0.35);
    final frames = (cfg['noct_min_frames'] as num?)?.toDouble();
    if (frames != null) _minFrames = frames.clamp(5.0, 300.0).round();
    final conf = (cfg['noct_min_dart_conf'] as num?)?.toDouble();
    if (conf != null) _minDartConf = conf.clamp(0.05, 0.80);
    final jit = (cfg['noct_jitter'] as num?)?.toDouble();
    if (jit != null) _jitter = jit <= 0 ? 0.0 : jit.clamp(0.05, 1.0);
    final jitMs = (cfg['noct_jitter_ms'] as num?)?.toDouble();
    if (jitMs != null) _jitterMs = jitMs.clamp(2000.0, 20000.0);
    final r15 = (cfg['noct_ratio_15'] as num?)?.toDouble();
    if (r15 != null) _ratio15 = r15 >= 0.5;
    final rAny = (cfg['noct_ratio_any'] as num?)?.toDouble();
    if (rAny != null) {
      _ratioAny = rAny <= 0 ? 0.0 : rAny.clamp(0.05, 0.50);
    }
    final rHigh = (cfg['noct_high_ratio'] as num?)?.toDouble();
    if (rHigh != null) {
      _highRatio = rHigh <= 0 ? 0.0 : rHigh.clamp(0.05, 0.50);
    }
  }
}
