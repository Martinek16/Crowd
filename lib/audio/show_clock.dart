import 'fast_pace.dart';
import 'steady_pace.dart';
import 'dart:math';

import 'package:crowd/core/dsp_params.dart';

import 'adaptive_fire_lead.dart';
import 'antiphase_guard.dart';
import 'audio_analyzer.dart' show AnalyzedAudio;
import 'bar_cadence.dart';
import 'beat_clock.dart' show BeatConfidence;
import 'onset_peak_goff.dart';
import 'onset_phase_tracker.dart';
import 'phase_resolver.dart';
import 'phase_source_selector.dart';

/// Where the show's beat is: Basic's beat chain, as one object (issue-123).
///
/// Motivation (iPhone 12, build 156, in-session A/B): the copy of Basic's
/// flywheel that Pulse and Flash got in issue-117 (`EffectBeatGrid`,
/// `egb_enabled`) fixed their uneven rhythm — Pulse bad windows 91 % -> 27 %,
/// Flash uneven 90 % -> 8 % — but off-the-beat rose: Pulse 3.5 % -> 12.7 %,
/// Flash 30 % -> 79 % (sessions c850bb1e / acdf315c). In acdf315c (B arm,
/// 134 BPM, half beat 224 ms) Flash's hearing offsets are spread flat from
/// -221 to +248 ms: the copy has the period but not the phase. It lacks the
/// phase trackers, the anti-phase test and PhaseResolver that keep Basic on
/// the beat, and it fires with lead 0.
///
/// So the chain itself moves here, out of `SwapEffect`, verbatim:
/// [BarCadence] (symmetry guard on), [AntiphaseGuard], the four
/// [OnsetPhaseTracker]s, [PhaseSourceSelector], [PhaseResolver], [KickEdge]
/// and the in-scope / coast / searching bookkeeping. Basic still drives it at
/// the same call sites with the same inputs ([tickBasic]); the swap log on the
/// goldens is bit-identical (test/features/visualizer/swap_log_golden_test).
///
/// While another effect is on screen and `shc_enabled` is on, the
/// MusicalConductor drives it with [tickStandalone]: Basic's in-scope rule
/// (`cm_min_conf`, `cm_drifting`) without its colour snaps, silence from the
/// conductor's noise gate. The same objects keep running, so the phase
/// carries across an effect switch both ways. Every tick publishes the beat
/// outputs ([beatThisFrame], [lastBeatMs], [pos], [onDownbeat], [bpm],
/// [leadMs], [source], [nextBeatMs]); a beat edge comes [leadMs] before the
/// beat it names, as Basic's swaps do.
///
/// Pure Dart, injected time (`nowMs`), no wall clock.
class ShowClock {
  final BarCadence _bar = BarCadence()
    ..strideCap = true
    ..symmetryGuard = true;
  final AntiphaseGuard _antiphase = AntiphaseGuard();

  /// `fe_fast_pace` (issue-147, dark): every beat in loud, fast, sure music,
  /// for whichever effect is on screen.
  final FastPace _fastPace = FastPace();
  bool _fastSet = false;
  int _anchorSeen = 0;
  final SteadyPace _steady = SteadyPace();
  bool _steadyGuard = false;
  bool get steadyPace => _steady.enabled;

  /// `fe_start_wait_s` (issue-164, dark): at the start of a show, while the
  /// on-device model has not named a tempo yet, change every 4 beats. The
  /// value is how long to wait for it at most; 0 = off.
  double _startWaitMs = 0;
  // A model that is loaded answers within this; the pace is left alone until
  // then, so a normal start does not go slow and back.
  static const int _startGraceMs = 6000;
  bool _modelTempo = false;
  bool _modelSeen = false;
  int _firstRunMs = -1;

  /// `fe_start_calm_s` (issue-171, dark): at the start of a show hold the
  /// changes until sure model readings and the published tempo (or its half or
  /// double) have agreed for [_startSureMs], at most this long from the first
  /// frame. 0 = off.
  double _startCalmMs = 0;

  /// `fe_start_step_ms`: while held, one change every this long, on a clear hit
  /// if one comes just before it is due. 0 = hold the first colour instead.
  double _startStepMs = 1000;
  int _stepLastMs = -1;
  int _stepSoundFromMs = -1;
  int _stepFrameMs = -1;
  bool _stepNow = false;
  bool _stepOver = false;
  double _stepPrevOnset = 0;
  static const double _stepHitLevel = 0.5;
  static const double _stepSoundRms = 0.005;
  static const int _stepHitEarlyMs = 150;
  static const int _stepFirstMs = 600;

  /// Shortest gap, in steps, at the handover to the grid.
  static const double _stepMinGap = 0.75;
  static const double _stepLate = 1.35;
  int _startCalmFromMs = -1;
  bool _startCalmDone = false;
  static const double _startSureConf = 0.5;
  static const double _startSureTol = 0.06;
  static const int _startSureMs = 1000;
  int _startSureFromMs = -1;
  int _startSureLastMs = -1;
  double _startSureBpm = 0;

  /// The master clock leads (`smc_enabled`): this object then only counts its
  /// beats, for every effect alike. [forTorch]: the light is the torch, which
  /// needs its own switch-on time on top of the lead.
  bool _master = false;
  bool _masterHold = false;
  bool _masterHasBeat = false;
  bool forTorch = false;
  bool get masterLeads => _master;

  /// The shared state wants a change every four beats (`scg_enabled`).
  bool slowPace = false;
  bool get masterHasBeat => _masterHasBeat;

  /// The start is held by the master clock: no beat yet, the colour breathes.
  bool get masterHolding => _masterHold;

  /// True while the start of the show is held: no tempo is sure yet.
  bool get startHolding =>
      _masterHold ||
      _startCalmMs > 0 &&
      _modelTempo &&
      _startCalmFromMs >= 0 &&
      !_startCalmDone;

  /// This frame is one of the even start steps: every effect changes on it.
  bool get startStepNow => _stepNow;

  /// A grid change now would double up with the start step just made.
  bool startStepRecent(int nowMs) =>
      _stepLastMs >= 0 &&
      nowMs - _stepLastMs < _stepMinGap * _startStepMs;

  /// The grid made its first change after the release: the steps are over.
  void endStartSteps() {
    if (_startCalmDone) _stepOver = true;
  }

  void _startStep(AnalyzedAudio a, int nowMs) {
    if (nowMs == _stepFrameMs) return;
    _stepFrameMs = nowMs;
    _stepNow = false;
    final hit =
        a.gatedOnset >= _stepHitLevel && _stepPrevOnset < _stepHitLevel;
    _stepPrevOnset = a.gatedOnset;
    if (_startStepMs <= 0 || _startCalmMs <= 0 || !_modelTempo || _stepOver) {
      return;
    }
    if (_startCalmDone && _stepLastMs < 0) {
      _stepOver = true;
      return;
    }
    if (a.raw.rms < _stepSoundRms) return;
    if (_stepSoundFromMs < 0) _stepSoundFromMs = nowMs;
    final bool fire;
    if (_stepLastMs < 0) {
      fire = hit || nowMs - _stepSoundFromMs >= _stepFirstMs;
    } else if (_startCalmDone) {
      // Released: one more step, on a beat of the fresh grid, which counts on
      // from it. Without a beat in time it goes by itself.
      final since = nowMs - _stepLastMs;
      fire = since >= _stepLate * _startStepMs ||
          (_beatThisFrame && since >= _stepMinGap * _startStepMs);
      if (fire) _stepOver = true;
    } else {
      final since = nowMs - _stepLastMs;
      fire = since >= _startStepMs ||
          (hit && since >= _startStepMs - _stepHitEarlyMs);
    }
    if (fire) {
      _stepNow = true;
      _stepLastMs = nowMs;
    }
  }

  /// True while every beat is a change.
  bool get fastPace =>
      _steady.enabled ? _steady.stride == 1 : _fastPace.active;
  final OnsetPhaseTracker _onsetPhase = OnsetPhaseTracker();
  // Shadow candidates for the onset signal (2026-09-26), never steer:
  // gated OSF, native isBeat impulses, native raw bass magnitude.
  final OnsetPhaseTracker _opOsf = OnsetPhaseTracker()..useRise = false;
  final OnsetPhaseTracker _opNatBeat = OnsetPhaseTracker()..useRise = false;
  final OnsetPhaseTracker _opBass = OnsetPhaseTracker();
  // bl_phase_live: which of the above (or the PLL, or nobody) drives BarCadence.
  final PhaseSourceSelector _phaseSel = PhaseSourceSelector();
  // bl_pr: the any-onset leaders (nb, osf) sit on the "and" half the time on
  // phone audio; PhaseResolver picks their side from the broadband attack.
  // The PLL side stays _antiphase's (bc_antiphase) unless bl_pr_pll is on,
  // in which case PhaseResolver takes sole ownership of 'pll' anti-phase.
  final PhaseResolver _phaseRes = PhaseResolver();
  final KickEdge _kickEdge = KickEdge();

  /// `bl_op_warm` (2026-09-30): feed the phase trackers from the first frame
  /// with a tempo, not only once BarCadence is in scope. Measured (eval, b1 /
  /// t2): in scope at ~3.5 s, the trackers then need 4 beats of history, so
  /// until ~5.8 s the phase came from the native PLL, 190–230 ms off — the
  /// first stable swap came after 6–8 s (work/issue-5.md). The trackers reset
  /// themselves on a > 3 % tempo change, so they are not reset on
  /// "searching" either while this is on.
  bool _opWarm = false;

  // Last frame the chain was in charge — the start of a `bl_coast_ms` window.
  int _activeMs = -1;
  bool _wasInScope = false;
  int _seeds = 0;
  // The current anti-phase test was armed at the end of a coast, so the
  // flywheel phase is a real memory of the old grid and may break a tie.
  bool _apFromCoast = false;
  String _apWhy = 'enter';
  bool _onsetWasTrusted = false;
  bool _coasting = false;
  int _coastStartMs = -1;
  int _lossMs = -1; // grid lost (left scope or a gap); -1 = not pending
  int _lastTickMs = -1;

  /// `shc_enabled` (dark, default OFF): Pulse and Flash read this clock
  /// (MusicalConductor). Basic drives and reads it whatever the flag says.
  bool _enabled = false;

  // Basic's scope inputs for the standalone tick, with their owners' clamps
  // (SwapEffect `cm_drifting`, ColorMetronome `cm_min_conf`).
  bool _scopeDrifting = false;
  double _scopeMinConf = 0.5;

  // The static parts of Basic's fire lead (SwapEffect.sharedFireLeadMs +
  // deviceLeadOffsetMs, bounded like SwapEffect.boundedLead), same keys and
  // clamps.
  double _fireLeadMs = 40;
  double _softAttackLeadMs = 0;
  bool _latCalEnabled = true;
  double _latCalMaxMs = 150;
  double _calLatencyLeadRawMs = 0;

  /// Basic's closed-loop fire lead (issue-123 step 4): ONE loop for the show.
  /// SwapEffect feeds and reads it while Basic is on screen, exactly as it
  /// did with its own instance; it also holds the `afl_min_lead_ms` floor and
  /// the 120 ms ceiling the static lead is bounded by.
  final AdaptiveFireLead adaptiveLead = AdaptiveFireLead();

  /// `shc_lead_auto` (dark, default OFF): while another effect is on screen
  /// the standalone tick feeds [adaptiveLead] with goff samples (Basic's
  /// rule: gated-onset rising edge, or OnsetPeakGoff with `opg_enabled`) and
  /// fires with Basic's full lead ([standaloneLeadMs]) instead of the static
  /// part only. Off: the static lead, and the loop is Basic's alone.
  bool _leadAuto = false;
  // `se_lead_auto_enabled`, SwapEffect's switch for the same loop.
  bool _seLeadAuto = true;

  /// `shc_nat_phase_bias_ms` (dark, default 0.0, clamp -60..60, issue-127):
  /// additive grid-phase advance (ms) applied in [ShowClock._run] when
  /// `a.bpmSourceIsNative` is true. Positive values advance `gridPhase` so
  /// `grid_beat` lands earlier, shifting `hoffr50` (`t_onset - grid_beat`)
  /// positive (e.g. +30 ms moves measured `-30 ms` on native-driven windows
  /// toward `0 ms` across Basic, Pulse, and Flash). 0.0 = off, bit-identical.
  double _natPhaseBiasMs = 0.0;
  /// `bml_phase_src` (dark, default OFF): when on-device BeatML is
  /// active (`a.bmlActive`), steer BarCadence directly from BeatML's neural beat
  /// phase (`a.beatPhase`) instead of the competing legacy onset trackers
  /// (`bass`/`osf`/`nb`/`b01`). Eliminates mid-window `bl_ps` switches and
  /// phase drift across Basic, Pulse, and Flash.
  bool _bmlPhaseSrc = false;
  bool get bmlPhaseSrc => _bmlPhaseSrc;
  final OnsetPeakGoff _peakGoff = OnsetPeakGoff();
  double _prevGatedOnset = 0;

  // Published beat (every tick).
  bool _beatThisFrame = false;
  // Basic's colour-swap edge (BarCadence stride edge) of the last tick, for
  // effects that follow Basic's cadence exactly (issue-134, Flash
  // `fe_basic_cadence`).
  bool _strideEdgeThisFrame = false;
  int _lastBeats = 0;
  int _pos = -1;
  int _bpb = 4;
  bool _anchored = false;
  int _pubSeeds = 0;
  int _pubResumes = 0;
  int _lastPublishMs = -1;
  double _leadMs = 0;

  // What the last tick decided (read by Basic right after it).
  ShowClockMode _mode = ShowClockMode.none;
  bool _live = false;
  String _liveSrc = '';
  bool _onsetSteer = false;
  bool _pllTrusted = false;
  bool _coastStarted = false;
  int _coastedMs = 0;
  int _coastExpiredMs = -1;

  bool get enabled => _enabled;
  bool get leadAuto => _leadAuto;
  double get natPhaseBiasMs => _natPhaseBiasMs;

  /// This device's measured input latency (ms); the screen sets it as it sets
  /// SwapEffect's. Non-finite reads as 0.
  set calibrationLatencyLeadMs(double v) {
    _calLatencyLeadRawMs = v.isFinite ? v : 0.0;
  }

  /// The static parts of Basic's lead (ms): `se_fire_lead_ms` +
  /// `bl_soft_attack_lead_ms` (non-bass source) + the device calibration,
  /// bounded [`afl_min_lead_ms`, 120]. The standalone tick's lead while
  /// `shc_lead_auto` is off (see [standaloneLeadMs]).
  double get staticLeadMs {
    var lead = _fireLeadMs;
    if (_softAttackLeadMs > 0.0 &&
        _phaseSel.source != 'bass' &&
        _phaseSel.source != 'b01') {
      lead += _softAttackLeadMs;
    }
    if (_latCalEnabled) {
      lead += _calLatencyLeadRawMs.clamp(-30.0, _latCalMaxMs);
    }
    return lead.clamp(adaptiveLead.minLeadMs, adaptiveLead.maxLeadMs);
  }

  /// The lead the standalone tick fires with (ms): [staticLeadMs] while
  /// `shc_lead_auto` is off; with it Basic's own sum — the closed loop
  /// (`se_lead_auto_enabled`), the soft-attack part and the device
  /// calibration, bounded like SwapEffect.boundedLead. Basic's quiet-level
  /// boost (`afl_quiet_boost`, off on the live row) is not in it.
  double get standaloneLeadMs {
    if (!_leadAuto) return staticLeadMs;
    var lead = _seLeadAuto
        ? adaptiveLead.effectiveLead(_fireLeadMs)
        : _fireLeadMs;
    if (_softAttackLeadMs > 0.0 &&
        _phaseSel.source != 'bass' &&
        _phaseSel.source != 'b01') {
      lead += _softAttackLeadMs;
    }
    if (_latCalEnabled) {
      lead += _calLatencyLeadRawMs.clamp(-30.0, _latCalMaxMs);
    }
    return lead.clamp(adaptiveLead.minLeadMs, adaptiveLead.maxLeadMs);
  }

  /// Basic's goff sample for one frame (SwapEffect's rule, same sign): the
  /// grid-vs-onset offset in ms on a gated-onset rising edge (or the
  /// OnsetPeakGoff peak), null otherwise. Feeds [adaptiveLead].
  double? _sampleGoff(AnalyzedAudio a, int nowMs) {
    final onsetEdge = a.gatedOnset >= 0.5 && _prevGatedOnset < 0.5;
    _prevGatedOnset = a.gatedOnset;
    if (a.beatClockState == BeatConfidence.searching || !(a.bpm > 0)) {
      _peakGoff.reset();
      return null;
    }
    final beatMs = 60000.0 / a.bpm;
    final peakToNext = _peakGoff.onFrame(
      onset: a.gatedOnset,
      msToNextBeat: a.msToNextBeat,
      nowMs: nowMs.toDouble(),
      beatMs: beatMs,
    );
    final double? toNext = _peakGoff.enabled
        ? peakToNext
        : (onsetEdge && a.msToNextBeat > 0 ? a.msToNextBeat : null);
    if (toNext == null) return null;
    final offset = toNext <= beatMs / 2 ? toNext : -(beatMs - toNext);
    adaptiveLead.addSample(offset, beatMs: beatMs);
    return offset;
  }

  /// A flywheel beat was published by the tick at [lastTickMs].
  bool get beatThisFrame => _beatThisFrame;

  /// True on the frame Basic would swap colour: BarCadence's stride edge
  /// (in scope or coasting), the same rule and stride Basic uses. Only
  /// meaningful on the frame of the last tick (see [lastTickMs]).
  bool get strideEdgeThisFrame => _strideEdgeThisFrame;

  /// When the last beat is heard (its fire instant + [leadMs]), -1 none.
  double get lastBeatMs => _bar.lastBeatMs;

  /// Beats since the bar-aligned anchor (0 = a downbeat), -1 before any.
  int get pos => _pos;

  /// The beat just published starts a bar (anchored count only).
  bool get onDownbeat => _anchored && _pos % _bpb == 0;

  /// The flywheel's smoothed tempo (0 before the first seed).
  double get bpm => _bar.anchorBpm;

  /// The lead the last tick fired with (ms).
  double get leadMs => _leadMs;

  /// What steers the phase: a tracker (`bass`, `b01`, `osf`, `nb`), `pll`,
  /// `free`, `op` (bl_onset_phase), `fly` (coasting), '' (not leading).
  String get source => switch (_mode) {
    ShowClockMode.none => '',
    ShowClockMode.coast => 'fly',
    ShowClockMode.inScope =>
      _live ? _liveSrc : (_onsetSteer ? 'op' : PhaseSourceSelector.pll),
  };

  /// When the next beat is due to be heard (ms), -1 when not running.
  double get nextBeatMs => _bar.running ? _bar.nextFireMs + _leadMs : -1;

  /// Continuous fire-aligned beat phase `[0, 1)` at [nowMs] in the clock's own
  /// time base (`0.0` = exact fire instant when [pos] increments), or `-1.0`
  /// when not leading. Aligned to `_bar.nextFireMs` (not the heard beat
  /// `nextBeatMs`) so Pulse v2's core phase wraps to `0.0` at the exact
  /// instant [pos] increments and a ring spawns — never jumping backward
  /// `leadMs` later.
  double beatPhaseAt(int nowMs) {
    final bpm = _bar.anchorBpm;
    if (!leading || !_bar.running || !bpm.isFinite || bpm <= 0) return -1.0;
    final beatMs = 60000.0 / bpm;
    final nextFire = _bar.nextFireMs;
    if (!nextFire.isFinite || nextFire < 0) return -1.0;
    var d = nextFire - nowMs.toDouble();
    if (d < 0) d += beatMs * (-d / beatMs).ceil();
    d = d.clamp(0.0, beatMs);
    return (1.0 - d / beatMs).clamp(0.0, 1.0);
  }

  int get lastTickMs => _lastTickMs;

  /// The syncTick beat fields from this clock (issue-123 step 4), or null
  /// when it has no beat to send (not leading, no tempo, a stale tick).
  ///
  /// The clock runs on [tickAudioMs] (the audio timestamp with
  /// `se_audio_clock`), the payload on wall time: the last tick happened at
  /// wall [tickWallMs], so "now" in the clock's base is [tickAudioMs] +
  /// ([wallNowMs] - [tickWallMs]) — the epoch of the audio clock drops out.
  /// [msToNext] is to the next HEARD beat: between a fire edge and the beat
  /// it names, [nextBeatMs] already names the beat after it, while
  /// [lastBeatMs] is still ahead. [phase] = 1 - msToNext / beat.
  ({double msToNext, double phase})? syncFields({
    required int tickAudioMs,
    required int tickWallMs,
    required int wallNowMs,
  }) {
    final bpm = _bar.anchorBpm;
    if (!leading ||
        _lastTickMs < 0 ||
        tickAudioMs != _lastTickMs ||
        !bpm.isFinite ||
        bpm <= 0) {
      return null;
    }
    final beatMs = 60000.0 / bpm;
    final age = wallNowMs - tickWallMs;
    if (age < 0 || age > beatMs) return null;
    final clockNow = (tickAudioMs + age).toDouble();
    final last = _bar.lastBeatMs;
    final nextHeard = last > clockNow ? last : nextBeatMs;
    if (!nextHeard.isFinite || nextHeard < 0) return null;
    var d = nextHeard - clockNow;
    if (d < 0) d += beatMs * (-d / beatMs).ceil();
    d = d.clamp(0.0, beatMs);
    return (msToNext: d, phase: (1.0 - d / beatMs).clamp(0.0, 1.0));
  }

  /// The chain led on the last tick: in scope or coasting.
  bool get leading => _mode != ShowClockMode.none;

  /// The flywheel. Basic sets its stride inputs (`sectionStride`,
  /// `overrideCapMs`, `strideOverride`, `calm`) and colour snaps on it.
  BarCadence get barCadence => _bar;
  AntiphaseGuard get antiphase => _antiphase;
  PhaseResolver get phaseResolver => _phaseRes;
  OnsetPhaseTracker get onsetPhase => _onsetPhase;
  OnsetPhaseTracker get opOsf => _opOsf;
  OnsetPhaseTracker get opNatBeat => _opNatBeat;
  OnsetPhaseTracker get opBass => _opBass;

  /// The phase source the selector holds (`bass`, `b01`, `nb`, `osf`, `pll`,
  /// `free`, or '' before the first selection).
  String get phaseSource => _phaseSel.source;
  bool get opWarm => _opWarm;

  /// Last frame in scope, -1 never.
  int get activeMs => _activeMs;
  String get apWhy => _apWhy;
  int get lossMs => _lossMs;
  void clearLoss() => _lossMs = -1;

  ShowClockMode get mode => _mode;
  bool get live => _live;
  String get liveSrc => _liveSrc;
  bool get onsetSteer => _onsetSteer;
  bool get pllTrusted => _pllTrusted;

  /// This tick started a coast (`coast_start`).
  bool get coastStarted => _coastStarted;

  /// In scope this tick: how long the coast that just ended ran (0 none).
  int get coastedMs => _coastedMs;

  /// Out of scope this tick: a coast ran out after this many ms (-1 none).
  int get coastExpiredMs => _coastExpiredMs;

  /// The clock's own keys. A missing or non-numeric key keeps its value,
  /// except `bl_symmetry_guard` / `bl_stride_cap`, which fall back to ON as
  /// they did in SwapEffect (the flywheel is tuned exactly like Basic's).
  /// Applied by the screen AND by SwapEffect (same map, idempotent), so the
  /// clock is configured whichever effect was created first.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'shc_enabled') ?? _enabled;
    _fastPace.applyRemoteConfig(cfg);
    _steady.applyRemoteConfig(cfg);
    _steadyGuard = cfgBool(cfg, 'fe_steady_tempo_guard') ?? _steadyGuard;
    _bar.guardInSection = _steadyGuard && _steady.enabled;
    _startWaitMs =
        1000 * (_num(cfg, 'fe_start_wait_s', 0.0, 60.0) ?? _startWaitMs / 1000);
    _modelTempo = cfgBool(cfg, 'bml_tempo_src') ?? _modelTempo;
    _startCalmMs = 1000 *
        (_num(cfg, 'fe_start_calm_s', 0.0, 15.0) ?? _startCalmMs / 1000);
    // 0 holds; under 500 ms Pulse could ring more than 3 times a second.
    final step = _num(cfg, 'fe_start_step_ms', 0.0, 3000.0) ?? _startStepMs;
    _startStepMs = step <= 0 ? 0 : max(step, 500);
    _scopeDrifting = cfgBool(cfg, 'cm_drifting') ?? _scopeDrifting;
    _scopeMinConf = _num(cfg, 'cm_min_conf', 0.0, 1.0) ?? _scopeMinConf;
    _fireLeadMs = _num(cfg, 'se_fire_lead_ms', 0.0, 120.0) ?? _fireLeadMs;
    _softAttackLeadMs =
        _num(cfg, 'bl_soft_attack_lead_ms', 0.0, 50.0) ?? _softAttackLeadMs;
    _latCalEnabled = cfgBool(cfg, 'se_lat_cal_enabled') ?? _latCalEnabled;
    _latCalMaxMs = _num(cfg, 'se_lat_cal_max_ms', 0.0, 400.0) ?? _latCalMaxMs;
    _leadAuto = cfgBool(cfg, 'shc_lead_auto') ?? _leadAuto;
    _seLeadAuto = cfgBool(cfg, 'se_lead_auto_enabled') ?? _seLeadAuto;
    _natPhaseBiasMs =
        _num(cfg, 'shc_nat_phase_bias_ms', -60.0, 60.0) ?? _natPhaseBiasMs;
    _bmlPhaseSrc = cfgBool(cfg, 'bml_phase_src') ?? _bmlPhaseSrc;
    // The loop's own keys, with SwapEffect's clamps (it applies the same map
    // to the same object; idempotent).
    adaptiveLead.minLeadMs =
        _num(cfg, 'afl_min_lead_ms', -80.0, 120.0) ?? adaptiveLead.minLeadMs;
    adaptiveLead.targetTotalEarlyMs =
        _num(cfg, 'se_lead_target_early_ms', 40.0, 140.0) ??
        adaptiveLead.targetTotalEarlyMs;
    adaptiveLead.lagEnabled =
        cfgBool(cfg, 'afl_lag_enabled') ?? adaptiveLead.lagEnabled;
    adaptiveLead.maxLagMs =
        _num(cfg, 'afl_lag_max_ms', 0.0, 120.0) ?? adaptiveLead.maxLagMs;
    adaptiveLead.sampleWindowFrac =
        _num(cfg, 'afl_window_frac', 0.0, 0.5) ?? adaptiveLead.sampleWindowFrac;
    adaptiveLead.slowAlpha =
        _num(cfg, 'afl_slow_alpha', 0.0, 0.04) ?? adaptiveLead.slowAlpha;
    _peakGoff.applyRemoteConfig(cfg);
    _bar.applyRemoteConfig(cfg);
    final sgGuard = (cfg['bl_symmetry_guard'] as num?)?.toDouble();
    if (sgGuard != null) {
      _bar.symmetryGuard = sgGuard >= 0.5;
    } else {
      _bar.symmetryGuard = true;
    }
    final slowBpmOverride = (cfg['bl_slow_bpm'] as num?)?.toDouble();
    if (slowBpmOverride != null) {
      _bar.slowBpm = slowBpmOverride.clamp(60.0, 200.0);
    }
    final fastBpmOverride = (cfg['bl_fast_bpm'] as num?)?.toDouble();
    if (fastBpmOverride != null) {
      _bar.fastBpm = fastBpmOverride.clamp(60.0, 220.0);
    }
    final strideCapOverride = (cfg['bl_stride_cap'] as num?)?.toDouble();
    if (strideCapOverride != null) {
      _bar.strideCap = strideCapOverride >= 0.5;
    } else {
      _bar.strideCap = true;
    }
    final prefStride2 = (cfg['bl_prefer_stride_2'] as num?)?.toDouble();
    if (prefStride2 != null) {
      _bar.preferStride2 = prefStride2 >= 0.5;
    }
    _antiphase.applyRemoteConfig(cfg);
    // Ratio from bc_antiphase_ratio; ON/OFF only from its own key — the
    // guard's own parser reads bc_antiphase, which is 1 on the live row.
    _phaseRes.applyRemoteConfig(cfg);
    _opWarm = cfgBool(cfg, 'bl_op_warm') ?? _opWarm;
    _onsetPhase.applyRemoteConfig(cfg);
    _phaseSel.applyRemoteConfig(cfg);
    _kickEdge.applyRemoteConfig(cfg);
  }

  static double? _num(
    Map<String, dynamic> cfg,
    String key,
    double lo,
    double hi,
  ) {
    final v = cfgDouble(cfg, key);
    return v == null || !v.isFinite ? null : v.clamp(lo, hi);
  }

  void feedTrackers(AnalyzedAudio a, int nowMs) {
    final tNow = nowMs.toDouble();
    _onsetPhase.onBands(nowMs: tNow, bpm: a.bpm, bands: a.raw.bands);
    _opOsf.onFrame(nowMs: tNow, bpm: a.bpm, energy: a.gatedOsf);
    _opNatBeat.onFrame(
      nowMs: tNow,
      bpm: a.bpm,
      energy: (a.raw.nativeIsBeat ?? false) ? 1.0 : 0.0,
    );
    _opBass.onFrame(
      nowMs: tNow,
      bpm: a.bpm,
      energy: a.raw.nativeBassRaw ?? 0.0,
    );
    if (_phaseRes.enabled) {
      _phaseRes.onBands(nowMs: tNow, bpm: a.bpm, bands: a.raw.bands);
    }
  }

  /// Basic's published-grid phase rule: the PLL grid while it is trusted,
  /// the analyzer's flywheel otherwise.
  static bool usesBeatPhase(AnalyzedAudio a) {
    if (a.beatClockState == BeatConfidence.searching) return false;
    // When locked, always use beatPhase — the PLL grid is authoritative.
    // The old 0.42 bar caused flywheelPhase to be used at avg_conf 0.25–0.32,
    // which lets the flywheel drift onto backbeats and produce off-beat swaps.
    if (a.beatClockState == BeatConfidence.locked) return true;
    return a.bpmConfidence >= 0.34;
  }

  static double alignmentPhase(AnalyzedAudio a) =>
      usesBeatPhase(a) ? a.beatPhase : a.flywheelPhase;

  /// Basic's frame of the chain (cm_bar_lock on). [inScope] is Basic's scope
  /// test, [pllOk] its native-vs-published tempo check (only read in scope),
  /// [leadMs] the lead its chain fires with, [calm] its NO PULSE state.
  /// Basic sets the stride inputs on [barCadence] before an in-scope tick.
  /// Returns true on a stride edge (in scope or coasting); [mode] says which.
  bool tickBasic({
    required AnalyzedAudio a,
    required int nowMs,
    required bool inScope,
    required bool pllOk,
    required double leadMs,
    required bool calm,
  }) {
    _guardJump(nowMs);
    _lastTickMs = nowMs;
    final edge = _run(
      a: a,
      nowMs: nowMs,
      inScope: inScope,
      pllOk: pllOk,
      leadMs: leadMs,
      calm: calm,
    );
    _strideEdgeThisFrame = edge;
    _publish(a, nowMs, leadMs);
    return edge;
  }

  /// Basic's fast start (before its scope): the flywheel runs on the Dart
  /// tempo with no jumps. Published like any tick, so a switch to Pulse or
  /// Flash mid fast start sees no stale beat count. Returns true on a beat.
  bool tickFastStart({
    required AnalyzedAudio a,
    required int nowMs,
    required double phase,
    required double bpm,
    required double leadMs,
  }) {
    _guardJump(nowMs);
    _lastTickMs = nowMs;
    _mode = ShowClockMode.none;
    final edge = _bar.onFrame(
      nowMs: nowMs.toDouble(),
      phase: phase,
      bpm: bpm,
      leadMs: leadMs,
      jumpAllowed: false,
    );
    _strideEdgeThisFrame = edge;
    _publish(a, nowMs, leadMs);
    return edge;
  }

  /// One frame while Basic is NOT on screen (Pulse / Flash / Flow). Basic's
  /// in-scope rule, no colour snaps, no calm (NO PULSE is the conductor's).
  /// A [silent] frame never reaches the chain, as Basic's rms gate returns
  /// before it. A second tick at the same [nowMs] (by either driver) is a
  /// no-op. Returns [beatThisFrame].
  bool tickStandalone({
    required int nowMs,
    required AnalyzedAudio a,
    required bool silent,
    required double leadMs,
  }) {
    if (nowMs == _lastTickMs) return false;
    if (silent) {
      _beatThisFrame = false;
      _strideEdgeThisFrame = false;
      return false;
    }
    _guardJump(nowMs);
    _lastTickMs = nowMs;
    if (_leadAuto) _sampleGoff(a, nowMs);
    final lead = leadMs.isFinite ? leadMs : 0.0;
    final state = a.beatClockState;
    final inScope =
        state != BeatConfidence.searching &&
        (state == BeatConfidence.locked ||
            (_scopeDrifting && state == BeatConfidence.drifting)) &&
        a.bpmConfidence >= _scopeMinConf;
    if (_opWarm && a.bpm > 0) feedTrackers(a, nowMs);
    final pllOk =
        inScope &&
        BarCadence.tempiAgree(
          a.raw.nativePllBpm ?? a.nativeBpmRaw,
          a.bpm,
          _bar.srcTol,
        );
    _strideEdgeThisFrame = _run(
      a: a,
      nowMs: nowMs,
      inScope: inScope,
      pllOk: pllOk,
      leadMs: lead,
      calm: false,
    );
    _publish(a, nowMs, lead);
    return _beatThisFrame;
  }

  /// Every flywheel beat (grid, free run, coast) with its bar position. The
  /// bar count is anchored once on a downbeat and never realigned
  /// mid-pattern (a realign IS an uneven gap); a stretch out of the lead, a
  /// frame gap > 1 s, a reseed or a coast resume re-anchors it.
  void _publish(AnalyzedAudio a, int nowMs, double leadMs) {
    _leadMs = _master && a.smcLocked ? _masterLead(a) : leadMs;
    _beatThisFrame = false;
    if (_mode == ShowClockMode.none ||
        (_lastPublishMs >= 0 && nowMs - _lastPublishMs > 1000)) {
      _anchored = false;
    }
    _lastPublishMs = nowMs;
    if (_bar.seeds != _pubSeeds || _bar.resumes != _pubResumes) {
      _pubSeeds = _bar.seeds;
      _pubResumes = _bar.resumes;
      _anchored = false;
    }
    final beats = _bar.beats;
    if (beats == _lastBeats) return;
    _lastBeats = beats;
    _beatThisFrame = true;
    final bpb = a.beatsPerBar > 0 ? a.beatsPerBar : 4;
    _bpb = bpb;
    final upcoming = _upcoming(a, bpb);
    if (!_anchored && upcoming == 0) {
      // Never realigned mid-pattern; only (re)anchored after a gap, reseed
      // or resume, where the beats in between were not counted anyway.
      _anchored = true;
      _pos = 0;
    } else {
      _pos++;
    }
  }

  /// A clock switch (audio <-> wall time) moved time back by more than a
  /// second: the schedule is in the future and would freeze, so start over.
  void _guardJump(int nowMs) {
    if (_lastTickMs >= 0 && nowMs < _lastTickMs - 1000) reset();
  }

  /// The start hold, once per frame. The owner calls it before anything may
  /// change: the fast start returns before the grid ever runs.
  void startFrame(AnalyzedAudio a, int nowMs) {
    // The old trackers take over (no model, no beat in the music): they find
    // their own place, not the master's.
    if (_master && !a.smcActive) _bar.stopMaster();
    _master = a.smcActive;
    _masterHold = a.smcActive && a.smcHold;
    _masterHasBeat = a.smcActive && a.smcLocked;
    if (_master) return;
    _startRelease(a, nowMs);
    _startStep(a, nowMs);
  }

  void _startRelease(AnalyzedAudio a, int nowMs) {
    if (_startCalmDone) return;
    if (_startCalmFromMs < 0 || nowMs < _startCalmFromMs) {
      _startCalmFromMs = nowMs;
    }
    // A reading the model is unsure of says nothing either way.
    final model = a.raw.bmlBpm ?? 0;
    final read = a.bmlActive &&
        (a.raw.bmlConf ?? 0) >= _startSureConf &&
        model > 0 &&
        a.bpm > 0;
    var release = false;
    if (read) {
      final r = a.bpm / model;
      final agrees = (r - 1).abs() <= _startSureTol ||
          (r / 2 - 1).abs() <= _startSureTol ||
          (r * 2 - 1).abs() <= _startSureTol;
      if (!agrees) {
        _startSureFromMs = -1;
      } else {
        // One run, not two lone readings far apart.
        if (_startSureFromMs < 0 ||
            nowMs - _startSureLastMs > _startSureMs ||
            (model / _startSureBpm - 1).abs() > _startSureTol) {
          _startSureFromMs = nowMs;
          _startSureBpm = model;
        }
        _startSureLastMs = nowMs;
        release = nowMs - _startSureFromMs >= _startSureMs;
      }
    }
    if (release) {
      _startCalmDone = true;
      // Nothing measured on the unsure tempo carries over: the grid starts
      // on the next beat.
      if (_startCalmMs > 0 && _modelTempo) _bar.reset();
    } else if (nowMs - _startCalmFromMs >= _startCalmMs) {
      _startCalmDone = true;
    }
  }

  /// Every effect's frame while the master clock leads.
  bool _runMaster(
    AnalyzedAudio a,
    int nowMs, {
    required bool inScope,
    required bool calm,
  }) {
    _coastStarted = false;
    _coastedMs = 0;
    _coastExpiredMs = -1;
    _live = true;
    _liveSrc = 'smc';
    _onsetSteer = false;
    _pllTrusted = true;
    _wasInScope = inScope;
    if (!inScope) {
      _mode = ShowClockMode.none;
      _bar.stopMaster();
      return false;
    }
    _mode = ShowClockMode.inScope;
    _activeMs = nowMs;
    _bar.slow = slowPace;
    _setPace(a, nowMs, calm);
    final beat = forTorch ? a.smcTorchBeat : a.smcScreenBeat;
    final lead = _masterLead(a);
    final beatMs = 60000.0 / a.bpm;
    var toNext = (a.msToNextBeat - lead) % beatMs;
    if (toNext <= 0) toNext += beatMs;
    final bpb = a.beatsPerBar > 0 ? a.beatsPerBar : 4;
    return _bar.onMaster(
      nowMs: nowMs.toDouble(),
      beat: beat,
      bpm: a.bpm,
      msToNext: toNext,
      leadMs: lead,
      barPos: _upcoming(a, bpb),
      barSure: a.smcBarSure,
      beatsPerBar: bpb,
    );
  }

  double _masterLead(AnalyzedAudio a) =>
      forTorch ? a.smcTorchLeadMs : a.smcScreenLeadMs;

  /// The beat fires a lead before it is heard, so the place in the bar that
  /// counts is the UPCOMING beat's (bar_cadence `_onBeat`, same rule).
  static int _upcoming(AnalyzedAudio a, int bpb) => a.beatInBar < 0
      ? -1
      : (a.beatPhase > 0.5 ? a.beatInBar + 1 : a.beatInBar) % bpb;

  /// One pace for every effect; nothing else sets the stride.
  void _setPace(AnalyzedAudio a, int nowMs, bool calm) {
    _fastPace.update(
      nowMs: nowMs.toDouble(),
      rms: a.raw.rms,
      bpm: a.bpm,
      confidence: a.bpmConfidence,
      modelBpm: a.modelRawBpm,
      modelConf: a.modelRawConf,
    );
    if (calm) return;
    _bar.strideOverride = _steady.enabled
        ? _steady.update(
            nowMs: nowMs.toDouble(),
            wanted: _fastPace.active ? 1 : 2,
            bpm: a.bpm,
            confidence: a.bpmConfidence,
          )
        : (_fastPace.active ? 1 : null);
  }

  bool _run({
    required AnalyzedAudio a,
    required int nowMs,
    required bool inScope,
    required bool pllOk,
    required double leadMs,
    required bool calm,
  }) {
    if (_firstRunMs < 0) _firstRunMs = nowMs;
    if (a.bmlActive) _modelSeen = true;
    startFrame(a, nowMs);
    if (_master) return _runMaster(a, nowMs, inScope: inScope, calm: calm);
    _mode = ShowClockMode.none;
    _coastStarted = false;
    _coastedMs = 0;
    _coastExpiredMs = -1;
    // A (re)lock or the end of a coast: test which half of the beat the
    // grid is on before trusting it (bc_antiphase).
    // Also after a frame gap (the rms gate skips silent frames, so a break
    // never shows up as a state change here) and after BarCadence re-seeds
    // on a new tempo — a hard cut keeps the clock locked throughout.
    if (inScope) {
      final gap = _activeMs >= 0 && nowMs - _activeMs > 1000;
      final back = !_wasInScope || gap;
      if (gap && _lossMs < 0) _lossMs = _activeMs;
      if (back || _bar.seeds != _seeds) {
        _apWhy = back ? (gap ? 'gap' : 'enter') : 'seed';
        _antiphase.arm();
        // Only a real coast carries a memory worth siding with: on speech
        // the flywheel merely lags a wandering grid, and siding with it
        // flipped golden n3_speech.dev0 (cadence 1.00 -> 0.86).
        _apFromCoast = back && _bar.running;
      }
    }
    _seeds = _bar.seeds;
    _wasInScope = inScope;
    if (inScope) {
      _activeMs = nowMs;
      if (_kickEdge.onFrame(a.raw.bands, nowMs.toDouble())) {
        _bar.onKick(nowMs: nowMs.toDouble(), leadMs: leadMs);
      }
      final bands = a.raw.bands;
      // Always runs: shadow telemetry (op_*) even with bl_onset_phase off.
      // With bl_op_warm the trackers are fed from the first frame instead.
      if (!_opWarm) feedTrackers(a, nowMs);
      // bl_phase_live: the onset trackers lead when one is confident; the
      // native PLL only while it is live; otherwise nobody (free flywheel).
      // Off: the +77 path below, untouched.
      final live = _phaseSel.enabled;
      final liveSrc = live
          ? _phaseSel.select(
              nowMs: nowMs.toDouble(),
              bpm: a.bpm,
              pllOk: _phaseSel.pllLive(
                nativeConf: a.raw.nativeTempoConf ?? 0.0,
                pllBpm: a.raw.nativePllBpm ?? a.nativeBpmRaw,
                bpm: a.bpm,
              ),
              nativeConf: a.raw.nativeTempoConf ?? 0.0,
              conf: {
                'nb': _opNatBeat.confidence,
                'b01': _onsetPhase.confidence,
                'osf': _opOsf.confidence,
                'bass': _opBass.confidence,
              },
            )
          : '';
      final entered = _phaseSel.takeEntered();
      final trackerSwitched = _phaseSel.takeTrackerSwitched();
      final bassBacked = liveSrc == 'bass' || liveSrc == 'b01';
      if (live && entered) {
        _bar.snapNextObservation();
      } else if (live &&
          _phaseSel.trackerSnapEnabled &&
          trackerSwitched &&
          bassBacked) {
        _bar.snapNextObservation(phaseOnly: true);
      }
      final onsetSteer = !live && _onsetPhase.enabled && _onsetPhase.steering;
      if (onsetSteer && !_onsetWasTrusted) {
        _bar.snapNextObservation();
      }
      _onsetWasTrusted = onsetSteer;
      final pllPhase = _antiphase.onFrame(
        phase: alignmentPhase(a),
        bpm: a.bpm,
        energy: bands.length >= 2 ? bands[0] + bands[1] : 0.0,
        flywheelPhase: _apFromCoast
            ? _bar.flywheelPhase(nowMs.toDouble(), leadMs)
            : null,
      );
      // Onset phase while it is confident; otherwise the +77 path (PLL
      // phase through the anti-phase test), never a free run.
      final liveTracker = switch (liveSrc) {
        'nb' => _opNatBeat,
        'b01' => _onsetPhase,
        'osf' => _opOsf,
        'bass' => _opBass,
        _ => null,
      };
      final prOwnsPll = _phaseRes.enabled &&
          live &&
          liveSrc == 'pll' &&
          _phaseRes.appliesTo(liveSrc);
      final useBmlPhase = _bmlPhaseSrc && a.bmlActive;
      if (useBmlPhase && a.gridAnchor > _anchorSeen) _bar.snapNextObservation();
      _anchorSeen = a.gridAnchor;
      var gridPhase = useBmlPhase
          ? a.beatPhase
          : (liveTracker != null
              ? _phaseSel.corrected(liveSrc, liveTracker.phase, a.bpm)
              : (onsetSteer
                  ? _onsetPhase.phase
                  : (prOwnsPll ? alignmentPhase(a) : pllPhase)));
      if (!useBmlPhase && _phaseRes.enabled && live) {
        _phaseRes.noteLeader(liveSrc, a.bpm);
        if (_phaseRes.appliesTo(liveSrc)) {
          gridPhase = _phaseRes.resolve(
            nowMs: nowMs.toDouble(),
            bpm: a.bpm,
            leaderPhase: gridPhase,
          );
        }
        // A side change is a pure phase step: never period evidence.
        if (_phaseRes.takeFlipped() && !calm) {
          _bar.snapNextObservation(phaseOnly: true);
        }
      }
      if (!useBmlPhase && _natPhaseBiasMs != 0.0 && a.bpmSourceIsNative && a.bpm > 0) {
        final beatMs = 60000.0 / a.bpm;
        gridPhase = (gridPhase + _natPhaseBiasMs / beatMs) % 1.0;
        if (gridPhase < 0) gridPhase += 1.0;
      }
      final pllTrusted = useBmlPhase
          ? true
          : (live
              ? liveSrc != PhaseSourceSelector.none
              : onsetSteer || !_bar.srcConsistency || pllOk);
      _fastPace.update(
        nowMs: nowMs.toDouble(),
        rms: a.raw.rms,
        bpm: a.bpm,
        confidence: a.bpmConfidence,
        modelBpm: a.modelRawBpm,
        modelConf: a.modelRawConf,
      );
      if (_steady.enabled && !calm) {
        // One pace for every effect; nothing else sets the stride.
        _bar.sectionStride = true;
        final stride = _steady.update(
          nowMs: nowMs.toDouble(),
          wanted: _fastPace.active ? 1 : 2,
          bpm: a.bpm,
          confidence: a.bpmConfidence,
        );
        final age = nowMs - _firstRunMs;
        final waiting = _modelTempo &&
            !_modelSeen &&
            age >= _startGraceMs &&
            age < _startWaitMs;
        _bar.strideOverride = waiting ? 4 : stride;
      } else if (_fastPace.active && !calm) {
        // Basic rewrites both every frame; the standalone path keeps what was
        // last set, so it is taken back below.
        if (_bar.strideOverride == null) {
          _bar.sectionStride = true;
          _bar.strideOverride = 1;
          _fastSet = true;
        }
      } else if (_fastSet) {
        _fastSet = false;
        if (_bar.strideOverride == 1) _bar.strideOverride = null;
      }
      final edge = _bar.onFrame(
        pllTrusted: pllTrusted,
        nowMs: nowMs.toDouble(),
        phase: gridPhase,
        bpm: a.bpm,
        leadMs: leadMs,
        beatInBar: a.beatInBar,
        beatsPerBar: a.beatsPerBar,
        jumpAllowed:
            a.bpmConfidence >=
            (calm ? min(_bar.jumpMinConf, 0.50) : _bar.jumpMinConf),
        accentCycle: a.accentCycle,
        accentPhase: a.accentPhase,
        accentContrast: a.accentContrast,
      );
      _mode = ShowClockMode.inScope;
      _live = useBmlPhase ? true : live;
      // Logged as the phase source; the webapp reads it under this name.
      _liveSrc = useBmlPhase ? 'btl' : liveSrc;
      _onsetSteer = onsetSteer;
      _pllTrusted = pllTrusted;
      _coastedMs = _coasting ? nowMs - _coastStartMs : 0;
      _coasting = false;
      return edge;
    }
    // bl_coast_ms: no grid for a moment (searching, low confidence) — the
    // flywheel keeps the last tempo instead of handing the colour back to
    // the old path. Only after the window runs out does it reset.
    if (_bar.coastMs > 0 &&
        _bar.running &&
        _activeMs >= 0 &&
        nowMs - _activeMs < _bar.coastMs) {
      if (!_coasting) {
        _coasting = true;
        _coastStartMs = nowMs;
        if (_lossMs < 0) _lossMs = nowMs;
        _coastStarted = true;
      }
      _mode = ShowClockMode.coast;
      return _bar.coast(nowMs.toDouble());
    }
    if (_coasting) {
      _coasting = false;
      _coastExpiredMs = nowMs - _coastStartMs;
    }
    if (_wasInScope && _lossMs < 0) _lossMs = nowMs;
    if (a.beatClockState == BeatConfidence.searching) {
      _bar.reset();
      _antiphase.reset();
      if (!_opWarm) {
        _onsetPhase.reset();
        _opOsf.reset();
        _opNatBeat.reset();
        _opBass.reset();
        _phaseRes.reset();
      }
      _phaseRes.clearSide();
      _phaseSel.reset();
      _onsetWasTrusted = false;
    } else {
      _bar.pause();
    }
    return false;
  }

  /// Clear all evidence (session reset, a clock jump back). Config stays.
  /// Never called on an effect switch: the beat carries across effects.
  void reset() {
    _fastPace.reset();
    _steady.reset();
    _fastSet = false;
    _anchorSeen = 0;
    _modelSeen = false;
    _firstRunMs = -1;
    _startCalmFromMs = -1;
    _startCalmDone = false;
    _startSureFromMs = -1;
    _stepLastMs = -1;
    _stepSoundFromMs = -1;
    _stepFrameMs = -1;
    _stepNow = false;
    _stepOver = false;
    _stepPrevOnset = 0;
    _bar.reset();
    _master = false;
    _masterHold = false;
    _masterHasBeat = false;
    _antiphase.reset();
    _onsetPhase.reset();
    _opOsf.reset();
    _opNatBeat.reset();
    _opBass.reset();
    _phaseRes.reset();
    _phaseRes.clearSide();
    _phaseSel.reset();
    _kickEdge.reset();
    // adaptiveLead is NOT reset here: Basic resets it with its own reset()
    // (as before the move); the screen resets it with the session.
    _peakGoff.reset();
    _prevGatedOnset = 0;
    _activeMs = -1;
    _wasInScope = false;
    _seeds = _bar.seeds;
    _apFromCoast = false;
    _apWhy = 'enter';
    _onsetWasTrusted = false;
    _coasting = false;
    _coastStartMs = -1;
    _lossMs = -1;
    _lastTickMs = -1;
    _mode = ShowClockMode.none;
    _live = false;
    _liveSrc = '';
    _onsetSteer = false;
    _pllTrusted = false;
    _coastStarted = false;
    _coastedMs = 0;
    _coastExpiredMs = -1;
    _beatThisFrame = false;
    _strideEdgeThisFrame = false;
    // BarCadence keeps its lifetime beat count across reset().
    _lastBeats = _bar.beats;
    _pos = -1;
    _bpb = 4;
    _anchored = false;
    _pubSeeds = _bar.seeds;
    _pubResumes = _bar.resumes;
    _lastPublishMs = -1;
    _leadMs = 0;
  }
}

/// What the chain did on the last tick: [inScope] the grid steers it,
/// [coast] it runs on the last tempo, [none] neither (paused or reset).
enum ShowClockMode { none, inScope, coast }
