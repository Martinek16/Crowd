import 'dart:math';

import 'package:crowd/core/dsp_params.dart';

import 'antiphase_guard.dart';
import 'audio_analyzer.dart' show AnalyzedAudio;
import 'bar_cadence.dart';
import 'beat_clock.dart' show BeatConfidence;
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
/// Pure Dart, injected time (`nowMs`), no wall clock.
class ShowClock {
  final BarCadence _bar = BarCadence()
    ..strideCap = true
    ..symmetryGuard = true;
  final AntiphaseGuard _antiphase = AntiphaseGuard();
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
  // The PLL side stays _antiphase's (bc_antiphase).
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

  void feedTrackers(AnalyzedAudio a, int nowMs) {
    final tNow = nowMs.toDouble();
    _onsetPhase.onBands(nowMs: tNow, bpm: a.bpm, bands: a.raw.bands);
    _opOsf.onFrame(nowMs: tNow, bpm: a.bpm, energy: a.gatedOsf);
    _opNatBeat.onFrame(
        nowMs: tNow,
        bpm: a.bpm,
        energy: (a.raw.nativeIsBeat ?? false) ? 1.0 : 0.0);
    _opBass.onFrame(nowMs: tNow, bpm: a.bpm, energy: a.raw.nativeBassRaw ?? 0.0);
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
    return _run(
        a: a,
        nowMs: nowMs,
        inScope: inScope,
        pllOk: pllOk,
        leadMs: leadMs,
        calm: calm);
  }

  /// A clock switch (audio <-> wall time) moved time back by more than a
  /// second: the schedule is in the future and would freeze, so start over.
  void _guardJump(int nowMs) {
    if (_lastTickMs >= 0 && nowMs < _lastTickMs - 1000) reset();
  }

  bool _run({
    required AnalyzedAudio a,
    required int nowMs,
    required bool inScope,
    required bool pllOk,
    required double leadMs,
    required bool calm,
  }) {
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
        flywheelPhase:
            _apFromCoast ? _bar.flywheelPhase(nowMs.toDouble(), leadMs) : null,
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
      var gridPhase = liveTracker != null
          ? _phaseSel.corrected(liveSrc, liveTracker.phase, a.bpm)
          : (onsetSteer ? _onsetPhase.phase : pllPhase);
      if (_phaseRes.enabled && live) {
        _phaseRes.noteLeader(liveSrc, a.bpm);
        if (PhaseResolver.applies(liveSrc)) {
          gridPhase = _phaseRes.resolve(
              nowMs: nowMs.toDouble(), bpm: a.bpm, leaderPhase: gridPhase);
        }
        // A side change is a pure phase step: never period evidence.
        if (_phaseRes.takeFlipped() && !calm) {
          _bar.snapNextObservation(phaseOnly: true);
        }
      }
      final pllTrusted = live
          ? liveSrc != PhaseSourceSelector.none
          : onsetSteer || !_bar.srcConsistency || pllOk;
      final edge = _bar.onFrame(
        pllTrusted: pllTrusted,
        nowMs: nowMs.toDouble(),
        phase: gridPhase,
        bpm: a.bpm,
        leadMs: leadMs,
        beatInBar: a.beatInBar,
        beatsPerBar: a.beatsPerBar,
        jumpAllowed: a.bpmConfidence >=
            (calm ? min(_bar.jumpMinConf, 0.50) : _bar.jumpMinConf),
        accentCycle: a.accentCycle,
        accentPhase: a.accentPhase,
        accentContrast: a.accentContrast,
      );
      _mode = ShowClockMode.inScope;
      _live = live;
      _liveSrc = liveSrc;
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
    _bar.reset();
    _antiphase.reset();
    _onsetPhase.reset();
    _opOsf.reset();
    _opNatBeat.reset();
    _opBass.reset();
    _phaseRes.reset();
    _phaseRes.clearSide();
    _phaseSel.reset();
    _kickEdge.reset();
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
  }
}

/// What the chain did on the last tick: [inScope] the grid steers it,
/// [coast] it runs on the last tempo, [none] neither (paused or reset).
enum ShowClockMode { none, inScope, coast }
