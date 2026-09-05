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
/// Dark-launched: [_enabled] is false until `noct_enabled = 1` ships.
class NativeOctaveGuard {
  bool _enabled = false;
  double _ratioTol = 0.15; // accept dartBpm/nativeBpm in [1.85, 2.15]
  int _minFrames = 30;
  double _minDartConf = 0.25;
  bool _ratio15 = false;
  double _ratioAny = 0.0;

  int _halvedFrames = 0;
  int _agreeFrames = 0;
  bool _suspect = false;

  bool get enabled => _enabled;

  /// True while the native tempo is believed to be an octave below the music.
  bool get suspect => _suspect;

  /// Consecutive frames of ~2x disagreement (diagnostics).
  int get halvedFrames => _halvedFrames;

  /// Feed one analysis frame. [dartRailed] means the IOI histogram is pinned at
  /// its clamp — its BPM is then an artifact and cannot serve as the reference.
  void update({
    required double nativeBpm,
    required double dartBpm,
    required double dartConf,
    required bool dartRailed,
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
    final ratio = dartBpm / nativeBpm;
    final low = (ratio - 2.0).abs() <= _ratioTol ||
        (_ratio15 && (ratio - 1.5).abs() <= _ratioTol) ||
        (_ratioAny > 0 && ratio >= 1.0 + _ratioAny);
    if (low) {
      _agreeFrames = 0;
      _halvedFrames++;
      if (_halvedFrames >= _minFrames) _suspect = true;
    } else {
      _halvedFrames = 0;
      _agreeFrames++;
      if (_agreeFrames >= _minFrames) _suspect = false;
    }
  }

  void reset() {
    _halvedFrames = 0;
    _agreeFrames = 0;
    _suspect = false;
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
    final r15 = (cfg['noct_ratio_15'] as num?)?.toDouble();
    if (r15 != null) _ratio15 = r15 >= 0.5;
    final rAny = (cfg['noct_ratio_any'] as num?)?.toDouble();
    if (rAny != null) {
      _ratioAny = rAny <= 0 ? 0.0 : rAny.clamp(0.05, 0.50);
    }
  }
}
