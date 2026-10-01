import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../../common/models.dart';
import '../../common/constants.dart';
import '../../audio/audio_features.dart';
import '../../audio/audio_analyzer.dart';

// Shared exponential approximation helper (avoids import of dart:math exp everywhere)
double _expDecay(double k, double dt) => exp(-k * dt);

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
// SWAP — Instant color snap on beat, hold color, brief glow
// ──────────────────────────────────────────────────────────────

class SwapEffect extends VisualizerEffect {
  bool _showingA = true;       // which color is currently displayed
  double _beatEnergy = 0.0;    // energy at last beat (drives glow intensity)
  double _glowIntensity = 0.0; // decays per frame (~115ms half-life)
  double _centroid = 0.5;      // smoothed spectral centroid (drives glow spread)

  // Hold-period countdown: decrements on each beat trigger.
  // When it reaches 0 the next eligible beat performs the color swap.
  // This guarantees EXACTLY N beats between swaps — never more, never less.
  int _beatsUntilNextSwap = 0;

  // Timestamp of the last beat we processed (isBeatImminent OR isBeat).
  // Used to deduplicate: if isBeatImminent fires at t=0, isBeat at t=25ms
  // both reference the same musical beat and only one should count.
  int _lastBeatMs = 0;

  // Tracks whether rhythm was locked last frame so we can reset the hold
  // counter when lock is freshly acquired after a break.
  bool _wasLocked = false;

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    final onsetT = AppConstants.onsetForSensitivity(0.5);
    final envT = AppConstants.envForSensitivity(0.5);
    final trigger = f.onset >= onsetT || f.env >= envT;
    if (trigger && (nowMs - _lastBeatMs) >= AppConstants.cooldownSwapMs) {
      _showingA = !_showingA;
      _beatEnergy = f.env.clamp(0.2, 1.0);
      _glowIntensity = _beatEnergy * 0.55;
      _lastBeatMs = nowMs;
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) return;

    // Smooth centroid — bright (treble) audio = wider glow spread
    _centroid += (a.spectralCentroid - _centroid) * 0.15;

    // Reset hold counter when rhythm lock is freshly acquired so the very
    // first locked beat triggers a swap (clean start after silence / break).
    if (a.isRhythmLocked && !_wasLocked) {
      _beatsUntilNextSwap = 0;
      _lastBeatMs = 0;
    }
    _wasLocked = a.isRhythmLocked;

    // isBeatImminent fires 25 ms before the predicted beat to compensate for
    // Flutter render latency. isBeat is a fallback for the first beat of a
    // new lock (no imminent signal precedes it) or if imminent was missed.
    // No fallback when unlocked — wrong-moment swaps are worse than no swaps.
    final isTrigger = a.isRhythmLocked && (a.isBeatImminent || a.isBeat);
    if (!isTrigger) return;

    // Deduplicate: isBeatImminent and isBeat reference the same musical beat
    // (~25 ms apart). Only process the first arrival per beat window.
    // Window size = half the beat interval (generous to handle BPM drift).
    final halfBeatMs = a.bpm > 0 ? (30000 / a.bpm).round() : 250;
    if (nowMs - _lastBeatMs < halfBeatMs) return;
    _lastBeatMs = nowMs;

    if (_beatsUntilNextSwap <= 0) {
      // Hold period is over — swap colors on this beat.
      _showingA = !_showingA;
      _beatEnergy = a.energyLevel.clamp(0.2, 1.0);
      _glowIntensity = (_beatEnergy * (0.4 + _centroid * 0.3)).clamp(0.1, 0.85);
      // Lock in the hold duration at swap time so mid-phrase BPM fluctuations
      // cannot shorten the hold and cause a premature double-swap.
      _beatsUntilNextSwap = _swapIntervalBeats(a.bpm) - 1;
    } else {
      _beatsUntilNextSwap--;
    }
  }

  /// Beats to hold current color before swapping again.
  /// BPM-adaptive: slow music swaps more often; fast music holds longer.
  int _swapIntervalBeats(double bpm) {
    if (bpm < 90) return 2;
    if (bpm < 130) return 4;
    if (bpm < 160) return 8;
    return 16;
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);

    // Instant snap — solid current color, no crossfade
    final bgColor   = _showingA ? a : b;
    final glowColor = _showingA ? b : a;
    c.drawRect(Offset.zero & s, Paint()..color = bgColor);

    // Glow decays with ~115ms half-life (k = ln(2)/0.115 ≈ 6.0)
    _glowIntensity *= _expDecay(6.0, dt);

    if (_glowIntensity > 0.005) {
      final center = Offset(s.width * 0.5, s.height * 0.45);
      // Spread: loud + bright audio = wider glow
      final radius = s.longestSide * (0.30 + _beatEnergy * 0.25 + _centroid * 0.15);
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center, radius,
          [
            glowColor.withValues(alpha: _glowIntensity),
            glowColor.withValues(alpha: 0.0),
          ],
        );
      c.drawRect(Offset.zero & s, paint);
    }
  }

  @override
  void reset() {
    _showingA = true;
    _beatEnergy = 0.0;
    _glowIntensity = 0.0;
    _centroid = 0.5;
    _beatsUntilNextSwap = 0;
    _lastBeatMs = 0;
    _wasLocked = false;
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
  int _lastWaveMs = 0;
  int _lifetimeMs = 800; // ~1.6× beat at 120 BPM → 2 rings visible at once
  double _impactFlash = 0.0; // brief center circle on beat
  double _centroid = 0.5;    // smoothed spectral centroid (bass=thick rings, treble=thin)

  void _spawnWave(int nowMs, double intensity) {
    if (_waves.length >= _maxWaves) _waves.removeAt(0);
    _waves.add(_PulseWave(nowMs, intensity));
    _impactFlash = intensity;
    _lastWaveMs = nowMs;
  }

  int _bpmCooldown(double bpm) {
    if (bpm <= 0) return AppConstants.cooldownSwapMs;
    // Quarter-beat cooldown at fast BPM allows denser ring spawning
    if (bpm > 130) return (15000 / bpm).round().clamp(100, 450);
    return (30000 / bpm).round().clamp(180, 800);
  }

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    if ((f.onset >= AppConstants.onsetForSensitivity(0.5) ||
            f.env >= AppConstants.envForSensitivity(0.5)) &&
        (nowMs - _lastWaveMs) >= 300) {
      _spawnWave(nowMs, f.env.clamp(0.3, 1.0));
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) return;

    // Smooth centroid — bass (low) = thick rings, treble (high) = thin rings
    _centroid += (a.spectralCentroid - _centroid) * 0.12;

    // Dynamic ring count and lifetime scale with BPM
    if (a.bpm > 0 && a.bpmConfidence > 0.2) {
      _maxWaves = (a.bpm / 28).round().clamp(3, 8);
      _lifetimeMs = ((60000 / a.bpm) * 1.6).round().clamp(600, 1100);
    }

    final intensity = (a.normalizedEnv * 0.55 + a.normalizedRms * 0.45).clamp(0.3, 1.0);

    if (a.isBeat && (nowMs - _lastWaveMs) >= _bpmCooldown(a.bpm)) {
      _spawnWave(nowMs, intensity);
    } else if (!a.isRhythmLocked &&
        (a.gatedOnset >= 0.65 || a.normalizedEnv >= 0.60) &&
        (nowMs - _lastWaveMs) >= 1200) {
      _spawnWave(nowMs, intensity);
    }
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
    _impactFlash *= _expDecay(14.0, dt); // ~50ms half-life

    // Background: solid color A
    c.drawRect(Offset.zero & s, Paint()..color = a);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final center = Offset(s.width * 0.5, s.height * 0.5);

    // Brief filled center circle at beat impact
    if (_impactFlash > 0.01) {
      final fr = s.shortestSide * 0.08 * _impactFlash;
      c.drawCircle(center, fr, Paint()..color = b.withValues(alpha: _impactFlash * 0.85));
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

      // Glow halo
      c.drawCircle(center, r, Paint()
        ..color = b.withValues(alpha: alpha * 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 2.5);

      // Core ring
      c.drawCircle(center, r, Paint()
        ..color = b.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke);

      return false;
    });
  }

  @override
  void reset() {
    _waves.clear();
    _lastWaveMs = 0;
    _maxWaves = 5;
    _lifetimeMs = 800;
    _impactFlash = 0.0;
    _centroid = 0.5;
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

  // Beat state
  double _beatPulse = 0.0;
  int _lastBeatMs = 0;

  // Spectral / energy profile
  double _centroid = 0.5;    // drives blob drift speed (treble = faster)
  double _energyScale = 1.0; // calm=0.75, moderate=1.0, intense=1.25

  // Slow organic color cycle (replaces hard beat color swap)
  // Advances continuously: silent ~20s/cycle, loud ~5s/cycle
  double _colorPhase = 0.0;

  // Accelerometer tilt state (lazy exponential smoothing)
  double _tiltX = 0.0; // phone left/right lean
  double _tiltZ = 0.0; // phone forward/back tilt
  StreamSubscription<AccelerometerEvent>? _sensorSub;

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

    // Soft beat pulse only (no color swap trigger)
    if (a.isBeat && (nowMs - _lastBeatMs) >= _bpmCooldown(a.bpm)) {
      _beatPulse = a.energyLevel;
      _lastBeatMs = nowMs;
    } else if (!a.isRhythmLocked &&
        (a.gatedOnset >= 0.65 || a.normalizedEnv >= 0.60) &&
        (nowMs - _lastBeatMs) >= 1200) {
      _beatPulse = a.normalizedEnv * 0.75;
      _lastBeatMs = nowMs;
    }
  }

  int _bpmCooldown(double bpm) {
    if (bpm <= 0) return AppConstants.cooldownSwapMs;
    return (30000 / bpm).round().clamp(200, 1000);
  }

  @override
  void paint(Canvas c, Size s, Color colorA, Color colorB,
      VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);

    // Phase advances — barely moves when silent, sweeps faster at loud peaks.
    _phase += dt * (0.18 + _energy * 0.55) * (0.8 + _centroid * 0.5);

    // Beat pulse decay (~140ms half-life)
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
    c.drawRect(Offset.zero & s,
        Paint()..color = Color.lerp(Colors.black, tint, 0.08 + _energy * 0.06)!);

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

    // ── Beat pulse — radial white burst, α×0.5 for calm look ─
    if (_beatPulse > 0.015) {
      c.drawRect(Offset.zero & s, Paint()
        ..shader = ui.Gradient.radial(
          Offset(cx, cy),
          s.longestSide * (0.28 + _beatPulse * 0.38),
          [
            Colors.white.withValues(alpha: (_beatPulse * 0.15 * _energyScale).clamp(0.0, 1.0)),
            Colors.white.withValues(alpha: 0.0),
          ],
        ));
    }
  }

  /// Draw one soft radial glow blob.
  void _blob(Canvas c, Size s, Offset pos, double radius, Color color, double alpha) {
    c.drawRect(Offset.zero & s, Paint()
      ..shader = ui.Gradient.radial(
        pos, radius,
        [color.withValues(alpha: alpha.clamp(0.0, 1.0)), color.withValues(alpha: 0.0)],
      ));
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
    _lastBeatMs = 0;
    _centroid = 0.5;
    _energyScale = 1.0;
  }
}

// ──────────────────────────────────────────────────────────────
// FLASH — Phase-driven torch metronome
//         Torch is ON for the first 40% of each beat cycle,
//         OFF for the remaining 60%. At >140 BPM, half-time
//         (only every other beat) prevents rapid strobing.
// ──────────────────────────────────────────────────────────────

class FlashEffect extends VisualizerEffect {
  bool active = false;        // torch state (on/off)
  int _lastTriggerMs = 0;
  double _screenFlash = 0.0;  // brief white screen flash on beat (decays fast)
  int _beatCount = 0;         // counts eligible beats for half-time logic
  double _energyScale = 1.0;  // calm=0.75, moderate=1.0, intense=1.25

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    // No BPM info: simple onset-triggered toggle (fallback behavior)
    final onsetT = AppConstants.onsetForSensitivity(0.5);
    final envT = AppConstants.envForSensitivity(0.5);
    final trigger = f.onset >= onsetT || f.env >= envT;
    if (trigger && (nowMs - _lastTriggerMs) >= AppConstants.cooldownSwapMs) {
      active = !active;
      if (active) _screenFlash = 0.7;
      _lastTriggerMs = nowMs;
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) return;

    _energyScale = switch (a.energyProfile) {
      EnergyProfile.calm     => 0.75,
      EnergyProfile.moderate => 1.00,
      EnergyProfile.intense  => 1.25,
    };

    if (a.bpmConfidence > 0.35) {
      // Count confirmed beats (throttled to one per beat interval)
      if (a.isBeat && (nowMs - _lastTriggerMs) >= _bpmCooldown(a.bpm)) {
        _beatCount++;
        _lastTriggerMs = nowMs;
        // Screen flash on each active beat
        final isActiveBeat = a.bpm <= 140 || (_beatCount % 2 == 0);
        if (isActiveBeat) {
          _screenFlash = ((0.35 + a.energyLevel * 0.65) * _energyScale).clamp(0.25, 1.0);
        }
      }
      // Torch on/off driven continuously by beat phase:
      // ON for first 40% of active beat cycles, OFF otherwise.
      final isActiveBeat = a.bpm <= 140 || (_beatCount % 2 == 0);
      active = isActiveBeat && a.beatPhase < 0.40;
    } else {
      // No BPM: onset-triggered toggle (higher threshold to avoid false strobing)
      final trigger = a.gatedOnset >= 0.45 || a.normalizedEnv >= 0.50;
      if (trigger && (nowMs - _lastTriggerMs) >= AppConstants.cooldownSwapMs) {
        active = !active;
        if (active) _screenFlash = (0.6 * _energyScale).clamp(0.25, 1.0);
        _lastTriggerMs = nowMs;
      }
    }
  }

  int _bpmCooldown(double bpm) {
    if (bpm <= 0) return AppConstants.cooldownSwapMs;
    // Full beat interval — prevents double-counting the same beat
    return (60000 / bpm).round().clamp(300, 1200);
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
    _screenFlash *= _expDecay(18.0, dt); // ~55ms half-life — fast, punchy
    // Always paint solid black first so the canvas is never transparent.
    // Without this the previous frame leaks through on Impeller (Vulkan/GL).
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF000000));
    if (_screenFlash > 0.01) {
      c.drawRect(Offset.zero & s, Paint()..color = Colors.white.withValues(alpha: _screenFlash));
    }
  }

  @override
  void reset() {
    active = false;
    _lastTriggerMs = 0;
    _screenFlash = 0.0;
    _beatCount = 0;
    _energyScale = 1.0;
  }
}
