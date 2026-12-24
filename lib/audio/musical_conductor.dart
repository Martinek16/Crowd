import 'dart:math' as math;

import 'accent_selector.dart';
import 'audio_analyzer.dart' show AnalyzedAudio;
import 'beat_clock.dart' show BeatConfidence;
import 'effect_beat_grid.dart';
import 'noise_floor_gate.dart';
import 'pulse_state.dart';
import 'section_level.dart';
import 'show_clock.dart';
import 'show_state.dart';
import 'unified_musical_state.dart';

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
  /// Low-band (kick) and mid-high-band (clap/snare) energies for dual-band
  /// accent selection (issue-128). Default 0.0 for legacy/test callers.
  final double lowBand;
  final double highBand;
  final double spectralCentroid;
  final double brightnessEnv;

  /// How long before the beat [beatEdge] fires (ms): the ShowClock's lead
  /// with `shc_enabled`, else 0. Effects report it with their visual event
  /// so the hearing probe does not read a correctly early event as late.
  final double leadMs;

  /// Monotonic bar-aligned beat index (`0` = downbeat, `-1` = unknown).
  /// Sourced from `ShowClock.pos` (solo/host) or host `syncTick` (client).
  final int beatIdx;

  /// Continuous beat phase `[0, 1)` (`0.0` = on beat), derived from
  /// `ShowClock.beatPhaseAt` when leading or host `syncTick` in group mode.
  final double beatPhase;

  /// Clamped `[0, 1]` BPM confidence for effect-local loss/recovery hysteresis.
  final double bpmConfidence;

  /// Bar-level section rate (`quiet / normal / drop`) from the shared
  /// [SectionLevel] (or host `syncTick` in group mode).
  final DynRate section;

  /// Shared 4-bit accent position mask (`0..15`) from the dual-band
  /// [AccentSelector] (Flash `fe_punch` + Pulse v2 `pe_v2`). `0` = no standout.
  final int accentMask;

  /// True when [accentMask] was produced by [MusicalConductor]'s shared
  /// [AccentSelector] (false for standalone test/legacy [MusicalFrame]s).
  final bool hasSharedAccent;

  /// Primary accent beat from the shared dual-band [AccentSelector]
  /// (`(accentMask & (1 << pos)) != 0` when mask != 0, else `downbeatEdge`;
  /// or host wire bit in group mode).
  final bool isAccentBeat;

  /// Secondary accent beat (beat 3 in 4/4 when `accentMask == 0`).
  final bool isSecondaryAccent;

  /// True when this frame's beat grid came from a Group Mode host `syncTick`.
  final bool isHostBeat;

  /// Kick anchor from the shared [AccentSelector] (issue-132, Flash
  /// `fe_kick_anchor`): kick parity for 1/2-beat holds (0 = positions 0 & 2,
  /// 1 = 1 & 3) and the single kick position for 4-beat holds. -1 = unknown
  /// (and always -1 for host-driven frames).
  final int kickParity;
  final int kickPos;

  /// issue-134: the ShowClock's own beat this frame (or the host's beat for a
  /// group client), NOT gated by [isConfidentPulse] and never from
  /// EffectBeatGrid. False while the clock does not lead (out of scope and
  /// not coasting) and in silence. Pulse `pe_clean_rings` spawns on it.
  final bool clockBeat;

  /// issue-134: Basic's colour-swap edge this frame (BarCadence stride edge,
  /// in scope or coasting), same gates as [clockBeat]. Flash
  /// `fe_basic_cadence` toggles on it. Always false for host-driven frames.
  final bool clockStrideEdge;

  /// issue-134: the ShowClock leads this frame (in scope or coasting).
  final bool clockLeading;

  /// issue-147: the ShowClock runs every beat (`fe_fast_pace`).
  final bool fastPace;

  /// `fe_start_calm_s`: the start of the show is still held.
  final bool startHold;

  /// One of the even start steps of `fe_start_calm_s`.
  final bool startStep;

  /// issue-143: true during a pre-drop breath / micro-silence from
  /// [BuildupDropDetector] (`bdd_enabled`) or [UnifiedMusicalState].
  final bool isPreDropBreath;

  /// issue-148: the shared show state; null while `sst_enabled` is off.
  final ShowState? show;

  /// issue-145: single unified musical state snapshot when `ums_enabled = 1`.
  final UnifiedMusicalState? unifiedState;

  /// issue-145: true when `SingleMasterClock` (`smc_enabled = 1`) is active.
  final bool smcActive;

  /// issue-145: predicted rear-LED torch beat crossing from `SingleMasterClock`.
  final bool torchBeatEdge;

  /// issue-145: predicted rear-LED torch fractional phase `[0, 1)`.
  final double torchPhase;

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
    this.lowBand = 0.0,
    this.highBand = 0.0,
    required this.spectralCentroid,
    required this.brightnessEnv,
    this.leadMs = 0,
    this.beatIdx = -1,
    this.beatPhase = 0.0,
    this.bpmConfidence = 0.0,
    this.section = DynRate.normal,
    this.accentMask = 0,
    this.hasSharedAccent = false,
    this.isAccentBeat = false,
    this.isSecondaryAccent = false,
    this.isHostBeat = false,
    this.kickParity = -1,
    this.kickPos = -1,
    this.clockBeat = false,
    this.clockStrideEdge = false,
    this.clockLeading = false,
    this.fastPace = false,
    this.startHold = false,
    this.startStep = false,
    this.isPreDropBreath = false,
    this.show,
    this.unifiedState,
    this.smcActive = false,
    this.torchBeatEdge = false,
    this.torchPhase = 0.0,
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

  /// issue-129: single shared [SectionLevel] owned by VisualizerScreen (same
  /// pattern as [showClock]). Ticked here only when Basic is not on screen and
  /// `!hostBeats`, so Basic <-> Pulse switches keep one continuous 30 s EMA.
  SectionLevel? sectionLevel;

  /// Shared dual-band 4-beat accent selector for Flash (`fe_punch`) and
  /// Pulse v2 (`pe_v2`), fed via per-beat peak hold inside [update].
  final AccentSelector _accentSelector = AccentSelector();
  int _pendingAccentPos = -1;
  int _lastAccentBeatIdx = -1;
  double _pendingLowPeak = 0.0;
  double _pendingHighPeak = 0.0;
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

  /// Set by the screen before [update] (issue-148).
  ShowState? showState;
  EffectBeatGrid get beatGrid => _grid;
  AccentSelector get accentSelector => _accentSelector;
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
    _accentSelector.applyRemoteConfig(cfg);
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
    bool hostHold = false,
    DynRate? hostSection,
    int? hostBeatIdx,
    bool? hostAccent,
  }) {
    if (!_enabled) return null;

    // One director: with the shared state the effects see no second one
    // (issue-177).
    final ums = showState == null ? a.unifiedState : null;
    _noiseGate.update(a.raw.rms, nowMs.toDouble());
    final isSilentLegacy = !_noiseGate.isOpen && !a.smcHeard;
    final isSilent =
        ums != null ? ums.section == UnifiedSection.silence : isSilentLegacy;

    final clock = showClock;
    final shc = clock != null && clock.enabled && !hostBeats && !hostHold;
    if (shc && tickClock) {
      clock.slowPace = showState?.slow ?? false;
      clock.tickStandalone(
        nowMs: nowMs,
        a: a,
        silent: isSilent,
        leadMs: clock.standaloneLeadMs,
      );
    }
    final sec = sectionLevel;
    if (sec != null && tickClock && !hostBeats && !isSilent) {
      final bands = a.raw.bands;
      final bass = bands.length > 1 ? bands[0] + bands[1] : 0.0;
      sec.onFrame(
        nowMs: nowMs.toDouble(),
        rawRms: a.raw.rms,
        bassEnergy: bass,
        onset: a.gatedOnset,
        beatInBar: a.beatInBar,
        beatsPerBar: a.beatsPerBar,
        bpm: a.bpm,
      );
    }
    final clockNow = shc && clock.lastTickMs == nowMs;

    final bool isConfidentPulse;
    final bool gridConfident;
    if (hostHold) {
      isConfidentPulse = false;
      gridConfident = false;
    } else if (ums != null) {
      isConfidentPulse = !isSilent && ums.isRhythmic;
      gridConfident = isConfidentPulse;
    } else {
      if (!isSilentLegacy) {
        _pulseState.onFrame(
          nowMs: nowMs.toDouble(),
          bands: a.raw.bands,
          bpm: a.bpm,
        );
      }
      gridConfident =
          a.beatClockState != BeatConfidence.searching &&
          a.bpmConfidence >= _calmConfMin;
      final pulseOk = !_pulseState.enabled || _pulseState.pulse;
      isConfidentPulse = !isSilent && gridConfident && pulseOk;
    }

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
    if (a.smcActive && !hostBeats && !useClock) {
      _dropPendingMs = -1;
      beatEdge = isConfidentPulse && a.smcScreenBeatEdge;
      downbeatEdge = beatEdge && a.isDownbeat;
      dropEdge = !isSilent && a.isDropEdge;
    } else if (useClock || _grid.enabled || hostBeats) {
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
    // Both parts from one clock, or Flow's tide would jump by a beat.
    final rawBarPhase = a.smcActive && useClock
        ? (clock.pos + clock.beatPhaseAt(nowMs)) / beatsPerBar
        : (a.beatInBar + a.beatPhase) / beatsPerBar;
    final barPhase = ((rawBarPhase % 1.0) + 1.0) % 1.0;

    // Monotonic beat index & continuous beat phase (unified solo + Group Mode).
    final int beatIdx;
    if (hostHold) {
      beatIdx = -1;
    } else if (useClock) {
      beatIdx = clock.pos;
    } else if (hostBeats && hostBeatIdx != null && hostBeatIdx >= 0) {
      beatIdx = hostBeatIdx;
    } else if (a.barIndex >= 0 && a.beatInBar >= 0) {
      beatIdx = a.barIndex * beatsPerBar + a.beatInBar;
    } else {
      beatIdx = -1;
    }

    final double beatPhase;
    if (a.smcActive && !hostBeats && !useClock) {
      beatPhase = a.beatPhase.clamp(0.0, 1.0);
    } else if (useClock) {
      final shcPhase = clock.beatPhaseAt(nowMs);
      beatPhase = shcPhase >= 0 ? shcPhase : a.beatPhase.clamp(0.0, 1.0);
    } else if (hostBeats) {
      beatPhase = a.beatPhase.clamp(0.0, 1.0);
    } else {
      final rawP =
          a.beatClockState == BeatConfidence.locked || a.bpmConfidence >= 0.34
          ? a.beatPhase
          : a.flywheelPhase;
      beatPhase = rawP.isFinite ? rawP.clamp(0.0, 1.0) : 0.0;
    }

    // Section rate: host wire value in group mode, else shared SectionLevel.
    final resolvedSection = hostBeats && hostSection != null
        ? hostSection
        : (sec != null ? sec.rawDynRate : DynRate.normal);

    final energy = a.energyLevel.clamp(0.0, 1.0);
    final bands = a.raw.bands;
    final subBass = bands.isNotEmpty ? bands[0].clamp(0.0, 1.0) : 0.0;
    final lowBand = bands.length >= 2
        ? ((bands[0] + bands[1]) * 0.5).clamp(0.0, 1.0)
        : subBass;
    final highBand = bands.length >= 5
        ? (0.45 * bands[3] + 0.45 * bands[4] + 0.10 * (bands.length >= 6 ? bands[5] : 0.0))
            .clamp(0.0, 1.0)
        : 0.0;

    // Reset AccentSelector when ShowClock re-anchors (beatIdx jumps backward
    // after a reseed / octave flip / >1 s gap) so pos % 4 never drifts.
    if (useClock &&
        beatIdx >= 0 &&
        _lastAccentBeatIdx >= 0 &&
        beatIdx < _lastAccentBeatIdx) {
      _accentSelector.reset();
      _pendingAccentPos = -1;
      _pendingLowPeak = 0.0;
      _pendingHighPeak = 0.0;
    }
    if (beatIdx >= 0) _lastAccentBeatIdx = beatIdx;

    // Feed shared dual-band AccentSelector (peak-hold across each beat window
    // so anticipated edges still capture the full drum transient).
    final curAccentPos = beatIdx >= 0
        ? (((beatIdx % 4) + 4) % 4)
        : (downbeatEdge
              ? 0
              : (_pendingAccentPos >= 0 ? (_pendingAccentPos + 1) % 4 : 0));
    if (!hostBeats && isConfidentPulse && (lowBand > 0.0 || highBand > 0.0)) {
      if (beatEdge) {
        if (_pendingAccentPos >= 0) {
          _accentSelector.onBeat(
            pos: _pendingAccentPos,
            lowEnergy: _pendingLowPeak,
            highEnergy: _pendingHighPeak,
          );
        }
        _pendingAccentPos = curAccentPos;
        _pendingLowPeak = lowBand;
        _pendingHighPeak = highBand;
      } else if (_pendingAccentPos >= 0) {
        if (lowBand > _pendingLowPeak) _pendingLowPeak = lowBand;
        if (highBand > _pendingHighPeak) _pendingHighPeak = highBand;
      }
    }

    final accentMask = hostBeats ? 0 : _accentSelector.mask;
    final isAccentBeat = hostBeats
        ? (beatEdge && (hostAccent ?? downbeatEdge))
        : (accentMask != 0
              ? (beatEdge && ((accentMask & (1 << curAccentPos)) != 0))
              : downbeatEdge);
    final barBeatPos = useClock && clock.pos >= 0
        ? clock.pos % beatsPerBar
        : a.beatInBar;
    final isSecondaryAccent = !hostBeats &&
        accentMask == 0 &&
        beatEdge &&
        !downbeatEdge &&
        beatsPerBar == 4 &&
        barBeatPos == 2;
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

    // fe_start_calm_s: the first grid beat after the release ends the steps.
    // Basic reads the same clock and ends them on its own change.
    final stepRecent = clock?.startStepRecent(nowMs) ?? false;
    if (tickClock && useClock && clock.beatThisFrame && !stepRecent) {
      clock.endStartSteps();
    }

    final frame = MusicalFrame(
      nowMs: nowMs,
      isSilent: isSilent,
      isConfidentPulse: isConfidentPulse,
      beatEdge: beatEdge,
      downbeatEdge: downbeatEdge,
      // issue-150: with the shared state on, the drop detector shows nothing;
      // the effects react to [ShowState.hit] and the level.
      dropEdge: dropEdge && showState == null,
      // With the grid on, the flywheel's smoothed tempo: the effects pick
      // their stride from it (Pulse sharp 1/2 at 140, Flash 1/2/4), and the
      // raw published bpm wobbling across a threshold flips the stride.
      bpm: a.smcActive && !useClock && !hostBeats && a.bpm.isFinite && a.bpm > 0
          ? a.bpm.clamp(0.0, 300.0)
          : (useClock && clock.bpm > 0
              ? clock.bpm.clamp(0.0, 300.0)
              : (_grid.enabled && _grid.bpm > 0
                  ? _grid.bpm.clamp(0.0, 300.0)
                  : (a.bpm.isFinite ? a.bpm.clamp(0.0, 300.0) : 0.0))),
      barPhase: barPhase,
      energy: energy,
      subBass: subBass,
      lowBand: lowBand,
      highBand: highBand,
      spectralCentroid: centroid,
      brightnessEnv: _smoothBrt.clamp(0.0, 1.0),
      leadMs: useClock ? clock.leadMs : 0.0,
      beatIdx: beatIdx,
      beatPhase: beatPhase,
      bpmConfidence: a.bpmConfidence.isFinite
          ? a.bpmConfidence.clamp(0.0, 1.0)
          : 0.0,
      section: resolvedSection,
      accentMask: accentMask,
      hasSharedAccent: !hostBeats,
      kickParity: hostBeats ? -1 : _accentSelector.kickParity,
      kickPos: hostBeats ? -1 : _accentSelector.kickPos,
      isAccentBeat: isAccentBeat,
      isSecondaryAccent: isSecondaryAccent,
      isHostBeat: hostBeats,
      clockBeat: hostHold
          ? false
          : hostBeats
          ? (!isSilent && a.isBeat)
          : a.smcActive && !useClock
          ? (!isSilent && a.smcScreenBeatEdge)
          : (useClock && !isSilent && clock.beatThisFrame),
      clockStrideEdge: !hostHold &&
          !hostBeats &&
          !isSilent &&
          (a.smcActive && !useClock
              ? a.smcScreenBeatEdge
              : (useClock && clock.strideEdgeThisFrame)),
      clockLeading: a.smcActive || useClock,
      fastPace: useClock && clock.fastPace,
      startHold:
          !hostBeats && ((clock?.startHolding ?? false) || stepRecent),
      startStep: !hostBeats && (clock?.startStepNow ?? false),
      isPreDropBreath: !isSilent && a.isPreDropBreath,
      show: showState,
      unifiedState: ums,
      smcActive: a.smcActive,
      torchBeatEdge: isConfidentPulse &&
          (a.smcActive && !useClock ? a.smcTorchBeatEdge : beatEdge),
      torchPhase: a.smcActive && !useClock ? a.smcTorchPhase : beatPhase,
    );
    _lastFrame = frame;
    return frame;
  }

  /// Clear dynamic audio history and envelopes; preserves remote config.
  void reset() {
    _noiseGate.reset();
    _pulseState.reset();
    _grid.reset();
    _accentSelector.reset();
    _pendingAccentPos = -1;
    _lastAccentBeatIdx = -1;
    _pendingLowPeak = 0.0;
    _pendingHighPeak = 0.0;
    _dropPendingMs = -1;
    _lastMs = -1;
    _smoothBrt = 0.65;
    _lastFrame = null;
  }
}
