import 'dart:math';

/// Which phase drives BarCadence (`bl_phase_live`, 2026-09-28). Dark: off.
///
/// WHY. Field +94 (d85b01ad, af825476): the native PLL is FROZEN for the whole
/// session — native tempo confidence ≈ 0.10 < 0.3, so the PLL blends at 0.002
/// toward a stale memorised tempo (`pll_frz` 1.0, `pll_r50` 1.16–1.78) — and
/// BarCadence took its phase from it for 99.7 % of all swaps (`bl_ps`).
///
/// WHAT ELSE THERE IS, measured offline (replay_show, live config):
/// * Truth goldens t1–t5 / d1–d3 / x1–x3: the onset-histogram phase
///   ([OnsetPhaseTracker]) puts 86–100 % of swaps within ±60 ms of their
///   median offset to the true beat on 9 of 11 traces; the PLL 34–97 %.
/// * Field traces 2def / 63f / c32: only the tracker fed by native isBeat
///   (`nb`) is confident there — peak/mean ≥ 3 on 53–85 % of swaps — while
///   the kick-energy trackers (`bass`, `b01`) reach it on 1–9 %.
///
/// WHY AN ORDER, NOT THE MOST CONFIDENT. `bass` (raw bass magnitude) and
/// `b01` (rise of bands 0+1) are KICK energy: on the truth goldens `bass` put
/// its swaps −52…0 ms from the beat on all 11. `nb` and `osf` count ANY onset
/// and peak wherever most of them land — on t4 / d1 / t5 that is the "and"
/// (+196…+219 ms), and the most-confident rule let `nb` lead there (t4 on
/// the true beat 97 % → 52 %). So a kick tracker leads whenever one is
/// confident; `nb` only when none is — which is the field case. And `nb`
/// only while native confidence ≤ [nbCleanConf]: above it native isBeat also
/// carries PLL-wrap beats and echoes the PLL.
///
/// RULE, every frame:
/// 1. The first tracker in [trackers] order at or above [confMin] leads. The
///    leader keeps the lead while it stays above `confMin − 0.5`; under that
///    for 2 beats it loses it. A higher-ranked tracker takes over once it has
///    been confident for 2 beats in a row; a lower-ranked one never displaces
///    a confident leader.
/// 2. Otherwise the native PLL, but only while it is live: native confidence
///    ≥ [pllConfMin] AND its own tempo within [pllTol] of the published one.
/// 3. Otherwise nobody: the caller runs BarCadence's flywheel on the published
///    tempo and ignores every grid crossing (`pllTrusted: false`).
///
/// Tempo is not chosen here — it stays the arbiter's (bex / bank / IOI). None
/// of those has a phase of its own in Dart; the bank's phase IS the native PLL.
///
/// BIAS. A tracker's phase is 0 at its onset peak. [biasMs] per source shifts
/// it so the swap lands where the fire lead aims (+ = later). Measured on the
/// truth goldens as −median(swap − true beat + lead) over the swaps each
/// source led: `bass` −13 ms over 1359 swaps → +13. `nb` ≈ 0 on the traces
/// where it sat on the beat (t2 / t3 / t5 / x1 / x2: −8…+8). `osf` led 11
/// swaps and `b01` none — too few to measure, so 0.
///
/// AGREE (`bl_pl_agree`, issue-28, dark). Confidence is peak / mean: how
/// CONCENTRATED a tracker's onsets are, not where they sit. `nb` is fed
/// one-frame isBeat impulses, so it is concentrated by construction (device
/// matrix `base`, tempo-correct cells: nb conf p50 3.4–10.9, bass 1.6–2.6) and
/// leads through the order whenever bass stays under [confMin] — on phone
/// audio almost always. Where it leads it sits on the "and" or late: straight
/// +198…+216 ms from bass on 4 of 6 cells, in⅛ 0.05–0.39 at every confidence;
/// bass on the same frames 0.65–0.82 (replay `t28l_pst_base`, 2026-10-07).
/// With [agree] a would-be `nb` leader is vetoed while bass (conf ≥
/// [agreeConf]) puts the beat more than [agreeTol] beat elsewhere — then bass
/// leads, through the same 2-beat hysteresis. Exception: `osf` (conf ≥
/// [agreeConf]) backs nb and not bass. That is the synthetic sidechain bass
/// (gen_songs.py: louder off-beat 8th, one kick per bar): bass on the "and",
/// osf and nb on the beat (collect1 song_15 / 22 / 7, corpus song_7). Without
/// the exception those lose 0.11–0.21 in⅛; with it nothing measured loses
/// > 0.1 (counterfactual on base / collect1 / corpus rows).
///
/// Pure Dart, injected time.
class PhaseSourceSelector {
  static const String pll = 'pll';
  static const String none = 'free';

  /// Leadership order, kick energy first.
  static const List<String> trackers = ['bass', 'b01', 'osf', 'nb'];

  bool enabled = false;

  /// `bl_pl_conf_min`: tracker confidence (peak / mean) that may lead.
  double confMin = 3.0;

  /// `bl_pl_pll_conf`: native tempo confidence under which the PLL is frozen.
  double pllConfMin = 0.3;

  /// `bl_pl_pll_tol`: PLL tempo vs published tempo, relative.
  double pllTol = 0.03;

  /// Native tempo confidence above which native isBeat carries PLL-wrap beats
  /// (AudioReactivePlugin `nativeTempoConf > 0.45f`), so `nb` is not an onset
  /// witness any more.
  static const double nbCleanConf = 0.45;

  /// `bl_pl_bias_<src>_ms`, clamped ±150.
  final Map<String, double> biasMs = {
    'bass': 13,
    'b01': 0,
    'osf': 0,
    'nb': 0,
  };

  /// `bl_pl_agree`: nb may not lead against bass unless osf backs it.
  bool agree = false;

  /// `bl_pl_agree_conf`, clamped 1–4: bass (and a backing osf) need this.
  double agreeConf = 1.5;

  /// `bl_pl_agree_tol`, clamped 0.05–0.25 beat: phases closer than this agree.
  double agreeTol = 0.125;

  String _src = pll;
  double _prevMs = -1;
  double _lowBeats = 0;
  String? _challenger;
  double _challengeBeats = 0;
  bool _entered = false;

  /// The source chosen on the last [select].
  String get source => _src;

  /// True once after [select] moved INTO a tracker from the PLL or from
  /// nobody: the caller takes the next grid crossing whole.
  bool takeEntered() {
    final e = _entered;
    _entered = false;
    return e;
  }

  /// Is the native PLL live? [pllBpm] ≤ 0 or non-finite = unknown, which is
  /// not evidence against it (older builds do not publish it).
  bool pllLive({
    required double nativeConf,
    required double pllBpm,
    required double bpm,
  }) {
    if (!nativeConf.isFinite || nativeConf < pllConfMin) return false;
    if (!(pllBpm > 0) || !(bpm > 0) || !pllBpm.isFinite) return true;
    return (pllBpm / bpm - 1).abs() <= pllTol;
  }

  /// One frame. [conf] maps tracker name → confidence; [nativeConf] is the
  /// native tempo confidence, which decides whether `nb` is clean. [phase]
  /// maps tracker name → bias-corrected phase (0–1); only [agree] reads it.
  String select({
    required double nowMs,
    required double bpm,
    required bool pllOk,
    required Map<String, double> conf,
    double nativeConf = 0,
    Map<String, double>? phase,
  }) {
    final beatMs = bpm > 0 && bpm.isFinite ? 60000.0 / bpm : 500.0;
    final db =
        _prevMs < 0 ? 0.0 : (nowMs - _prevMs).clamp(0.0, 2000.0) / beatMs;
    _prevMs = nowMs;
    final nbClean = nativeConf <= nbCleanConf;
    double raw(String k) {
      final v = conf[k] ?? 0.0;
      return v.isFinite ? v : 0;
    }

    final veto = agree && nbClean && phase != null && _nbVetoed(raw, phase);
    double c(String k) {
      if (k == 'nb' && (!nbClean || veto)) return 0;
      if (k == 'bass' && veto) return max(raw(k), confMin);
      return raw(k);
    }

    String? best;
    for (final k in trackers) {
      if (c(k) >= confMin) {
        best = k;
        break;
      }
    }

    final prev = _src;
    final rank = trackers.indexOf(_src);
    if (rank >= 0) {
      if (c(_src) >= confMin - 0.5) {
        _lowBeats = 0;
        if (best != null && trackers.indexOf(best) < rank) {
          if (_challenger == best) {
            _challengeBeats += db;
          } else {
            _challenger = best;
            _challengeBeats = 0;
          }
          if (_challengeBeats >= 2) _setSrc(best);
        } else {
          _challenger = null;
          _challengeBeats = 0;
        }
      } else {
        _lowBeats += db;
        if (_lowBeats >= 2) _setSrc(best ?? (pllOk ? pll : none));
      }
    } else {
      _setSrc(best ?? (pllOk ? pll : none));
    }
    if (_src != prev && trackers.contains(_src) && !trackers.contains(prev)) {
      _entered = true;
    }
    return _src;
  }

  /// [agree]: nb could lead (no higher-ranked tracker is confident, nb is
  /// near [confMin]) while bass puts the beat elsewhere and osf does not back
  /// nb. Unknown or non-finite phases veto nothing.
  bool _nbVetoed(double Function(String) raw, Map<String, double> phase) {
    if (raw('nb') < confMin - 0.5) return false;
    for (final k in trackers) {
      if (k == 'nb') break;
      if (raw(k) >= confMin) return false;
    }
    if (raw('bass') < agreeConf) return false;
    final pn = phase['nb'], pb = phase['bass'];
    if (pn == null || pb == null || !pn.isFinite || !pb.isFinite) return false;
    double dist(double a, double b) {
      final d = (a - b) % 1.0;
      return min(d, 1.0 - d);
    }

    if (dist(pn, pb) <= agreeTol) return false;
    final po = phase['osf'];
    final osfBacksNb = raw('osf') >= agreeConf &&
        po != null &&
        po.isFinite &&
        dist(po, pn) <= agreeTol &&
        dist(po, pb) > agreeTol;
    return !osfBacksNb;
  }

  void _setSrc(String s) {
    if (s == _src) return;
    _src = s;
    _lowBeats = 0;
    _challenger = null;
    _challengeBeats = 0;
  }

  /// [phase] of tracker [src] shifted by its bias. + bias = later swaps.
  double corrected(String src, double phase, double bpm) {
    final b = biasMs[src] ?? 0.0;
    if (b == 0 || !(bpm > 0)) return phase;
    var p = (phase - b / (60000.0 / bpm)) % 1.0;
    if (p < 0) p += 1.0;
    return p;
  }

  void reset() {
    _src = pll;
    _prevMs = -1;
    _lowBeats = 0;
    _challenger = null;
    _challengeBeats = 0;
    _entered = false;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bl_phase_live'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final cm = (cfg['bl_pl_conf_min'] as num?)?.toDouble();
    if (cm != null) confMin = cm.clamp(1.5, 8.0);
    final pc = (cfg['bl_pl_pll_conf'] as num?)?.toDouble();
    if (pc != null) pllConfMin = pc.clamp(0.0, 1.0);
    final pt = (cfg['bl_pl_pll_tol'] as num?)?.toDouble();
    if (pt != null) pllTol = pt.clamp(0.01, 0.2);
    final ag = (cfg['bl_pl_agree'] as num?)?.toDouble();
    if (ag != null) agree = ag >= 0.5;
    final ac = (cfg['bl_pl_agree_conf'] as num?)?.toDouble();
    if (ac != null) agreeConf = ac.clamp(1.0, 4.0);
    final at = (cfg['bl_pl_agree_tol'] as num?)?.toDouble();
    if (at != null) agreeTol = at.clamp(0.05, 0.25);
    for (final k in trackers) {
      final b = (cfg['bl_pl_bias_${k}_ms'] as num?)?.toDouble();
      if (b != null) biasMs[k] = b.clamp(-150.0, 150.0);
    }
  }
}
