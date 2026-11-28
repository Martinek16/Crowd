import 'dart:math' as math;
import 'dart:ui' show Color;

import 'flash_limiter.dart';

/// Unified, locally un-bypassable WCAG 2.3.1 / 2.3.2 safety seam (MS-08).
///
/// Wraps [FlashLimiter] with a shared 1000 ms transition budget across all
/// screen effects (`Basic` swaps, `Pulse` background + center/drop blooms,
/// `Flow` ambient wash + drop surges), runtime saturated-red clamping, and a
/// local hardware torch toggle floor (>= 334 ms) for `Flash` (both solo beats
/// and incoming group sync ticks).
///
/// Pure Dart, injected `nowMs` integers only — zero `DateTime.now()`, zero
/// Flutter widget dependencies. Never returns black on rejection (holds the
/// last admitted safe colour, preserving Never-Freeze).
class VisualSafetySeam {
  VisualSafetySeam({
    int maxFlashesPerSecond = hardMaxFlashesPerSecond,
    double deltaLThreshold = hardMaxDeltaL,
    int minTorchGapMs = defaultMinTorchGapMs,
  })  : _screenLimiter = FlashLimiter(
          maxFlashesPerSecond: maxFlashesPerSecond.clamp(1, hardMaxFlashesPerSecond),
          deltaLThreshold: deltaLThreshold.clamp(0.02, hardMaxDeltaL),
        ),
        _minTorchGapMs = minTorchGapMs.clamp(hardMinTorchGapMs, 5000) {
    _screenLimiter.onBlocked = () => onBlocked?.call();
    _screenLimiter.onSafetyNotice = (msg) => onSafetyNotice?.call(msg);
  }

  /// Hard local WCAG ceiling for general flashes per sliding 1000 ms window.
  static const int hardMaxFlashesPerSecond = 3;

  /// Hard local WCAG ceiling for relative-luminance contrast threshold.
  static const double hardMaxDeltaL = 0.10;

  /// Hard local minimum gap (ms) between hardware torch state toggles (<= 3 Hz).
  static const int hardMinTorchGapMs = 334;

  /// Default concert-paced torch toggle gap when remote config is absent.
  static const int defaultMinTorchGapMs = 700;

  static const int _windowMs = 1000;

  final FlashLimiter _screenLimiter;

  /// Shared timestamps (ms) of all qualifying luminance swings/surges across
  /// screen fills, ambient wash reversals, and high-coverage overlay blooms.
  final List<int> _sharedFlashesMs = <int>[];

  // ── Flow (ambient wash) direction-aware state ─────────────────────────────
  Color? _washCurrent;
  double? _washExtremeL;
  int _washDir = 0; // -1 = dimming, 0 = unset, +1 = brightening

  // ── Flash (rear torch) local floor state ──────────────────────────────────
  int _minTorchGapMs;
  int? _lastTorchToggleMs;

  void Function()? onBlocked;
  void Function(String message)? onSafetyNotice;

  bool get enabled => _screenLimiter.enabled;
  int get maxFlashesPerSecond => _screenLimiter.maxFlashesPerSecond;
  double get deltaLThreshold => _screenLimiter.deltaLThreshold;
  int get minTorchGapMs => _minTorchGapMs;
  FlashLimiter get limiter => _screenLimiter;

  Color? get currentScreenColor => _screenLimiter.current;
  Color? get currentWashColor => _washCurrent;

  /// Screen fill seam for `Basic` (`SwapEffect.drawGate`) and `Pulse`
  /// background colour. Enforces saturated-red clamp and shared `<= 3/s`
  /// sliding budget, holding the previous safe colour on rejection.
  Color admitScreenColor(Color wanted, int nowMs) {
    final safe = FlashLimiter.clampSafeRed(wanted);
    if (_screenLimiter.current == null) {
      return _screenLimiter.admit(safe, nowMs);
    }
    final isFlash = _screenLimiter.isQualifyingFlash(safe);
    if (isFlash) {
      _prune(nowMs);
      if (_sharedFlashesMs.length >= maxFlashesPerSecond &&
          !_screenLimiter.wouldBlock(safe, nowMs)) {
        // Shared budget already consumed by overlay surges even if raw
        // screen-only window had room.
        onBlocked?.call();
        return _screenLimiter.current!;
      }
    }
    final out = _screenLimiter.admit(safe, nowMs);
    if (isFlash && out == safe) {
      _sharedFlashesMs.add(nowMs);
    }
    return out;
  }

  /// Ambient wash seam for `Flow` (`BarsEffect`).
  ///
  /// Smooth monotonic colour tides pass with zero visual stutter; opposing
  /// luminance reversals crossing `>= deltaLThreshold` (with darker `< 0.80`)
  /// share the sliding `<= 3/s` budget, and staircase / rapid alternation
  /// attacks hold the previously admitted safe wash colour.
  Color admitAmbientWash(Color wanted, int nowMs) {
    final safe = FlashLimiter.clampSafeRed(wanted);
    final prev = _washCurrent;
    final extreme = _washExtremeL;
    if (prev == null || extreme == null) {
      final l = FlashLimiter.relativeLuminance(safe);
      _washCurrent = safe;
      _washExtremeL = l;
      _washDir = 0;
      return safe;
    }
    if (prev == safe) return prev;

    final l = FlashLimiter.relativeLuminance(safe);
    final d = l - extreme;
    if (_washDir == 0) {
      final darker = l < extreme ? l : extreme;
      if (d.abs() >= deltaLThreshold && darker < 0.80) {
        _prune(nowMs);
        if (_sharedFlashesMs.length >= maxFlashesPerSecond) {
          onBlocked?.call();
          return prev;
        }
        _sharedFlashesMs.add(nowMs);
        _washDir = d >= 0 ? 1 : -1;
        _washExtremeL = l;
      }
      _washCurrent = safe;
      return safe;
    }

    if ((_washDir > 0 && l >= extreme) || (_washDir < 0 && l <= extreme)) {
      // Continuing in the current monotonic direction: extend peak/trough
      // freely so slow fades never stutter.
      _washExtremeL = l;
      _washCurrent = safe;
      return safe;
    }

    // Moving opposite to current direction — measure cumulative reversal
    // against the extremum [_washExtremeL] (anti-staircase).
    final reversal = (extreme - l).abs();
    final darker = l < extreme ? l : extreme;
    if (reversal < deltaLThreshold || darker >= 0.80) {
      _washCurrent = safe;
      return safe;
    }

    _prune(nowMs);
    if (_sharedFlashesMs.length >= maxFlashesPerSecond) {
      onBlocked?.call();
      return prev;
    }
    _sharedFlashesMs.add(nowMs);
    _washDir = -_washDir;
    _washExtremeL = l;
    _washCurrent = safe;
    return safe;
  }

  /// Overlay bloom / drop-surge seam for `Pulse` (`_impactFlash` center/drop
  /// bloom) and `Flow` (`_dropPunch` white surge).
  ///
  /// Returns true when permitted (sub-threshold or within sliding budget),
  /// false when blocked so the effect holds/decays instead of flashing.
  bool admitOverlaySurge({
    required Color baseColor,
    required Color peakColor,
    required double coverageAlpha,
    required int nowMs,
  }) {
    final safeBase = FlashLimiter.clampSafeRed(baseColor);
    final safePeak = FlashLimiter.clampSafeRed(peakColor);
    final alpha = coverageAlpha.clamp(0.0, 1.0);
    final effective = Color.lerp(safeBase, safePeak, alpha) ?? safeBase;
    if (!_screenLimiter.isFlashBetween(safeBase, effective)) {
      return true;
    }
    _prune(nowMs);
    if (_sharedFlashesMs.length >= maxFlashesPerSecond) {
      onBlocked?.call();
      return false;
    }
    _sharedFlashesMs.add(nowMs);
    return true;
  }

  /// Hardware torch toggle guard for `FlashEffect` (solo beats and client
  /// `syncTick` consumption). Guarantees a minimum local gap >= 334 ms and
  /// rejects rapid bursts or backward clock jumps.
  bool admitTorchToggle(int nowMs, {int? minGapMs}) {
    final effectiveGap = math.max(hardMinTorchGapMs, minGapMs ?? _minTorchGapMs);
    final last = _lastTorchToggleMs;
    if (last != null && (nowMs - last) < effectiveGap) {
      onBlocked?.call();
      return false;
    }
    _lastTorchToggleMs = nowMs;
    return true;
  }

  /// Record a safety turn-off (e.g. silence watchdog turning torch OFF) so a
  /// subsequent turn-on still honours [hardMinTorchGapMs].
  void recordTorchToggle(int nowMs) {
    _lastTorchToggleMs = nowMs;
  }

  /// Parse `fl_*` and `fe_min_toggle_gap_ms` remote config keys while
  /// rejecting disable attempts and clamping above WCAG ceilings.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _screenLimiter.applyRemoteConfig(cfg);
    final gapMs = (cfg['fe_min_toggle_gap_ms'] as num?)?.toInt();
    if (gapMs != null) {
      if (gapMs < hardMinTorchGapMs) {
        onSafetyNotice?.call(
          'Remote fe_min_toggle_gap_ms=$gapMs clamped to ${hardMinTorchGapMs}ms',
        );
      }
      _minTorchGapMs = gapMs.clamp(hardMinTorchGapMs, 5000);
    }
  }

  void reset() {
    _screenLimiter.reset();
    _sharedFlashesMs.clear();
    _washCurrent = null;
    _washExtremeL = null;
    _washDir = 0;
    _lastTorchToggleMs = null;
  }

  void _prune(int nowMs) {
    _sharedFlashesMs.removeWhere((t) => nowMs - t >= _windowMs);
  }
}
