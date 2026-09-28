/// Was a colour swap HEARD? Telemetry only — decides nothing (2026-09-28).
///
/// Phase 0 of the heard-onset redesign measured that BarCadence (`bl`, 99.6 %
/// of all swaps on 2b6e9cd5 / 858272d3) swaps at the same rate whether a
/// regular beat is audible or not: 0.75 swaps per tempo beat with bp_50 < 0.2,
/// 0.78 with bp_50 ≥ 0.4 (2b6e9cd5). The owner's report is the same thing by
/// ear — the Highway to Hell intro keeps changing colour between the chords.
/// Nothing in the chain measures it per swap. This does, so the rule that
/// replaces it ("no heard onset, no swap") can be sized on field data, and so
/// its pass criterion ("swaps without a heard onset → 0") has a counter.
///
/// Every swap is registered with the BEAT it belongs to (commit time + fire
/// lead) and the path that produced it. Once [searchMs] has passed after that
/// beat, the nearest onset within ±[searchMs] is looked up:
///
/// * `onset`   — any onset edge within ±[heardMs] (drums OR tonal — a guitar
///   chord is an onset too; that is the owner's rule);
/// * `regular` — a REGULAR onset ([BeatPresence.regularEdge]) within the same
///   window. Kept alongside because a bare onset edge is near chance level in
///   the field (81–224 edges/min with and without drums), so the two together
///   say whether "heard" means anything;
/// * `offsetMs` — signed distance of the nearest onset (any kind) to the beat,
///   positive = onset after the beat, NaN when none within ±[searchMs]. On
///   field material this is dominated by chance onsets (kick edges vs the swap
///   grid: vector strength 0.01–0.05), so it cannot judge the phase there;
/// * `regularOffsetMs` — the same for the nearest REGULAR onset. This is the
///   field phase measure (`hoffr`).
///
/// Pure Dart, injected time.
class SwapHearing {
  final String path;
  final bool onset;
  final bool regular;
  final double offsetMs;
  final double regularOffsetMs;
  const SwapHearing(this.path, this.onset, this.regular, this.offsetMs,
      [this.regularOffsetMs = double.nan]);
}

class SwapHearingProbe {
  /// Half-width that counts as heard. Logging threshold only.
  double heardMs = 80;

  /// How far the nearest onset is searched for, and how long a swap waits
  /// after its beat before it is resolved.
  double searchMs = 250;

  final List<double> _onsets = <double>[];
  final List<double> _regular = <double>[];
  final List<(double, String)> _pending = <(double, String)>[];

  /// Register a swap whose beat falls at [beatMs].
  void noteSwap({required double beatMs, required String path}) {
    if (!beatMs.isFinite) return;
    _pending.add((beatMs, path));
  }

  /// One frame. Returns the swaps resolved on it (usually none).
  List<SwapHearing> onFrame({
    required double nowMs,
    required bool onset,
    required bool regular,
  }) {
    if (onset) _onsets.add(nowMs);
    if (regular) _regular.add(nowMs);
    // A swap is registered up to ~300 ms (the fire lead) before its beat, and
    // looks back [searchMs] from it.
    final keep = 2 * searchMs + 400;
    while (_onsets.isNotEmpty && nowMs - _onsets.first > keep) {
      _onsets.removeAt(0);
    }
    while (_regular.isNotEmpty && nowMs - _regular.first > keep) {
      _regular.removeAt(0);
    }
    if (_pending.isEmpty || nowMs < _pending.first.$1 + searchMs) {
      return const <SwapHearing>[];
    }
    final out = <SwapHearing>[];
    while (_pending.isNotEmpty && nowMs >= _pending.first.$1 + searchMs) {
      final (beat, path) = _pending.removeAt(0);
      final off = _nearest(_onsets, beat);
      final reg = _nearest(_regular, beat);
      out.add(SwapHearing(
        path,
        !off.isNaN && off.abs() <= heardMs,
        !reg.isNaN && reg.abs() <= heardMs,
        off,
        reg,
      ));
    }
    return out;
  }

  double _nearest(List<double> times, double beat) {
    var best = double.nan;
    for (final t in times) {
      final d = t - beat;
      if (d.abs() > searchMs) continue;
      if (best.isNaN || d.abs() < best.abs()) best = d;
    }
    return best;
  }

  void reset() {
    _onsets.clear();
    _regular.clear();
    _pending.clear();
  }
}
