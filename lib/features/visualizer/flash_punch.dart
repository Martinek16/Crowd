import 'dart:math' as math;

import '../../audio/accent_selector.dart';

export '../../audio/accent_selector.dart' show AccentSelector;

/// Backwards-compatible alias for the shared dual-band [AccentSelector].
typedef FlashAccentSelector = AccentSelector;

/// One timestamped step in a precomputed torch punch envelope (issue-128).
///
/// The render ticker advances through the schedule and invokes the platform
/// torch API **only** when crossing into a new step (2 calls per ON/OFF punch;
/// a smooth fade on a >= 16-level torch sends one call per `fe_punch_tick_ms`
/// at most, and only when the level changes — issue-130).
class TorchStep {
  final int atMs;
  final double level;
  const TorchStep(this.atMs, this.level);

  @override
  bool operator ==(Object other) =>
      other is TorchStep && other.atMs == atMs && other.level == level;

  @override
  int get hashCode => Object.hash(atMs, level);

  @override
  String toString() => 'TorchStep(atMs: $atMs, level: $level)';
}

/// Musical section intensity for Flash fallback stride when no single beat
/// position stands out (e.g. four-on-the-floor house).
enum FlashSection { quiet, normal, drop }

/// Concert blinder / punch envelope with precomputed step schedule and
/// data-driven accent selection for the Flash effect (issue-128, dark
/// `fe_punch`).
///
/// Design (owner 2026-12-14):
/// - **Accent-first:** Flash fires on standout positions learned by
///   [FlashAccentSelector] (dual-band low/high over 4-beat bar). When no
///   position stands out (four-on-the-floor), falls back to section stride:
///   `quiet` = 4 (every bar), `normal` = 2 (every 2nd beat), `drop` = 1
///   (every beat ≤ 150 BPM for at most 2 bars, then half-time for 1 bar).
/// - **Tempo-scaled hold & fade (`gap_ms` = time to next flash):**
///   - `hold_ms = clamp(fe_hold_frac * gap_ms, fe_hold_min_ms, fe_hold_max_ms)`,
///     equal for every hit,
///   - `fade_ms = clamp(fe_fade_frac * gap_ms, fe_punch_fade_min_ms,
///     fe_punch_fade_max_ms)`.
/// - **Look (issue-130, owner 2026-12-14 "kot luč na koncertu"):** every hit
///   at full level 1.0, then smoothly to fully off. Smooth only on a torch
///   with >= 16 levels (iOS continuous, Android 13+ strength levels): a
///   perceptual `(1 - x)^2.2` fade. Fewer levels: clean ON for
///   `clamp(hold_ms + 0.3 * fade_ms, 150, 300)` then OFF — never stairs.
/// - **Hard floor:** ≥ **360 ms** between leading edges above everything.
/// - **NO PULSE:** grace `fe_punch_no_pulse_grace_ms` (1500 ms) without blind
///   keep-alive toggling, then clean OFF.
///
/// Pure Dart, injected timestamps, deterministic.
class FlashPunch {
  /// Hard floor between leading edges (ms). ITU-R BT.1702 (9 frames @ 25 fps).
  static const int kHardMinGapMs = 360;

  /// Consecutive stride-1 beats before stepping down to half-time (2 bars).
  static const int kMaxEveryBeatRun = 8;

  /// Beats spent in half-time recovery before allowing stride-1 again (1 bar).
  static const int kHalfTimeRecoveryBeats = 4;

  final FlashAccentSelector accent = FlashAccentSelector();

  bool _enabled = false;
  double _holdFrac = 0.10;
  int _holdMinMs = 60;
  int _holdMaxMs = 150;
  int _tickMs = 33;
  double _fadeFrac = 0.45;
  int _fadeMinMs = 250;
  int _fadeMaxMs = 900;
  int _minGapMs = kHardMinGapMs;
  int _noPulseGraceMs = 1500;
  // Reserved until hardware torch_sum p50/p95 is measured in the field
  // (issue-128 fallback: 0 = use screen leadMs).
  int _torchLeadMs = 0;

  List<TorchStep> _schedule = const [];
  int _appliedIdx = -1;
  int _attackMs = -1;
  double _currentLevel = 0.0;

  int _beatInBar = -1;
  int _beatCount = 0;
  int _burstBeats = 0;
  int _recoveryBeatsLeft = 0;
  int _lastBeatsToNext = 2;
  int _lastEffectiveMask = 0;

  bool get enabled => _enabled;
  double get holdFrac => _holdFrac;
  int get holdMinMs => _holdMinMs;
  int get holdMaxMs => _holdMaxMs;
  int get tickMs => _tickMs;
  double get fadeFrac => _fadeFrac;
  int get fadeMinMs => _fadeMinMs;
  int get fadeMaxMs => _fadeMaxMs;
  int get minGapMs => _minGapMs;
  int get noPulseGraceMs => _noPulseGraceMs;
  int get torchLeadMs => _torchLeadMs;

  double get currentLevel => _currentLevel;
  int get lastAttackMs => _attackMs;
  int get lastBeatsToNext => _lastBeatsToNext;
  int get accentMask => _lastEffectiveMask != 0 ? _lastEffectiveMask : accent.mask;
  List<TorchStep> get schedule => _schedule;
  bool get hasPendingSteps =>
      _schedule.isNotEmpty && _appliedIdx + 1 < _schedule.length;

  /// Keys: `fe_punch` (>= 0.5 on), `fe_accent_thresh` (1.05–2.50, default 1.30),
  /// `fe_hold_frac` (0.04–0.25, default 0.10), `fe_hold_min_ms` (30–120,
  /// default 60), `fe_hold_max_ms` (80–250, default 150),
  /// `fe_fade_frac` (0.15–0.85, default 0.45), `fe_punch_fade_min_ms` (100–600,
  /// default 250), `fe_punch_fade_max_ms` (400–2000, default 900),
  /// `fe_punch_gap_ms` (360–1000), `fe_punch_no_pulse_grace_ms` (0–3000),
  /// `fe_torch_lead_ms` (0–150), `fe_punch_tick_ms` (25–80, default 33).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['fe_punch'] as num?)?.toDouble();
    if (en != null && !en.isNaN) _enabled = en >= 0.5;
    accent.applyRemoteConfig(cfg);

    final hf = (cfg['fe_hold_frac'] as num?)?.toDouble();
    if (hf != null && hf.isFinite) _holdFrac = hf.clamp(0.04, 0.25);
    final hMin = (cfg['fe_hold_min_ms'] as num?)?.toDouble();
    if (hMin != null && hMin.isFinite) _holdMinMs = hMin.round().clamp(30, 120);
    final hMax = (cfg['fe_hold_max_ms'] as num?)?.toDouble();
    if (hMax != null && hMax.isFinite) _holdMaxMs = hMax.round().clamp(80, 250);
    final tick = (cfg['fe_punch_tick_ms'] as num?)?.toDouble();
    if (tick != null && tick.isFinite) _tickMs = tick.round().clamp(25, 80);

    final frac = (cfg['fe_fade_frac'] as num?)?.toDouble();
    if (frac != null && frac.isFinite) _fadeFrac = frac.clamp(0.15, 0.85);
    final fMin = (cfg['fe_punch_fade_min_ms'] as num?)?.toDouble();
    if (fMin != null && fMin.isFinite) {
      _fadeMinMs = fMin.round().clamp(100, 600);
    }
    final fMax = (cfg['fe_punch_fade_max_ms'] as num?)?.toDouble();
    if (fMax != null && fMax.isFinite) {
      _fadeMaxMs = fMax.round().clamp(400, 2000);
    }
    final gap = (cfg['fe_punch_gap_ms'] as num?)?.toDouble();
    if (gap != null && gap.isFinite) {
      _minGapMs = gap.round().clamp(kHardMinGapMs, 1000);
    }
    final grace = (cfg['fe_punch_no_pulse_grace_ms'] as num?)?.toDouble();
    if (grace != null && grace.isFinite) {
      _noPulseGraceMs = grace.round().clamp(0, 3000);
    }
    final lead = (cfg['fe_torch_lead_ms'] as num?)?.toDouble();
    if (lead != null && lead.isFinite) {
      _torchLeadMs = lead.round().clamp(0, 150);
    }
  }

  /// Section-based fallback stride when no accent position stands out.
  int fallbackStrideFor(double bpm, {FlashSection section = FlashSection.normal}) {
    switch (section) {
      case FlashSection.quiet:
        return 4;
      case FlashSection.normal:
        return 2;
      case FlashSection.drop:
        if (_recoveryBeatsLeft > 0) return 2;
        if (bpm > 0 && 60000.0 / bpm < _minGapMs + 40) return 2;
        return 1;
    }
  }

  /// Compute tempo-scaled hold duration (ms) from [gapMs]:
  /// `clamp(fe_hold_frac * gap, fe_hold_min_ms, fe_hold_max_ms)`, the same for
  /// every hit (issue-130 removed the accent/drop ×1.5 boost).
  int holdMsFor(double gapMs) {
    final maxH = math.max(_holdMinMs, _holdMaxMs);
    return (_holdFrac * gapMs).round().clamp(_holdMinMs, maxH);
  }

  /// Compute tempo-scaled fade duration (ms) from [gapMs].
  int fadeMsFor(double gapMs) {
    return (_fadeFrac * gapMs)
        .round()
        .clamp(_fadeMinMs, math.max(_fadeMinMs, _fadeMaxMs));
  }

  /// Compute non-dimmable ON pulse duration (ms):
  /// `clamp(hold_ms + 0.3 * fade_ms, 150, 300)`.
  int onOffMsFor(int holdMs, int fadeMs) =>
      (holdMs + (0.3 * fadeMs).round()).clamp(150, 300);

  /// Advance bar/beat counter, update [accent] profile (if energies supplied),
  /// and decide whether this beat should punch.
  ///
  /// Returns `(hit, isAccentHit, beatsToNext)` where `beatsToNext` is the
  /// expected beat gap until the next flash (used to compute `gap_ms`).
  ({bool hit, bool isAccent, int beatsToNext}) evaluateBeat({
    required double bpm,
    required bool downbeat,
    double lowEnergy = 0.0,
    double highEnergy = 0.0,
    bool hasBandData = false,
    FlashSection section = FlashSection.normal,
    int? externalAccentMask,
    int? beatIdx,
  }) {
    final int pos;
    if (beatIdx != null && beatIdx >= 0) {
      pos = beatIdx % 4;
      _beatInBar = pos;
    } else {
      if (downbeat) {
        _beatInBar = 0;
      } else if (_beatInBar >= 0) {
        _beatInBar = (_beatInBar + 1) % 4;
      }
      pos = _beatInBar >= 0 ? _beatInBar : (_beatCount % 4);
    }
    _beatCount++;

    if (hasBandData && externalAccentMask == null) {
      accent.onBeat(pos: pos, lowEnergy: lowEnergy, highEnergy: highEnergy);
    }

    final mask = (externalAccentMask ?? accent.mask) & 0x0F;
    _lastEffectiveMask = mask;
    if (mask != 0) {
      final hit = (mask & (1 << pos)) != 0;
      final beatsNext = AccentSelector.beatsToNextInMask(pos, mask) ?? 4;
      _lastBeatsToNext = beatsNext;
      _burstBeats = 0;
      _recoveryBeatsLeft = 0;
      return (hit: hit, isAccent: hit, beatsToNext: beatsNext);
    }

    // No standout position → fallback to section stride.
    final stride = fallbackStrideFor(bpm, section: section);
    final hit = pos % stride == 0;
    _lastBeatsToNext = stride;

    if (section == FlashSection.drop) {
      if (_recoveryBeatsLeft > 0) {
        _recoveryBeatsLeft--;
        if (_recoveryBeatsLeft == 0) _burstBeats = 0;
      } else if (stride == 1 && hit) {
        _burstBeats++;
        if (_burstBeats >= kMaxEveryBeatRun) {
          _recoveryBeatsLeft = kHalfTimeRecoveryBeats;
        }
      } else if (stride > 1) {
        _burstBeats = 0;
      }
    } else {
      _burstBeats = 0;
      _recoveryBeatsLeft = 0;
    }

    return (hit: hit, isAccent: false, beatsToNext: stride);
  }

  /// True when an attack at [nowMs] respects [_minGapMs] (≥ 360 ms).
  bool gapOk(int nowMs) =>
      _attackMs < 0 || nowMs < _attackMs || nowMs - _attackMs >= _minGapMs;

  /// Smallest number of torch levels that allows a smooth fade (issue-130).
  /// Below it the punch is a clean ON/OFF: a stepped fade is never produced.
  static const int kSmoothMinSteps = 16;

  /// Perceptual fade curve exponent: `level = (1 - x)^2.2` so the perceived
  /// brightness falls roughly linearly.
  static const double kFadeGamma = 2.2;

  /// True when [deviceSteps] can show a smooth fade.
  static bool canFadeSmoothly(int deviceSteps) => deviceSteps >= kSmoothMinSteps;

  /// Build the precomputed step schedule for one punch starting at [nowMs].
  /// Returns the immediate attack level (always 1.0, issue-130).
  ///
  /// - [deviceSteps] < 16: ON at 1.0 for `clamp(hold + 0.3·fade, 150, 300)` ms,
  ///   then OFF — two calls, no fade.
  /// - [deviceSteps] >= 16: 1.0 for `hold`, then a perceptual fade
  ///   `(1 - x)^2.2` sampled every `fe_punch_tick_ms`, quantised to the device
  ///   steps; a point is scheduled only when the quantised level changes, and
  ///   levels never rise. Ends with 0.0 at `hold + fade`.
  ///
  /// [energy], [downbeat], [drop] and [isAccent] no longer change the peak or
  /// the hold (owner 2026-12-14: every hit equally strong); they are kept for
  /// call-site compatibility.
  double attack(
    int nowMs, {
    required int deviceSteps,
    double bpm = 120.0,
    int? beatsToNext,
    double energy = 0.5,
    bool downbeat = false,
    bool drop = false,
    bool isAccent = false,
  }) {
    _attackMs = nowMs;
    _appliedIdx = 0;

    final beatMs = (bpm.isFinite && bpm > 0) ? 60000.0 / bpm : 500.0;
    final bNext = (beatsToNext ?? _lastBeatsToNext).clamp(1, 4);
    final gapMs = math.max(_minGapMs.toDouble(), beatMs * bNext);

    final hold = holdMsFor(gapMs);
    final fadeMs = fadeMsFor(gapMs);

    if (!canFadeSmoothly(deviceSteps)) {
      final onMs = onOffMsFor(hold, fadeMs);
      _schedule = <TorchStep>[
        TorchStep(nowMs, 1.0),
        TorchStep(nowMs + onMs, 0.0),
      ];
      _currentLevel = 1.0;
      return _currentLevel;
    }

    final steps = <TorchStep>[TorchStep(nowMs, 1.0)];
    final fadeStart = nowMs + hold;
    final offAt = fadeStart + fadeMs;
    var prev = 1.0;
    for (var t = _tickMs; t < fadeMs; t += _tickMs) {
      final x = t / fadeMs;
      final raw = math.pow(1.0 - x, kFadeGamma).toDouble();
      // Nearest device level; OFF as soon as the curve rounds to 0, so a
      // coarse torch never sits on its lowest level for a long tail.
      final q = (raw * deviceSteps).round() / deviceSteps;
      if (q >= prev) continue;
      if (q <= 0.0) break;
      steps.add(TorchStep(fadeStart + t, q));
      prev = q;
    }
    final lastAt = steps.last.atMs;
    final roundsToZeroAt = fadeStart + _offTickMs(fadeMs, deviceSteps);
    final endAt = roundsToZeroAt < offAt ? roundsToZeroAt : offAt;
    steps.add(TorchStep(endAt > lastAt ? endAt : lastAt + 1, 0.0));

    _schedule = steps;
    _currentLevel = 1.0;
    return _currentLevel;
  }

  /// First fade tick (ms after the hold) at which the curve rounds to level 0.
  int _offTickMs(int fadeMs, int deviceSteps) {
    for (var t = _tickMs; t < fadeMs; t += _tickMs) {
      final raw = math.pow(1.0 - t / fadeMs, kFadeGamma).toDouble();
      if ((raw * deviceSteps).round() <= 0) return t;
    }
    return fadeMs;
  }

  /// Advance the precomputed schedule to [nowMs].
  ///
  /// Returns the new torch level (`0.0..1.0`) **only** when a scheduled step
  /// boundary was crossed; returns `null` when no native torch call is needed.
  double? advance(int nowMs) {
    if (_schedule.isEmpty) return null;
    if (_attackMs >= 0 && nowMs < _attackMs) {
      // Clock stepped backward: hold current level, never jump dark.
      return null;
    }
    var idx = _appliedIdx;
    while (idx + 1 < _schedule.length && _schedule[idx + 1].atMs <= nowMs) {
      idx++;
    }
    if (idx <= _appliedIdx) return null;
    _appliedIdx = idx;
    _currentLevel = _schedule[idx].level;
    return _currentLevel;
  }

  /// Clear any active schedule and turn off. Returns true if the level was > 0
  /// (caller should send OFF to the torch).
  bool off() {
    final wasOn = _currentLevel > 0.0;
    _schedule = const [];
    _appliedIdx = -1;
    _currentLevel = 0.0;
    return wasOn;
  }

  void reset() {
    off();
    accent.reset();
    _attackMs = -1;
    _beatInBar = -1;
    _beatCount = 0;
    _burstBeats = 0;
    _recoveryBeatsLeft = 0;
    _lastBeatsToNext = 2;
    _lastEffectiveMask = 0;
  }
}
