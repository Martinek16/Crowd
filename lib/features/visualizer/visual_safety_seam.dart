import 'dart:math' as math;
import 'dart:ui' show Color;

import '../../common/crowd_color_math.dart';
import 'flash_limiter.dart';

/// Unified, locally un-bypassable WCAG 2.2 SC 2.3.1 / 2.3.2 safety seam (MS-08,
/// upgraded in issue-142 for WCAG 2.2 linear-RGB + CIE 1976 UCS red flashes).
///
/// Wraps [FlashLimiter] with a shared 1000 ms transition budget across all
/// screen effects (`Basic` swaps, `Pulse` background + center/drop blooms,
/// `Flow` ambient wash + drop surges), and a local hardware torch toggle floor
/// (>= 334 ms) for `Flash` (both solo beats and incoming group sync ticks).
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
          maxFlashesPerSecond:
              maxFlashesPerSecond.clamp(1, hardMaxFlashesPerSecond),
          deltaLThreshold: deltaLThreshold.clamp(0.02, hardMaxDeltaL),
        ),
        _minTorchGapMs = minTorchGapMs.clamp(hardMinTorchGapMs, 5000) {
    _screenLimiter.onBlocked = () => onBlocked?.call();
    _screenLimiter.onSafetyNotice = (msg) => onSafetyNotice?.call(msg);
  }

  /// Hard local WCAG ceiling for general and red flashes per sliding 1000 ms.
  static const int hardMaxFlashesPerSecond = 3;

  /// Hard local WCAG ceiling for relative-luminance contrast threshold.
  static const double hardMaxDeltaL = 0.10;

  /// Hard local minimum gap (ms) between hardware torch state toggles (<= 3 Hz).
  static const int hardMinTorchGapMs = 334;

  /// Strict commercial WCAG 2.2 opposite-cycle minimum gap (<= 2.8 Hz).
  static const int strictOppositeCycleGapMs = FlashLimiter.strictOppositeCycleGapMs;

  /// Default concert-paced torch toggle gap when remote config is absent.
  static const int defaultMinTorchGapMs = 700;

  static const int _windowMs = 1000;

  final FlashLimiter _screenLimiter;

  /// Shared timestamps (ms) of all qualifying luminance or WCAG 2.2 red-flash
  /// swings across screen fills, ambient wash reversals, and overlay blooms.
  final List<int> _sharedFlashesMs = <int>[];

  /// Soft glides ([chargeGlide]): they take a place in the same second, but
  /// set no gap, so a colour change on the same hit still passes.
  final List<int> _glideMs = <int>[];

  // ── Flow (ambient wash) direction-aware + red-flash state ─────────────────
  Color? _washCurrent;
  double? _washExtremeL;
  double? _washRefU;
  double? _washRefV;
  bool _washRefSatRed = false;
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

  /// With the master clock the strict gap holds between ALL kinds of flash
  /// (screen, wash, overlay, glow, brightness step), not only within one kind.
  bool _tooSoon(int nowMs) {
    final gap = _screenLimiter.strictGapMs;
    if (gap <= 0 || _sharedFlashesMs.isEmpty) return false;
    final since = nowMs - _sharedFlashesMs.last;
    return since >= 0 && since < gap;
  }

  bool _full(int nowMs) =>
      _sharedFlashesMs.length + _glideMs.length >= maxFlashesPerSecond ||
      _tooSoon(nowMs);

  /// A Pulse ring takes one of the places in the second, so that rings, colour
  /// changes and the hit rise stay under one limit together. No gap: rings
  /// keep their beat. Only with the master clock; without it callers count on
  /// another clock, and a booking there would never expire.
  bool chargeRing(int nowMs) {
    if (_screenLimiter.strictGapMs <= 0) return true;
    _prune(nowMs);
    if (_sharedFlashesMs.length + _glideMs.length >= maxFlashesPerSecond) {
      onBlocked?.call();
      return false;
    }
    _glideMs.add(nowMs);
    return true;
  }

  /// A brightness rise that glides there and back (the screen's sudden hit).
  /// Colour changes come first: it needs two free places, its own and one for
  /// the next change. Taking the last free one held every following change
  /// back (show 35552e63 at 51:34: colours painted up to 0.17 s late).
  bool chargeGlide(int nowMs) {
    _prune(nowMs);
    if (_sharedFlashesMs.length + _glideMs.length >= maxFlashesPerSecond - 1) {
      return false;
    }
    _glideMs.add(nowMs);
    return true;
  }

  /// One fast brightness step (issue-148) counts like a flash.
  bool chargeBrightnessStep(int nowMs) {
    _prune(nowMs);
    if (_tooSoon(nowMs) ||
        _sharedFlashesMs.length + _glideMs.length >= maxFlashesPerSecond ||
        !_screenLimiter.charge(nowMs)) {
      return false;
    }
    _sharedFlashesMs.add(nowMs);
    return true;
  }

  /// Careful mode: the screen budget tightens (see [FlashLimiter]) and the
  /// rear torch never fires (the caller also switches Flash off).
  bool get carefulMode => _screenLimiter.carefulMode;
  set carefulMode(bool on) => _screenLimiter.carefulMode = on;

  Color? get currentScreenColor => _screenLimiter.current;
  Color? get currentWashColor => _washCurrent;

  /// Screen fill seam for `Basic` (`SwapEffect.drawGate`) and `Pulse`
  /// background colour. Enforces shared `<= 3/s` sliding budget for both
  /// general luminance flashes and WCAG 2.2 saturated-red flashes, holding the
  /// previous colour on rejection.
  Color admitScreenColor(Color wanted, int nowMs) {
    if (_screenLimiter.current == null) {
      return _screenLimiter.admit(wanted, nowMs);
    }
    final isFlash = _screenLimiter.isQualifyingFlash(wanted);
    if (isFlash) {
      _prune(nowMs);
      if (_full(nowMs) && !_screenLimiter.wouldBlock(wanted, nowMs)) {
        onBlocked?.call();
        return _screenLimiter.current!;
      }
    }
    final out = _screenLimiter.admit(wanted, nowMs);
    if (isFlash && out == wanted) {
      _sharedFlashesMs.add(nowMs);
    }
    return out;
  }

  /// Ambient wash seam for `Flow` (`BarsEffect`).
  ///
  /// Smooth monotonic colour tides pass with zero visual stutter; opposing
  /// luminance reversals crossing `>= deltaLThreshold` (with darker `< 0.80`)
  /// OR iso-luminant WCAG 2.2 saturated-red chromaticity swings (`Δu'v' > 0.20`)
  /// share the sliding `<= 3/s` budget.
  Color admitAmbientWash(Color wanted, int nowMs) {
    final prev = _washCurrent;
    final extreme = _washExtremeL;
    if (prev == null || extreme == null) {
      final l = FlashLimiter.relativeLuminance(wanted);
      final uv = CrowdColorMath.toCie1976Uv(wanted);
      _washCurrent = wanted;
      _washExtremeL = l;
      _washRefU = uv.u;
      _washRefV = uv.v;
      _washRefSatRed = FlashLimiter.isSaturatedRed(wanted);
      _washDir = 0;
      return wanted;
    }
    if (prev == wanted) return prev;

    final l = FlashLimiter.relativeLuminance(wanted);
    final d = l - extreme;

    final wantedSatRed = FlashLimiter.isSaturatedRed(wanted);
    var isRedSwing = false;
    ({double u, double v})? wantedUv;
    if (_washRefSatRed || wantedSatRed) {
      wantedUv = CrowdColorMath.toCie1976Uv(wanted);
      isRedSwing =
          CrowdColorMath.deltaUvCoords(
            _washRefU!,
            _washRefV!,
            wantedUv.u,
            wantedUv.v,
          ) >
          FlashLimiter.redFlashDeltaUvThreshold;
    }

    if (isRedSwing) {
      _prune(nowMs);
      if (_full(nowMs)) {
        onBlocked?.call();
        return prev;
      }
      _sharedFlashesMs.add(nowMs);
      _washRefU = wantedUv!.u;
      _washRefV = wantedUv.v;
      _washRefSatRed = wantedSatRed;
      _washExtremeL = l;
      if (d != 0) _washDir = d > 0 ? 1 : -1;
      _washCurrent = wanted;
      return wanted;
    }

    if (_washDir == 0) {
      final darker = l < extreme ? l : extreme;
      if (d.abs() >= deltaLThreshold && darker < 0.80) {
        _prune(nowMs);
        if (_full(nowMs)) {
          onBlocked?.call();
          return prev;
        }
        _sharedFlashesMs.add(nowMs);
        _washDir = d >= 0 ? 1 : -1;
        _washExtremeL = l;
        _updateWashChromaRef(wanted, wantedSatRed, wantedUv);
      } else if (!_washRefSatRed && wantedSatRed) {
        _updateWashChromaRef(wanted, true, wantedUv);
      }
      _washCurrent = wanted;
      return wanted;
    }

    if ((_washDir > 0 && l >= extreme) || (_washDir < 0 && l <= extreme)) {
      if (!_washRefSatRed && wantedSatRed) {
        _updateWashChromaRef(wanted, true, wantedUv);
      }
      _washExtremeL = l;
      _washCurrent = wanted;
      return wanted;
    }

    final reversal = (extreme - l).abs();
    final darker = l < extreme ? l : extreme;
    if (reversal < deltaLThreshold || darker >= 0.80) {
      if (!_washRefSatRed && wantedSatRed) {
        _updateWashChromaRef(wanted, true, wantedUv);
      }
      _washCurrent = wanted;
      return wanted;
    }

    _prune(nowMs);
    if (_full(nowMs)) {
      onBlocked?.call();
      return prev;
    }
    _sharedFlashesMs.add(nowMs);
    _washDir = -_washDir;
    _washExtremeL = l;
    _updateWashChromaRef(wanted, wantedSatRed, wantedUv);
    _washCurrent = wanted;
    return wanted;
  }

  void _updateWashChromaRef(
    Color c,
    bool isSatRed,
    ({double u, double v})? precomputedUv,
  ) {
    final uv = precomputedUv ?? CrowdColorMath.toCie1976Uv(c);
    _washRefU = uv.u;
    _washRefV = uv.v;
    _washRefSatRed = isSatRed;
  }

  /// Opaque ring seam for `PulseEffectV2` (`_paintClean` / `_paintV2`,
  /// issue-145). Prevents large opaque high-contrast or saturated-red rings
  /// from bypassing the shared WCAG 2.2 flash budget.
  bool admitOpaqueRing({
    required Color bgColor,
    required Color ringColor,
    required double coverageFrac,
    required int nowMs,
  }) => admitOverlaySurge(
    baseColor: bgColor,
    peakColor: ringColor,
    coverageAlpha: coverageFrac.clamp(0.0, 1.0),
    nowMs: nowMs,
  );

  /// Overlay bloom / drop-surge seam for `Pulse` (`_impactFlash` center/drop
  /// bloom) and `Flow` (`_dropPunch` white surge).
  bool admitOverlaySurge({
    required Color baseColor,
    required Color peakColor,
    required double coverageAlpha,
    required int nowMs,
  }) {
    final alpha = coverageAlpha.clamp(0.0, 1.0);
    final effective = Color.lerp(baseColor, peakColor, alpha) ?? baseColor;
    if (!_screenLimiter.isFlashBetween(baseColor, effective)) {
      return true;
    }
    _prune(nowMs);
    final minGap = _screenLimiter.minOppositeCycleGapMs;
    if (_sharedFlashesMs.length + _glideMs.length >= maxFlashesPerSecond ||
        (minGap > 0 &&
            _sharedFlashesMs.isNotEmpty &&
            (nowMs - _sharedFlashesMs.last) < minGap)) {
      onBlocked?.call();
      return false;
    }
    _sharedFlashesMs.add(nowMs);
    return true;
  }

  /// Hardware torch toggle guard for `FlashEffect` (solo beats and client
  /// `syncTick` consumption). Guarantees a minimum local gap >= 334 ms.
  bool admitTorchToggle(int nowMs, {int? minGapMs}) {
    final effectiveGap = math.max(
      math.max(hardMinTorchGapMs, _screenLimiter.strictGapMs),
      minGapMs ?? _minTorchGapMs,
    );
    final last = _lastTorchToggleMs;
    if (last != null && (nowMs - last) < effectiveGap) {
      onBlocked?.call();
      return false;
    }
    _lastTorchToggleMs = nowMs;
    return true;
  }

  int _lastGlowMs = -100000;
  int get lastGlowMs => _lastGlowMs;

  /// Flow's glow on a beat: one lighter-and-back is a whole flash and counts
  /// as one. Above ~166 BPM this leaves every second beat. No limit of its own
  /// without the master clock, as before.
  bool admitBeatGlow(int nowMs) {
    if (_screenLimiter.strictGapMs > 0) {
      _prune(nowMs);
      if (_full(nowMs)) return false;
      _sharedFlashesMs.add(nowMs);
    }
    _lastGlowMs = nowMs;
    return true;
  }

  /// Record a safety turn-off so a subsequent turn-on still honours
  /// [hardMinTorchGapMs].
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
    _glideMs.clear();
    _washCurrent = null;
    _washExtremeL = null;
    _washRefU = null;
    _washRefV = null;
    _washRefSatRed = false;
    _washDir = 0;
    _lastTorchToggleMs = null;
    _lastGlowMs = -100000;
  }

  void _prune(int nowMs) {
    _glideMs.removeWhere((t) => nowMs - t >= _windowMs);
    // The flag arrived mid-show: flashes booked on the wall clock until then
    // lie ahead of this one and would never leave the list. They count as just
    // now, so the switch-over is never over budget.
    if (_screenLimiter.strictGapMs > 0) {
      for (var i = 0; i < _sharedFlashesMs.length; i++) {
        if (_sharedFlashesMs[i] > nowMs) _sharedFlashesMs[i] = nowMs;
      }
    }
    _sharedFlashesMs.removeWhere((t) => nowMs - t >= _windowMs);
  }
}
