import 'dart:math' as math;

import 'audio_analyzer.dart' show AnalyzedAudio;
import 'beat_clock.dart' show BeatConfidence;
import 'noise_floor_gate.dart';
import 'pulse_state.dart';

/// Immutable per-frame musical snapshot produced by [MusicalConductor] and
/// consumed by visual effects (`Pulse`, `Flow`, `Flash`) so they share one
/// adaptive silence gate, `NO PULSE` composure, bar phase, and brightness curve.
class MusicalFrame {
  final int nowMs;
  final bool isSilent;
  final bool isConfidentPulse;
  final bool beatEdge;
  final bool downbeatEdge;
  final bool dropEdge;
  final double bpm;
  final double barPhase;
  final double energy;
  final double subBass;
  final double spectralCentroid;
  final double brightnessEnv;

  const MusicalFrame({
    required this.nowMs,
    required this.isSilent,
    required this.isConfidentPulse,
    required this.beatEdge,
    required this.downbeatEdge,
    required this.dropEdge,
    required this.bpm,
    required this.barPhase,
    required this.energy,
    required this.subBass,
    required this.spectralCentroid,
    required this.brightnessEnv,
  });
}

/// Shared pure-Dart musical conductor (MS-07).
///
/// Centralises adaptive silence detection ([NoiseFloorGate]), rhythmic composure
/// ([PulseState] + beat-clock confidence), bar-phase tracking, and the smooth
/// `brt_env` brightness envelope into one deterministic per-frame update so
/// `Pulse`, `Flow`, and `Flash` stay aligned on the same musical truth.
///
/// Dark-launched (`mc_enabled = 0` by default). Zero Flutter imports and no
/// wall-clock lookups — all timestamps are injected via `nowMs`.
class MusicalConductor {
  final NoiseFloorGate _noiseGate = NoiseFloorGate();
  final PulseState _pulseState = PulseState();

  bool _enabled = false;
  double _calmConfMin = 0.30;

  int _lastMs = -1;
  double _smoothBrt = 0.65;
  MusicalFrame? _lastFrame;

  bool get enabled => _enabled;
  double get calmConfMin => _calmConfMin;
  NoiseFloorGate get noiseGate => _noiseGate;
  PulseState get pulseState => _pulseState;
  MusicalFrame? get lastFrame => _lastFrame;

  /// Remote keys `mc_*` plus forwarded `calm_*` config. Clamped to safe
  /// bounds; `mc_enabled` defaults OFF (dark launch).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['mc_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;

    final absFloor = (cfg['mc_silence_abs_floor'] as num?)?.toDouble();
    if (absFloor != null) {
      _noiseGate.absFloor = absFloor.clamp(0.0003, 0.02);
    }
    final openK = (cfg['mc_silence_open_k'] as num?)?.toDouble();
    if (openK != null) {
      _noiseGate.openK = openK.clamp(1.2, 5.0);
    }
    final holdMs = (cfg['mc_silence_hold_ms'] as num?)?.toDouble();
    if (holdMs != null) {
      _noiseGate.holdMs = holdMs.clamp(300.0, 5000.0);
    }
    final confMin = (cfg['mc_calm_conf_min'] as num?)?.toDouble();
    if (confMin != null) {
      _calmConfMin = confMin.clamp(0.10, 0.80);
    }

    _pulseState.applyRemoteConfig(cfg);
  }

  /// Advance conductor state for one analyzed frame at [nowMs].
  /// Returns `null` while disabled (`mc_enabled = 0`).
  MusicalFrame? update(AnalyzedAudio a, int nowMs) {
    if (!_enabled) return null;

    _noiseGate.update(a.raw.rms, nowMs.toDouble());
    final isSilent = !_noiseGate.isOpen;

    if (!isSilent) {
      _pulseState.onFrame(
        nowMs: nowMs.toDouble(),
        bands: a.raw.bands,
        bpm: a.bpm,
      );
    }

    final gridConfident = a.beatClockState != BeatConfidence.searching &&
        a.bpmConfidence >= _calmConfMin;
    final pulseOk = !_pulseState.enabled || _pulseState.pulse;
    final isConfidentPulse = !isSilent && gridConfident && pulseOk;

    final beatEdge = isConfidentPulse && a.isBeat && !a.isFallbackPulse;
    final downbeatEdge = beatEdge && a.isDownbeat;
    final dropEdge = isConfidentPulse && a.isDropEdge;

    final beatsPerBar = a.beatsPerBar > 0 ? a.beatsPerBar : 4;
    final rawBarPhase = (a.beatInBar + a.beatPhase) / beatsPerBar;
    final barPhase = ((rawBarPhase % 1.0) + 1.0) % 1.0;

    final energy = a.energyLevel.clamp(0.0, 1.0);
    final subBass =
        a.raw.bands.isNotEmpty ? a.raw.bands[0].clamp(0.0, 1.0) : 0.0;
    final centroid = a.spectralCentroid.clamp(0.0, 1.0);

    // Smooth brt_env envelope: fast attack (τ 400 ms), slow release (τ 4000 ms).
    final double targetBrt;
    if (isSilent) {
      targetBrt = 0.18;
    } else {
      final presence = isConfidentPulse ? a.bpmConfidence.clamp(0.0, 1.0) : 0.15;
      final env = (0.6 * energy + 0.4 * presence).clamp(0.0, 1.0);
      targetBrt = (0.65 + 0.35 * env).clamp(0.18, 1.0);
    }
    final dtMs =
        _lastMs < 0 ? 33.0 : (nowMs - _lastMs).clamp(1, 1000).toDouble();
    _lastMs = nowMs;
    final tau = targetBrt > _smoothBrt ? 400.0 : 4000.0;
    _smoothBrt += (targetBrt - _smoothBrt) * (1.0 - math.exp(-dtMs / tau));

    final frame = MusicalFrame(
      nowMs: nowMs,
      isSilent: isSilent,
      isConfidentPulse: isConfidentPulse,
      beatEdge: beatEdge,
      downbeatEdge: downbeatEdge,
      dropEdge: dropEdge,
      bpm: a.bpm.isFinite ? a.bpm.clamp(0.0, 300.0) : 0.0,
      barPhase: barPhase,
      energy: energy,
      subBass: subBass,
      spectralCentroid: centroid,
      brightnessEnv: _smoothBrt.clamp(0.0, 1.0),
    );
    _lastFrame = frame;
    return frame;
  }

  /// Clear dynamic audio history and envelopes; preserves remote config.
  void reset() {
    _noiseGate.reset();
    _pulseState.reset();
    _lastMs = -1;
    _smoothBrt = 0.65;
    _lastFrame = null;
  }
}
