import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../../common/models.dart';
import '../../common/constants.dart';
import '../../audio/audio_features.dart';
import '../../audio/audio_analyzer.dart';
import '../../audio/signal_memory.dart';
import 'visual_state_machine.dart';

// Shared exponential approximation helper (avoids import of dart:math exp everywhere)
double _expDecay(double k, double dt) => exp(-k * dt);

/// Central beat trigger selector — single place that decides when an effect fires.
///
/// Three confidence tiers ensure effects are always on-beat:
///
/// **High confidence (>0.52)**: Only time-based phase crossings trigger.
///   Pre/post-beat instruments are completely ignored. Visual is precisely on-beat.
///
/// **Medium confidence (0.28–0.52)**: Phase crossings OR pulses that are within
///   the beat-alignment window ([AnalyzedAudio.isOnBeatPulse]).
///   Works well during warmup or when music has less prominent beats.
///
/// **Low confidence (<0.28)**: All trigger sources used to find the groove.
///   [isKick] only active here — ghost kicks don't pollute high-confidence mode.
///
/// [isFallbackPulse] always passes in all tiers (synthetic pulse during silence).
bool _beatTrigger(AnalyzedAudio a, {bool beatEdge = false, bool isKick = false}) {
  // a.isBeat is already a one-shot phase crossing (fires once per beat cycle).
  final edge = beatEdge || a.isBeat;
  // Flywheel locked during warmup (bpmConf 0.28–0.52) → use high-confidence
  // filtering immediately, without waiting for native confidence to climb.
  final highConf = a.bpmConfidence > 0.52 ||
      (a.beatClockState == BeatConfidence.locked && a.bpmConfidence > 0.28);
  if (highConf) {
    return edge || a.isFallbackPulse;
  } else if (a.bpmConfidence > 0.28) {
    return edge || a.isOnBeatPulse || a.isFallbackPulse;
  } else {
    return a.isPulse || edge || a.isFallbackPulse || isKick;
  }
}

abstract class VisualizerEffect {
  /// Legacy: called with raw audio features.
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings);

  /// New: called with enriched analyzed audio (BPM, beat phase, auto-gain).
  /// Default implementation delegates to onAudio for backwards compatibility.
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    onAudio(a.raw, nowMs, settings);
  }

  /// [deltaTimeMs] is the elapsed time since the previous paint call in
  /// milliseconds, as measured by the render ticker. Effects must use this
  /// value for smoothing to remain frame-rate independent.
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs);
  void reset();

  /// Release resources (e.g. sensor subscriptions). No-op by default.
  void dispose() {}
}

// ──────────────────────────────────────────────────────────────
// SWAP — Instant color snap on beat: exactly color A or color B, never a mix.
// ──────────────────────────────────────────────────────────────────────────────

class SwapEffect extends VisualizerEffect {
  bool _showingA = true;
  double _smoothSubBass = 0.0;     // short-term EMA (~0.3 s @ 30 Hz) for kick detection
  double _recentSubBassAvg = 0.0;  // medium-term EMA (~1 s @ 30 Hz) for relative kick significance
  final _fillPaint = Paint();

  /// One rising edge per beat cycle — avoids counting the same PLL beat across
  /// many consecutive feature frames as multiple swaps.
  bool _beatHeld = false;

  /// BPM-aware dynamic minimum gap between color swaps.
  /// Set in onAnalyzedAudio to 78% of the beat interval so only one swap
  /// per beat is physically possible (replaces the old static 220ms floor).
  /// Floor is 350ms (≈ 2.86 Hz) to stay below the WCAG 2.3.1 3 Hz limit.
  int _dynamicMinGap = 350;

  /// Last color swap timestamp for gap enforcement.
  int _lastColorSwapMs = 0;

  /// Tracked for dynamic min gap and trigger-mode selection.
  double _bpm = 0.0;
  double _bpmConfidence = 0.0;

  final VisualStateMachine _vsm =
      VisualStateMachine(minHoldMs: 150, decayK: 5.5);

  /// Tracks BPM stability over the last ~2 seconds.
  /// When [SignalMemory.isInSteadyState] is true, only the PLL beat edge
  /// triggers color swaps — heuristic pulses are suppressed so that stable
  /// music produces consistent, beat-locked color alternation.
  final SignalMemory _signalMemory = SignalMemory();

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    final onsetT = AppConstants.onsetForSensitivity(0.5);
    final envT = AppConstants.envForSensitivity(0.5);
    final trigger = f.onset >= onsetT || f.env >= envT;
    final peakIntensity = f.env.clamp(0.2, 1.0) * 0.55;
    final gapOk = nowMs - _lastColorSwapMs >= _dynamicMinGap;
    if (trigger && gapOk && _vsm.trigger(peakIntensity)) {
      _lastColorSwapMs = nowMs;
      _showingA = !_showingA;
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) return;

    _bpm = a.bpm;
    _bpmConfidence = a.bpmConfidence;

    // Sub-bass kick detector — only active at low confidence as fallback.
    // At high confidence, kick IS the beat and isBeat handles it cleanly.
    _smoothSubBass = _smoothSubBass * 0.90 + a.raw.bands[0] * 0.10;
    final isKick = a.raw.bands[0] > _smoothSubBass * 1.8 && a.raw.bands[0] > 0.10;

    // Medium-term EMA: slower window than _smoothSubBass so it captures
    // the contextual sub-bass level over the last ~1 s (at 30 Hz).
    _recentSubBassAvg = _recentSubBassAvg * 0.97 + a.raw.bands[0] * 0.03;

    // Beat as one shot per 0→1 edge so the same beat does not toggle twice.
    final beatEdge = a.isBeat && !_beatHeld;
    _beatHeld = a.isBeat;

    // BPM-aware minimum gap: 78% of beat interval → at most one swap per beat.
    // Floor is 350ms (≈ 2.86 Hz) when BPM is known, 600ms when searching.
    //
    // The higher searching floor (600ms ≈ 1.67 Hz) prevents cluster storms
    // in noisy environments where multiple transients (kick, snare, hi-hat)
    // arrive within one beat period and each independently satisfies the
    // low-confidence trigger condition. Without the higher floor, the gap of
    // 350ms allows up to 2.85 Hz firing — visible as rapid random flickering.
    // 600ms keeps the visual rate at ≤ 1.67 Hz while the system finds the beat.
    //
    // Flywheel not-searching → use BPM even during native confidence warmup.
    final useBpmForGap = (_bpm > 0 && _bpmConfidence > 0.28) ||
        (_bpm > 0 && a.beatClockState != BeatConfidence.searching);
    final beatIntervalMs = useBpmForGap ? (60000.0 / _bpm) : 450.0;
    // Floor adapts to BeatClock confidence: tighter when BPM is known,
    // conservative when searching to suppress noisy-environment flickering.
    final gapFloorMs = a.beatClockState == BeatConfidence.searching ? 600.0 : 350.0;
    // Contextual kick boost: shorten cooldown up to 20 % for kicks that are
    // significantly louder than the recent average (e.g. the first kick after
    // a quiet buildup). WCAG 2.3.1 floor is preserved by the clamp.
    final subBassBoost = _subBassRelativeBoost(a);
    _dynamicMinGap = (beatIntervalMs * 0.78 * (1.0 - subBassBoost * 0.20))
        .clamp(gapFloorMs, 900.0)
        .toInt();

    // BPM-aware VSM hold: ensures VSM also blocks re-triggers within the beat.
    _vsm.updateBpmHold(_bpm, _bpmConfidence);

    final peakIntensity = a.isFallbackPulse
        ? a.energyLevel.clamp(0.2, 0.5)
        : (a.pulseConfidence > 0 ? a.pulseConfidence : a.energyLevel)
            .clamp(0.4, 1.0);

    // ── Signal stability gate ─────────────────────────────────────────────────
    // Track BPM consistency over the last ~2 seconds. When the tempo has been
    // stable and confident (steady state), suppress the heuristic pulse path
    // entirely — only the PLL beat edge triggers swaps. This eliminates the
    // random-looking color changes that occur when heuristic pulses (snare,
    // hi-hat anticipations) fire at different phases than the real beat edge.
    _signalMemory.update(a.bpm, a.bpmConfidence);
    final inSteadyState = _signalMemory.isInSteadyState;

    final elapsedMs = nowMs - _lastColorSwapMs;

    // Beat path uses the same gap as pulse path — both paths are equally
    // throttled. Native refractory (280ms+) already ensures beat events
    // are spaced correctly, so the 200ms shortcut is no longer needed.
    final wantsBeatSwap = beatEdge && elapsedMs >= _dynamicMinGap;

    // Heuristic pulse path: suppressed in steady state so only the PLL beat
    // edge triggers. isFallbackPulse (silence / no real pulse for >1s) still
    // passes through so the effect stays alive during musical breakdowns.
    final wantsPulseSwap = (!inSteadyState
            ? _swapPulseTrigger(a, isKick: isKick)
            : a.isFallbackPulse)
        && elapsedMs >= _dynamicMinGap;

    if ((wantsBeatSwap || wantsPulseSwap) && _vsm.trigger(peakIntensity)) {
      _lastColorSwapMs = nowMs;
      _showingA = !_showingA;
    }
  }

  /// How much louder this sub-bass hit is vs. the recent medium-term average.
  /// Returns 0.0 (no boost) – 1.0 (3 × above average).
  double _subBassRelativeBoost(AnalyzedAudio a) {
    if (_recentSubBassAvg < 0.01) return 0.0;
    return ((a.raw.bands[0] / _recentSubBassAvg) - 1.0).clamp(0.0, 2.0) / 2.0;
  }

  /// Heuristic pulse triggers for when the PLL beat edge is absent.
  ///
  /// At high confidence (> 0.52): PLL beats handle everything; only
  ///   isFallbackPulse (silence) passes through here.
  ///
  /// At medium confidence (0.28–0.52): restrict to pulses within ±60ms of
  ///   the predicted beat (beatPhase < 0.12 or > 0.88 at the current BPM).
  ///   The ±130ms window of [isOnBeatPulse] is intentionally NOT used here
  ///   because pre/post-beat instruments (snare anticipations, claps) within
  ///   that wider window cause early swaps that then block the real beat.
  ///
  /// At low confidence (< 0.28): all pulse sources, including kick detector.
  bool _swapPulseTrigger(AnalyzedAudio a, {bool isKick = false}) {
    // When the flywheel is locked AND BPM is at least partially known, treat
    // as high confidence. This tightens filtering during the warmup window
    // (native bpmConfidence 0.28–0.52) without changing fully-locked behavior.
    final flywheelLocked = a.beatClockState == BeatConfidence.locked;
    final highConf = a.bpmConfidence > 0.52 ||
        (flywheelLocked && a.bpmConfidence > 0.28);

    if (highConf) {
      // PLL + flywheel locked — only fallback pulse (silence) passes through.
      return a.isFallbackPulse;
    }
    if (a.bpmConfidence > 0.28) {
      // Tight ±60ms window: beatPhase < 12% (just after beat) or > 88% (just
      // before next beat). Equivalent to ±60ms at 120 BPM, ±80ms at 90 BPM.
      final nearBeat = a.beatPhase < 0.12 || a.beatPhase > 0.88;
      return (a.isPulse && nearBeat) || a.isFallbackPulse;
    }
    // Low confidence: pulse sources active, but require meaningful pulse
    // confidence to avoid false triggers from hi-hat transients and crowd
    // noise. The 0.60 threshold accepts pulses that are clearly stronger
    // than the ambient floor while still allowing beat-finding behavior.
    // isKick bypasses the confidence check — a prominent sub-bass hit is
    // an unambiguous event even when the BPM grid is not yet established.
    return (a.isPulse && a.pulseConfidence >= 0.60) || a.isFallbackPulse || isKick;
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    // Advance VSM (manages hold → idle transition for anti-spam timing).
    _vsm.advance(deltaTimeMs);

    // Pure solid fill — exactly the selected color, no blending or glow overlay.
    // A radial gradient of the opposite color was previously drawn here on beat
    // but created intermediate tints (e.g. red + 50% blue = purple).
    // The effect is a clean binary swap: only color A or color B, never a mix.
    _fillPaint.color = _showingA ? a : b;
    c.drawRect(Offset.zero & s, _fillPaint);
  }

  @override
  void reset() {
    _showingA = true;
    _smoothSubBass = 0.0;
    _recentSubBassAvg = 0.0;
    _beatHeld = false;
    _lastColorSwapMs = 0;
    _dynamicMinGap = 350;
    _bpm = 0.0;
    _bpmConfidence = 0.0;
    _vsm.reset();
    _signalMemory.reset();
  }
}

// ──────────────────────────────────────────────────────────────
// PULSE — Sonar-style concentric circles that expand out then
//         contract back in on each beat. Ring count scales with
//         BPM: faster music = more rings visible at once.
// ──────────────────────────────────────────────────────────────

class _PulseWave {
  final int startMs;
  final double intensity; // 0.3–1.0
  _PulseWave(this.startMs, this.intensity);
}

class PulseEffectV2 extends VisualizerEffect {
  final List<_PulseWave> _waves = [];
  int _maxWaves = 5; // dynamic — scales with BPM (90BPM→3, 160BPM→6)
  int _lifetimeMs = 800; // ~1.6× beat at 120 BPM → 2 rings visible at once
  double _impactFlash = 0.0; // brief center circle on beat
  double _centroid = 0.5;    // smoothed spectral centroid (bass=thick rings, treble=thin)
  final _bgPaint = Paint();
  final _glowPaint = Paint()..style = PaintingStyle.stroke;
  final _ringPaint = Paint()..style = PaintingStyle.stroke;
  final _flashPaint = Paint();

  final VisualStateMachine _vsm =
      VisualStateMachine(minHoldMs: 220, decayK: 5.5);

  void _spawnWave(int nowMs, double intensity) {
    if (_waves.length >= _maxWaves) _waves.removeAt(0);
    _waves.add(_PulseWave(nowMs, intensity));
    _impactFlash = intensity;
  }

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    final hasTrigger = f.onset >= AppConstants.onsetForSensitivity(0.5) ||
        f.env >= AppConstants.envForSensitivity(0.5);
    if (hasTrigger && _vsm.trigger(f.env.clamp(0.3, 1.0))) {
      _spawnWave(nowMs, _vsm.intensity);
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) return;

    // Smooth centroid — bass (low) = thick rings, treble (high) = thin rings
    _centroid += (a.spectralCentroid - _centroid) * 0.12;

    // Dynamic ring count and lifetime scale with BPM, capped by device quality level.
    // qualityLevel: 0=safe(max 3), 1=balanced(max 5), 2=high(max 8)
    if (a.bpm > 0 && a.bpmConfidence > 0.2) {
      final maxByQuality = settings.qualityLevel == 0 ? 3
                         : settings.qualityLevel == 1 ? 5
                         : 8;
      _maxWaves = (a.bpm / 28).round().clamp(3, maxByQuality);
      _lifetimeMs = ((60000 / a.bpm) * 1.6).round().clamp(600, 1100);
    }

    final intensity = (a.normalizedEnv * 0.55 + a.normalizedRms * 0.45).clamp(0.3, 1.0);
    final peakIntensity = a.isFallbackPulse
        ? (intensity * 0.6).clamp(0.2, 0.7)
        : (a.pulseConfidence > 0 ? a.pulseConfidence : intensity).clamp(0.3, 1.0);

    // BPM-aware hold prevents multiple waves spawning from the same beat.
    _vsm.updateBpmHold(a.bpm, a.bpmConfidence);

    // Beat-priority trigger: at high confidence only confirmed beats spawn waves.
    // This prevents a kick + snare + hi-hat from spawning 3 waves per beat.
    if (_beatTrigger(a) && _vsm.trigger(peakIntensity)) {
      _spawnWave(nowMs, _vsm.intensity);
    }
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
    _vsm.advance(deltaTimeMs); // advance hold → idle for anti-spam timing
    _impactFlash *= _expDecay(14.0, dt); // ~50ms half-life

    // Background: solid color A
    _bgPaint.color = a;
    c.drawRect(Offset.zero & s, _bgPaint);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final center = Offset(s.width * 0.5, s.height * 0.5);

    // Brief filled center circle at beat impact
    if (_impactFlash > 0.01) {
      final fr = s.shortestSide * 0.08 * _impactFlash;
      _flashPaint.color = b.withValues(alpha: _impactFlash * 0.85);
      c.drawCircle(center, fr, _flashPaint);
    }

    _waves.removeWhere((wave) {
      final progress = ((nowMs - wave.startMs) / _lifetimeMs).clamp(0.0, 1.0);
      if (progress >= 1.0) return true;

      // Ease-out: burst fast from center, decelerate toward edge
      final eased = sin(progress * pi / 2.0);

      // Max radius scales with intensity — loud beat fills the screen
      final maxR = s.longestSide * (0.28 + wave.intensity * 0.52);
      final r = eased * maxR;
      if (r < 1.0) return false;

      final fade = 1.0 - progress;
      final alpha = (fade * wave.intensity).clamp(0.0, 1.0);
      if (alpha < 0.01) return false;

      // Stroke width: thick at spawn, tapers as it expands.
      // Low centroid (bass) = thicker rings; high centroid (treble) = thinner.
      final centroidScale = 1.0 - _centroid * 0.4;
      final stroke = (8.0 + wave.intensity * 24.0) * fade.clamp(0.15, 1.0) * centroidScale;

      // Glow halo — skipped on safe quality (qualityLevel 0) to reduce draw calls
      if (settings.qualityLevel > 0) {
        _glowPaint
          ..color = b.withValues(alpha: alpha * 0.28)
          ..strokeWidth = stroke * 2.5;
        c.drawCircle(center, r, _glowPaint);
      }

      // Core ring
      _ringPaint
        ..color = b.withValues(alpha: alpha)
        ..strokeWidth = stroke;
      c.drawCircle(center, r, _ringPaint);

      return false;
    });
  }

  @override
  void reset() {
    _waves.clear();
    _maxWaves = 5;
    _lifetimeMs = 800;
    _impactFlash = 0.0;
    _centroid = 0.5;
    _vsm.reset();
  }
}

// ──────────────────────────────────────────────────────────────
// FLOW — Three colored light orbs drifting in organic Lissajous
//        paths. Color cycles slowly via phase (not hard beat swap).
//        Phone tilt (accelerometer) drifts all blob positions.
// ──────────────────────────────────────────────────────────────

class BarsEffect extends VisualizerEffect {
  // Single phase drives all blob paths — different irrational frequency
  // ratios per axis and per blob ensure paths never repeat (quasi-periodic).
  double _phase = 0.0;

  // Smoothed audio energy
  double _energy = 0.0;

  // Beat state — VSM-triggered, then decays at its own rate in paint()
  double _beatPulse = 0.0;

  // Spectral / energy profile
  double _centroid = 0.5;    // drives blob drift speed (treble = faster)
  double _energyScale = 1.0; // calm=0.75, moderate=1.0, intense=1.25

  // Continuous phase drive — smooth "breathing" with the detected tempo
  // between discrete beat pops. Tracked from AnalyzedAudio.phaseIntensity.
  double _phaseIntensity = 0.0;
  double _bpmConfidence = 0.0;

  // Slow organic color cycle (replaces hard beat color swap)
  // Advances continuously: silent ~20s/cycle, loud ~5s/cycle
  double _colorPhase = 0.0;

  // Accelerometer tilt state (lazy exponential smoothing)
  double _tiltX = 0.0; // phone left/right lean
  double _tiltZ = 0.0; // phone forward/back tilt
  StreamSubscription<AccelerometerEvent>? _sensorSub;

  final VisualStateMachine _vsm =
      VisualStateMachine(minHoldMs: 180, decayK: 5.5);

  final _bgPaint = Paint();
  final _blobPaint = Paint();
  final _beatFlashPaint = Paint();

  BarsEffect() {
    try {
      _sensorSub = accelerometerEventStream().listen((event) {
        // Heavy smoothing (α=0.04) for a lazy, floating drift feel
        _tiltX += (event.x - _tiltX) * 0.04;
        _tiltZ += (event.z - _tiltZ) * 0.04;
      });
    } catch (_) {
      // Sensors unavailable (emulator, desktop, or permission denied)
    }
  }

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    _energy += (f.env - _energy) * 0.15;
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) {
      _energy += (0.0 - _energy) * 0.06;
      return;
    }
    _energy += (a.normalizedEnv * 0.6 + a.normalizedRms * 0.4 - _energy) * 0.18;

    // Spectral centroid — blob drift speed tracks audio brightness
    _centroid += (a.spectralCentroid - _centroid) * 0.12;

    // Energy profile — scale blob size and pulse intensity to venue loudness
    _energyScale = switch (a.energyProfile) {
      EnergyProfile.calm     => 0.75,
      EnergyProfile.moderate => 1.00,
      EnergyProfile.intense  => 1.25,
    };

    _phaseIntensity = a.phaseIntensity;
    _bpmConfidence = a.bpmConfidence;

    final peakIntensity = a.isFallbackPulse
        ? a.energyLevel.clamp(0.2, 0.5)
        : a.energyLevel.clamp(0.3, 1.0);

    // BPM-aware hold + beat-priority trigger.
    _vsm.updateBpmHold(a.bpm, a.bpmConfidence);
    if (_beatTrigger(a) && _vsm.trigger(peakIntensity)) {
      _beatPulse = _vsm.intensity;
    }
  }

  @override
  void paint(Canvas c, Size s, Color colorA, Color colorB,
      VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);

    // Phase advances — barely moves when silent, sweeps faster at loud peaks.
    _phase += dt * (0.18 + _energy * 0.55) * (0.8 + _centroid * 0.5);

    // Advance VSM (manages hold → idle for anti-spam timing).
    _vsm.advance(deltaTimeMs);
    // Beat pulse decays at its own rate (~140ms half-life)
    _beatPulse *= _expDecay(5.0, dt);

    // Color phase: slow organic cycle (silent ~20s, loud ~5s per cycle)
    _colorPhase = (_colorPhase + dt * (0.05 + _energy * 0.15)) % 1.0;
    final colorBlend = (sin(_colorPhase * 2 * pi) + 1) / 2; // smooth 0→1→0

    final cx = s.width / 2;
    final cy = s.height / 2;

    // Current primary / secondary colors (smooth phase-driven cycle)
    final colA = Color.lerp(colorA, colorB, colorBlend)!;
    final colB = Color.lerp(colorB, colorA, colorBlend)!;

    // Very dark background — tinted slightly by the blended palette
    final tint = Color.lerp(colA, colB, 0.5)!;
    _bgPaint.color = Color.lerp(Colors.black, tint, 0.08 + _energy * 0.06)!;
    c.drawRect(Offset.zero & s, _bgPaint);

    // Blob radius scales with energy AND energy profile
    final baseR = s.longestSide * (0.52 + _energy * 0.24) * _energyScale;

    // Tilt drift: phone lean shifts all blobs as a group
    final driftX = (_tiltX / 9.8) * s.width  * 0.15;
    final driftY = (_tiltZ / 9.8) * s.height * 0.10;

    // ── Blob A — primary color, wide slow arc ─────────────────
    final aPos = Offset(
      cx + sin(_phase * 0.73) * s.width  * 0.36 + driftX,
      cy + cos(_phase * 0.51) * s.height * 0.40 + driftY,
    );
    _blob(c, s, aPos, baseR,        colA, 0.70 + _energy * 0.22);

    // ── Blob B — secondary color, offset by 2π/3 in phase ────
    final bPos = Offset(
      cx + sin(_phase * 0.67 + 2.09) * s.width  * 0.38 + driftX,
      cy + cos(_phase * 0.89 + 1.15) * s.height * 0.36 + driftY,
    );
    _blob(c, s, bPos, baseR * 0.90, colB, 0.65 + _energy * 0.24);

    // ── Blob C — mix color, smaller, adds depth in overlap ───
    final mPos = Offset(
      cx + sin(_phase * 1.13 + 4.19) * s.width  * 0.26 + driftX,
      cy + cos(_phase * 0.61 + 2.80) * s.height * 0.30 + driftY,
    );
    _blob(c, s, mPos, baseR * 0.55,
        Color.lerp(colA, colB, 0.5)!, 0.50 + _energy * 0.28);

    // ── Beat visualization — discrete pop + continuous phase breathing ─
    // phaseIntensity provides a smooth sin²(phase·π) pulse that peaks on
    // every beat even between discrete triggers — blobs "breathe" with the tempo.
    // The discrete _beatPulse overlays a stronger flash when the beat fires.
    final continuousPhase = _phaseIntensity * _bpmConfidence * 0.30;
    final beatVisualization =
        _beatPulse > continuousPhase ? _beatPulse : continuousPhase;
    if (beatVisualization > 0.015) {
      _beatFlashPaint.shader = ui.Gradient.radial(
        Offset(cx, cy),
        s.longestSide * (0.28 + beatVisualization * 0.38),
        [
          Colors.white.withValues(alpha: (beatVisualization * 0.15 * _energyScale).clamp(0.0, 1.0)),
          Colors.white.withValues(alpha: 0.0),
        ],
      );
      c.drawRect(Offset.zero & s, _beatFlashPaint);
    }
  }

  /// Draw one soft radial glow blob.
  void _blob(Canvas c, Size s, Offset pos, double radius, Color color, double alpha) {
    _blobPaint.shader = ui.Gradient.radial(
      pos, radius,
      [color.withValues(alpha: alpha.clamp(0.0, 1.0)), color.withValues(alpha: 0.0)],
    );
    c.drawRect(Offset.zero & s, _blobPaint);
  }

  @override
  void dispose() {
    _sensorSub?.cancel();
    _sensorSub = null;
  }

  @override
  void reset() {
    _phase = 0.0;
    _energy = 0.0;
    _beatPulse = 0.0;
    _colorPhase = 0.0;
    _tiltX = 0.0;
    _tiltZ = 0.0;
    _centroid = 0.5;
    _energyScale = 1.0;
    _phaseIntensity = 0.0;
    _bpmConfidence = 0.0;
    _vsm.reset();
  }
}

// ──────────────────────────────────────────────────────────────
// FLASH — Phase-driven torch metronome
//         Torch is ON for the first 40% of each beat cycle,
//         OFF for the remaining 60%. At >140 BPM, half-time
//         (only every other beat) prevents rapid strobing.
// ──────────────────────────────────────────────────────────────

class FlashEffect extends VisualizerEffect {
  bool active = false;    // torch state (on/off) — phase-driven
  bool _screenOn = false; // screen state: purely binary, no fade
  double _energy = 0.0;  // smoothed section energy — drives flash brightness
  int _beatCount = 0;
  double _energyScale = 1.0;

  static final _blackPaint = Paint()..color = const Color(0xFF000000);
  final _flashPaint = Paint();

  // minHoldMs = photosensitivity floor (≤3 Hz, WCAG 2.3.1).
  // Was 180 ms — that allowed up to 5 flashes/second, too aggressive.
  final VisualStateMachine _vsm = VisualStateMachine(
    minHoldMs: VisualStateMachine.kPhotosensitivityFloorMs,
    decayK: 5.5,
  );

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    final onsetT = AppConstants.onsetForSensitivity(0.5);
    final envT = AppConstants.envForSensitivity(0.5);
    if ((f.onset >= onsetT || f.env >= envT) && _vsm.trigger(0.7)) {
      _screenOn = true;
      active = true;
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) {
      _energy += (0.0 - _energy) * 0.06;
      return;
    }

    _energy += (a.normalizedEnv * 0.6 + a.normalizedRms * 0.4 - _energy) * 0.15;

    _energyScale = switch (a.energyProfile) {
      EnergyProfile.calm     => 0.75,
      EnergyProfile.moderate => 1.00,
      EnergyProfile.intense  => 1.25,
    };

    final flashIntensity = a.isFallbackPulse
        ? (0.28 * _energyScale).clamp(0.15, 0.50)
        : ((0.25 + a.energyLevel * 0.45) * _energyScale).clamp(0.18, 0.70);

    _vsm.updateBpmHold(a.bpm, a.bpmConfidence);

    if (_beatTrigger(a) && _vsm.trigger(flashIntensity)) {
      _beatCount++;
      // Half-time at >90 BPM: only every other beat fires.
      final isActiveBeat = a.bpm <= 90 || (_beatCount % 2 == 0);
      if (isActiveBeat || a.bpmConfidence < 0.35) {
        _screenOn = true; // stays on until VSM hold ends in paint()
      }
    }

    // Torch: phase-driven when BPM established, mirrors screen in fallback.
    if (a.bpmConfidence > 0.35) {
      final isActiveBeat = a.bpm <= 90 || (_beatCount % 2 == 0);
      active = isActiveBeat && a.beatPhase < 0.40;
    } else {
      active = _screenOn;
    }
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings,
      double deltaTimeMs) {
    _vsm.advance(deltaTimeMs);

    // Screen turns OFF the instant VSM hold ends — no decay, no fade.
    // This is what makes it binary: screen was on during hold, off from now on.
    if (_screenOn && !_vsm.isHolding) {
      _screenOn = false;
    }

    // Solid black base.
    c.drawRect(Offset.zero & s, _blackPaint);

    // Screen: fixed brightness while on, completely dark otherwise.
    // Brightness scales slightly with section energy so loud sections feel punchier.
    if (_screenOn) {
      final alpha = (0.50 + _energy * 0.15).clamp(0.40, 0.65);
      _flashPaint.color = Colors.white.withValues(alpha: alpha);
      c.drawRect(Offset.zero & s, _flashPaint);
    }
  }

  @override
  void reset() {
    active = false;
    _screenOn = false;
    _energy = 0.0;
    _beatCount = 0;
    _energyScale = 1.0;
    _vsm.reset();
  }
}
