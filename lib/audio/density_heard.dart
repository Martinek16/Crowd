import 'pulse_periodicity.dart';

/// Swap DENSITY from how much pulse is heard right now (`bl_density_heard`,
/// 2026-09-29). Dark: off.
///
/// Owner: "swap density must follow how much rhythm is actually heard right
/// now, not the tempo." Before this, once the tempo was held BarCadence swapped
/// at full density until silence, and the stride came from the BPM alone —
/// test day run 1 (2026-09-28): Adele, piano only, 0.6–1.05 swaps per beat;
/// a TEDx speech 0.4–0.6.
///
/// WHY NOT "SHARE OF BEATS WITH AN ONSET NEAR THEM". Measured first on run 1
/// and the goldens: an OSF / native isBeat edge within ±60 ms of each
/// BarCadence beat, over 12–32 beats, chance-corrected. It reads chance on
/// piano and speech, but ALSO for 20–35 % of the beats of drum tracks
/// recorded through the phone (Modjo at a correct 126 BPM: 0.4–2 edges per
/// beat in random phase, vector strength 0.05–0.4), pink noise read 0.53, and
/// a grid that comes back from a break 0.4 beat off (t4/t5/d3) reads as "no
/// rhythm".
///
/// WHAT IS MEASURED. Pulse clarity: the autocorrelation of the CONTINUOUS
/// native OSF (10 ms resampling) at the best lag in 300–1000 ms, minus the
/// mean at 0.6/0.7/0.8/1.2/1.3/1.4 × that lag — over the last 8 s ([c8]),
/// 3 s ([c3]) and 2 s ([c2]), every 0.5 s. No edges, no grid, no tempo.
///
/// V1 (a clarity → stride map, 0.20 hold … 0.40 every beat) was right on calm
/// material and wrong on rock and pop through the phone microphone: sustained
/// guitars flatten the OSF pulse to 0.19–0.40, so Believer fell to 0.44–0.63
/// swaps per beat, Highway to Hell (drums in) 0.30–0.43, D.R.E. 0.58 — where
/// the beat engine alone was right ~90 % of the time. And after the drums came
/// back the 8 s window took 6–12 s to notice.
///
/// RULE (v2): the engine's every-beat stays the default; hearing decides only
/// when to STOP. Evidence of a beat is a clear pulse in any window —
/// [c8] ≥ [evC8] while [c3] ≥ [freshC3], [c3] ≥ [evC3] or [c2] ≥ [evC2] (the
/// short ones are the fast way back in). While evidence was seen within [releaseMs]: every beat. After
/// that the colour HOLDS only when two independent signals agree there is no
/// beat — [c8] < [holdBelow] AND BeatPresence < [holdBp] (a regular onset
/// chain, grid-free) — and otherwise swaps once a bar. In hold nothing
/// changes the colour: no grid swap, no watchdog, no `bl_heard` hit (a piano
/// note after a pause was 42 swaps in 200 s of Adele).
///
/// Measured on runs 1 + 2, the goldens and field_2def / 63f / c32 (0.5 s steps,
/// swaps per beat estimated from the level): Modjo 0.90 / 0.91, Believer
/// 0.89 / 0.95, D.R.E. 0.96 / 0.97, Fisher 1.00, WMU drums 0.85 / 0.84, the
/// goldens 1.00, field bars with BeatPresence ≥ 0.5 0.98–1.00; Adele 0.21,
/// speech 0.25, the WMU verse 0.29 / 0.30, pink noise 0.23, silence 0; back to
/// every beat 0–2.5 s after the drums enter (spliced s2 2.0 s). Not met:
/// Highway to Hell with drums 0.80 / 0.62 — its pulse reads like a ballad's
/// for stretches longer than any release that keeps Adele under 0.3.
///
/// Why these partners. A clear pulse is rare in calm material: 8 s ≥ 0.26 in
/// 2.0 % of calm samples, 3 s ≥ 0.40 in 1.3 %, 2 s ≥ 0.50 in 0–1.4 %.
/// BeatPresence and regular-onset counts are not evidence of a beat (pink
/// noise: bp ≥ 0.5 in 13 %, ≥ 0.25 in 46 %) but a low one IS a second witness
/// for "no beat" (calm p90 ≤ 0.19). Every 2nd as the in-between level instead
/// of every bar put calm material over 0.3.
///
/// Pure Dart, injected time.
class DensityHeard {
  /// `bl_density_heard`.
  bool enabled = false;

  /// `bl_dh_ev` / `bl_dh_ev3` / `bl_dh_ev2`: clarity that counts as a beat
  /// heard, over 8 s / 3 s / 2 s.
  double evC8 = 0.26;
  double evC3 = 0.40;
  double evC2 = 0.50;

  /// `bl_dh_fresh`: an 8 s pulse counts only while the 3 s window still
  /// holds at least this much — otherwise it is the previous song leaving the
  /// window (run 1: the Adele intro carried the end of Wake Me Up for 6 s, the
  /// Wake Me Up verse the end of D.R.E.; that verse 0.29 → 0.21 swaps/beat).
  double freshC3 = 0.15;

  /// `bl_dh_release_ms`: every beat for this long after the last evidence.
  double releaseMs = 6000;

  /// `bl_dh_hold` / `bl_dh_hold_bp`: the colour holds only under both.
  double holdBelow = 0.20;
  double holdBp = 0.10;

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
  double _bp = 0;
  double _lastEvidenceMs = -1;
  int? _stride;

  /// Clarity over 8 s / 3 s / 2 s (0 before the window is full).
  double get clarity => _c8;
  double get c8 => _c8;
  double get c3 => _c3;
  double get c2 => _c2;

  /// The lag the 8 s clarity peaked at (ms), 0 before the first window.
  double get bestLagMs => _bestLagMs;

  /// Beats between swaps the heard pulse asks for: 1, 4, or 0 = hold. Null
  /// before the first full 8 s window (and always while off).
  int? get stride => enabled ? _stride : null;

  /// The same answer, computed whether or not the flag is on (telemetry).
  int? get shadowStride => _stride;

  /// The colour must stand still (flag on, no beat heard by either witness).
  bool get holds => stride == 0;

  /// Feed every frame with the native OSF and BeatPresence's presence. True
  /// when a new measurement was taken on this frame.
  bool onFrame({
    required double nowMs,
    required double osf,
    double presence = 0,
  }) {
    _bp = presence.isFinite ? presence : 0.0;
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
    if (_lastEvidenceMs < 0 ||
        (_c8 >= evC8 && _c3 >= freshC3) ||
        _c3 >= evC3 ||
        _c2 >= evC2) {
      // The first full window starts on every beat, as the tempo rule did.
      _lastEvidenceMs = nowMs;
    }
    _stride = nowMs - _lastEvidenceMs < releaseMs
        ? 1
        : (_c8 < holdBelow && _bp < holdBp ? 0 : 4);
    return true;
  }

  /// Clear all evidence (session reset).
  void reset() {
    _pulse.reset();
    _nextEvalMs = -1;
    _c8 = 0;
    _c3 = 0;
    _c2 = 0;
    _bestLagMs = 0;
    _bp = 0;
    _lastEvidenceMs = -1;
    _stride = null;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? n(String k) => (cfg[k] as num?)?.toDouble();
    final on = n('bl_density_heard');
    if (on != null) enabled = on >= 0.5;
    final e8 = n('bl_dh_ev');
    if (e8 != null) evC8 = e8.clamp(0.1, 1.0);
    final fr = n('bl_dh_fresh');
    if (fr != null) freshC3 = fr.clamp(0.0, 1.0);
    final e3 = n('bl_dh_ev3');
    if (e3 != null) evC3 = e3.clamp(0.1, 2.0);
    final e2 = n('bl_dh_ev2');
    if (e2 != null) evC2 = e2.clamp(0.1, 2.0);
    final rel = n('bl_dh_release_ms');
    if (rel != null) releaseMs = rel.clamp(1000.0, 30000.0);
    final h = n('bl_dh_hold');
    if (h != null) holdBelow = h.clamp(0.0, 0.8);
    final hb = n('bl_dh_hold_bp');
    if (hb != null) holdBp = hb.clamp(0.0, 1.0);
  }
}
