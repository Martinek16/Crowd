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
  double absoluteMinGapMs = 250,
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
