/// In-session A/B: the session alternates between the row (A) and the row
/// with `alt_b` laid over it (B), every `alt_period_min` minutes (issue-92).
/// Off unless both keys are set.
///
/// WHY. One test phone (iPhone 12) and no way to install a build for weeks:
/// every lever has to be judged by config alone. Between-session spread on the
/// cadence metrics is 0.025 sd at identical config (memory "A/B noise floor"),
/// and evenings differ in music, so an A session against a B session reads the
/// evening, not the lever. A–B–A–B blocks inside ONE session hear the same
/// room, the same playlist and the same phone — the paired design the owner's
/// replay rule asks for, on the device.
///
/// RULES.
///   * `alt_b` is a JSON object of numeric keys. Keys starting `alt_` or
///     `cfg_` are ignored (the split cannot switch itself or the refresh).
///   * Every `alt_b` key must also be in the row, as a number. Going back to A re-applies
///     the row; a key the row does not carry would stay at its B value, so a
///     B that cannot be undone is refused, whole, and logged ([stateRefused]).
///   * Block k = floor(elapsed / period); even = A, odd = B. The session's
///     first block is A.
///
/// Pure Dart, injected time.
library;

abstract final class AltSplit {
  static const int stateOff = 0;
  static const int stateActive = 1;
  static const int stateRefused = 2;

  /// Balanced per-session pattern (A, B, B, A) used when `alt_per_session >= 0.5`.
  static const List<int> sessionPattern = <int>[0, 1, 1, 0];

  /// Returns (arm 0/1, state, ms until the next block boundary or null when
  /// off/refused or per-session). Writes the B overlay into [cfg] when arm == 1.
  ///
  /// When `alt_per_session >= 0.5` (issue-133, dark), the arm is chosen once
  /// for the whole session from [sessionN] (`AbSplit.n`, A/B/B/A) and never
  /// switches mid-session (`nextMs == null`).
  static (int, int, int?) apply(
    Map<String, dynamic> cfg,
    int elapsedMs, {
    int sessionN = 0,
  }) {
    final perSessionRaw = cfg['alt_per_session'];
    final perSession =
        perSessionRaw is num && perSessionRaw.isFinite && perSessionRaw >= 0.5;
    final period = (cfg['alt_period_min'] as num?)?.toDouble() ?? 0.0;
    final b = cfg['alt_b'];
    if ((!perSession && period < 1.0) || b is! Map || b.isEmpty) {
      return (0, stateOff, null);
    }
    final overlay = <String, num>{};
    for (final e in b.entries) {
      final k = e.key.toString();
      if (k.startsWith('alt_') || k.startsWith('cfg_')) continue;
      final v = e.value;
      // The row must carry a NUMBER: null or a string is skipped by every
      // module on the way back to A, so B would never be undone.
      if (v is! num || !v.isFinite || cfg[k] is! num) {
        return (0, stateRefused, null);
      }
      overlay[k] = v;
    }
    if (overlay.isEmpty) return (0, stateRefused, null);
    if (perSession) {
      final arm = sessionN > 0
          ? sessionPattern[(sessionN - 1) % sessionPattern.length]
          : 0;
      if (arm == 1) cfg.addAll(overlay);
      return (arm, stateActive, null);
    }
    final periodMs = (period.clamp(1.0, 30.0) * 60000).round();
    final e = elapsedMs < 0 ? 0 : elapsedMs;
    final block = e ~/ periodMs;
    final arm = block.isOdd ? 1 : 0;
    if (arm == 1) cfg.addAll(overlay);
    return (arm, stateActive, (block + 1) * periodMs - e);
  }
}
