/// Computes effect-swap times from the host's authoritative beat grid.
///
/// The host broadcasts a compact grid descriptor (tempo + a known downbeat
/// anchor + stride + epoch). Every device — host included — runs this scheduler
/// locally to decide *when* the next swap happens, in host time, so all devices
/// flip together without a per-swap packet. Pure: no timers, no I/O. The caller
/// converts host time to local time (via [ClockSync]) and schedules the flip.
class SwapScheduler {
  bool _ready = false;
  double _beatMs = 0.0;
  double _swapMs = 0.0;
  int _anchorHostMs = 0;
  int _epoch = 0;
  int _paletteSeed = 0;

  bool get ready => _ready;
  int get epoch => _epoch;

  /// Install the latest grid. A changed [epoch] re-anchors the timeline
  /// (tempo jump or downbeat re-lock on the host).
  void updateGrid({
    required double bpm,
    required int anchorHostMs,
    required int swapStride,
    required int epoch,
    int paletteSeed = 0,
  }) {
    if (bpm <= 0 || swapStride <= 0) return;
    _beatMs = 60000.0 / bpm;
    _swapMs = _beatMs * swapStride;
    _anchorHostMs = anchorHostMs;
    _epoch = epoch;
    _paletteSeed = paletteSeed;
    _ready = true;
  }

  /// Host time of the first stride-aligned swap strictly after [nowHostMs].
  int nextSwapHostMs({required int nowHostMs}) {
    final delta = nowHostMs - _anchorHostMs;
    final k = (delta / _swapMs).floor() + 1; // strictly after now
    return (_anchorHostMs + k * _swapMs).round();
  }

  /// Zero-based swap index for a given host time (which swap this is since anchor).
  int swapIndexAt(int hostMs) {
    final delta = hostMs - _anchorHostMs;
    return (delta / _swapMs).round();
  }

  /// Index of the swap *interval* containing [hostMs] (floor, not round).
  /// Increments by exactly one each time host time crosses a swap boundary, so
  /// a follower flips once per boundary by toggling whenever this value changes.
  /// Distinct from [swapIndexAt], which rounds to the nearest boundary.
  int currentSwapIndex(int hostMs) {
    final delta = hostMs - _anchorHostMs;
    return (delta / _swapMs).floor();
  }

  /// Index of the BEAT interval containing [hostMs] — [currentSwapIndex] at
  /// stride 1. The sync-quality click and per-beat telemetry run on every beat
  /// of the shared grid, not only on swaps.
  int currentBeatIndex(int hostMs) {
    final delta = hostMs - _anchorHostMs;
    return (delta / _beatMs).floor();
  }

  /// Whether a follower that last acted on swap index [seed] should act on
  /// [idx]. Forward steps always act. A ONE-step drop is clock jitter right at
  /// a boundary (offset floor snapping, anchor rounding) — hold, or the colour
  /// would toggle back and forth. A drop of two or more is a new timeline (host
  /// restart, re-anchor without an epoch bump, wall-clock step) — adopt it, or
  /// the follower freezes until the old high-water index is reached again.
  static bool shouldAct(int idx, int seed) => idx > seed || idx < seed - 1;

  /// Deterministic palette index for the swap landing at [hostMs]. All devices
  /// derive the same value from (seed, swapIndex) → no per-swap colour packet.
  int paletteIndexForSwapAt(int hostMs, {int paletteCount = 1 << 30}) {
    final idx = swapIndexAt(hostMs);
    // Cheap integer hash (splitmix-ish) over seed mixed with the swap index.
    var h = (_paletteSeed * 0x9E3779B1) ^ (idx * 0x85EBCA77);
    h ^= h >>> 15;
    h *= 0xC2B2AE35;
    h ^= h >>> 13;
    final positive = h & 0x7FFFFFFF;
    return positive % paletteCount;
  }

  void reset() {
    _ready = false;
    _beatMs = 0.0;
    _swapMs = 0.0;
    _anchorHostMs = 0;
    _epoch = 0;
    _paletteSeed = 0;
  }
}
