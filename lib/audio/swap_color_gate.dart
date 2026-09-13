/// Pure gate deciding whether a colour swap is allowed at [nowMs].
///
/// Two conditions must both hold:
///  1. An absolute floor ([absoluteMinGapMs]) since the last colour swap —
///     protects against strobe-like flips regardless of tempo estimate.
///  2. A tempo-relative floor of [minGapFrac] x beat interval — rejects the
///     occasional mid-beat ("half-beat") swap that reads as a glitch: a swap
///     arriving well inside the current beat's window cannot be a real beat
///     boundary, so it is demoted to a pulse by the caller.
bool colorSwapAllowed({
  required double nowMs,
  required double lastColorSwapMs,
  required double bpm,
  required double minGapFrac,
  // 334 ms = 3 Hz, the WCAG 2.3.1 general-flash floor. Was 250 (4 Hz) until
  // 2026-09-13 on the claim that a colour swap carries no luminance change —
  // measured ΔL is 0.395–1.000 on four of six shipping palettes, so it does.
  double absoluteMinGapMs = 334,
}) {
  if (lastColorSwapMs <= 0) return true;
  final elapsed = nowMs - lastColorSwapMs;
  if (elapsed < absoluteMinGapMs) return false;
  if (bpm > 0 && minGapFrac > 0) {
    final beatMs = 60000.0 / bpm;
    final minGap = beatMs * minGapFrac.clamp(0.0, 0.95);
    if (elapsed < minGap) return false;
  }
  return true;
}

/// Fast-lock colour folding: how many chain FIREs one colour swap should
/// span so the colour cadence never drops below [foldMinMs].
///
/// A double-tempo octave lock (192 reported for a true 96) halves beatMs, so
/// colour-per-fire reads as chaos (~312 ms flips). Folding to
/// ceil(foldMinMs / beatMs) puts the colour back on the true musical beat
/// (fold 2 at 192-grid = every 96-BPM beat) while brightness still pulses on
/// every fire. Returns 1 (no fold) when disabled or tempo is slow enough.
int colorFoldStride({
  required double bpm,
  required double foldMinMs,
  int maxStride = 8,
}) {
  if (bpm <= 0 || foldMinMs <= 0) return 1;
  final beatMs = 60000.0 / bpm;
  return (foldMinMs / beatMs).ceil().clamp(1, maxStride);
}

/// Largest divisor of [beatsPerBar] that is `<= desired` (floor 1). Snapping
/// the stride to a bar divisor guarantees `beatInBar % stride == 0` selects a
/// *regular* in-bar subdivision (e.g. bar 4, desired 3 → 2 = beats 0,2; a raw
/// stride of 3 against a 4-beat bar would land 0,3,2,1… — irregular). In 3/4
/// no divisor ≤ 2 exists above 1, so a min-stride of 2 falls back to 1 (every
/// beat) rather than jumping up to bar-only.
int barDivisorAtMost(int desired, int beatsPerBar) {
  final bpb = beatsPerBar >= 1 ? beatsPerBar : 4;
  final d = desired < 1 ? 1 : desired;
  var best = 1;
  for (var s = 1; s <= bpb; s++) {
    if (bpb % s == 0 && s <= d) best = s;
  }
  return best;
}

/// Bar-anchored colour-cadence decision (dark launch `se_color_anchor_downbeat`).
///
/// The unified chain FIREs on ~60 % of beats under evidence-first cadence, so
/// swapping colour on every FIRE lands random 1-or-2-beat gaps (`cov_reg` 0.49
/// measured on session 295ada5b) — the "not consistent" look. This regularises
/// the *phase*: among the beats that already FIRE, only those on a downbeat-
/// anchored grid swap colour, at a minimum stride of [minStride] (2 = every
/// other beat). Evidence-first is preserved by the caller — only fired beats
/// reach here; this just picks a regular bar-aligned subset.
///
/// [beatInBar] is 0..beatsPerBar-1 from BeatClock (−1 = unknown → falls back to
/// the plain fire-count stride so an unreliable bar never drives the cadence).
/// [firesSinceSwap] is the FIRE count since the last colour swap; it powers a
/// liveness rescue (`>= 2×stride`) so a mis-anchored bar can never hold the
/// palette longer than two stride windows (the 7 s watchdog stays the hard
/// floor above this).
bool anchoredStrideAllows({
  required int beatInBar,
  required int beatsPerBar,
  required int desiredStride,
  required int firesSinceSwap,
  int minStride = 2,
}) {
  if (beatInBar < 0) return firesSinceSwap >= desiredStride; // no bar info
  final desired = desiredStride < minStride ? minStride : desiredStride;
  final stride = barDivisorAtMost(desired, beatsPerBar);
  if (beatInBar % stride == 0) return true;
  return firesSinceSwap >= stride * 2; // liveness rescue
}
