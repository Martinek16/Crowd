import 'dart:math';

import 'pulse_periodicity.dart';

/// The colour RATE from how much pulse is heard right now (`bl_dh_rate`,
/// 2026-10-04, work/issue-18.md). Dark: off.
///
/// Owner (2026-10-04): "like concert lights — when there is no beat follow the
/// music's tempo and do not change on random stuff; not too many changes;
/// consistent within the same part." Measured on 13 full real tracks recorded
/// through the phone (live config): 100 swaps/min where a beat plays (every
/// beat at 120–128), 86/min where none does (ambient, rubato piano, speech) —
/// 94 % of them BarCadence grid swaps: the clock locks on anything.
///
/// WHAT IS MEASURED. Pulse clarity: the autocorrelation of the CONTINUOUS
/// native OSF (10 ms resampling) at the best lag in 300–1000 ms, minus the
/// mean at 0.6/0.7/0.8/1.2/1.3/1.4 × that lag — over the last 8 s ([c8]),
/// 3 s ([c3]) and 2 s ([c2]), every 0.5 s. No edges, no grid, no tempo.
///
/// WHY NO BEAT / NO-BEAT SWITCH. On phone audio no captured signal separates
/// the reference's pulse / no_pulse sections well: [c8] AUC 0.83 over 14 528
/// half-second samples (collect_real_l + matrix base + devreal_P), the best
/// other feature 0.80; level is useless (the phone hears a breakdown −1 dB).
/// Every binary switch failed on it — `calm_enabled` calm 90 % of PULSE time,
/// `evidence_gate` and the v2 rule of this class froze the colour 8–36 s. So
/// the evidence sets the RATE, on the tempo grid, never a hold: a wrong guess
/// costs "calmer but still on the tempo", never a freeze and never a flicker.
///
/// RULE — a graded rate, not a switch. The phone's clarity is high for a drum
/// pulse (EDM 0.57–0.66), middling for a played pulse (stride piano 0.37,
/// a nocturne's accompaniment 0.28) and low for speech (0.10):
///  * [DhLevel.tempo] (BarCadence's tempo rule) while [c8] ≥ [hi] — or both
///    short windows at once ([c3] and [c2] ≥ [evC3], drums coming back) — was
///    seen within [releaseMs];
///  * [DhLevel.half] (at least every 2nd beat) while weaker evidence was —
///    [c8] ≥ [evC8], [c3] ≥ [evC3] or [c2] ≥ [evC2] (the short windows are the
///    fast way back after a break, and only reach this level) — or [c8] ≥ [lo];
///  * [DhLevel.bar] (every bar) below that, [DhLevel.twoBars] once [c8] < [lo2].
/// A step to a slower level waits [holdMs] since the last change (one pattern
/// per part) and [releaseMs] since the evidence for the faster one. A step back
/// up needs the RAW answer of this measurement (no release latch) to stay
/// faster for [upMs] in a row — one 0.5 s spike of a 2 s window is no beat.
///
/// Calibrated on the phone traces (`tools/eval/dh_calibrate.py`, simulated
/// rule): share of pulse time at tempo / bar / two bars 0.81 / 0.11 / 0.09,
/// no_pulse 0.38 / 0.28 / 0.33, ~3 level changes per minute. The v2 thresholds
/// (0.26 / 0.40 / 0.50) left no_pulse at the tempo rate 48 % of the time.
///
/// COLD START (2026-10-06, work/issue-21.md). Before the first full 8 s
/// window the level is null (the tempo rule); the first window is judged on
/// what it heard. It used to count as strong, so every calm clip kept the
/// tempo rate for a further [releaseMs]. Paired phone replays (live + L4 +
/// this flag): no_pulse violations base_n 435 → 177, matrix base 563 → 207,
/// ab_dhr 417 → 145; cost: a pulse whose first window reads middling (its
/// 8 s still spans the time before the music) starts at [DhLevel.half] and
/// needs [upMs] to reach the tempo rate (jump_100_140 first stable swap
/// 3.6 → 8.4 s), clear-beat on_beat −0.01 on ab_oct / ab_dhr / corpus.
/// Falsified by its own pre-registered criteria (narrowly) — see the issue.
///
/// Replaces v2 (`bl_density_heard`: every beat / every bar / HOLD): its hold
/// froze real music 19–45 s in the field and it overrode the tempo rule (every
/// beat at 128 BPM). That key now wires to nothing.
///
/// Pure Dart, injected time.
enum DhLevel { tempo, half, bar, twoBars }

class DensityHeard {
  /// `bl_dh_rate`.
  bool rateEnabled = false;

  /// `bl_dh_rate_hi`: the 8 s clarity of a strong (drum) pulse — the tempo rate.
  double hi = 0.45;

  /// `bl_dh_ev` / `bl_dh_ev3` / `bl_dh_ev2`: clarity that counts as a beat
  /// heard, over 8 s / 3 s / 2 s.
  double evC8 = 0.30;
  double evC3 = 0.45;
  double evC2 = 0.60;

  /// `bl_dh_release_ms`: the tempo rate for this long after the last evidence.
  double releaseMs = 8000;

  /// `bl_dh_rate_lo` / `bl_dh_rate_lo2`: under these 8 s clarities (and no
  /// fresh evidence), every bar / every two bars.
  double lo = 0.30;
  double lo2 = 0.15;

  /// `bl_dh_rate_hold_ms`: the least time since the last level change before
  /// a step down; `bl_dh_rate_up_ms`: how long a faster answer must last.
  double holdMs = 24000;
  double upMs = 4000;

  /// `bl_dh_rate_cap_ms`: a slow level's gap never exceeds this (under the
  /// 4.5 s watchdog). BarCadence applies it against its own anchor tempo.
  double capMs = 3500;

  static const double _hopMs = 500;
  static const int _n8 = 800;
  static const int _n3 = 300;
  static const int _n2 = 200;

  final PulsePeriodicity _pulse = PulsePeriodicity(_n8);
  double _nextEvalMs = -1;

  double _c8 = 0;
  double _c3 = 0;
  double _c2 = 0;
  double _bestLagMs = 0;
  double _lastEvidenceMs = -1;
  double _lastStrongMs = -1;
  double _lastChangeMs = -1e12;
  // Per level: since when the raw answer has been at that level or faster,
  // without a break (-1 = not now).
  final List<double> _fasterSince = List<double>.filled(4, -1);
  DhLevel? _level;
  bool _changed = false;

  /// Clarity over 8 s / 3 s / 2 s (0 before the window is full).
  double get clarity => _c8;
  double get c8 => _c8;
  double get c3 => _c3;
  double get c2 => _c2;

  /// The lag the 8 s clarity peaked at (ms), 0 before the first window.
  double get bestLagMs => _bestLagMs;

  /// The rate level in force: null while off or before the first full 8 s
  /// window (= the tempo rule).
  DhLevel? get level => rateEnabled ? _level : null;

  /// The same answer whether or not the flag is on (telemetry).
  DhLevel? get shadowLevel => _level;

  /// True once after the shadow level changed.
  bool takeChanged() {
    final c = _changed;
    _changed = false;
    return c;
  }

  /// The stride [level] asks for: null = the tempo rule; [DhLevel.half] at
  /// least every 2nd beat (the tempo rule's stride 2 is the same, its every
  /// beat halves); [DhLevel.bar] and [DhLevel.twoBars] every bar (SPEC R1:
  /// 1, 2, 4 — two bars is a telemetry level; an 8-beat arm measured nothing).
  /// BarCadence halves it while the gap at its anchor tempo exceeds [capMs].
  int? strideFor() {
    final l = level;
    if (l == null || l == DhLevel.tempo) return null;
    return l == DhLevel.half ? 2 : 4;
  }

  DhLevel _answer({required bool strong, required bool evidence}) => strong
      ? DhLevel.tempo
      : (evidence || _c8 >= lo
          ? DhLevel.half
          : (_c8 < min(lo2, lo) ? DhLevel.twoBars : DhLevel.bar));

  /// Feed every frame with the native OSF. True when a new measurement was
  /// taken on this frame.
  bool onFrame({required double nowMs, required double osf}) {
    _pulse.onFrame(nowMs: nowMs, osf: osf);
    if (_nextEvalMs < 0) {
      _nextEvalMs = nowMs + _hopMs;
      return false;
    }
    if (nowMs < _nextEvalMs) return false;
    _nextEvalMs = nowMs + _hopMs;
    if (_pulse.filled < _n8) return false;
    final (c8, lag8) = _pulse.measure(_n8);
    _c8 = c8;
    _bestLagMs = lag8;
    _c3 = _pulse.measure(_n3).$1;
    _c2 = _pulse.measure(_n2).$1;
    // The first full window is judged on what it heard, like every later
    // one: it used to count as strong AND as evidence, so a calm track kept
    // the tempo rate for a further [releaseMs] — 0.5–1 s gaps on a clock
    // already locked on a wrong tempo (ossuary 200 BPM). 85–87 % of the
    // no_pulse violations left under `bl_dh_rate` on 60 s phone clips were
    // in their first 18 s (work/issue-21.md).
    if (_c8 >= evC8 || _c3 >= evC3 || _c2 >= evC2) _lastEvidenceMs = nowMs;
    // Strong: the 8 s window, or BOTH short windows at once — drums coming
    // back light 2 s and 3 s together while the 8 s window still spans the
    // break (song_6: c3/c2 0.53/0.66 at the entry, c8 0.07 for 7 s more).
    final strongNow = _c8 >= hi || (_c3 >= evC3 && _c2 >= evC3);
    if (strongNow) _lastStrongMs = nowMs;
    // Latched: what the last [releaseMs] of evidence allows (steps down).
    final want = _answer(
        strong: _lastStrongMs >= 0 && nowMs - _lastStrongMs < releaseMs,
        evidence: _lastEvidenceMs >= 0 && nowMs - _lastEvidenceMs < releaseMs);
    // Raw: this measurement alone (steps up).
    final raw = _answer(
        strong: strongNow,
        evidence: _c8 >= evC8 || _c3 >= evC3 || _c2 >= evC2);
    final cur = _level;
    for (var i = 0; i < 4; i++) {
      if (raw.index <= i) {
        if (_fasterSince[i] < 0) _fasterSince[i] = nowMs;
      } else {
        _fasterSince[i] = -1;
      }
    }
    if (cur == null) {
      // The first answer is a start, not a change: a calm track may slow down
      // as soon as the release runs out, not one hold later (it swapped on
      // every beat for its first ~33 s otherwise).
      _level = want;
      _changed = true;
    } else if (raw.index < cur.index) {
      // Up to the fastest level the raw answer has supported for the whole
      // of the last [upMs] — a last-sample spike counts for nothing.
      for (var i = 0; i < cur.index; i++) {
        if (_fasterSince[i] >= 0 && nowMs - _fasterSince[i] >= upMs) {
          _set(DhLevel.values[i], nowMs);
          break;
        }
      }
    } else if (want.index > cur.index) {
      if (nowMs - _lastChangeMs >= holdMs) _set(want, nowMs);
    }
    return true;
  }

  void _set(DhLevel l, double nowMs) {
    if (l == _level) return;
    _level = l;
    _lastChangeMs = nowMs;
    _changed = true;
  }

  /// Clear all evidence (session reset).
  void reset() {
    _pulse.reset();
    _nextEvalMs = -1;
    _c8 = 0;
    _c3 = 0;
    _c2 = 0;
    _bestLagMs = 0;
    _lastEvidenceMs = -1;
    _lastStrongMs = -1;
    _lastChangeMs = -1e12;
    _fasterSince.fillRange(0, 4, -1);
    _level = null;
    _changed = false;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? n(String k) {
      final v = cfg[k];
      return v is num && v.isFinite ? v.toDouble() : null;
    }

    final on = n('bl_dh_rate');
    if (on != null) rateEnabled = on >= 0.5;
    final e8 = n('bl_dh_ev');
    if (e8 != null) evC8 = e8.clamp(0.1, 1.0);
    final e3 = n('bl_dh_ev3');
    if (e3 != null) evC3 = e3.clamp(0.1, 2.0);
    final e2 = n('bl_dh_ev2');
    if (e2 != null) evC2 = e2.clamp(0.1, 2.0);
    final rel = n('bl_dh_release_ms');
    if (rel != null) releaseMs = rel.clamp(1000.0, 30000.0);
    final hh = n('bl_dh_rate_hi');
    if (hh != null) hi = hh.clamp(0.1, 1.0);
    final l1 = n('bl_dh_rate_lo');
    if (l1 != null) lo = l1.clamp(0.0, 0.8);
    final l2 = n('bl_dh_rate_lo2');
    if (l2 != null) lo2 = l2.clamp(0.0, 0.8); // used as min(lo2, lo)
    final h = n('bl_dh_rate_hold_ms');
    if (h != null) holdMs = h.clamp(4000.0, 60000.0);
    final u = n('bl_dh_rate_up_ms');
    if (u != null) upMs = u.clamp(0.0, 20000.0);
    final cap = n('bl_dh_rate_cap_ms');
    if (cap != null) capMs = cap.clamp(2000.0, 4400.0);
  }
}
