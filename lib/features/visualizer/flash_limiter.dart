import 'dart:ui' show Color;

import '../../common/crowd_color_math.dart';

/// Last step of the render chain: a sliding-window cap on how often the full
/// screen may make a general luminance flash OR a WCAG 2.2 saturated-red flash
/// (WCAG 2.2 SC 2.3.1 / ITU-R BT.1702-3 / ISO 9241-391: max 3 flashes in any
/// one second, >= 334 ms between leading edges).
///
/// **General flash:** relative luminance step `ΔY >= 0.10` with darker state
/// `< 0.80`.
/// **WCAG 2.2 saturated-red flash (issue-142):** at least one endpoint has
/// linear-RGB red share `R_lin / (R_lin + G_lin + B_lin) >= 0.80` AND CIE 1976
/// UCS chromaticity distance `Δu'v' > 0.20` — charged to the same `<= 3/s`
/// sliding budget even when `ΔY < 0.10`.
///
/// **On a block the previous colour is HELD, never black.** Preserves the
/// Never-Freeze mandate. Locally un-bypassable: remote config may tighten
/// bounds (`fl_max_per_s` 1..3, `fl_delta_l` 0.02..0.10), never relax them or
/// turn the guard off. Deterministic and device-free — all time is injected.
class FlashLimiter {
  FlashLimiter({
    int maxFlashesPerSecond = 3,
    double deltaLThreshold = 0.10,
    int minOppositeCycleGapMs = 0,
  })  : _maxFlashesPerSecond = maxFlashesPerSecond.clamp(1, 3),
        _deltaLThreshold = deltaLThreshold.clamp(0.02, 0.10),
        _minOppositeCycleGapMs = minOppositeCycleGapMs.clamp(0, 1000);

  /// WCAG 2.3.1 general-flash allowance inside any 1000 ms window.
  int _maxFlashesPerSecond;

  /// Minimum relative-luminance step that counts as a general flash.
  double _deltaLThreshold;

  /// Optional strict minimum gap (ms) between opposite flash cycles (360 ms =
  /// <= 2.78 Hz <= 2.8 Hz commercial WCAG safety margin, issue-145).
  int _minOppositeCycleGapMs;

  /// Commercial WCAG half-time stride threshold (above 168 BPM -> 2.8 Hz).
  static const double halfTimeBpmThreshold = 168.0;

  /// Strict opposite-cycle minimum gap in ms (<= 2.8 opposite cycles/s).
  static const int strictOppositeCycleGapMs = 360;

  static bool requiresHalfTimeStride(double bpm) =>
      bpm.isFinite && bpm > halfTimeBpmThreshold;

  /// Fired once per rejected colour.
  void Function()? onBlocked;

  /// Optional diagnostic callback when remote config attempts to disable or
  /// loosen local WCAG safety ceilings.
  void Function(String message)? onSafetyNotice;

  /// Rolling timestamps of admitted flashes, oldest first.
  final List<int> _flashesMs = <int>[];

  Color? _current;

  /// Relative luminance at the last COUNTED flash (or seed), not the last
  /// frame — defeats staircase attacks.
  double? _refL;

  /// CIE 1976 UCS `(u', v')` and linear saturated-red flag at the last COUNTED
  /// flash (or seed) — defeats chromaticity staircase attacks on red flashes.
  double? _refU;
  double? _refV;
  bool _refSatRed = false;

  /// Careful mode (the epilepsy switch): a calmer floor on top of whatever the
  /// local or remote limits are. It only ever tightens: at most
  /// [carefulMaxFlashesPerSecond] flashes a second, at least
  /// [carefulMinCycleGapMs] between them, and smaller luminance steps already
  /// count as flashes. 2/s sits under the 3/s ceiling of WCAG 2.2 SC 2.3.1 /
  /// ITU-R BT.1702; this margin is Crowd's own choice, not a standard.
  static const int carefulMaxFlashesPerSecond = 2;
  static const int carefulMinCycleGapMs = 500;
  static const double carefulDeltaL = 0.05;

  bool carefulMode = false;

  /// With the master clock (`smc_enabled`, issue-175) at least
  /// [strictOppositeCycleGapMs] lie between two flashes, whatever
  /// `fl_min_cycle_gap_ms` says; the config can only ask for more.
  bool _strictGap = false;
  int get _baseGapMs =>
      _strictGap && _minOppositeCycleGapMs < strictOppositeCycleGapMs
      ? strictOppositeCycleGapMs
      : _minOppositeCycleGapMs;

  int get maxFlashesPerSecond => carefulMode
      ? (_maxFlashesPerSecond < carefulMaxFlashesPerSecond
            ? _maxFlashesPerSecond
            : carefulMaxFlashesPerSecond)
      : _maxFlashesPerSecond;
  /// The threshold without careful mode on top.
  double get configuredDeltaL => _deltaLThreshold;

  double get deltaLThreshold => carefulMode
      ? (_deltaLThreshold < carefulDeltaL ? _deltaLThreshold : carefulDeltaL)
      : _deltaLThreshold;
  int get minOppositeCycleGapMs => carefulMode
      ? (_baseGapMs > carefulMinCycleGapMs ? _baseGapMs : carefulMinCycleGapMs)
      : _baseGapMs;

  /// The same gap for lights outside this limiter (torch, Flow's glow); 0
  /// while the master clock is off.
  int get strictGapMs => _strictGap ? minOppositeCycleGapMs : 0;

  /// Always armed locally; remote config cannot disable photosensitivity
  /// protection.
  bool get enabled => true;

  /// Colour currently on screen as far as the limiter knows. Null before the
  /// first [admit].
  Color? get current => _current;

  /// Relative luminance at the last counted flash (or seed).
  double? get refLuminance => _refL;

  /// The colour it is safe to paint at [nowMs].
  ///
  /// Calibrated colours (including Crimson Voltage `#DC142C`) are preserved
  /// un-mutated when within budget; any transition exceeding `<= 3/s` (whether
  /// general luminance OR WCAG 2.2 saturated red) holds the previous colour.
  Color admit(Color wanted, int nowMs) {
    final prev = _current;
    final ref = _refL;
    if (prev == null || ref == null) {
      _current = wanted;
      _refL = relativeLuminance(wanted);
      _refSatRed = isSaturatedRed(wanted);
      final uv = CrowdColorMath.toCie1976Uv(wanted);
      _refU = uv.u;
      _refV = uv.v;
      return wanted;
    }
    if (prev == wanted) return prev;

    final l = relativeLuminance(wanted);
    final d = (l - ref).abs();
    final darker = l < ref ? l : ref;
    final isGeneralFlash = d >= deltaLThreshold && darker < 0.80;

    final wantedSatRed = isSaturatedRed(wanted);
    var isRedFlash = false;
    ({double u, double v})? wantedUv;
    if (_refSatRed || wantedSatRed) {
      wantedUv = CrowdColorMath.toCie1976Uv(wanted);
      final refU = _refU!;
      final refV = _refV!;
      isRedFlash =
          CrowdColorMath.deltaUvCoords(refU, refV, wantedUv.u, wantedUv.v) >
          redFlashDeltaUvThreshold;
    }

    if (!isGeneralFlash && !isRedFlash) {
      // Latch saturated-red reference state if an uncounted frame enters
      // saturated red while !_refSatRed — defeats the A (non-red) -> B (close
      // sat-red) -> C (iso-luminant cyan) <-> B red-flash bypass.
      if (!_refSatRed && wantedSatRed) {
        _refSatRed = true;
        final uv = wantedUv ?? CrowdColorMath.toCie1976Uv(wanted);
        _refU = uv.u;
        _refV = uv.v;
      }
      _current = wanted;
      return wanted;
    }

    _prune(nowMs);
    if (_flashesMs.length >= maxFlashesPerSecond ||
        (minOppositeCycleGapMs > 0 &&
            _flashesMs.isNotEmpty &&
            (nowMs - _flashesMs.last) < minOppositeCycleGapMs)) {
      onBlocked?.call();
      return prev;
    }
    _flashesMs.add(nowMs);
    _current = wanted;
    _refL = l;
    _refSatRed = wantedSatRed;
    final uv = wantedUv ?? CrowdColorMath.toCie1976Uv(wanted);
    _refU = uv.u;
    _refV = uv.v;
    return wanted;
  }

  /// True when [wanted] counts as a general flash OR WCAG 2.2 saturated-red
  /// flash against the last counted reference state (ignoring current window
  /// budget).
  bool isQualifyingFlash(Color wanted) {
    final prev = _current;
    final ref = _refL;
    if (prev == null || ref == null || prev == wanted) return false;
    final l = relativeLuminance(wanted);
    final d = (l - ref).abs();
    final darker = l < ref ? l : ref;
    if (d >= deltaLThreshold && darker < 0.80) return true;

    final wantedSatRed = isSaturatedRed(wanted);
    if (_refSatRed || wantedSatRed) {
      final uv = CrowdColorMath.toCie1976Uv(wanted);
      return CrowdColorMath.deltaUvCoords(_refU!, _refV!, uv.u, uv.v) >
          redFlashDeltaUvThreshold;
    }
    return false;
  }

  /// True when [admit] would reject [wanted] at [nowMs]. Pure — no state
  /// change.
  bool wouldBlock(Color wanted, int nowMs) {
    if (!isQualifyingFlash(wanted)) return false;
    var live = 0;
    for (final t in _flashesMs) {
      if (nowMs - t < _windowMs) live++;
    }
    if (live >= maxFlashesPerSecond) return true;
    if (minOppositeCycleGapMs > 0 &&
        _flashesMs.isNotEmpty &&
        (nowMs - _flashesMs.last) < minOppositeCycleGapMs) {
      return true;
    }
    return false;
  }

  /// Books one fast brightness step (issue-148) into the same window as the
  /// colour flashes; false = no room, do not make the step. Only tightens.
  bool charge(int nowMs) {
    _prune(nowMs);
    if (_flashesMs.length >= maxFlashesPerSecond ||
        (minOppositeCycleGapMs > 0 &&
            _flashesMs.isNotEmpty &&
            (nowMs - _flashesMs.last) < minOppositeCycleGapMs)) {
      return false;
    }
    _flashesMs.add(nowMs);
    return true;
  }

  /// WCAG 2.x relative luminance of [c] in sRGB, 0.0 (black) – 1.0 (white).
  static double relativeLuminance(Color c) =>
      CrowdColorMath.relativeLuminance(c);

  /// WCAG 2.2 / ISO 9241-391 "saturated red":
  /// `R_lin / (R_lin + G_lin + B_lin) >= 0.80` in linear RGB.
  static bool isSaturatedRed(Color c) => CrowdColorMath.isLinearSaturatedRed(c);

  /// WCAG 2.2 saturated-red flash transition check: at least one endpoint is
  /// linear saturated red AND CIE 1976 UCS `Δu'v' > 0.20`.
  static bool isRedFlashBetween(Color a, Color b) =>
      CrowdColorMath.isWcag22RedFlash(a, b);

  /// Optional helper that lifts linear G and B equally until linear red ratio
  /// drops below [safeRedTargetRatio]. Not applied automatically in [admit]
  /// (WCAG 2.2 permits saturated red when rate-limited to `<= 3/s`).
  static Color clampSafeRed(Color c) {
    final rLin = CrowdColorMath.srgbToLinear(c.r);
    final gLin = CrowdColorMath.srgbToLinear(c.g);
    final bLin = CrowdColorMath.srgbToLinear(c.b);
    final sum = rLin + gLin + bLin;
    if (sum <= 1e-12 || rLin / sum < saturatedRedRatio) return c;
    final targetOtherSum =
        rLin * ((1.0 - safeRedTargetRatio) / safeRedTargetRatio);
    final needed = targetOtherSum - (gLin + bLin);
    if (needed <= 0.0) return c;
    final half = needed * 0.5;
    final gOut = CrowdColorMath.linearToSrgb((gLin + half).clamp(0.0, 1.0));
    final bOut = CrowdColorMath.linearToSrgb((bLin + half).clamp(0.0, 1.0));
    return c.withValues(green: gOut, blue: bOut);
  }

  /// Threshold used by [isSaturatedRed] (linear RGB). Not remote-configurable.
  static const double saturatedRedRatio = CrowdColorMath.saturatedRedRatio;

  /// WCAG 2.2 CIE 1976 UCS chromaticity threshold for red-flash transitions.
  static const double redFlashDeltaUvThreshold =
      CrowdColorMath.redFlashDeltaUvThreshold;

  /// Safe linear-red clamp target for [clampSafeRed].
  static const double safeRedTargetRatio = 0.77;

  static const int _windowMs = 1000;

  void reset() {
    _flashesMs.clear();
    _current = null;
    _refL = null;
    _refU = null;
    _refV = null;
    _refSatRed = false;
  }

  /// Every remote key this module expects to find.
  static const List<String> configKeys = <String>[
    'fl_enabled',
    'fl_max_per_s',
    'fl_delta_l',
  ];

  /// `fl_*` remote keys. Remote config may tighten bounds (`1..3` flashes/s,
  /// `0.02..0.10` delta L), never loosen them or disable the guard.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['fl_enabled'] as num?)?.toDouble();
    if (en != null && en < 0.5) {
      onSafetyNotice?.call(
        'Remote fl_enabled=$en ignored — local WCAG photosensitivity guard is always armed',
      );
    }
    final maxPerS = (cfg['fl_max_per_s'] as num?)?.toInt();
    if (maxPerS != null) {
      if (maxPerS > 3) {
        onSafetyNotice?.call('Remote fl_max_per_s=$maxPerS clamped to 3');
      }
      _maxFlashesPerSecond = maxPerS.clamp(1, 3);
    }
    final dl = (cfg['fl_delta_l'] as num?)?.toDouble();
    if (dl != null) {
      if (dl > 0.10) {
        onSafetyNotice?.call('Remote fl_delta_l=$dl clamped to 0.10');
      }
      _deltaLThreshold = dl.clamp(0.02, 0.10);
    }
    final master = (cfg['smc_enabled'] as num?)?.toDouble();
    if (master != null) _strictGap = master >= 0.5;
    final minCycleGap = (cfg['fl_min_cycle_gap_ms'] as num?)?.toInt();
    if (minCycleGap != null) {
      _minOppositeCycleGapMs = minCycleGap.clamp(0, 1000);
    }
  }

  void _prune(int nowMs) {
    _flashesMs.removeWhere((t) => nowMs - t >= _windowMs);
  }

  /// True when a direct transition between [a] and [b] qualifies as either a
  /// WCAG 2.x general flash OR a WCAG 2.2 saturated-red flash.
  bool isFlashBetween(Color a, Color b) {
    final la = relativeLuminance(a);
    final lb = relativeLuminance(b);
    final darker = la < lb ? la : lb;
    if (darker < 0.80 && (la - lb).abs() >= deltaLThreshold) return true;
    return isRedFlashBetween(a, b);
  }
}
