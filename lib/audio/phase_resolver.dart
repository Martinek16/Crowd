import 'dart:math';

import 'onset_phase_tracker.dart';

/// Which side of the beat an `nb` / `osf` leader sits on (`bl_pr`,
/// 2026-10-03, work/issue-17.md, goal T1). Dark: off.
///
/// WHY. On phone input (device matrix `base`, SM-G780G mic + JBL, 34–42
/// clips) BarCadence's swaps are phase-locked (vector strength 0.41) but on a
/// random side of the beat: swap_in_eighth_share 0.26, chance 0.25. There
/// [PhaseSourceSelector] lets `nb` (native isBeat) or `osf` lead — `bass`
/// rarely reaches its confidence — and folded at the published tempo on the
/// reference beats their beat sits on the "and" 50 % of the time (devreal_P
/// 68 %): through a small speaker and a phone mic the off-beat bass rules the
/// low band and off-beat hats the top band. The rolling AntiphaseGuard
/// (`bl_pl_antiphase`, retired) read the b0+b1 rise — the band on the "and" —
/// and never changed a trace.
///
/// WHAT IS ON THE BEAT. A kick or a snare/clap is a broadband attack. The sum
/// of the WHITENED rises of bands 1–4 (60 Hz–6 kHz; each band's half-wave
/// rise divided by its own ~2 s mean) leaves the sub band and the hats out
/// and lets no single band dominate. Folded into an [OnsetPhaseTracker]
/// (16 bins, 16-beat memory) at the published tempo, its beat is within ±⅛
/// beat of the reference on 80 % of tempo-correct phone frames (devreal_P
/// 85 %), half a beat off on 16 % (13 %), median −7 ms (−2 ms). Re-siding
/// `nb` by it: 31 % → 70 % (devreal_P 23 % → 78 %). Compressing it (cap,
/// sqrt, log) or a product of bands lost 6–17 points: the big attacks ARE
/// the kicks.
///
/// WHY ONLY A SIDE, AND ONLY FOR nb / osf. Letting the attack tracker lead
/// itself failed the offline corpus (13 tracks −2, b1_128_openhat −15: on
/// WAV `bass` is on the beat and the two sources alternating half a beat
/// apart wound BarCadence's period integral to +10.6 ms on synth_song_6).
/// Re-siding `bass` cost d2_120_calm −5.8. So the leader keeps its fine
/// phase and `bass` / `b01` are never touched; this picks k ∈ {0, ½}.
///
/// RULE. The side flips to ½ (or back) when, held for [holdBeats] beats:
/// attack peak/mean ≥ [confMin], histogram mass around the other side
/// ≥ [ratio] × mass around the current one, and ≥ [votesNeed] of the last
/// [voteBeats] beats carried more attack within ±1/16 beat of the other side.
/// The votes are what keep noise out: without them random onsets flipped 70
/// times in 20 × 200 beats, with them 0. A new leader, or the tempo moving
/// > 3 % from where the side was learnt, puts k back to 0. Every change of k
/// is reported once by [takeFlipped]; the caller snaps phase-only
/// (`snapNextObservation(phaseOnly: true)`), so a flip never winds the
/// period integral (work/issue-16.md).
///
/// MEASURED (prototype, bl_snap_hold_freq=1): offline corpus 63.65 → 63.78,
/// no track −2 (edm_running +7.5, straight +2.2); phone matrix in⅛ 0.260 →
/// 0.277, inside ¼ 0.498 → 0.531; devreal_P 0.306 → 0.399; collect1 synth
/// unchanged (bass leads). Not the T1 milestone: the adaptive fire lead puts
/// swaps ~50 ms early and 30 of 42 matrix clips run a wrong tempo.
///
/// Pure Dart, injected time.
class PhaseResolver {
  /// `bl_pr`.
  bool enabled = false;

  /// `bl_pr_pll` (dark, default OFF, issue-127): also resolve 180° anti-phase
  /// when the native PLL (`'pll'`) leads in [ShowClock]. Field evidence
  /// (1.0.0+160, e13a829f / 15745d14): `bl_pr=1` cut Pulse failed windows
  /// 32.2 % -> 21.0 %, but `src_nat >= 0.5` windows still had 31.6 %
  /// anti-phase (`|hoffr50| > 140 ms`) because `applies('pll')` was false.
  bool includePll = false;

  /// `bl_pr_ratio`, clamped 1.1–3.
  double ratio = 1.3;

  /// `bl_pr_hold_beats`, clamped 1–32.
  double holdBeats = 4;

  /// Attack histogram peak/mean before it may decide.
  static const double confMin = 1.4;

  /// Of the last [voteBeats] beats, how many must favour the other side.
  static const int votesNeed = 5;
  static const int voteBeats = 8;

  /// Attack histogram memory in beats.
  static const double memBeats = 16;

  /// Time constant of each band's rise mean (whitening), and the warm-up
  /// before the attack counts at all.
  static const double whitenMs = 2000;
  static const double warmMs = 1000;

  /// Bands summed into the attack: 60–250 Hz, 250–600, 0.6–2 k, 2–6 k.
  static const List<int> attackBands = [1, 2, 3, 4];

  /// Leaders whose side is resolved. `bass` / `b01` are kick energy and
  /// were on the beat on every golden.
  static bool applies(String src) => src == 'nb' || src == 'osf';

  /// Instance-aware check: always resolves `nb` / `osf`; also resolves `pll`
  /// when [includePll] (`bl_pr_pll`) is enabled.
  bool appliesTo(String src) =>
      applies(src) || (includePll && src == 'pll');

  final OnsetPhaseTracker _atk = OnsetPhaseTracker()
    ..useRise = false
    ..memBeats = memBeats;
  final List<double> _prev = List<double>.filled(6, -1);
  final List<double> _mean = List<double>.filled(6, 0);
  double _prevMs = -1;
  double _warm = 0;
  double _attack = 0;

  int _k = 0; // 0 = leader's own beat, 2 = half a beat later (quarters)
  int _cand = -1;
  double _candBeats = 0;
  double _prevResMs = -1;
  String _leader = '';
  double _refBpm = 0;
  bool _flipped = false;
  final List<int> _votes = <int>[];
  final List<double> _acc = List<double>.filled(4, 0);
  double _prevLp = -1;

  /// Side flips earned on evidence (not the resets to 0).
  int flips = 0;

  /// The leader the side was learnt for (telemetry).
  String get leader => _leader;

  /// 0 = the leader's own beat, 2 = half a beat later.
  int get k => _k;

  /// The attack tracker (read-only use: tests, telemetry).
  OnsetPhaseTracker get attack => _atk;

  /// Feed one frame's raw bands. Every frame the other trackers get.
  void onBands({
    required double nowMs,
    required double bpm,
    required List<double> bands,
  }) {
    final dt = _prevMs < 0 || !nowMs.isFinite
        ? 0.0
        : (nowMs - _prevMs).clamp(0.0, 200.0);
    if (nowMs.isFinite) _prevMs = nowMs;
    _warm += dt;
    final a = 1 - exp(-dt / whitenMs);
    var sum = 0.0;
    for (final b in attackBands) {
      final v = b < bands.length && bands[b].isFinite ? bands[b] : 0.0;
      final r = _prev[b] < 0 ? 0.0 : max(0.0, v - _prev[b]);
      _prev[b] = v;
      _mean[b] += a * (r - _mean[b]);
      sum += r / (_mean[b] + 1e-4);
    }
    _attack = _warm >= warmMs ? sum : 0.0;
    _atk.onFrame(nowMs: nowMs, bpm: bpm, energy: _attack);
  }

  /// Every frame the selector runs: a new leader, or the tempo moving more
  /// than 3 % from where the side was learnt, puts the side back to 0.
  void noteLeader(String leader, double bpm) {
    final tempoMoved = bpm.isFinite &&
        bpm > 0 &&
        _refBpm > 0 &&
        (bpm / _refBpm - 1).abs() > 0.03;
    if (leader != _leader) {
      // Back to the new leader's own beat WITHOUT a snap request: a switch
      // between trackers is the selector's snap policy (it snaps only on
      // entering a tracker from pll/free), not evidence of a side change.
      _k = 0;
      _flipped = false;
    } else if (tempoMoved) {
      // Same leader, side dropped by us: a pure ½-beat phase step, so the
      // caller snaps phase-only (never period evidence, issue-16).
      _setSide(0);
    }
    if (leader != _leader || tempoMoved) {
      _leader = leader;
      _cand = -1;
      _candBeats = 0;
      _votes.clear();
      _acc.fillRange(0, 4, 0);
      _prevLp = -1;
      _refBpm = 0;
    }
    if (_refBpm <= 0 && bpm.isFinite && bpm > 0) _refBpm = bpm;
  }

  /// True once after the side changed: the caller snaps phase-only.
  bool takeFlipped() {
    final f = _flipped;
    _flipped = false;
    return f;
  }

  /// The leader's phase (0 = its beat), moved onto the attack side. Call
  /// only while an [applies] leader steers, after [noteLeader].
  double resolve({
    required double nowMs,
    required double bpm,
    required double leaderPhase,
  }) {
    if (!enabled || !leaderPhase.isFinite) return leaderPhase;
    final beatMs = bpm > 0 && bpm.isFinite ? 60000.0 / bpm : 500.0;
    final db = _prevResMs < 0 || !nowMs.isFinite
        ? 0.0
        : (nowMs - _prevResMs).clamp(0.0, 200.0) / beatMs; // a gap is no hold
    if (nowMs.isFinite) _prevResMs = nowMs;

    // Per-beat votes: attack within ±1/16 beat of each side, closed at
    // leader phase 0.75 (after the "and", before the next beat).
    for (var k = 0; k < 4; k += 2) {
      if (_circ(leaderPhase - k / 4).abs() <= 1 / 16) _acc[k] += _attack;
    }
    if (_prevLp >= 0 && _prevLp < 0.75 && leaderPhase >= 0.75) {
      _votes.add(_acc[2] > _acc[0] ? 2 : (_acc[0] > _acc[2] ? 0 : -1));
      if (_votes.length > voteBeats) _votes.removeAt(0);
      _acc.fillRange(0, 4, 0);
    }
    _prevLp = leaderPhase;

    // The leader's beat in the attack tracker's ψ frame.
    final at = _atk.phase + _atk.peak - leaderPhase;
    final v0 = _atk.massAt(at);
    final v2 = _atk.massAt(at + 0.5);
    final other = _k == 0 ? 2 : 0;
    final vCur = _k == 0 ? v0 : v2;
    final vOther = _k == 0 ? v2 : v0;
    final agree = _votes.where((x) => x == other).length >= votesNeed;
    if (_atk.confidence >= confMin && vOther >= ratio * vCur && vOther > 0 &&
        agree) {
      if (_cand == other) {
        _candBeats += db;
      } else {
        _cand = other;
        _candBeats = 0;
      }
      if (_candBeats >= holdBeats) {
        _setSide(other);
        flips++;
        _cand = -1;
        _candBeats = 0;
      }
    } else {
      _cand = -1;
      _candBeats = 0;
    }
    var p = (leaderPhase - _k / 4) % 1.0;
    if (p < 0) p += 1.0;
    return p;
  }

  void _setSide(int k) {
    if (k == _k) return;
    _k = k;
    _flipped = true;
  }

  static double _circ(double x) => x - x.roundToDouble();

  /// Searching: the side is meaningless now. The attack evidence survives
  /// (the caller resets it with the other trackers unless `bl_op_warm`).
  void clearSide() {
    _setSide(0);
    _flipped = false;
    _leader = '';
    _refBpm = 0;
    _cand = -1;
    _candBeats = 0;
    _votes.clear();
    _acc.fillRange(0, 4, 0);
    _prevLp = -1;
    _prevResMs = -1;
  }

  /// Everything, the attack evidence included.
  void reset() {
    clearSide();
    _atk.reset();
    _prev.fillRange(0, 6, -1);
    _mean.fillRange(0, 6, 0);
    _prevMs = -1;
    _warm = 0;
    _attack = 0;
  }

  /// `bl_pr`, `bl_pr_pll`, `bl_pr_ratio`, `bl_pr_hold_beats` — type-checked,
  /// clamped.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? n(String key) {
      final v = cfg[key];
      return v is num && v.isFinite ? v.toDouble() : null;
    }

    final on = n('bl_pr');
    if (on != null) enabled = on >= 0.5;
    final pll = n('bl_pr_pll');
    if (pll != null) {
      includePll = pll >= 0.5;
      if (!includePll && _leader == 'pll') clearSide();
    }
    final r = n('bl_pr_ratio');
    if (r != null) ratio = r.clamp(1.1, 3.0);
    final h = n('bl_pr_hold_beats');
    if (h != null) holdBeats = h.clamp(1.0, 32.0);
  }
}
