import 'dart:math' as math;

import 'audio_analyzer.dart' show AnalyzedAudio;
import 'beat_clock.dart' show BeatConfidence;
import 'effect_beat_grid.dart';
import 'noise_floor_gate.dart';
import 'pulse_state.dart';
import 'show_clock.dart';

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

  /// How long before the beat [beatEdge] fires (ms): the ShowClock's lead
  /// with `shc_enabled`, else 0. Effects report it with their visual event
  /// so the hearing probe does not read a correctly early event as late.
  final double leadMs;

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
    this.leadMs = 0,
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

  /// issue-117 (dark `egb_enabled`): beat edges from Basic's steady flywheel
  /// instead of `a.isBeat` (the native PLL tick). See [EffectBeatGrid].
  final EffectBeatGrid _grid = EffectBeatGrid();

  /// issue-123 (dark `shc_enabled`, read from the clock): the screen's
  /// [ShowClock] — Basic's own chain, phase trackers and anti-phase test
  /// included. Precedence over [EffectBeatGrid].
  ShowClock? showClock;
  int _dropPendingMs = -1;

  bool _enabled = false;
  double _calmConfMin = 0.30;

  int _lastMs = -1;
  double _smoothBrt = 0.65;
  MusicalFrame? _lastFrame;

  bool get enabled => _enabled;
  double get calmConfMin => _calmConfMin;
  NoiseFloorGate get noiseGate => _noiseGate;
  PulseState get pulseState => _pulseState;
  EffectBeatGrid get beatGrid => _grid;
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
    _grid.applyRemoteConfig(cfg);
  }

  /// Advance conductor state for one analyzed frame at [nowMs].
  /// Returns `null` while disabled (`mc_enabled = 0`).
  ///
  /// [tickClock]: Basic is not on screen, so this frame drives [showClock]
  /// (standalone tick, silence from this gate). While Basic is on screen it
  /// drives the clock itself and this must be false.
  ///
  /// [hostBeats] (group client, issue-123 step 4): the frame is a host
  /// syncTick whose beat fields came from the host's ShowClock
  /// (`kShowClockBeatFlag`). The host's clock is the only beat source: this
  /// phone's clock is not ticked, EffectBeatGrid is not fed, and a beat edge
  /// is the host's `isBeat` (lead 0 — the host's edge already carries its
  /// lead; the packet flight is the only delay).
  MusicalFrame? update(
    AnalyzedAudio a,
    int nowMs, {
    bool tickClock = false,
    bool hostBeats = false,
  }) {
    if (!_enabled) return null;

    _noiseGate.update(a.raw.rms, nowMs.toDouble());
    final isSilent = !_noiseGate.isOpen;

    final clock = showClock;
    final shc = clock != null && clock.enabled && !hostBeats;
    if (shc && tickClock) {
      clock.tickStandalone(
        nowMs: nowMs,
        a: a,
        silent: isSilent,
        leadMs: clock.standaloneLeadMs,
      );
    }
    final clockNow = shc && clock.lastTickMs == nowMs;

    if (!isSilent) {
      _pulseState.onFrame(
        nowMs: nowMs.toDouble(),
        bands: a.raw.bands,
        bpm: a.bpm,
      );
    }

    final gridConfident =
        a.beatClockState != BeatConfidence.searching &&
        a.bpmConfidence >= _calmConfMin;
    final pulseOk = !_pulseState.enabled || _pulseState.pulse;
    final isConfidentPulse = !isSilent && gridConfident && pulseOk;

    // ShowClock is preferred while it leads (in scope or coasting) this
    // frame; otherwise the previous source carries on — EffectBeatGrid when
    // egb_enabled, else the native tick. Between the conductor's own
    // confidence gate (0.30) and Basic's scope (cm_min_conf 0.5) the clock
    // gives no beat, and the show must never be darker than without it
    // (with fe_no_pulse_off a NO PULSE frame turns Flash off).
    final useClock = shc && clockNow && clock.leading;

    final bool beatEdge;
    final bool downbeatEdge;
    final bool dropEdge;
    if (useClock || _grid.enabled || hostBeats) {
      // One steady beat: the flywheel is fed on every frame the grid is in
      // scope (also through a missing pulse, so it keeps the phase), and an
      // edge is shown only while the pulse is confident. The downbeat is the
      // flywheel's own bar count, and a drop waits for the next grid beat:
      // an edge between two grid beats would itself be the uneven gap.
      // EffectBeatGrid is fed whenever it is on, also while the clock leads,
      // so it is warm when it has to take over.
      final egbBeat =
          !hostBeats &&
          _grid.enabled &&
          !isSilent &&
          _grid.onFrame(
            nowMs: nowMs.toDouble(),
            trusted: gridConfident,
            phase:
                a.beatClockState == BeatConfidence.locked ||
                    a.bpmConfidence >= 0.34
                ? a.beatPhase
                : a.flywheelPhase,
            bpm: a.bpm,
            bpmConfidence: a.bpmConfidence,
            leadMs: 0,
            beatInBar: a.beatInBar,
            beatsPerBar: a.beatsPerBar,
            nativeBpm: a.raw.nativePllBpm ?? a.nativeBpmRaw,
            tick: a.isBeat && !a.isFallbackPulse,
          );
      // A client on the host's beat: the host's ShowClock edge (isBeat).
      final gridBeat = hostBeats
          ? a.isBeat
          : useClock
          ? !isSilent && clock.beatThisFrame
          : egbBeat;
      if (isConfidentPulse && a.isDropEdge) _dropPendingMs = nowMs;
      // A drop not shown within a second (no grid beat) is stale.
      if (!isConfidentPulse ||
          nowMs < _dropPendingMs ||
          nowMs - _dropPendingMs > 1000) {
        _dropPendingMs = -1;
      }
      beatEdge = isConfidentPulse && gridBeat;
      downbeatEdge =
          beatEdge &&
          (hostBeats
              ? a.isDownbeat
              : useClock
              ? clock.onDownbeat
              : _grid.onDownbeat);
      dropEdge = beatEdge && _dropPendingMs >= 0;
      if (dropEdge) _dropPendingMs = -1;
    } else {
      _dropPendingMs = -1;
      beatEdge = isConfidentPulse && a.isBeat && !a.isFallbackPulse;
      downbeatEdge = beatEdge && a.isDownbeat;
      dropEdge = isConfidentPulse && a.isDropEdge;
    }

    final beatsPerBar = a.beatsPerBar > 0 ? a.beatsPerBar : 4;
    final rawBarPhase = (a.beatInBar + a.beatPhase) / beatsPerBar;
    final barPhase = ((rawBarPhase % 1.0) + 1.0) % 1.0;

    final energy = a.energyLevel.clamp(0.0, 1.0);
    final subBass = a.raw.bands.isNotEmpty
        ? a.raw.bands[0].clamp(0.0, 1.0)
        : 0.0;
    final centroid = a.spectralCentroid.clamp(0.0, 1.0);

    // Smooth brt_env envelope: fast attack (τ 400 ms), slow release (τ 4000 ms).
    final double targetBrt;
    if (isSilent) {
      targetBrt = 0.18;
    } else {
      final presence = isConfidentPulse
          ? a.bpmConfidence.clamp(0.0, 1.0)
          : 0.15;
      final env = (0.6 * energy + 0.4 * presence).clamp(0.0, 1.0);
      targetBrt = (0.65 + 0.35 * env).clamp(0.18, 1.0);
    }
    final dtMs = _lastMs < 0
        ? 33.0
        : (nowMs - _lastMs).clamp(1, 1000).toDouble();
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
      // With the grid on, the flywheel's smoothed tempo: the effects pick
      // their stride from it (Pulse sharp 1/2 at 140, Flash 1/2/4), and the
      // raw published bpm wobbling across a threshold flips the stride.
      bpm: useClock && clock.bpm > 0
          ? clock.bpm.clamp(0.0, 300.0)
          : (_grid.enabled && _grid.bpm > 0
                ? _grid.bpm.clamp(0.0, 300.0)
                : (a.bpm.isFinite ? a.bpm.clamp(0.0, 300.0) : 0.0)),
      barPhase: barPhase,
      energy: energy,
      subBass: subBass,
      spectralCentroid: centroid,
      brightnessEnv: _smoothBrt.clamp(0.0, 1.0),
      leadMs: useClock ? clock.leadMs : 0.0,
    );
    _lastFrame = frame;
    return frame;
  }

  /// Clear dynamic audio history and envelopes; preserves remote config.
  void reset() {
    _noiseGate.reset();
    _pulseState.reset();
    _grid.reset();
    _dropPendingMs = -1;
    _lastMs = -1;
    _smoothBrt = 0.65;
    _lastFrame = null;
  }
}
