import 'dart:math' as math;

import '../../audio/show_state.dart';
import '../../audio/unified_musical_state.dart';
import '../../common/crowd_color_math.dart';
import '../../core/device/device_checker.dart';
import '../../core/dsp_params.dart';

/// Thermal guard tiers mapped from native `ThermalState`.
///
/// - L0/L1: Full OS brightness (1.0), rear LED enabled.
/// - L2 (`serious`): OS brightness capped to 0.82, rear LED disabled (screen
///   fallback for `Flash`).
/// - L3 (`critical`): OS brightness capped to 0.60, painted APL capped <= 0.35,
///   rear LED disabled.
enum ThermalGuardLevel {
  l0Nominal,
  l1Fair,
  l2Serious,
  l3Critical;

  static ThermalGuardLevel fromThermalState(ThermalState s) => switch (s) {
    ThermalState.nominal => ThermalGuardLevel.l0Nominal,
    ThermalState.fair => ThermalGuardLevel.l1Fair,
    ThermalState.serious => ThermalGuardLevel.l2Serious,
    ThermalState.critical => ThermalGuardLevel.l3Critical,
  };

  double get osBrightnessCap => switch (this) {
    ThermalGuardLevel.l0Nominal => 1.0,
    ThermalGuardLevel.l1Fair => 0.95,
    ThermalGuardLevel.l2Serious => 0.82,
    ThermalGuardLevel.l3Critical => 0.60,
  };

  /// The rear torch keeps flashing on a warm phone and stops only at the
  /// critical level (owner 2026-12-22). The screen stays black either way.
  bool get allowRearTorch => this != ThermalGuardLevel.l3Critical;

  /// Average Picture Level (paint gain) ceiling at L3 critical thermal state.
  double get maxPaintGain =>
      this == ThermalGuardLevel.l3Critical ? 0.35 : 1.0;
}

/// Unified OLED PWM-safe brightness envelope (issue-145).
///
/// Runs at render frame rate (60/120 FPS) from [UnifiedMusicalState], applying
/// all musical brightness modulation in the paint/shader pass via Stevens'
/// Power Law (`V_sRGB = B_env^1.364`, `B_env in [0.14, 1.00]`) while keeping
/// OS hardware brightness locked high (subject only to [ThermalGuardLevel]).
///
/// Guardrails:
/// 1. When active (`ube_enabled = 1`), completely bypasses legacy
///    `MusicalConductor.brightnessEnv` and legacy 4000 ms decay — zero double
///    smoothing.
/// 2. `ThermalGuardLevel.maxPaintGain` caps the gain at L3.
class UnifiedBrightnessEnvelope {
  bool _enabled = false;
  double _bEnv = 0.55;
  double _smoothEnergy = 0.45;
  bool _energySeeded = false;
  double _lastNowMs = -1.0;

  static const double minBrightness = 0.14;
  static const double maxBrightness = 1.00;
  static const double stevensExponent = 1.364;

  bool get enabled => _enabled;
  double get brightness => _bEnv;

  /// The multiplier for stored (sRGB) colour values, `V = B_env^1.364`. The
  /// painter's `dimGain` is linear light: `CrowdColorMath.srgbToLinear` first.
  double get srgbGain => stevensGain(_bEnv);

  static double stevensGain(double bEnv) =>
      math.pow(bEnv.clamp(minBrightness, maxBrightness), stevensExponent)
          .toDouble()
          .clamp(0.0, 1.0);

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'ube_enabled') ?? _enabled;
  }

  void reset({double initialBrightness = 0.55}) {
    _bEnv = initialBrightness.clamp(minBrightness, maxBrightness);
    _smoothEnergy = 0.45;
    _energySeeded = false;
    _lastNowMs = -1.0;
    _breathMs = 0;
    _punchLeftS = 0;
    _punchWas = false;
  }

  /// True while the brightness envelope is still gliding toward its target
  /// (keeps the render ticker smooth during silence/outro fade-outs).
  bool isSettlingFor(UnifiedMusicalState state) {
    final p = profileFor(state, smoothedEnergy: _energySeeded ? _smoothEnergy : state.energy);
    return (p.target - _bEnv).abs() > 0.004;
  }

  /// Compute the continuous, cliff-free target brightness, organic time
  /// constants, and per-second slew-rate caps for a given [UnifiedMusicalState].
  ///
  /// Design (field feedback v180): brightness must breathe smoothly with the
  /// music — gradual rise on buildups, slow glide down on outro/silence,
  /// controlled inhale on pre-drop breath, and a clean punch to peak only on
  /// confirmed drops.
  static ({
    double target,
    double tauUpSec,
    double tauDownSec,
    double maxSlewUpPerSec,
    double maxSlewDownPerSec,
  }) profileFor(UnifiedMusicalState s, {double? smoothedEnergy}) {
    final e = (smoothedEnergy ?? s.energy).clamp(0.0, 1.0);
    final r = s.pulseConfidence.clamp(0.0, 1.0);
    final t = math.max(s.tension, s.tensionMemory).clamp(0.0, 1.0);
    final tMem = s.tensionMemory.clamp(0.0, 1.0);
    final phraseLift = (s.phraseProgress * s.phraseConfidence).clamp(0.0, 1.0);
    final tBeat = s.beatPeriodSec.clamp(0.30, 1.20);

    // Continuous cliff-free musical base across introCalm / groove / buildup:
    // stays off the 0% and 100% rails so headroom is preserved for drops.
    final continuousBase = (0.24 + 0.44 * e + 0.12 * r).clamp(0.20, 0.80);

    return switch (s.section) {
      UnifiedSection.silence => (
        target: 0.16,
        tauUpSec: 1.80,
        tauDownSec: 3.60,
        maxSlewUpPerSec: 0.14,
        maxSlewDownPerSec: 0.11,
      ),
      UnifiedSection.introCalm => (
        target: continuousBase,
        tauUpSec: (3.2 * tBeat).clamp(1.30, 2.40),
        tauDownSec: (6.0 * tBeat).clamp(2.60, 4.20),
        maxSlewUpPerSec: 0.15,
        maxSlewDownPerSec: 0.11,
      ),
      UnifiedSection.groove => (
        target: continuousBase,
        tauUpSec: (2.4 * tBeat).clamp(1.00, 1.80),
        tauDownSec: (5.0 * tBeat).clamp(2.20, 3.60),
        maxSlewUpPerSec: 0.18,
        maxSlewDownPerSec: 0.13,
      ),
      UnifiedSection.buildup => (
        // Progressive, continuous lift as tension & phrase progress build.
        target: (continuousBase + 0.14 * t + 0.06 * phraseLift).clamp(0.26, 0.90),
        tauUpSec: (1.8 * tBeat).clamp(0.80, 1.40),
        tauDownSec: (4.5 * tBeat).clamp(2.00, 3.20),
        maxSlewUpPerSec: 0.24,
        maxSlewDownPerSec: 0.12,
      ),
      UnifiedSection.preDropBreath => (
        // Controlled, short inhale ("vdih") to maximize drop impact.
        target: (0.34 * (1.0 - 0.32 * tMem)).clamp(0.22, 0.34),
        tauUpSec: 0.60,
        tauDownSec: 0.75,
        maxSlewUpPerSec: 0.25,
        maxSlewDownPerSec: 0.42,
      ),
      UnifiedSection.drop => (
        // Clean, strong lift to peak on a confirmed drop.
        target: (0.90 +
                0.10 * e +
                0.08 * math.exp(-s.timeSinceDropSec / (6.0 * tBeat)))
            .clamp(0.24, 1.0),
        tauUpSec: 0.16,
        tauDownSec: (3.8 * tBeat).clamp(1.80, 3.00),
        maxSlewUpPerSec: 1.15,
        maxSlewDownPerSec: 0.16,
      ),
      UnifiedSection.outro => (
        // Slow, smooth descent as music calms down.
        target: (0.18 + 0.36 * e).clamp(0.18, 0.64),
        tauUpSec: 1.80,
        tauDownSec: (7.5 * tBeat).clamp(3.20, 5.00),
        maxSlewUpPerSec: 0.12,
        maxSlewDownPerSec: 0.10,
      ),
    };
  }

  /// Advance the brightness envelope by `dtSec` (at 60/120 FPS) and return the
  /// Stevens-mapped sRGB paint gain (`[0, 1]`).
  double step({
    required UnifiedMusicalState state,
    required double dtSec,
    ThermalGuardLevel thermal = ThermalGuardLevel.l0Nominal,
  }) {
    final dt = dtSec.isFinite ? dtSec.clamp(0.0, 0.25) : 0.01667;

    // Smooth raw musical energy so brightness tracks the phrase loudness arc
    // rather than pumping on individual notes.
    final rawE = state.energy.clamp(0.0, 1.0);
    if (!_energySeeded) {
      _smoothEnergy = rawE;
      _energySeeded = true;
    } else {
      final eTau = rawE >= _smoothEnergy ? 0.65 : 1.40;
      final eAlpha = 1.0 - math.exp(-dt / eTau);
      _smoothEnergy += eAlpha * (rawE - _smoothEnergy);
    }

    final p = profileFor(state, smoothedEnergy: _smoothEnergy);
    final rising = p.target >= _bEnv;
    final tau = rising ? p.tauUpSec : p.tauDownSec;
    final alpha = tau <= 1e-6 ? 1.0 : 1.0 - math.exp(-dt / tau);
    final rawDelta = alpha * (p.target - _bEnv);
    final maxStep = (rising ? p.maxSlewUpPerSec : p.maxSlewDownPerSec) * dt;
    final clampedDelta = rawDelta.clamp(-maxStep, maxStep);
    _bEnv = (_bEnv + clampedDelta).clamp(minBrightness, maxBrightness);

    return math.min(stevensGain(_bEnv), thermal.maxPaintGain);
  }

  /// The value that paints [share] of the panel's light, 0..1: the inverse of
  /// [stevensGain] with the display's own curve.
  static double forLight(double share) => math.pow(
          CrowdColorMath.linearToSrgb(share.clamp(0.0, 1.0)), 1 / stevensExponent)
      .toDouble()
      .clamp(minBrightness, maxBrightness);

  /// The brightness of each step of the shared state (issue-177): a few fixed
  /// levels far apart, reached in one glide and then left alone.
  /// Levels far apart (owner 2026-12-24): quiet, usual and loud are about 8,
  /// 25 and 55 % of the panel's light, so the short peak (100 %) still stands
  /// out. Never near black: "music over" also fires in very quiet playing.
  static const Map<ShowLight, double> levels = {
    ShowLight.rest: 0.43,
    ShowLight.breath: 0.43,
    ShowLight.open: 0.50,
    ShowLight.calm: 0.43,
    ShowLight.usual: 0.63,
    ShowLight.full: 0.82,
    ShowLight.peak: 1.00,
  };

  static const double _breathDepth = 0.18;

  /// Per second: up, down. The rise to a drop is the fastest, and still slower
  /// than the 0.08 in 100 ms that reads as a jump (SPEC R3).
  static const double _dropPerS = 0.72;
  static const double _upPerS = 0.22;
  static const double _downPerS = 0.12;
  static const double _breathPerS = 0.30;
  double _breathMs = 0;

  /// A sudden hit ([ShowState.punch]) takes the light to the top for this
  /// long, at the drop's rate; from there it glides down as always.
  static const double _punchHoldS = 0.5;
  double _punchLeftS = 0;
  bool _punchWas = false;

  /// Takes the hit's place in the flash budget; false = no rise.
  bool Function()? admitPunch;

  /// True while a glide or a breath is under way. [light] as in [stepShow].
  bool isMovingFor(ShowState show, {double? light}) =>
      light != null
          ? (forLight(light) - _bEnv).abs() > 0.004
          : show.punch ||
              _punchLeftS > 0 ||
              _breathes(show) ||
              (levels[show.light]! - _bEnv).abs() > 0.004;

  /// Without a beat the light breathes on the level it is on, but not on one so
  /// low that the breath would end in the dark.
  static bool _breathes(ShowState show) =>
      show.light == ShowLight.open ||
      (show.noPulse && show.light != ShowLight.breath);

  /// As [step], led by the shared state: with it on there is one director, and
  /// [UnifiedMusicalState] (its sections changed 17 times a minute on the
  /// bench) does not move the light.
  ///
  /// [light] replaces the steps with a share of the panel's light: a host with
  /// guests shows what they show (they follow one panel number), reached at the
  /// same rates, so a guest joining or leaving is a glide and not a jump.
  double stepShow({
    required ShowState show,
    required double dtSec,
    ThermalGuardLevel thermal = ThermalGuardLevel.l0Nominal,
    double? light,
    bool punches = true,
  }) {
    final dt = dtSec.isFinite ? dtSec.clamp(0.0, 0.25) : 0.01667;
    // A late frame (4 fps while idle, a resumed app) moves no further than a
    // tenth of a second would: more reads as a jump (SPEC R3).
    final slew = math.min(dt, 0.1);
    var target = light != null ? forLight(light) : levels[show.light]!;
    if (light == null && _breathes(show)) {
      _breathMs += dt * 1000;
      target = math.max(target, levels[ShowLight.open]!) -
          _breathDepth *
          (0.5 -
              0.5 *
                  math.cos(
                      2 * math.pi * _breathMs / ShowStateEngine.breathPeriodMs));
    } else {
      _breathMs = 0;
    }
    // Not on guests' panel number, and not while the beat or the music is gone.
    // Started once per hit: a frozen state (audio stopped) cannot hold it.
    final hit = show.punch && !_punchWas;
    _punchWas = show.punch;
    var first = false;
    if (!punches ||
        light != null ||
        show.noPulse ||
        show.light.index < ShowLight.calm.index) {
      _punchLeftS = 0;
    } else if (hit && (admitPunch?.call() ?? true)) {
      _punchLeftS = _punchHoldS;
      first = true;
    }
    final punching = _punchLeftS > 0;
    if (punching) {
      _punchLeftS -= slew;
      target = maxBrightness;
    }
    final up = show.showsDrop || punching ? _dropPerS : _upPerS;
    final down = show.light == ShowLight.breath ? _breathPerS : _downPerS;
    // The first frame of a hit may come late (idle at 4 fps): one ordinary
    // frame's worth, or the next frames add up to a jump.
    final rise = first ? math.min(slew, 1 / 60) : slew;
    _bEnv = (_bEnv + (target - _bEnv).clamp(-down * slew, up * rise))
        .clamp(minBrightness, maxBrightness);
    return math.min(stevensGain(_bEnv), thermal.maxPaintGain);
  }

  /// Convenience step using monotonic millisecond timestamps.
  double stepAt({
    required UnifiedMusicalState state,
    required double nowMs,
    ThermalGuardLevel thermal = ThermalGuardLevel.l0Nominal,
  }) {
    if (!nowMs.isFinite) return math.min(srgbGain, thermal.maxPaintGain);
    final dtSec = (_lastNowMs < 0.0 || nowMs < _lastNowMs)
        ? 0.01667
        : ((nowMs - _lastNowMs) / 1000.0).clamp(0.0, 0.25);
    _lastNowMs = nowMs;
    return step(
      state: state,
      dtSec: dtSec,
      thermal: thermal,
    );
  }
}
