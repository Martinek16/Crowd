import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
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
// SWAP — Beat-synced crossfade between two colors
// ──────────────────────────────────────────────────────────────

class SwapEffect extends VisualizerEffect {
  // Always animate forward (0→1). On each beat, swap which color is "incoming"
  // and reset blend to 0 so the new color always fades IN, never reverses out.
  double _blend = 1.0;        // starts at 1.0 (fully showing color A)
  double _blendTarget = 1.0;
  bool _showingA = true;      // which color is the current target (blend=1)
  int _lastTriggerMs = 0;
  double _beatEnergy = 0.0;   // energy at last beat trigger (drives glow intensity)
  double _glowIntensity = 0.0; // decays per frame

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    final onsetT = AppConstants.onsetForSensitivity(0.5);
    final envT = AppConstants.envForSensitivity(0.5);
    final trigger = f.onset >= onsetT || f.env >= envT;
    if (trigger && (nowMs - _lastTriggerMs) >= AppConstants.cooldownSwapMs) {
      _showingA = !_showingA;
      _blend = 0.0;
      _blendTarget = 1.0;
      _beatEnergy = f.env.clamp(0.2, 1.0);
      _glowIntensity = _beatEnergy * 0.35;
      _lastTriggerMs = nowMs;
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) return;

    if (a.isBeat && a.bpmConfidence > 0.40 && (nowMs - _lastTriggerMs) >= _bpmCooldown(a.bpm)) {
      _showingA = !_showingA;
      _blend = 0.0;
      _blendTarget = 1.0;
      _beatEnergy = a.energyLevel.clamp(0.2, 1.0);
      _glowIntensity = _beatEnergy * 0.55;
      _lastTriggerMs = nowMs;
    } else if (a.bpmConfidence < 0.3) {
      // Higher fallback thresholds — event crowd noise needs stronger signal to trigger
      final trigger = a.normalizedOnset >= 0.40 || a.normalizedEnv >= 0.45;
      if (trigger && (nowMs - _lastTriggerMs) >= AppConstants.cooldownSwapMs) {
        _showingA = !_showingA;
        _blend = 0.0;
        _blendTarget = 1.0;
        _beatEnergy = a.normalizedEnv.clamp(0.2, 1.0);
        _glowIntensity = _beatEnergy * 0.55;
        _lastTriggerMs = nowMs;
      }
    }
  }

  int _bpmCooldown(double bpm) {
    if (bpm <= 0) return AppConstants.cooldownSwapMs;
    // Full beat interval — prevents double-trigger from double kicks or phase jitter
    return (60000 / bpm).round().clamp(350, 1200);
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);

    // Always animate blend forward (0→1). _showingA determines which color is "to".
    final fromColor = _showingA ? b : a;
    final toColor   = _showingA ? a : b;

    // Crossfade speed scales with beat energy: louder beat = snappier cut (k 10→18)
    final k = 10.0 + _beatEnergy * 8.0;
    _blend += (_blendTarget - _blend) * (1.0 - _expDecay(k, dt));

    // Decay glow (~200ms half-life)
    _glowIntensity *= _expDecay(5.0, dt);

    final bgColor = Color.lerp(fromColor, toColor, _blend.clamp(0.0, 1.0))!;
    c.drawRect(Offset.zero & s, Paint()..color = bgColor);

    // Radial glow at beat impact — incoming color glows in
    if (_glowIntensity > 0.005) {
      final glowColor = toColor;
      final center = Offset(s.width * 0.5, s.height * 0.45);
      final radius = s.longestSide * (0.4 + _beatEnergy * 0.35);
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
    _blend = 1.0;
    _blendTarget = 1.0;
    _showingA = true;
    _lastTriggerMs = 0;
    _beatEnergy = 0.0;
    _glowIntensity = 0.0;
  }
}

// ──────────────────────────────────────────────────────────────
// PULSE — Sonar-style concentric circles that expand out then
//         contract back in on each beat. Layers appear staggered
//         (outermost first, inner follows). Completely still
//         when no audio — 100% live reactive.
// ──────────────────────────────────────────────────────────────

class _PulseWave {
  final int startMs;
  final double intensity; // 0.3–1.0
  _PulseWave(this.startMs, this.intensity);
}

class PulseEffectV2 extends VisualizerEffect {
  final List<_PulseWave> _waves = [];
  static const int _maxWaves = 5;
  int _lastWaveMs = 0;
  int _lifetimeMs = 800; // ~1.6× beat at 120 BPM → 2 rings visible at once
  double _impactFlash = 0.0; // brief center circle on beat

  void _spawnWave(int nowMs, double intensity) {
    if (_waves.length >= _maxWaves) _waves.removeAt(0);
    _waves.add(_PulseWave(nowMs, intensity));
    _impactFlash = intensity;
    _lastWaveMs = nowMs;
  }

  int _bpmCooldown(double bpm) {
    if (bpm <= 0) return AppConstants.cooldownSwapMs;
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

    // Lifetime = 1.6× beat interval so you see ~2 rings expanding simultaneously
    if (a.bpm > 0 && a.bpmConfidence > 0.2) {
      _lifetimeMs = ((60000 / a.bpm) * 1.6).round().clamp(600, 1100);
    }

    final intensity = (a.normalizedEnv * 0.55 + a.normalizedRms * 0.45).clamp(0.3, 1.0);

    if (a.isBeat && (nowMs - _lastWaveMs) >= _bpmCooldown(a.bpm)) {
      _spawnWave(nowMs, intensity);
    } else if (a.bpmConfidence < 0.3) {
      if ((a.normalizedOnset >= 0.40 || a.normalizedEnv >= 0.45) &&
          (nowMs - _lastWaveMs) >= AppConstants.cooldownSwapMs) {
        _spawnWave(nowMs, intensity);
      }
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

      // Stroke: thick at spawn, tapers as it expands
      final stroke = (8.0 + wave.intensity * 24.0) * fade.clamp(0.15, 1.0);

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
    _lifetimeMs = 800;
    _impactFlash = 0.0;
  }
}

// ──────────────────────────────────────────────────────────────
// FLOW — Three colored light orbs drifting in organic Lissajous
//        paths across a dark canvas. Audio energy speeds them up
//        and expands their glow. On every confirmed beat the two
//        colors swap, creating a dramatic shift without any hard
//        geometric edges.
// ──────────────────────────────────────────────────────────────

class BarsEffect extends VisualizerEffect {
  // Single phase drives all blob paths — different irrational frequency
  // ratios per axis and per blob ensure paths never repeat (quasi-periodic).
  double _phase = 0.0;

  // Smoothed audio energy
  double _energy = 0.0;

  // Beat state
  double _beatPulse = 0.0;
  double _colorSwap = 0.0;        // 0 = A primary / B secondary, 1 = swapped
  double _colorSwapTarget = 0.0;
  int _lastBeatMs = 0;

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

    if (a.isBeat && a.energyLevel > 0.40 &&
        (nowMs - _lastBeatMs) >= _bpmCooldown(a.bpm)) {
      _beatPulse = a.energyLevel;
      _colorSwapTarget = _colorSwapTarget < 0.5 ? 1.0 : 0.0;
      _lastBeatMs = nowMs;
    } else if (a.bpmConfidence < 0.3) {
      if ((a.normalizedOnset >= 0.40 || a.normalizedEnv >= 0.45) &&
          (nowMs - _lastBeatMs) >= AppConstants.cooldownSwapMs) {
        _beatPulse = a.normalizedEnv * 0.75;
        _lastBeatMs = nowMs;
      }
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

    // Phase advances — barely moves when silent, sweeps faster at loud peaks
    _phase += dt * (0.18 + _energy * 0.55);

    // Smooth color swap (~80 ms, k=14)
    _colorSwap += (_colorSwapTarget - _colorSwap) * (1.0 - _expDecay(14.0, dt));

    // Beat pulse decay (~140 ms half-life)
    _beatPulse *= _expDecay(5.0, dt);

    final cx = s.width / 2;
    final cy = s.height / 2;

    // Current primary / secondary colors (swap on beat)
    final colA = Color.lerp(colorA, colorB, _colorSwap)!;
    final colB = Color.lerp(colorB, colorA, _colorSwap)!;

    // Very dark background — tinted slightly by the blended palette
    // so the screen never feels completely dead even at silence.
    final tint = Color.lerp(colA, colB, 0.5)!;
    c.drawRect(Offset.zero & s,
        Paint()..color = Color.lerp(Colors.black, tint, 0.08 + _energy * 0.06)!);

    // Blob radius scales with energy — grows meaningfully on loud passages
    final baseR = s.longestSide * (0.52 + _energy * 0.24);

    // ── Blob A — primary color, wide slow arc ─────────────────
    // x: 0.73 rad/phase, y: 0.51 rad/phase → irrational ratio, never repeats
    final aPos = Offset(
      cx + sin(_phase * 0.73) * s.width  * 0.36,
      cy + cos(_phase * 0.51) * s.height * 0.40,
    );
    _blob(c, s, aPos, baseR,        colA, 0.70 + _energy * 0.22);

    // ── Blob B — secondary color, offset by 2π/3 in phase ────
    final bPos = Offset(
      cx + sin(_phase * 0.67 + 2.09) * s.width  * 0.38,
      cy + cos(_phase * 0.89 + 1.15) * s.height * 0.36,
    );
    _blob(c, s, bPos, baseR * 0.90, colB, 0.65 + _energy * 0.24);

    // ── Blob C — mix color, smaller, adds depth in overlap ───
    // Faster frequency gives it independent character
    final mPos = Offset(
      cx + sin(_phase * 1.13 + 4.19) * s.width  * 0.26,
      cy + cos(_phase * 0.61 + 2.80) * s.height * 0.30,
    );
    _blob(c, s, mPos, baseR * 0.55,
        Color.lerp(colA, colB, 0.5)!, 0.50 + _energy * 0.28);

    // ── Beat pulse — radial white burst from center ───────────
    if (_beatPulse > 0.015) {
      c.drawRect(Offset.zero & s, Paint()
        ..shader = ui.Gradient.radial(
          Offset(cx, cy),
          s.longestSide * (0.28 + _beatPulse * 0.38),
          [
            Colors.white.withValues(alpha: _beatPulse * 0.30),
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
  void reset() {
    _phase = 0.0;
    _energy = 0.0;
    _beatPulse = 0.0;
    _colorSwap = 0.0;
    _colorSwapTarget = 0.0;
    _lastBeatMs = 0;
  }
}

// ──────────────────────────────────────────────────────────────
// FLASH — BPM-aware physical torch + on-screen flash
// ──────────────────────────────────────────────────────────────

class FlashEffect extends VisualizerEffect {
  bool active = false;        // torch state (on/off)
  int _lastTriggerMs = 0;
  double _screenFlash = 0.0;  // brief white screen flash on beat (decays fast)
  int _beatCount = 0;         // counts eligible beats for half-time logic

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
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

    if (a.isBeat && (nowMs - _lastTriggerMs) >= _bpmCooldown(a.bpm)) {
      _beatCount++;
      // Half-time at fast BPM (>128): only flash every other beat.
      // Prevents overly rapid strobing that looks chaotic at events.
      final halfTime = a.bpm > 128 && _beatCount % 2 != 0;
      if (!halfTime) {
        active = !active;
        // Full energy range — strobe effect must be felt, not just seen
        if (active) _screenFlash = (0.35 + a.energyLevel * 0.65).clamp(0.35, 1.0);
      }
      _lastTriggerMs = nowMs;
    } else if (a.bpmConfidence < 0.3) {
      // Higher fallback thresholds — event noise must not fake a strobe trigger
      final trigger = a.normalizedOnset >= 0.50 || a.normalizedEnv >= 0.50;
      if (trigger && (nowMs - _lastTriggerMs) >= AppConstants.cooldownSwapMs) {
        active = !active;
        if (active) _screenFlash = 0.6;
        _lastTriggerMs = nowMs;
      }
    }
  }

  int _bpmCooldown(double bpm) {
    if (bpm <= 0) return AppConstants.cooldownSwapMs;
    // Half-time cooldown doubles at fast BPM so timing stays locked
    final base = (30000 / bpm).round().clamp(200, 1000);
    return bpm > 128 ? base * 2 : base;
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
  }
}
