import 'dart:math';

/// `brt_env` (2026-09-27): screen brightness as a slow envelope of the music,
/// never of the beat.
///
/// The old target was a 4 s low-pass of `energyLevel`, which is post-AutoGain
/// and flat all session, so the brightness barely followed the song. Here the
/// target mixes the section intensity (SectionLevel, 0.5 = as usual) and the
/// beat presence (BeatPresence, 0 = no regular kick): a breakdown without
/// drums dims, a drop brightens. It maps to 0.65–1.0 of the ceiling (never
/// below the floor). Up fast (τ 0.4 s), down slow (τ 4 s), per update, so no
/// beat can modulate it.

/// The brightness the envelope heads for.
double brtEnvTarget({
  required double intensity,
  required double presence,
  required double floor,
  required double ceiling,
}) {
  final i = ((intensity - 0.2) / 0.6).clamp(0.0, 1.0);
  final env = (0.6 * i + 0.4 * presence.clamp(0.0, 1.0)).clamp(0.0, 1.0);
  final level = 0.65 + 0.35 * env;
  return max(floor, level * ceiling);
}

/// One smoothing step over [dtMs]: τ 400 ms up, 4000 ms down.
double brtEnvStep(double current, double target, double dtMs) {
  final tau = target > current ? 400.0 : 4000.0;
  final a = 1 - exp(-dtMs.clamp(0.0, 1000.0) / tau);
  return current + (target - current) * a;
}
