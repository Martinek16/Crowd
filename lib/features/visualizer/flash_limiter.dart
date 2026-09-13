import 'dart:math' as math;
import 'dart:ui' show Color;

/// Last step of the render chain: a sliding-window cap on how often the full
/// screen may make a luminance step (WCAG 2.3.1, max 3 general flashes in any
/// one second).
///
/// **Why this exists as one object instead of another per-branch threshold.**
/// The 2026-09-13 audit found seven independent rate guards inside `SwapEffect`,
/// each with its own value, none of them counting across a window, and two of
/// them inert on the live remote config. Field telemetry then showed the
/// consequence: 4 colour swaps in 879 ms on the Rush palette (1.4.9, 8 separate
/// occurrences), and 3 in 659 ms on 1.5.1 — at the limit. A guard per decision
/// branch cannot see a burst that is assembled from several branches, so the
/// count has to live where the pixels do.
///
/// **A colour swap is a flash.** The code used to assert the opposite
/// ("colour swaps (no luminance change)") and priced its floor at 4 Hz on that
/// basis. Measured WCAG sRGB relative luminance over the shipping palettes:
/// Glam ΔL 0.413, Rush 0.395, Volt 0.274, Mono 0.266, Surf 0.093, Barça 0.008.
/// (Mono was 1.000 and Volt 0.630 until the palettes were corrected on
/// 2026-09-13; four of six were past the threshold then, four of six still are.)
/// Several are past the 0.10 general-flash threshold, over far more than
/// the 25 % of the field of view a phone at arm's length occupies in a dark
/// room. So the luminance rule applies to this product, not just to strobes.
///
/// **On a block the previous colour is HELD, never black.** Going dark would
/// itself be the largest possible luminance step, and the never-freeze mandate
/// forbids a dark screen during music. A held colour costs one doubled interval
/// and nothing else. There is deliberately no catch-up afterwards: catching up
/// would manufacture exactly the burst this class exists to prevent.
///
/// **Armed by default (§12.6), killable by config.** `_enabled` starts true and
/// `fl_enabled = 0` turns it off — the inverse of every other module here, on
/// purpose: a guard that waits for a server is missing in exactly the build
/// that reads no server (§15.31). Every dsp_version_config row carries
/// `fl_enabled = 0`, so the field behaviour is unchanged.
/// Deterministic and device-free — all time is injected.
class FlashLimiter {
  FlashLimiter({
    int maxFlashesPerSecond = 3,
    double deltaLThreshold = 0.10,
  })  : _maxFlashesPerSecond = maxFlashesPerSecond,
        _deltaLThreshold = deltaLThreshold;

  /// WCAG 2.3.1 general-flash allowance inside any 1000 ms window.
  int _maxFlashesPerSecond;

  /// Minimum relative-luminance step that counts as a flash.
  double _deltaLThreshold;

  /// §12.6 — ON by default, and this is the one module where that is the
  /// correct direction.
  ///
  /// A photosensitivity guard whose compile-time default is `false` is a guard
  /// that is absent exactly when nothing else is working: a build that reads no
  /// remote config (§15.31) is precisely the build nobody is watching. The
  /// rest of the dark-launch rule still holds — `fl_enabled = 0` on every
  /// dsp_version_config row keeps it off wherever config DOES arrive, so this
  /// changes no field behaviour today; it only removes the case where the
  /// limiter is silently missing.
  bool _enabled = true;

  /// Fired once per rejected colour. Wired to the session logger so we can see
  /// whether the limiter still trips at all once the grid engine lands (it
  /// should not: a correct grid never asks for a swap inside 334 ms).
  void Function()? onBlocked;

  /// Rolling timestamps of admitted flashes, oldest first. Bounded by
  /// [_maxFlashesPerSecond] + 1, so no growth concern.
  final List<int> _flashesMs = <int>[];

  Color? _current;

  /// Relative luminance at the last COUNTED flash, not at the last frame.
  ///
  /// Measuring the step against the previous frame leaves a staircase: when a
  /// rise is refused the held colour stays put, but every subsequent frame that
  /// is individually under the threshold is admitted, and the level walks up to
  /// the peak anyway a few frames later. Measured at a 3.33 Hz pulse train:
  /// four drawn luminance swings inside one sliding second while the limiter
  /// believed it had admitted three.
  ///
  /// Same lesson as `brt_write_eps` in §18.1-a: a threshold is only a bound if
  /// it is measured against the last thing that COUNTED.
  double? _refL;

  int get maxFlashesPerSecond => _maxFlashesPerSecond;
  double get deltaLThreshold => _deltaLThreshold;
  bool get enabled => _enabled;

  /// Colour currently on screen as far as the limiter knows. Null before the
  /// first [admit].
  Color? get current => _current;

  /// The colour it is safe to paint at [nowMs].
  ///
  /// Returns [wanted] when the transition is within budget (and then remembers
  /// it), or the previously admitted colour when it is not.
  Color admit(Color wanted, int nowMs) {
    if (!_enabled) {
      _current = wanted;
      return wanted;
    }
    final prev = _current;
    final ref = _refL;
    if (prev == null || ref == null) {
      // First colour of the session. Nothing to measure a step against, so it
      // can never be blocked, and it is not charged either: it is the state the
      // screen starts in, not a transition out of one. What used to leak here
      // was not this call but the staircase below — see [_refL].
      _current = wanted;
      _refL = relativeLuminance(wanted);
      return wanted;
    }
    if (prev == wanted) return prev;

    final l = relativeLuminance(wanted);
    final d = (l - ref).abs();
    final darker = l < ref ? l : ref;
    if (d < _deltaLThreshold || darker >= 0.80) {
      // Below the general-flash threshold measured from the last counted
      // flash — a real transition, but not one the rule counts (Barça at
      // ΔL 0.008 must stay free to swap every beat) — or a step between two
      // already-bright colours, which WCAG does not count either.
      _current = wanted;
      return wanted;
    }
    // BOTH directions are charged. WCAG defines a flash as an opposing pair,
    // so charging only the rise would give 3 pairs per second — but the
    // shipped behaviour, its field evidence (4 Rush swaps in 879 ms) and every
    // test here are built on the stricter reading of 3 TRANSITIONS per second,
    // and a photosensitivity guard is not the place to loosen a bound because
    // a looser reading is defensible.
    _prune(nowMs);
    if (_flashesMs.length >= _maxFlashesPerSecond) {
      onBlocked?.call();
      return prev;
    }
    _flashesMs.add(nowMs);
    _current = wanted;
    _refL = l;
    return wanted;
  }

  /// True when [admit] would reject [wanted] at [nowMs]. Pure — no state
  /// change, so tests and telemetry can ask without perturbing the window.
  bool wouldBlock(Color wanted, int nowMs) {
    if (!_enabled) return false;
    final prev = _current;
    final ref = _refL;
    if (prev == null || ref == null || prev == wanted) return false;
    final l = relativeLuminance(wanted);
    final d = (l - ref).abs();
    final darker = l < ref ? l : ref;
    if (d < _deltaLThreshold || darker >= 0.80) return false;
    var live = 0;
    for (final t in _flashesMs) {
      if (nowMs - t < _windowMs) live++;
    }
    return live >= _maxFlashesPerSecond;
  }

  /// WCAG 2.x relative luminance of [c] in sRGB, 0.0 (black) – 1.0 (white).
  static double relativeLuminance(Color c) =>
      0.2126 * _linear(c.r) + 0.7152 * _linear(c.g) + 0.0722 * _linear(c.b);

  /// WCAG 2.3.1 "saturated red": R / (R + G + B) >= 0.8 on the raw sRGB
  /// channels. Flashing this is prohibited outright, at any rate.
  static bool isSaturatedRed(Color c) {
    final sum = c.r + c.g + c.b;
    if (sum <= 0.0) return false;
    return c.r / sum >= saturatedRedRatio;
  }

  /// Threshold used by [isSaturatedRed]. Not remote-configurable: remote may
  /// make this system more conservative, never less.
  static const double saturatedRedRatio = 0.8;

  static const int _windowMs = 1000;

  void reset() {
    _flashesMs.clear();
    _current = null;
    _refL = null;
  }

  /// Every remote key this module expects to find. Reported through
  /// `remote_cfg.miss` when the server does not deliver one — see
  /// `missingConfigKeys` in `dsp_params.dart` for why that matters.
  static const List<String> configKeys = <String>[
    'fl_enabled',
    'fl_max_per_s',
    'fl_delta_l',
  ];

  /// `fl_*` remote keys. Every value clamped; the enable flag is numeric
  /// (>= 0.5 is on) like every other module in this pipeline.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['fl_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    final maxPerS = (cfg['fl_max_per_s'] as num?)?.toInt();
    if (maxPerS != null) _maxFlashesPerSecond = maxPerS.clamp(1, 3);
    final dl = (cfg['fl_delta_l'] as num?)?.toDouble();
    if (dl != null) _deltaLThreshold = dl.clamp(0.02, 0.50);
  }

  void _prune(int nowMs) {
    _flashesMs.removeWhere((t) => nowMs - t >= _windowMs);
  }

  /// WCAG counts a general flash when the relative-luminance step is at least
  /// [_deltaLThreshold] **and** the darker of the two is below 0.80 — a step
  /// between two already-bright colours does not qualify.
  ///
  /// Kept for callers that want to ask about a pair directly; [admit] measures
  /// against [_refL] instead, for the staircase reason documented there.
  bool isFlashBetween(Color a, Color b) {
    final la = relativeLuminance(a);
    final lb = relativeLuminance(b);
    final darker = la < lb ? la : lb;
    if (darker >= 0.80) return false;
    return (la - lb).abs() >= _deltaLThreshold;
  }

  static double _linear(double channel01) {
    final c = channel01.clamp(0.0, 1.0);
    return c <= 0.03928
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }
}
