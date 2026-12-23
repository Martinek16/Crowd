import 'dart:math';

import 'package:flutter/foundation.dart';

import '../audio/session_clock.dart';
import 'app_info.dart';
import 'logger.dart';

/// Share of [gapsMs] that sit within ±15 % of a whole number of beats — the
/// objective form of "does the colour follow the tempo". 0 when there is no
/// tempo to judge against or nothing to judge.
///
/// A gap of half a beat, or of 1.4 beats, means the change did not land on the
/// grid; the tolerance widens with the multiple because a 3-beat gap inherits
/// three beats' worth of grid jitter.
/// Colour-swap gaps expressed in whole beats, as a 6-bucket histogram:
/// `[sub-beat, 1, 2, 3, 4, 5+]`.
///
/// `gap_p05` / `gap_p50` cannot answer "how many beats between colour changes":
/// they are built from [_visualGapsMs], which counts brightness pulses as well
/// as swaps, and with `se_pulse_gain` = 0 those pulses are invisible on screen.
/// So the owner's report — clear beats at 120 BPM, "zadene, dva izpusti,
/// zadene", i.e. a three-beat gap where the cadence should hold two — had no
/// metric at all. The mean does not show it either: a mix of 1-, 2- and
/// 3-beat gaps averages to the same 0.56 swaps/beat that a clean stride 2
/// would produce. This histogram is the shape.
///
/// A clean stride-2 cadence is one tall bar at index 2 and nothing else.
/// Index 0 is a swap inside the same beat (two controllers, or a re-phase);
/// index 3+ is a dropped metronome tick — the chain's `due` flag is what
/// ColorMetronome counts, and it can both double and drop when the grid
/// re-phases, so its "exactly one swap per stride beats" holds only as far as
/// that tick stream does.
int _medianOf(List<int> xs) {
  final ys = List<int>.from(xs)..sort();
  return ys[ys.length ~/ 2];
}

/// The same gaps in ABSOLUTE MILLISECONDS: `[<250, 250-350, 350-500, 500-700,
/// 700-1000, 1000-1500, >1500]`.
///
/// **Every other cadence metric is expressed in the app's own beats, and if the
/// tempo is wrong they are wrong with it — and they look HEALTHIEST exactly
/// when the error is internally consistent** (§13-b). Measured on the owner's
/// session of 2026-09-14: one segment had its `sgap` peak at two beats and
/// looked like the well-behaved one. They were two WRONG beats — the app ran at
/// 91 BPM on a 160 BPM song.
///
/// This histogram needs no tempo to be read. A 600 ms cadence is 600 ms whether
/// the app believes it is running at 100 or at 200 BPM, and the owner can hold
/// it against the real tempo of the record.
List<int> swapGapMsHistogram(List<int> gapsMs) {
  const edges = <int>[250, 350, 500, 700, 1000, 1500];
  final h = List<int>.filled(edges.length + 1, 0);
  for (final g in gapsMs) {
    var i = 0;
    while (i < edges.length && g >= edges[i]) {
      i++;
    }
    h[i]++;
  }
  return h;
}

List<int> swapGapBeatHistogram(List<int> gapsMs, double beatMs) {
  final h = List<int>.filled(6, 0);
  if (!beatMs.isFinite || beatMs <= 0) return h;
  for (final g in gapsMs) {
    final beats = g / beatMs;
    if (beats < 0.75) {
      h[0]++;
    } else {
      h[beats.round().clamp(1, 5)]++;
    }
  }
  return h;
}

/// Regularity of the colour cadence inside one 10 s window, from swap-to-swap
/// gaps only (no pulses).
///
/// This is the baseline for the metronome rework: the target after `GridEngine`
/// is `cv < 0.03`, and there is no way to compute it from the telemetry that
/// existed before 2026-09-13. `gap_p05`/`gap_p50` are built from
/// [_visualGapsMs], which counts brightness pulses as well, and `sgap` is a
/// shape, not a number you can put a threshold on.
///
/// **Nominal = the window median, not a configured interval.** Before
/// `GridEngine` there is no epoch to compare against, so the cadence is judged
/// against itself. That keeps working unchanged afterwards, when the median
/// converges on `intervalUs`. Two consequences worth knowing when reading the
/// numbers:
///
/// * A cleanly bimodal window (half the gaps at 1 beat, half at 2) reports a
///   high `cv` and **zero** drought — the median lands between the two humps.
///   That is the correct reading: it is a regularity failure, not a dropout.
/// * A window that is uniformly wrong (every gap 2x too long, but even) reports
///   `cv` 0. Rate is `ev_s`/`sgap`'s job; this measures evenness.
///
/// Returns null below [minSamples] rather than a noisy number from three gaps.
({double cv, double jitterP95, double jitterMax, int drought, int n})?
    swapRegularity(
  List<int> gapsMs, {
  int minSamples = 5,
  double droughtFactor = 1.25,
}) {
  if (gapsMs.length < minSamples) return null;
  final sorted = List<int>.from(gapsMs)..sort();
  final n = sorted.length;
  final median = sorted[n ~/ 2].toDouble();

  var sum = 0.0;
  for (final g in sorted) {
    sum += g;
  }
  final mean = sum / n;
  if (!mean.isFinite || mean <= 0) return null;

  var sumSq = 0.0;
  for (final g in sorted) {
    final d = g - mean;
    sumSq += d * d;
  }
  final sigma = sqrt(sumSq / n);

  // Nearest-rank p95, same convention as the `gap_p05` above: conservative on
  // purpose, so a single 8 s dropout in a ten-gap window is reported instead of
  // being averaged away.
  //
  // **p95 is not comparable across windows of different size.** At n = 7 it IS
  // the maximum; only around n >= 20 does it separate from it. That makes a
  // single "< 25 ms" target mean two different things depending on how many
  // swaps the window happened to hold, so `jitterMax` is reported alongside it:
  // at small n the two are equal and the reader can see that immediately.
  // The target applies to windows with n >= 20 (see QUERIES.md Q10).
  final dev = <double>[for (final g in sorted) (g - median).abs()]..sort();
  final jitterP95 = dev[(dev.length * 0.95).floor().clamp(0, dev.length - 1)];

  var drought = 0;
  for (final g in sorted) {
    if (g > droughtFactor * median) drought++;
  }

  return (
    cv: sigma / mean,
    jitterP95: jitterP95,
    jitterMax: dev.last,
    drought: drought,
    n: n,
  );
}

double gridGapFrac(List<int> gapsMs, double beatMs) {
  if (gapsMs.isEmpty || !beatMs.isFinite || beatMs <= 0) return 0.0;
  var onGrid = 0;
  for (final g in gapsMs) {
    final n = (g / beatMs).round();
    if (n >= 1 && (g - n * beatMs).abs() <= 0.15 * n * beatMs) onGrid++;
  }
  return onGrid / gapsMs.length;
}

/// Lightweight in-memory event logger for any visualizer session.
///
/// Records a timestamped timeline of everything that happens during a session:
/// effect changes, palette changes, silence events, periodic beat samples,
/// errors, and lifecycle markers.
///
/// At session end, [finish] returns a flat JSON-serialisable list of events
/// that can be stored as a JSONB column in Supabase — **no compression, fully
/// queryable** from SQL for graph rendering and post-event analysis.
///
/// Usage:
///   final log = SessionEventLogger();
///   log.start(effect: 'pulse', palette: 'neon', role: 'solo');
///   log.logEffectChange(from: 'pulse', to: 'flow');
///   log.logPaletteChange(from: 'neon', to: 'ocean');
///   log.sampleBeat(bpm: 128.0, isBeat: true, bpmConf: 0.71, clockState: 'locked', rms: 0.42);
///   final events = log.finish();   // List<Map> ready for Supabase
class SessionEventLogger {
  SessionEventLogger({int Function()? clockNowMs})
      : _clockNowMs = clockNowMs ?? (() => SessionClock.nowMs);

  final int Function() _clockNowMs;

  int _nowMs() => _clockNowMs();

  int? _startMs;

  /// Session start timestamp (monotonic ms from [SessionClock] by default).
  /// Null if not started. It is NOT on the wall clock: never subtract it from
  /// `DateTime.now()` — use [elapsedMs].
  int? get startMs => _startMs;

  /// Milliseconds since [start] on the logger's own clock; 0 before start.
  /// [startMs] is on SessionClock, not the wall clock: never subtract it from
  /// `DateTime.now()`.
  int get elapsedMs {
    final s = _startMs;
    if (s == null) return 0;
    final d = _nowMs() - s;
    return d > 0 ? d : 0;
  }

  /// Active effect style name — set in [start], updated in [logEffectChange].
  /// Tags every [beat_sample] window with `eff` so all per-window metrics
  /// (bpm, lock, conf, goff…) become attributable per effect. Empty until
  /// [start] runs; old sessions without the tag simply lack the field.
  String _currentEffect = '';

  /// Ordered event list — capped at [_maxEvents] for normal events, plus a
  /// separate [_maxDetailEvents] budget for per-change detail rows. Past the
  /// normal cap only [protectedCapEvents] are kept, each type with its own
  /// budget ([_protectedPerType], [_sampleReserve] for `beat_sample`) so one
  /// noisy type can never starve another.
  final List<Map<String, dynamic>> _events = [];

  static const int _maxEvents = 5000;

  /// Per-change detail rows (one per colour swap / withheld swap). They used to
  /// share the [_maxEvents] budget and filled it in ~50 min (~3 600 swaps +
  /// ~1 300 withheld per hour), after which every normal event stopped,
  /// beat_sample included — the 10 s windows the webapp scores sessions on.
  /// With their own budget the normal events last ~10 h. Upload keeps only the
  /// first 200 and last 1000 events of the list anyway (capEvents), and the
  /// show-log has every change to the millisecond.
  static const int _maxDetailEvents = 4000;
  static const Set<String> _detailEvents = {'swap', 'swap_blocked'};
  int _detailCount = 0;
  int _normalCount = 0;
  bool _detailCapEmitted = false;
  /// Per-type budget past the cap for every protected type but `beat_sample`.
  static const int _protectedPerType = 500;

  /// `beat_sample` budget past the cap. One row per 10 s is 1440 rows in 4 h;
  /// 1500 covers a 4 h 10 min show. Field 1.0.0+151: the shared 500-slot lane
  /// did not hold `beat_sample`, so four long sessions lost every window after
  /// ~3000 s (46–76 % window coverage, work/issue-95.md).
  static const int _sampleReserve = 1500;

  /// Low-rate rows that must survive the cap: sync/lifecycle, the 10 s
  /// `beat_sample` window, and the state changes the webapp reads a session's
  /// timeline from. High-rate rows (`swap`, `swap_blocked`, `error`, …) stay
  /// capped. Shared with [SupabaseService.capEvents], which keeps the same set
  /// in the middle of an uploaded log.
  static const Set<String> protectedCapEvents = {
    'sync_ctx',
    'sync_sum',
    'grid_swap',
    'member_join',
    'member_leave',
    'connection',
    'cap_reached',
    'detail_cap_reached',
    'session_end',
    'beat_sample',
    // issue-92: tempo-hold decisions (152, dark lever).
    'tjh',
    // issue-111: tempo folded back inside the rails (dark lever).
    'trf',
    // issue-115: a lone detector's tempo held back (dark lever).
    'tsg',
    // State changes — each debounced or hysteretic at its source.
    'bpm_state_change',
    'calm_on',
    'calm_off',
    'src_mismatch',
    'eg_state',
    'sl_stride_chg',
    'coast_start',
    'coast_end',
    'prior_lock',
    'bl_regular',
    'effect_change',
    'palette_change',
    'silence_start',
    'silence_end',
    'silence_auto_close',
    'thermal_transition',
    'low_power_change',
    'charging_change',
    'saturation_start',
    'saturation_end',
    'watchdog',
    'remote_cfg',
    'audio_config',
    'venue_cal',
    'learned_state',
    'mark',
  };

  bool _capReachedEmitted = false;
  final Map<String, int> _pastCapByType = <String, int>{};

  int _lastSwapBlockedEmitMs = -1;
  String _lastSwapBlockedReason = '';

  // ── Running beat stats (sampled at ~20 Hz, flushed every 10 s) ────────────
  double _bpmSum    = 0;
  int    _bpmCount  = 0;
  int    _beatCount = 0;
  double _liveConfSum = 0;
  int _liveConfCount = 0;

  // AccentProfile verdict (ap_enabled). `acyc` is the LAST verdict of the
  // window rather than a mean: a cycle length is a label, and averaging 3 and 4
  // into 3.5 would describe music that does not exist. `apct` is what says
  // whether the label held — a verdict present on 5 % of frames is noise
  // however clean the number looks. The slot index is deliberately NOT logged:
  // it is relative to the profile's own beat counter, which is never published,
  // so the number would not be interpretable outside the module.
  int _accCycle = 0;
  double _accConSum = 0;
  int _accConN = 0;
  int _accVerdictFrames = 0;
  int _accFrames = 0;
  double _confSum   = 0;
  int    _confCount = 0;
  double _minConf   = 1.0; // lowest confidence seen in the current window
  int    _goodBeats = 0;   // beats where OSF ≥ 0.79
  int    _badBeats  = 0;   // beats where OSF < 0.79
  double _rmsSum    = 0;
  int    _rmsCount  = 0;
  double _prevAvgRms = 0.0; // last window's avg_rms — persists across flushes for delta
  double _gainSum   = 0;
  int    _gainCount = 0;
  double _threshSum = 0;
  int    _threshCount = 0;
  int    _lockedN   = 0;   // frames where BeatClock was locked
  int    _driftingN = 0;   // frames where BeatClock was drifting
  int    _searchingN = 0;  // frames where BeatClock was searching
  int    _clusters  = 0;   // times 3+ beats occurred within a 2-second window
  int    _cwStart   = -1;  // cluster window start (monotonic ms)
  int    _cwBeats   = 0;   // beats counted in current cluster window
  int    _lastBeatSampleMs = 0;

  // ── Swap diagnostics (aggregated per beat_sample window) ────────────────
  // Tracks WHY swaps fire and what BLOCKS them. Counters reset every flush
  // so we never grow the event log. Path keys: P0/P1/P2/fw/pl/fe; block
  // keys: gap/vsm/cad/mbg/twn/phs/nrl/off (off = off-beat discipline reject).
  final Map<String, int> _swapPaths  = <String, int>{};
  final Map<String, int> _swapBlocks = <String, int>{};

  // ── Swap-phase consistency histogram (verification for downbeat anchoring) ──
  // Buckets the beat-grid phase at which each swap fired into 8 bins over one
  // beat period (0=on-beat … 4≈off-beat … 7≈just-before-beat). A *unimodal*
  // distribution concentrated in bins 0/7 means swaps are consistent (always
  // on the beat). A *bimodal* shape with a second peak around bin 4 means the
  // off-beat is being swapped on too — exactly the "swaps on the wrong beat"
  // failure. `_swapOnDownbeat` vs `_swapOffDownbeat` separately tracks whether
  // the swap landed on the musical downbeat (bar beat 0) the anchoring picked.
  final List<int> _swapPhaseBuckets = List<int>.filled(8, 0);
  int _swapOnDownbeat  = 0;
  int _swapOffDownbeat = 0;

  // ── SP1: SNR-bucketed swap-phase histograms + grid-hold counters ──────────
  // Same 8-bin phase data as [_swapPhaseBuckets] but split by SNR bucket
  // ('quiet'|'mid'|'loud') so low-SNR passages can be analysed separately.
  // [_swapHoldBySnr] counts candidate swaps rejected by off-beat discipline
  // (a skipped predicted grid beat — the "missed beat" proxy).
  final Map<String, List<int>> _swapPhaseBySnr = {
    'quiet': List<int>.filled(8, 0),
    'mid':   List<int>.filled(8, 0),
    'loud':  List<int>.filled(8, 0),
  };
  final Map<String, int> _swapHoldBySnr = {'quiet': 0, 'mid': 0, 'loud': 0};

  // ── Pulse/colour hierarchy + grid-offset (basic-effect redesign 2026-07-02) ─
  // 'pulses' counts brightness-only beat pulses (chain FIREs whose colour swap
  // was withheld by the stride) — NOT swaps, so they bypass logSwap and cannot
  // blind the drought/burst metrics. 'goff' aggregates the measured grid-vs-
  // music offset (ms) sampled on gated-onset edges while locked: mean > 0 =
  // grid late vs the music — the objective answer to "beats feel late".
  int    _beatPulses   = 0;

  // ── Visual-event cadence (2026-09-08) ─────────────────────────────────────
  // To the eye a colour swap and a full-amplitude brightness pulse are the same
  // event, so the only honest cadence metric counts both. Measured over the
  // three 2026-09-07 sessions: 1.23 swaps/s + 1.14 pulses/s = 2.37 events/s,
  // one every 0.42 s — the number behind "utripa prehitro", which swaps/beat
  // alone cannot show. [_lastVisualMs] deliberately survives the window reset:
  // the gap across a flush boundary is a real gap.
  int _visualEvents = 0;
  int _lastVisualMs = -1;
  final List<int> _visualGapsMs = <int>[];
  // Swap-to-swap gaps only — no pulses. See [swapGapBeatHistogram].
  final List<int> _swapGapsMs = <int>[];

  /// Colour-stride changes inside the current window. A window holding one is
  /// bimodal on purpose — see `cad_chg` in [sampleBeat].
  int _cadenceChanges = 0;

  /// BarCadence transition events this window, by name (`bl_ev`).
  final Map<String, int> _barEvents = <String, int>{};

  /// `bl_onset_phase` samples this window: |onset − PLL phase| in beats and
  /// the onset confidence, one per BarCadence swap.
  final List<double> _opDiff = <double>[];
  final Map<String, List<double>> _opCand = <String, List<double>>{};
  final List<double> _opConf = <double>[];
  int _opTrusted = 0;

  /// Longest stretch this window, in seconds, that a group client sat in
  /// follower mode with no fresh host packet. Measurement only — see
  /// [logFollowerStale].
  double _followerStaleMaxS = 0.0;
  // |phase error| of each colour swap in beat fractions (0 = on the grid edge,
  // 0.5 = the far side of the beat). Fed by [logSwapPhase]; the 8-bin histogram
  // is too coarse to answer "does the colour land on the tempo".
  final List<double> _swapPhaseErr = <double>[];

  double _gridOffSumMs = 0;
  int    _gridOffN     = 0;
  // goff distribution (2026-07-20): min/max/stddev over the window so a stable
  // vs. jittery timing can be told apart from the mean alone.
  double _gridOffMin   = 0;
  double _gridOffMax   = 0;
  double _gridOffSumSq = 0;
  // Universal grid-offset (effect-independent, from GridOffsetProbe). Same math
  // as goff but sampled for ALL effects, not just SwapEffect. Dark-launched via
  // ugoff_enabled; additive — does not touch the goff/bc_bias path.
  double _uGridOffSumMs = 0;
  int    _uGridOffN     = 0;
  double _uGridOffMin   = 0;
  double _uGridOffMax   = 0;
  double _uGridOffSumSq = 0;

  // ── BPM source arbiter + weak-drought visibility (2026-07-07) ─────────────
  // beat_sample's avg_conf is the unified confidence, which pins at 0.85 while
  // locked and hid the native-vs-Dart source flap for two rounds of analysis.
  // These expose what the arbiter actually sees: fraction of frames on the
  // native source ('src_nat'), the EMA'd native conf it thresholds ('nconf'),
  // the Dart IOI conf ('dconf'), and frames spent in the chain's sustained-weak
  // suspension ('wkd' — beat-less passage, forcing paths paused).
  int    _srcFrames    = 0;
  int    _srcNativeN   = 0;
  // §6.5 accumulators.
  int    _srcBexN      = 0;
  int    _bexStableN   = 0;
  int    _bexHeldN     = 0;
  // The LONGEST unbroken run on a held tempo, in ms. A share cannot show
  // this: 30 % held can be a hundred short gaps or one dead minute, and only
  // the second is a fault. Measured, not acted on (owner, 2026-09-14).
  int    _holdRunStartMs = -1;
  int    _holdMaxMs      = 0;
  int    _bexN         = 0;
  double _bexBpmSum    = 0;
  double _bexScoreSum  = 0;
  double _bexPrecSum   = 0;
  int    _bexFirstStableMs = -1;
  // BeatML (issue-140) per-window telemetry.
  int    _bmlN         = 0;
  double _bmlBpmSum    = 0;
  int    _bmlRunN      = 0;
  double _bmlRunMsSum  = 0;
  int    _firstLockedMs    = -1;
  // Every swap gap of the whole session, for the one number the owner can read
  // without tools: the median gap in MILLISECONDS, held against the real tempo
  // of the record (§13-b).
  final List<int> _sessionSwapGapsMs = <int>[];
  // Tempo dwell guard (2026-07-10): analyzer passes CUMULATIVE counters; the
  // window emits the delta since the previous flush ('dwl_hold' frames held,
  // 'dwl_commit' changes committed after the dwell, 'dwl_byp' confident
  // bypasses). Prev values live outside _resetAccumulators on purpose.
  int    _dwlHoldCum   = 0;
  int    _dwlRelCum    = 0;
  double _captureLatencyMs = 0.0;
  int    _dwlRelPrev   = 0;
  int    _dwlCommitCum = 0;
  int    _dwlBypCum    = 0;
  int    _dwlHoldPrev   = 0;
  int    _dwlCommitPrev = 0;
  int    _dwlBypPrev    = 0;
  double _nConfEmaSum  = 0;
  int    _nConfEmaN    = 0;
  double _dConfSum     = 0;
  // §13.4 on the clock: cumulative in, per-window deltas out, so a state
  // transition resetting the clock's internal counters cannot erase evidence.
  int _bcConfirmCum = 0, _bcConfirmPrev = 0;
  int _bcMissCum = 0, _bcMissPrev = 0;
  int _bcConfNatCum = 0, _bcConfNatPrev = 0;
  int _bcConfOsfCum = 0, _bcConfOsfPrev = 0;
  int    _dConfN       = 0;
  double _dBpmSum      = 0;
  int    _dBpmN        = 0;
  // Raw native filter-bank tempo, logged whether or not the arbiter is on it.
  double _nBpmSum      = 0;
  int    _nBpmN        = 0;
  // The native PLL's own tempo (pllBpm, 2026-09-26) — `nbpm` is the bank.
  double _pBpmSum      = 0;
  int    _pBpmN        = 0;
  // nb_v2 (2026-09-26): the bank's raw winner vs the published tempo, per
  // frame — bk_r1 / r2 / rh / r32 / r43 / ro (1, 2x, 1/2, 3:2 or 2:3, 4:3 or
  // 3:4, other), shares of the window.
  double _bkBpmSum = 0, _bkConfSum = 0;
  int    _bkN = 0;
  final List<int> _bkRatio = List<int>.filled(6, 0);
  // PLL phase at each BarCadence swap: circular sd per window (`pll_sd`).
  double _pllCos = 0, _pllSin = 0;
  int    _pllN = 0;
  // SectionLevel (sl_jump, 2026-09-26): intensity per closed bar, the jump
  // size in force per bar (small/medium/large), size changes, and per shown
  // swap whether it was a hard cut or a crossfade. Logged with the flag off.
  final List<double> _slI = <double>[];
  final List<int> _slSize = [0, 0, 0];
  int _slLastSize = -1;
  int _slChanges = 0;
  int _slHard = 0, _slSoft = 0;
  // sl_stride (2026-09-26): the stride in force (or, flag off, the shadow)
  // per closed bar — 1 / 2 / 4 beats — and its changes.
  final List<int> _sls = [0, 0, 0, 0];
  int _slsChg = 0;
  // evidence_gate (2026-09-27): resolved beats per state (A hears, B filling,
  // C no beat, D quiet) and the share of beats an onset confirmed. `eg_state`
  // carries every transition.
  final List<int> _egState = [0, 0, 0, 0];
  int _egBeats = 0, _egConfirmed = 0;
  // evidence_gate attribution (2026-09-28): unconfirmed beats that HAD a
  // regular onset within 4x the window (a miss by placement, not silence),
  // their offsets, and the reason code behind each resolved beat.
  int _egNear = 0;
  double _egNearSum = 0, _egNearAbsSum = 0;
  final Map<String, int> _egWhy = <String, int>{};
  // Heard-onset telemetry (2026-09-28, logging only): every BarCadence swap
  // by path — [n, heard onset, heard regular onset] — and the signed offset
  // of the nearest onset to its beat.
  final Map<String, List<int>> _hear = <String, List<int>>{};
  final List<double> _hearOff = <double>[];
  final List<double> _hearRegOff = <double>[];
  final Map<String, int> _blPs = <String, int>{};
  final Map<String, int> _blSw = <String, int>{};
  // Native PLL frozen (native tempo conf < 0.3: the PLL blends at 0.002 toward
  // a stale memorised tempo) and its tempo against the published one.
  int _pllFrozenN = 0, _pllConfN = 0;
  final List<double> _pllRatio = <double>[];
  int    _weakDroughtN = 0;
  double _brtSum       = 0;
  int    _brtN         = 0;
  // brt_env (2026-09-27): the brightness distribution, not only its mean.
  final List<double> _brtVals = <double>[];
  // Beat presence per bar (0 = no regular kick, 1 = every beat).
  final List<double> _bpVals = <double>[];
  // DensityHeard: pulse clarity (~2 per second) and the `bl_dh_rate` shadow
  // level as a stride (1 tempo, 2 half, 4 bar, 8 two bars), flag on or off.
  final List<double> _clarVals = <double>[];
  final Map<String, int> _dh = <String, int>{};
  // Effective native direct-onset gate (2026-07-12): avg of the ~1 Hz
  // dspAdaptiveOsfThresh telemetry over the window. Makes the adaptive OSF
  // threshold visible fleet-side — the score gate shown in the webapp is a
  // different (report-only) threshold.
  double _osfGateSum   = 0;
  int    _osfGateN     = 0;

  // Native octave demotions (2026-07-30). Cumulative from the plugin; emitted
  // as the per-window DELTA so a half-tempo stretch can be attributed: `oct`
  // present ⇒ the Kotlin halving path fired, absent ⇒ the resonator locked onto
  // the sub-harmonic by itself. Different bug, different fix.
  int _octHalvesCum  = 0;
  int _octHalvesPrev = 0;

  // HalfTempoGuard visibility (2026-08-13). Two field sessions ran a whole set
  // on a doubled grid while the guard stayed silent, and telemetry could not
  // tell "no evidence" from "evidence below the trigger bar". `htg_hi`/`htg_lo`
  // are the measured parity support rates the trigger compares against
  // htg_strong / htg_weak.
  // Fire lead + measured commit lag (2026-08-13). swap_quality reports where
  // the swap landed but not what the loop asked for, so an afl_lag arm that
  // never engaged and one whose correction saturated look identical.
  double _leadSum  = 0;
  int    _leadN    = 0;
  double _lagSum   = 0;
  int    _lagN     = 0;

  // Musical-section visibility (2026-09-06). The colour cadence is driven by
  // tempo alone; the only structural inputs are MusicalSection.breakSection and
  // the drop edge, and neither has ever been logged. So "the DJ drop changed
  // nothing" could not be told apart from "the detector never saw a drop".
  // `raw_rms/min/max` is the PRE-gain level span the detector cannot use today
  // — it reads energyLevel, which AutoGain has already flattened (session
  // 50cd5cfd: avg_rms pinned 0.233–0.308 while avg_gain swung 2.5–7.7).
  int _secFrames  = 0;
  int _secBuildN  = 0;
  int _secDropN   = 0;
  int _secBreakN  = 0;
  int _dropEdges  = 0;
  double _rawRmsSum = 0;
  int    _rawRmsN   = 0;
  double _rawRmsMin = 0;
  double _rawRmsMax = 0;

  int _htgActCum   = 0;
  int _htgActPrev  = 0;
  int _htgFrames   = 0;
  int _htgActiveN  = 0;
  double _htgHiSum = 0;
  double _htgLoSum = 0;
  int _htgParityN  = 0;

  // ── Per-swap anomaly tracking (v1.1.1) ──────────────────────────────────
  // Aggregated counters give per-10s totals but hide *when* within the window
  // problems happened. These per-incident events capture exactly the two
  // user-reported failure modes:
  //   • swap_burst   — ≥5 swaps in <1s (over-fire during transitions)
  //   • swap_drought — ≥8s gap (missed swap candidate)
  // Both are rate-limited so cardinality stays low (~10-50 events per session).
  int _lastSwapMs           = -1;
  int _burstWindowStartMs   = -1;
  int _burstCountInWindow   = 0;
  int _lastBurstEmitMs      = -1;
  static const int _burstThreshold     = 3;     // ≥3 swaps in window (lowered 5→3, observed 0 bursts at 5)
  static const int _burstWindowMs      = 1000;  // 1-second sliding window
  static const int _burstSuppressMs    = 2000;  // don't re-emit for 2s
  static const int _droughtThresholdMs = 8000;  // ≥8s gap counts as drought

  /// Flush a beat_sample event every 10 s — 3× finer than the previous 30 s,
  /// so short breakdowns and confidence drops become visible in the timeline.
  static const int _beatSampleIntervalMs = 10000;

  // ── Transition-event state ────────────────────────────────────────────────
  int _lastClockTransMs = -1; // debounce for bpm_state_change events

  // ── Silence tracking ──────────────────────────────────────────────────────
  bool _inSilence = false;

  // RMS-based mid-session silence (independent of startup overlay)
  bool _rmsInSilence = false;
  int _rmsSilenceStartMs = -1;
  static const double _rmsSilenceThresh = 0.015;
  static const int _rmsSilenceMinMs = 3000;

  bool get isStarted => _startMs != null;

  /// Snapshot of events accumulated so far (for periodic mid-session flushes).
  /// Does not finalize the session — call [finish] for that.
  List<Map<String, dynamic>> get currentEvents => List.unmodifiable(_events);

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Begin a session.  Call once when the visualizer opens.
  /// True when this binary carries no usable `GIT_SHA`.
  ///
  /// `app_version` + `app_build` identify a RELEASE, not a BINARY. On
  /// 2026-09-20 an 81-minute field session logged `sha: nosha`, and nothing in
  /// it could say which code had produced the numbers — the arm was lost, and
  /// the session was only discovered to be unusable after it had been analysed.
  /// A silent fallback to `'nosha'` is worse than a refusal: it looks like data.
  static bool get buildUnidentified {
    final sha = AppInfo.gitSha;
    return sha.isEmpty || sha == 'nosha';
  }

  /// Unit tests build without `--dart-define`, so every test binary is
  /// legitimately unidentified. Set once in `test/flutter_test_config.dart`
  /// rather than per file, so a NEW test that uses the logger is covered
  /// without knowing this exists.
  @visibleForTesting
  static bool debugAllowUnidentifiedBuild = false;

  void start({
    required String effect,
    required String palette,
    required String role,
  }) {
    // Refuse rather than record something that cannot be attributed. Every
    // other method guards on `isStarted`, so leaving `_startMs` null makes the
    // whole logger inert for this session instead of producing an orphan one.
    if (buildUnidentified && !debugAllowUnidentifiedBuild) {
      _startMs = null;
      AppLogger.e(
        'Telemetry',
        'session REFUSED: GIT_SHA absent, this binary cannot be identified. '
        'Build with scripts/build_apk.sh.',
      );
      return;
    }
    _startMs         = _nowMs();
    _lastBeatSampleMs = _startMs!;
    _events.clear();
    _capReachedEmitted = false;
    _detailCount = 0;
    _normalCount = 0;
    _detailCapEmitted = false;
    _pastCapByType.clear();
    _resetAccumulators();
    _resetSwapAnomalyState();
    _inSilence = false;
    _rmsInSilence = false;
    _rmsSilenceStartMs = -1;
    _lastClockTransMs = -1;
    _lastSwapBlockedEmitMs = -1;
    _lastVisualMs = -1;
    _currentEffect = effect;
    // `sha` identifies the BINARY; app_version/app_build identify the
    // release. Two binaries shared 1.6.1+43 once and nothing could tell
    // them apart. It rides in the event rather than a column so it needs
    // no migration to start being useful.
    _log({'e': 'session_start', 'effect': effect, 'palette': palette,
      'role': role, 'sha': AppInfo.gitSha});
  }

  // ── Event log helpers ─────────────────────────────────────────────────────

  /// Log an effect style change.
  void logEffectChange({required String from, required String to}) {
    if (from == to) return;
    _currentEffect = to;
    _log({'e': 'effect_change', 'from': from, 'to': to});
  }

  /// Log a colour palette change.
  void logPaletteChange({required String from, required String to}) {
    if (from == to) return;
    _log({'e': 'palette_change', 'from': from, 'to': to});
  }

  /// Log group member join count milestone (protected telemetry lane).
  void logMemberJoin(int memberCount) {
    if (!isStarted) return;
    _log({'e': 'member_join', 'n': memberCount});
  }

  /// Log group member leave count milestone (protected telemetry lane).
  void logMemberLeave(int memberCount) {
    if (!isStarted) return;
    _log({'e': 'member_leave', 'n': memberCount});
  }

  /// Log silence start.
  void logSilenceStart() {
    if (_inSilence) return;
    _inSilence = true;
    _log({'e': 'silence_start'});
  }

  /// Log silence end.
  void logSilenceEnd() {
    if (!_inSilence) return;
    _inSilence = false;
    _log({'e': 'silence_end'});
  }

  /// Log auto-close triggered by sustained silence (≥60 s).
  void logSilenceAutoClose() {
    _log({'e': 'silence_auto_close'});
  }

  /// Log an error (e.g. mic permission denied, audio watchdog timeout).
  void logError(String tag, String message) {
    _log({'e': 'error', 'tag': tag, 'msg': message});
  }

  /// Log a connection event (group mode): 'connected' | 'disconnected' | 'host_gone'.
  void logConnectionEvent(String event, {String? detail}) {
    _log({'e': 'connection', 'v': event, 'd': ?detail});
  }

  /// Log a BeatClock confidence state transition.
  ///
  /// Call when the [BeatConfidence] state changes: locked ↔ drifting ↔ searching.
  /// These transitions pinpoint exactly when tempo lock is acquired or lost,
  /// which is otherwise invisible in periodic beat_sample windows.
  ///
  /// Debounced to one event per 2 s — locked↔drifting flapping in marginal
  /// venues would otherwise flood the 5000-event cap. The dominant state per
  /// 10 s window is still visible in beat_sample's `clock` field.
  void logBeatClockTransition({
    required String from,
    required String to,
    required double bpm,
    required double conf,
  }) {
    final nowMs = _nowMs();
    if (_lastClockTransMs >= 0 && nowMs - _lastClockTransMs < 2000) return;
    _lastClockTransMs = nowMs;
    _log({
      'e': 'bpm_state_change',
      'from': from,
      'to': to,
      'bpm': double.parse(bpm.toStringAsFixed(1)),
      'conf': double.parse(conf.toStringAsFixed(3)),
    }, nowMs: nowMs);
  }

  /// Log completion of venue calibration (~5 s after session start).
  ///
  /// Records the detected venue loudness profile and noise floor — both are
  /// critical for diagnosing false beat detections in loud environments.
  void logVenueCalibration({
    required String profile,
    required double noiseFloor,
    required double sensitivity,
    bool reliable = true,
  }) {
    _log({
      'e': 'venue_cal',
      'profile': profile,
      'noise': double.parse(noiseFloor.toStringAsFixed(4)),
      'sens': double.parse(sensitivity.toStringAsFixed(2)),
      if (!reliable) 'unreliable': true,
    });
  }

  /// Log a significant BPM jump (>15% change in a single frame).
  ///
  /// Distinguishes gradual BPM drift (expected) from sudden tempo snaps
  /// (often caused by BPM doubling / halving in the IOI histogram peak).
  ///
  /// issue-92: [voters] = (bank, ioi, bex, period) BPM on that frame and [tc]
  /// whether `tc_consensus` set it — which stage moved the tempo.
  void logBpmJump({
    required double from,
    required double to,
    required double conf,
    (double, double, double, double)? voters,
    bool? tc,
  }) {
    double r1(double v) => double.parse(v.toStringAsFixed(1));
    _log({
      'e': 'bpm_jump',
      'from': r1(from),
      'to': r1(to),
      'conf': double.parse(conf.toStringAsFixed(3)),
      if (voters != null) 'v': [r1(voters.$1), r1(voters.$2), r1(voters.$3), r1(voters.$4)],
      'tc': ?tc,
    });
  }

  /// issue-92 — a `tjh_*` decision: a held jump that went back (`k` = 's') or
  /// was adopted after holding (`k` = 'a'), and how long it was held.
  void logTempoJumpHold({
    required String kind,
    required double from,
    required double to,
    required double heldMs,
  }) {
    _log({
      'e': 'tjh',
      'k': kind,
      'from': double.parse(from.toStringAsFixed(1)),
      'to': double.parse(to.toStringAsFixed(1)),
      'ms': heldMs.round(),
    });
  }

  /// issue-115 — a `tsg_*` hold ended: the lone candidate went back or was
  /// confirmed (`k` = 's'), or was adopted after the held tempo lost its
  /// backing (`k` = 'a'); [from] is the held tempo, [to] the candidate.
  /// Rate-limited by the caller, so `ns` / `na` carry the session totals and
  /// no hold goes uncounted.
  void logTempoSupportGate({
    required String kind,
    required double from,
    required double to,
    required double heldMs,
    required int suppressedTotal,
    required int adoptedTotal,
  }) {
    _log({
      'e': 'tsg',
      'k': kind,
      'from': double.parse(from.toStringAsFixed(1)),
      'to': double.parse(to.toStringAsFixed(1)),
      'ms': heldMs.round(),
      'ns': suppressedTotal,
      'na': adoptedTotal,
    });
  }

  /// Log a device thermal-status transition (Android PowerManager levels:
  /// 0=none 1=light 2=moderate 3=severe …). Pinpoints exactly when the device
  /// heated up or cooled down — otherwise only visible as per-15s samples in
  /// the heavy dsp log, which not every session uploads.
  void logThermalTransition({required int from, required int to}) {
    if (from == to) return;
    _log({'e': 'thermal_transition', 'from': from, 'to': to});
  }

  /// Log battery-saver (low-power mode) toggling mid-session. Low-power mode
  /// throttles CPU/GPU and is a common cause of sudden frame-rate drops.
  void logLowPowerChange({required bool on}) {
    _log({'e': 'low_power_change', 'on': on});
  }

  /// Log device charging state change (e.g. plugged into AC/USB or unplugged).
  /// Explains sudden thermal changes or why battery drain dropped to 0.
  void logChargingChange({required bool charging, required String plugged}) {
    _log({'e': 'charging_change', 'charging': charging, 'plugged': plugged});
  }

  /// Log an audio-watchdog state transition ('fired' | 'recovered' | 'reset').
  /// [reason] carries the trigger detail (e.g. 'plugin_frozen', 'no_frames').
  void logWatchdog({required String state, String? reason}) {
    _log({'e': 'watchdog', 'state': state, 'r': ?reason});
  }

  /// Log the negotiated audio configuration once native capture starts.
  /// Ties every session to its real input parameters (sample rate, buffer
  /// size, source) — essential for comparing DSP behaviour across devices.
  void logAudioConfig({
    required int sampleRate,
    required int bufferSize,
    String? format,
    String? source,
  }) {
    _log({
      'e': 'audio_config',
      'sr': sampleRate,
      'buf': bufferSize,
      'fmt': ?format,
      'source': ?source,
    });
  }

  /// Log arrival of the remote DSP config with the kill-switch flags that
  /// change runtime behaviour. Ground truth for "did the fetch deliver the
  /// switch" — sessions 744b8855/2595ebd4 (2026-07-10) had bass pinned at 1.0
  /// with no way to tell whether the running build ever received the flag.
  /// [applied] counts only keys the DspParams registry knows, so a module that
  /// reads its own keys (opg_*) never moves it — such flags must be logged
  /// explicitly or an A/B has no proof the switch was delivered at all.
  /// [flags] is the echo set, keyed by its WIRE name (`pg`, `opg`, `band_norm`,
  /// `dwell`, `pgl`, ...). A null value means the column was null in the config
  /// row and is omitted, so "key absent" reads as "not delivered" rather than
  /// as a zero. Passing the echoes as a map instead of one named parameter per
  /// switch is what keeps a newly-shipped lever from being invisible simply
  /// because nobody widened the signature.
  /// [applied] counts only keys the DspParams registry knows, so it never moves
  /// for a module that parses its own prefix — `remote_cfg n` has never been
  /// proof that a flag arrived. [cfg] is the raw merged server config, from
  /// which this logs two things that are proof: `k` (how many keys the server
  /// actually sent) and `h` (a fingerprint of all key=value pairs). Two
  /// sessions with the same `h` ran the same config, whatever the flag list
  /// below happens to name — the 2026-09-12 window needed three queries to
  /// establish that, because the row was edited live between sessions
  /// (cm_target_ms 900 → 540 → 950 → 1100) with nothing in the log to show it.
  /// [flags] stays for eyeballing the current A/B arms in a raw event dump.
  /// [missing] names the keys a module expected and the server did not send —
  /// `miss` in the event. Emitted only when non-empty, so its presence alone is
  /// the signal. This is the `basic_*` failure made visible: those columns never
  /// existed, `applyRemoteConfig` read nothing, and the feature sat off for
  /// months with no trace anywhere. See `missingConfigKeys` in `dsp_params.dart`.
  void logRemoteConfig({
    required int applied,
    required Map<String, dynamic> cfg,
    Map<String, double?> flags = const {},
    List<String> missing = const [],
  }) {
    final m = <String, dynamic>{
      'e': 'remote_cfg',
      'n': applied,
      'k': cfg.length,
      'h': _configFingerprint(cfg),
      if (missing.isNotEmpty) 'miss': List<String>.from(missing),
    };
    // A flag whose name collides with a field above does not add anything — it
    // RENAMES that field, silently and only in the builds that carry the flag.
    // Shipped once, 2026-09-18: a block counter called `n` replaced the applied-
    // key count, so 1.6.2 logged `n: 22` (keys applied) and 1.6.3 logged
    // `n: 1` (block index) under the same name, with nothing to say the meaning
    // had changed. The names are three characters long and the map is written
    // in a different file from the one that reads it; the next collision is a
    // matter of time, so it is an assertion rather than a convention.
    assert(
      !flags.keys.any(reservedEventKeys.contains),
      'remote_cfg flag name collides with a reserved field: '
      '${flags.keys.where(reservedEventKeys.contains).join(', ')}',
    );
    for (final entry in flags.entries) {
      final v = entry.value;
      if (v != null) m[entry.key] = v;
    }
    _log(m);
  }

  /// Field names [logRemoteConfig] writes before merging the flags map. A flag
  /// may not use any of them — see the assertion there.
  static const Set<String> reservedEventKeys = <String>{
    'e', 'n', 'k', 'h', 'miss',
  };

  /// FNV-1a over the sorted `key=value` pairs. Deliberately not `hashCode`:
  /// this number is compared across app runs and builds, so it must depend on
  /// nothing but the content.
  static int configFingerprint(Map<String, dynamic> cfg) => _configFingerprint(cfg);

  static int _configFingerprint(Map<String, dynamic> cfg) {
    final keys = cfg.keys.toList()..sort();
    var h = 0x811c9dc5;
    for (final k in keys) {
      for (final unit in '$k=${cfg[k]};'.codeUnits) {
        h = ((h ^ unit) * 0x01000193) & 0xffffffff;
      }
    }
    return h;
  }

  /// One-shot: how many per-device learned overrides were active this session.
  /// 0 means the device is cold and running fleet-default thresholds.
  void logLearnedState(int overrideCount) {
    if (!isStarted) return;
    _log({'e': 'learned_state', 'n': overrideCount});
  }

  /// When the beat model was loaded (issue-164): how long it took, how long
  /// before this row it was ready, and on which compute units (2 = all).
  void logModelLoad(Map<String, num> load) {
    if (!isStarted) return;
    _log({
      'e': 'model_load',
      for (final k in const [
        'loadMs', 'readyAgoMs', 'units', 'inLatMs', 'bufMs', //
      ])
        if (load[k] != null && load[k]!.isFinite) k: load[k]!.round(),
    });
  }

  // ── Periodic beat sampling ────────────────────────────────────────────────

  /// Call at ~20–30 Hz from audio frames.  Flushes a [beat_sample] event every
  /// 10 s so graphs can show BPM, confidence, and beat quality over time.
  ///
  /// Parameters:
  ///   [bpm]        — current BPM (0 = not yet detected).
  ///   [isBeat]     — true when a beat fired this frame.
  ///   [bpmConf]    — BPM confidence 0–1 (avg logged per window).
  ///   [isGoodBeat] — true when the beat was corroborated by OSF ≥ 0.79.
  ///   [clockState] — BeatClock confidence state: 'locked' | 'drifting' | 'searching'.
  ///   [rms]        — normalised RMS 0–1 (loudness; avg logged per window).
  ///   [gainMult]   — AutoGain multiplier (avg logged). <1 = compressed, >1 = boosted.
  ///   [onsetThresh]— Adaptive onset threshold (avg logged). High = fewer beats detected.
  void sampleBeat({
    required double bpm,
    required bool isBeat,
    double bpmConf     = 0.0,
    bool   isGoodBeat  = false,
    String clockState  = 'searching',
    double rms         = 0.0,
    double gainMult    = 0.0,
    double onsetThresh = 0.0,
    bool   bpmSrcNative = false,
    // §6.5: what the measure said, and whether it was the SOURCE this frame.
    double bexBpm      = 0.0,
    double bexScore    = 0.0,
    double bexPrec     = 0.0,
    bool   bexStable   = false,
    bool   bexIsSource = false,
    bool   bexIsHeld   = false,
    double nativeConfEma = 0.0,
    double dartConf    = 0.0,
    double dartBpm     = 0.0,
    double nativeBpm   = 0.0,
    double pllBpm      = 0.0,
    double nativeTempoConf = -1,
    double bankBpm     = 0.0,
    double bankConf    = 0.0,
    bool   weakDrought = false,
    double brightness  = -1,
    int? clockConfirms,
    int? clockMisses,
    int? clockConfirmsNative,
    int? clockConfirmsOnset,
    int    dwellHoldFrames = 0,
    int    dwellCommits    = 0,
    int    dwellBypasses   = 0,
    int    dwellReleases   = 0,
    double captureLatencyMs = 0.0,
    double osfGateEff  = 0.0,
    int    octaveHalves = 0,
    bool   htgActive      = false,
    int    htgActivations = 0,
    bool   htgHasParity   = false,
    double htgHi          = 0.0,
    double htgLo          = 0.0,
    double fireLeadMs     = 0.0,
    double commitLagMs    = 0.0,
    String section        = 'steady',
    bool   dropEdge       = false,
    double rawRms         = 0.0,
    double? liveConf,
    int    accentCycle    = 0,
    double accentContrast = 0.0,
    double bmlBpm         = 0.0,
    double bmlRunMs       = 0.0,
  }) {
    if (!isStarted) return;
    if (liveConf != null && liveConf.isFinite) { _liveConfSum += liveConf; _liveConfCount++; }
    _accFrames++;
    if (accentCycle > 0) {
      _accVerdictFrames++;
      _accCycle = accentCycle;
    }
    if (accentContrast.isFinite && accentContrast > 0) {
      _accConSum += accentContrast;
      _accConN++;
    }
    if (bpm > 0)    { _bpmSum  += bpm;    _bpmCount++;  }
    _srcFrames++;
    if (bpmSrcNative) _srcNativeN++;
    // The share by SOURCE is the first thing to read when the measure is
    // switched on: if it takes over 20 % of the time, we have solved a fifth of
    // the problem and have to know that on the first session, not in a week.
    if (bexIsSource) _srcBexN++;
    if (bexStable) _bexStableN++;
    if (bexIsHeld) _bexHeldN++;
    if (bexBpm > 0) {
      _bexBpmSum += bexBpm;
      _bexScoreSum += bexScore;
      _bexPrecSum += bexPrec;
      _bexN++;
    }
    if (bmlBpm.isFinite && bmlBpm > 0) {
      _bmlBpmSum += bmlBpm;
      _bmlN++;
    }
    if (bmlRunMs.isFinite && bmlRunMs > 0) {
      _bmlRunMsSum += bmlRunMs;
      _bmlRunN++;
    }
    if (clockConfirms != null) _bcConfirmCum = clockConfirms;
    if (clockMisses != null) _bcMissCum = clockMisses;
    if (clockConfirmsNative != null) _bcConfNatCum = clockConfirmsNative;
    if (clockConfirmsOnset != null) _bcConfOsfCum = clockConfirmsOnset;
    _dwlHoldCum   = dwellHoldFrames;
    _dwlCommitCum = dwellCommits;
    _dwlBypCum    = dwellBypasses;
    _dwlRelCum    = dwellReleases;
    if (captureLatencyMs > 0) _captureLatencyMs = captureLatencyMs;
    if (nativeConfEma > 0) { _nConfEmaSum += nativeConfEma; _nConfEmaN++; }
    if (dartConf > 0)      { _dConfSum    += dartConf;      _dConfN++;    }
    if (dartBpm > 0)       { _dBpmSum     += dartBpm;       _dBpmN++;     }
    if (nativeBpm > 0)     { _nBpmSum     += nativeBpm;     _nBpmN++;     }
    if (pllBpm > 0)        { _pBpmSum     += pllBpm;        _pBpmN++;     }
    if (pllBpm > 0 && nativeTempoConf >= 0) {
      _pllConfN++;
      if (nativeTempoConf < 0.3) _pllFrozenN++;
      if (bpm > 0) _pllRatio.add(pllBpm / bpm);
    }
    if (bankBpm > 0) {
      _bkBpmSum += bankBpm;
      _bkConfSum += bankConf;
      _bkN++;
      if (bpm > 0) _bkRatio[bankRatioClass(bankBpm / bpm)]++;
    }
    if (weakDrought) _weakDroughtN++;
    if (brightness >= 0) {
      _brtSum += brightness;
      _brtN++;
      _brtVals.add(brightness);
    }
    if (bpmConf > 0){
      _confSum += bpmConf;
      _confCount++;
      if (bpmConf < _minConf) _minConf = bpmConf;
    }
    if (rms > 0)        { _rmsSum   += rms;        _rmsCount++;   }
    if (gainMult > 0)   { _gainSum  += gainMult;   _gainCount++;  }
    if (onsetThresh > 0){ _threshSum += onsetThresh; _threshCount++; }
    if (osfGateEff > 0) { _osfGateSum += osfGateEff; _osfGateN++; }
    // Cumulative native octave demotions — latest value wins, same pattern as
    // the dwell counters above. Emitted as `oct` so a rising count identifies
    // the halving path as the cause of a half-tempo grid.
    _octHalvesCum = octaveHalves;
    _htgActCum = htgActivations;
    _htgFrames++;
    if (htgActive) _htgActiveN++;
    if (htgHasParity) { _htgHiSum += htgHi; _htgLoSum += htgLo; _htgParityN++; }
    if (fireLeadMs != 0) { _leadSum += fireLeadMs; _leadN++; }
    if (commitLagMs != 0) { _lagSum += commitLagMs; _lagN++; }

    _secFrames++;
    switch (section) {
      case 'buildup':      _secBuildN++; break;
      case 'drop':         _secDropN++;  break;
      case 'breakSection': _secBreakN++; break;
    }
    if (dropEdge) _dropEdges++;
    if (rawRms > 0) {
      if (_rawRmsN == 0 || rawRms < _rawRmsMin) _rawRmsMin = rawRms;
      if (rawRms > _rawRmsMax) _rawRmsMax = rawRms;
      _rawRmsSum += rawRms;
      _rawRmsN++;
    }

    final nowMs = _nowMs();
    if (bexIsHeld) {
      if (_holdRunStartMs < 0) _holdRunStartMs = nowMs;
      final run = nowMs - _holdRunStartMs;
      if (run > _holdMaxMs) _holdMaxMs = run;
    } else {
      _holdRunStartMs = -1;
    }

    if (isBeat) {
      _beatCount++;
      if (isGoodBeat) { _goodBeats++; } else { _badBeats++; }

      // Cluster detection: window scales with BPM so high-tempo music (160 BPM)
      // doesn't generate false cluster warnings. At 160 BPM, 3 beats in 2s is
      // expected every 2 seconds — use 750ms window instead.
      final beatIntervalMs = bpm > 0 ? (60000.0 / bpm).clamp(300.0, 750.0) : 750.0;
      final clusterWindowMs = (beatIntervalMs * 2).round();
      if (_cwStart < 0 || nowMs - _cwStart > clusterWindowMs) {
        _cwStart = nowMs;
        _cwBeats = 1;
      } else {
        _cwBeats++;
        if (_cwBeats == 3) _clusters++;
      }
    }

    // Two numbers, side by side, once per session (owner, 2026-09-14): how
    // long until the CLOCK locked, and how long until the MEASURE first had a
    // takeable answer. On synthetic material the measure is there in 2.75-4.5 s
    // while the clock takes 20-90 s; if that survives real audio, the start-up
    // complaint has an answer that costs nothing extra.
    if (_firstLockedMs < 0 && clockState == 'locked' && _startMs != null) {
      _firstLockedMs = nowMs - _startMs!;
    }
    // On this logger's own session clock, like lock_ms. It used to be copied
    // from AudioAnalyzer, whose start mark is the first frame of the PROCESS
    // (the analyzer outlives a show unless show_fresh_analyzer is on), so
    // 1.0.0+151 reported ~14 h (work/issue-95.md).
    if (_bexFirstStableMs < 0 && bexStable && _startMs != null) {
      _bexFirstStableMs = nowMs - _startMs!;
    }
    switch (clockState) {
      case 'locked':   _lockedN++;   break;
      case 'drifting': _driftingN++; break;
      default:         _searchingN++;
    }

    if (nowMs - _lastBeatSampleMs >= _beatSampleIntervalMs) {
      _flushBeatSample(nowMs);
    }

    // RMS-based mid-session silence (separate from startup overlay)
    if (rms > 0) {
      if (rms < _rmsSilenceThresh) {
        if (_rmsSilenceStartMs < 0) _rmsSilenceStartMs = nowMs;
        if (!_rmsInSilence && (nowMs - _rmsSilenceStartMs) >= _rmsSilenceMinMs) {
          _rmsInSilence = true;
          _log({'e': 'silence_start', 'src': 'rms'}, nowMs: nowMs);
        }
      } else {
        if (_rmsInSilence) {
          _rmsInSilence = false;
          _log({'e': 'silence_end', 'src': 'rms'}, nowMs: nowMs);
        }
        _rmsSilenceStartMs = -1;
      }
    }
  }

  void _flushBeatSample(int nowMs) {
    final avgBpm  = _bpmCount  > 0
        ? double.parse((_bpmSum  / _bpmCount ).toStringAsFixed(1))
        : 0.0;
    final avgConf = _confCount > 0
        ? double.parse((_confSum / _confCount).toStringAsFixed(3))
        : 0.0;
    final minConf = _confCount > 0
        ? double.parse(_minConf.toStringAsFixed(3))
        : 0.0;
    final avgRms  = _rmsCount  > 0
        ? double.parse((_rmsSum  / _rmsCount ).toStringAsFixed(3))
        : 0.0;
    final rmsDelta = double.parse((avgRms - _prevAvgRms).toStringAsFixed(3));
    final avgGain  = _gainCount  > 0
        ? double.parse((_gainSum  / _gainCount ).toStringAsFixed(2))
        : 0.0;
    final avgThresh = _threshCount > 0
        ? double.parse((_threshSum / _threshCount).toStringAsFixed(3))
        : 0.0;

    // Dominant clock state over the window (highest frame count wins).
    final String domClock;
    if (_lockedN >= _driftingN && _lockedN >= _searchingN) {
      domClock = 'locked';
    } else if (_driftingN >= _searchingN) {
      domClock = 'drifting';
    } else {
      domClock = 'searching';
    }

    // ── Visual-event cadence: what the eye actually saw in this window ───────
    final winS   = (nowMs - _lastBeatSampleMs) / 1000.0;
    final beatMs = avgBpm > 0 ? 60000.0 / avgBpm : 0.0;
    final evS    = winS > 0 ? _visualEvents / winS : 0.0;
    final gaps   = List<int>.from(_visualGapsMs)..sort();
    final swapGaps = List<int>.from(_swapGapsMs)..sort();
    final cadGaps = swapGaps.isNotEmpty ? swapGaps : gaps;
    final phaseErr = List<double>.from(_swapPhaseErr)..sort();
    final brtDrained = brightnessDrain?.call();
    final brtLimited = brightnessLimitDrain?.call();
    final leadClip = leadClampDrain?.call();
    final brtWrites = brtDrained?.$1;
    final brtHist = (brtDrained != null && brtDrained.$2.any((n) => n > 0))
        ? brtDrained.$2
        : null;
    final swapReg = swapRegularity(_swapGapsMs);
    final shadowReg = swapRegularity(_shadowGapsMs);
    final shadowPhase = List<int>.from(_shadowPhaseMs)..sort();

    _log({
      'e':         'beat_sample',
      'avg_bpm':   avgBpm,
      'beats':     _beatCount,
      'good':      _goodBeats,
      'bad':       _badBeats,
      'avg_conf':  avgConf,
      if (_liveConfCount > 0) 'live_conf': _liveConfSum / _liveConfCount,
      // AccentProfile: which beat carried the main drum this window.
      if (_accCycle > 0) 'acyc': _accCycle,
      if (_accConN > 0)
        'acon': double.parse((_accConSum / _accConN).toStringAsFixed(2)),
      if (_accFrames > 0 && _accVerdictFrames > 0)
        'apct': double.parse(
            (_accVerdictFrames / _accFrames).toStringAsFixed(2)),
      'min_conf':  minConf,
      'avg_rms':   avgRms,
      'rms_delta': rmsDelta,
      'clock':     domClock,
      'clusters':  _clusters,
      if (_currentEffect.isNotEmpty) 'eff': _currentEffect,
      if (avgGain > 0)   'avg_gain':  avgGain,
      if (avgThresh > 0) 'avg_thresh': avgThresh,
      // Inline swap diagnostics — only when non-empty to keep JSON small.
      if (_swapPaths.isNotEmpty)  'swaps':  Map<String, int>.from(_swapPaths),
      if (_swapBar.any((n) => n > 0)) 'swap_bar': List<int>.from(_swapBar),
      if (_swapBarPg.any((n) => n > 0))
        'swap_bar_pg': List<int>.from(_swapBarPg),
      if (_swapBlocks.isNotEmpty) 'blocks': Map<String, int>.from(_swapBlocks),
      // Swap-phase consistency: histogram + downbeat hit/miss for verification.
      if (_swapOnDownbeat + _swapOffDownbeat > 0)
        'sphase': List<int>.from(_swapPhaseBuckets),
      if (_swapOnDownbeat > 0)  'sdb': _swapOnDownbeat,
      if (_swapOffDownbeat > 0) 'sob': _swapOffDownbeat,
      // SP1 SNR-bucketed phase histograms (emit only non-empty buckets).
      if (_swapPhaseBySnr['quiet']!.any((v) => v > 0))
        'swap_phase_quiet': List<int>.from(_swapPhaseBySnr['quiet']!),
      if (_swapPhaseBySnr['mid']!.any((v) => v > 0))
        'swap_phase_mid': List<int>.from(_swapPhaseBySnr['mid']!),
      if (_swapPhaseBySnr['loud']!.any((v) => v > 0))
        'swap_phase_loud': List<int>.from(_swapPhaseBySnr['loud']!),
      if (_swapHoldBySnr['quiet']! > 0) 'swap_hold_quiet': _swapHoldBySnr['quiet'],
      if (_swapHoldBySnr['mid']!   > 0) 'swap_hold_mid':   _swapHoldBySnr['mid'],
      if (_swapHoldBySnr['loud']!  > 0) 'swap_hold_loud':  _swapHoldBySnr['loud'],
      // Pulse/colour hierarchy + grid-offset diagnostics (2026-07-02).
      if (_beatPulses > 0) 'pulses': _beatPulses,
      // Visual-event cadence (2026-09-08): swaps AND pulses together.
      if (winS > 0) 'ev_s': double.parse(evS.toStringAsFixed(2)),
      if (winS > 0 && avgBpm > 0)
        'ev_beat': double.parse((evS * 60.0 / avgBpm).toStringAsFixed(2)),
      if (gaps.isNotEmpty) 'gap_p50': gaps[gaps.length ~/ 2],
      if (gaps.isNotEmpty) 'gap_p05': gaps[(gaps.length * 0.05).floor()],
      if (_swapGapsMs.isNotEmpty && beatMs > 0)
        'sgap': swapGapBeatHistogram(_swapGapsMs, beatMs),
      // In ABSOLUTE time, so one metric in the window survives a wrong tempo
      // (§13-b). Emitted even when `beatMs` is 0, which is the case where the
      // beat-based histogram cannot be built at all.
      if (_swapGapsMs.isNotEmpty) 'sgap_ms': swapGapMsHistogram(_swapGapsMs),
      // Colour-cadence regularity on the CURRENT path — the A arm of the A/B.
      //
      // Named `cad_*`, not `grid_*`, since 2026-09-14. These are not the §13
      // quantities and never were: §13's `grid_jitter_max` is the deviation from
      // the epoch `GridEngine` minted, and this is the deviation from the
      // window's own median, because before the engine there is no epoch to
      // measure against (see `swapRegularity`). Two different measurements under
      // one name would have put the 25 ms target against the wrong column.
      // `grid_*` now belongs to the engine, `shadow_*` to its shadow run.
      //
      // The targets after the rework (cv < 0.03, jitter p95 < 25 ms, drought 0)
      // apply to the engine's numbers, not to these.
      // Absent when the window holds fewer than 5 gaps.
      if (swapReg != null)
        'swap_interval_cv':
            double.parse(swapReg.cv.toStringAsFixed(3)),
      if (swapReg != null)
        'cad_jitter_p95':
            double.parse(swapReg.jitterP95.toStringAsFixed(1)),
      // p95 == max below n ~20; reported so the reader can tell which they are
      // looking at instead of comparing two different statistics.
      if (swapReg != null)
        'cad_jitter_max':
            double.parse(swapReg.jitterMax.toStringAsFixed(1)),
      if (swapReg != null && swapReg.drought > 0)
        'cad_drought': swapReg.drought,
      if (swapReg != null) 'swap_gap_n': swapReg.n,
      // Windows that contain a cadence/stride change are bimodal by
      // construction and will show a large cv for a CORRECT reason. Marked,
      // never dropped — filtering is the reader's call.
      if (_cadenceChanges > 0) 'cad_chg': _cadenceChanges,
      if (_barEvents.isNotEmpty) 'bl_ev': Map<String, int>.of(_barEvents),
      // Onset-phase shadow (2026-09-26), one sample per BarCadence swap:
      // op_c10/50/90 = confidence (peak/mean), op_hi = share >= 3,
      // op_d / op_dsd = median and sd of the signed onset - PLL phase
      // (beats), op_t = share the onset phase actually steered.
      if (_opDiff.isNotEmpty) ..._opStats(),
      // Shadow onset candidates: opx_c50_<name>, opx_hi_<name> (share >= 4).
      for (final e in _opCand.entries)
        if (e.value.isNotEmpty) ...{
          'opx_c50_${e.key}': double.parse(
              ((List<double>.of(e.value)..sort())[e.value.length ~/ 2])
                  .toStringAsFixed(2)),
          'opx_hi_${e.key}': double.parse(
              (e.value.where((c) => c >= 4).length / e.value.length)
                  .toStringAsFixed(2)),
        },
      // ── GridEngine (§13). Absent until the engine runs, and absent is the
      //    honest reading: "not delivered", never a zero.
      if (_modeRatio(_gridModeFrames) != null)
        'grid_mode_ratio': _modeRatio(_gridModeFrames),
      // Count AND rate. The count is the primitive and is always right; the
      // rate needs a window and a window shorter than a second turns two
      // epochs into "120 per minute". A truncated window is what the last
      // flush of every session is, so the guard is not hypothetical.
      if (_gridEpochs > 0) 'grid_epoch_n': _gridEpochs,
      if (_gridEpochs > 0 && winS >= 1.0)
        'grid_epoch_rate':
            double.parse((_gridEpochs * 60.0 / winS).toStringAsFixed(2)),
      if (_gridReanchors > 0) 'grid_reanchor_count': _gridReanchors,
      if (_gridRuptures > 0) 'grid_rupture_count': _gridRuptures,
      if (_latencyCalMs > 0)
        'latency_cal_ms': double.parse(_latencyCalMs.toStringAsFixed(1)),
      if (_brightnessFrames > 0)
        'brightness_capped_pct': double.parse(
            (_brightnessCappedFrames / _brightnessFrames).toStringAsFixed(3)),
      // ── Clock confirmation evidence (§13.4). `clock` says WHICH state; these
      //    say WHY it is there. A crossing is confirmed by the native PLL or by
      //    onset strength over the confirm threshold, and the two failures need
      //    very different answers.
      if (_bcConfirmCum - _bcConfirmPrev > 0)
        'bc_conf_n': _bcConfirmCum - _bcConfirmPrev,
      if (_bcMissCum - _bcMissPrev > 0) 'bc_miss_n': _bcMissCum - _bcMissPrev,
      if (_bcConfNatCum - _bcConfNatPrev > 0)
        'bc_conf_nat': _bcConfNatCum - _bcConfNatPrev,
      if (_bcConfOsfCum - _bcConfOsfPrev > 0)
        'bc_conf_osf': _bcConfOsfCum - _bcConfOsfPrev,
      // ── Drawn events (§13.4). A count of events cannot say anything about
      //    WCAG without the size of each one, so the size ships beside it.
      //    `dl_flash` is keyed by the path that drew it — the question "which
      //    path is producing the flashes" has no answer otherwise.
      if (_drawChanges > 0) 'dl_n': _drawChanges,
      if (_drawChanges > 0)
        'dl_max': double.parse(_drawMaxDl.toStringAsFixed(3)),
      if (_drawChanges > 0) 'dl_hist': List<int>.from(_drawDlHist),
      if (_drawFlashSrc.isNotEmpty)
        'dl_flash': Map<String, int>.from(_drawFlashSrc),
      if (_drawChanges > 0 && winS >= 1.0)
        'dl_flash_s': double.parse(
            (_drawFlashSrc.values.fold(0, (a, b) => a + b) / winS)
                .toStringAsFixed(2)),
      // ── Panel writes (§18.1-a). The COUNT is the primitive and is always
      //    right; the rate needs a window, and the last flush of every session
      //    is a truncated one (§15.29). The histogram is the measurement the
      //    rule is judged on: a mean |delta| stays small even while the app
      //    makes 600 micro-moves a minute, which is the case the rule forbids.
      if (brtWrites != null && brtWrites > 0) 'brt_writes_n': brtWrites,
      if (brtWrites != null && brtWrites > 0 && winS >= 1.0)
        'brt_writes_min':
            double.parse((brtWrites * 60.0 / winS).toStringAsFixed(1)),
      'brt_dhist': ?brtHist,
      if (brtLimited != null && brtLimited > 0) 'brt_lim': brtLimited,
      // ── Shadow mode. Same window, same audio, nothing drawn.
      if (_modeRatio(_shadowModeFrames) != null)
        'shadow_mode_ratio': _modeRatio(_shadowModeFrames),
      if (shadowReg != null)
        'shadow_cv': double.parse(shadowReg.cv.toStringAsFixed(3)),
      if (_shadowEpochs > 0) 'shadow_epoch_n': _shadowEpochs,
      if (_shadowEpochs > 0 && winS >= 1.0)
        'shadow_epoch_rate':
            double.parse((_shadowEpochs * 60.0 / winS).toStringAsFixed(2)),
      // The four numbers the shadow run exists to answer, each one built so it
      // sits beside the live path's own number rather than next to it.
      //
      // `shadow_sgap` uses the SAME `beatMs` as `sgap` — the window's fused
      // tempo — on purpose. A shadow gap divided by the shadow's own beat and a
      // live gap divided by the live beat are two ratios with different
      // denominators, and the comparison "3.3 beats against 2.0 beats" would
      // then mean nothing. One denominator, two numerators (§13-b).
      if (_shadowSwaps > 0) 'shadow_swaps': _shadowSwaps,
      if (_shadowGapsMs.isNotEmpty && beatMs > 0)
        'shadow_sgap': swapGapBeatHistogram(_shadowGapsMs, beatMs),
      if (_shadowGapsMs.isNotEmpty)
        'shadow_sgap_ms': swapGapMsHistogram(_shadowGapsMs),
      // Where in the bar the shadow swap landed, filed by the LIVE bar counter,
      // so it reads directly against `swap_bar`.
      if (_shadowBar.any((n) => n > 0)) 'shadow_bar': List<int>.from(_shadowBar),
      // The grid's own distance from the beat, against `sphase` for the live
      // path. Until this existed the shadow could say the grid was STEADIER and
      // nothing at all about whether it was CLOSER — and steady-but-wrong reads
      // worse than jittery, because it looks deliberate.
      if (_shadowPhaseBuckets.any((n) => n > 0))
        'shadow_sphase': List<int>.from(_shadowPhaseBuckets),
      // Minting split by whether it MOVED the phase. Together they are an event
      // count without its own size: an interval refinement and a visible jump
      // look the same (§13.4). Emitted whenever the grid ran at all this
      // window, zeros included — "it never jumped" is a reading, "the counter
      // is missing" is not (§13-d).
      if (_shadowModeFrames.isNotEmpty) 'shadow_mint': <String, int>{
        'n': _shadowMintCum - _shadowMintPrev,
        'phase': _shadowPhaseMintCum - _shadowPhaseMintPrev,
      },
      // What the grid would have done where the live path parks (`pg`).
      //
      // All three counts emitted together and zeros included, the whole window
      // through: a field that disappears at zero turns "the grid never ticked
      // there" into "the measurement is missing", and the next reader infers
      // the takeover from an absence (§13-d).
      // §13-d: the +/-300 ms cut on the shared fire lead, with its denominator.
      // Emitted whenever a lead crossed the wire at all this window, zeros
      // included — a counter that only appears when it fires cannot tell "never
      // cut" from "never ran", and that is the whole reason it exists.
      if (leadClip != null && (leadClip.$1 > 0 || leadClip.$3 > 0))
        'lead_clip': <String, int>{
          'out': leadClip.$2,
          'out_n': leadClip.$1,
          'in': leadClip.$4,
          'in_n': leadClip.$3,
        },
      if (_shadowModeFrames.isNotEmpty) 'shadow_pg': <String, int>{
        'tick': _shadowPg['tick'] ?? 0,
        'quiet': _shadowPg['quiet'] ?? 0,
        'nogrid': _shadowPg['nogrid'] ?? 0,
      },
      // The tolerance-free version of the same thing: how far the nearest
      // shadow tick actually was, so the tick/quiet split can be re-derived
      // without trusting the eighth-of-an-interval line.
      if (_shadowPgMs.isNotEmpty) 'shadow_pg_ms': _medianOf(_shadowPgMs),
      // SIGNED, and never folded at either end (§14.-1a). The median alone
      // cannot show a two-sided spread, so the tails ship with it: a field that
      // is symmetric about zero says the two paths are unrelated, and one that
      // is tight around a non-zero value says they are offset by it. The old
      // absolute field could not tell those apart.
      if (shadowPhase.isNotEmpty) 'shadow_phase': shadowPhase[shadowPhase.length ~/ 2],
      if (shadowPhase.isNotEmpty)
        'shadow_phase_p05': shadowPhase[(shadowPhase.length * 0.05).floor()],
      if (shadowPhase.isNotEmpty)
        'shadow_phase_p95': shadowPhase[
            ((shadowPhase.length * 0.95).ceil() - 1).clamp(0, shadowPhase.length - 1)],
      if (shadowPhase.isNotEmpty) 'shadow_phase_n': shadowPhase.length,
      if (_shadowLockS >= 0)
        'shadow_lock_time': double.parse(_shadowLockS.toStringAsFixed(1)),
      // Group client only: longest stretch this window in follower mode with
      // no fresh host packet. Watching for the 30 s coast expiry (Q-4).
      if (_followerStaleMaxS > 0)
        'fol_stale': double.parse(_followerStaleMaxS.toStringAsFixed(1)),
      // Share of gaps that sit on a whole number of beats. Measured on colour
      // swap gaps (_swapGapsMs) when available so mid-beat pulses do not dilute
      // the cadence metric; falls back to all visual gaps when no swaps occurred.
      if (cadGaps.isNotEmpty && beatMs > 0)
        'cad_frac':
            double.parse(gridGapFrac(cadGaps, beatMs).toStringAsFixed(2)),
      if (phaseErr.isNotEmpty && beatMs > 0)
        'off_p50': double.parse(
            (phaseErr[phaseErr.length ~/ 2] * beatMs).toStringAsFixed(1)),
      if (_gridOffN > 0)
        'goff': double.parse((_gridOffSumMs / _gridOffN).toStringAsFixed(1)),
      if (_gridOffN > 0) 'goff_n': _gridOffN,
      if (_gridOffN > 0) 'goff_min': double.parse(_gridOffMin.toStringAsFixed(1)),
      if (_gridOffN > 0) 'goff_max': double.parse(_gridOffMax.toStringAsFixed(1)),
      if (_gridOffN > 1)
        'goff_sd': double.parse(
            _stdDev(_gridOffSumMs, _gridOffSumSq, _gridOffN).toStringAsFixed(1)),
      // Universal grid-offset (all effects, ugoff_enabled). Mirrors goff fields.
      if (_uGridOffN > 0)
        'ugoff': double.parse((_uGridOffSumMs / _uGridOffN).toStringAsFixed(1)),
      if (_uGridOffN > 0) 'ugoff_n': _uGridOffN,
      if (_uGridOffN > 0)
        'ugoff_min': double.parse(_uGridOffMin.toStringAsFixed(1)),
      if (_uGridOffN > 0)
        'ugoff_max': double.parse(_uGridOffMax.toStringAsFixed(1)),
      if (_uGridOffN > 1)
        'ugoff_sd': double.parse(
            _stdDev(_uGridOffSumMs, _uGridOffSumSq, _uGridOffN)
                .toStringAsFixed(1)),
      // BPM source arbiter + weak-drought visibility (2026-07-07).
      if (_srcFrames > 0)
        'src_nat':
            double.parse((_srcNativeN / _srcFrames).toStringAsFixed(2)),
      // Emitted whenever the measure SPOKE, including when the value is 0.00.
      // A field that vanishes at zero cannot be told apart from a field that
      // was never implemented — which is exactly how this one was read as
      // missing on its first session (§12.2, one level down).
      if (_srcFrames > 0 && _bexN > 0)
        'src_bex': double.parse((_srcBexN / _srcFrames).toStringAsFixed(2)),
      if (_srcFrames > 0 && _bexN > 0)
        'bex_take':
            double.parse((_bexStableN / _srcFrames).toStringAsFixed(2)),
      if (_srcFrames > 0 && _bexN > 0)
        'bex_hold': double.parse((_bexHeldN / _srcFrames).toStringAsFixed(2)),
      // Also per WINDOW, not only in session_end: session 59518c62 was killed
      // rather than closed, so it has no session_end at all and every
      // session-level number was lost. A diagnostic that survives only a
      // clean exit is missing exactly when something went wrong.
      if (_holdMaxMs > 0)
        'hold_max_s': double.parse((_holdMaxMs / 1000).toStringAsFixed(1)),
      if (_firstLockedMs >= 0) 'lock_ms': _firstLockedMs,
      if (_bexFirstStableMs >= 0) 'bex_first_ms': _bexFirstStableMs,
      if (_bexN > 0) 'bex_bpm': double.parse((_bexBpmSum / _bexN).toStringAsFixed(1)),
      // Also under the old names until the webapp reads bml_*.
      if (_bmlN > 0) 'bml_bpm': double.parse((_bmlBpmSum / _bmlN).toStringAsFixed(1)),
      if (_bmlRunN > 0) 'bml_ms': double.parse((_bmlRunMsSum / _bmlRunN).toStringAsFixed(1)),
      if (_bmlN > 0) 'btl_bpm': double.parse((_bmlBpmSum / _bmlN).toStringAsFixed(1)),
      if (_bmlRunN > 0) 'btl_ms': double.parse((_bmlRunMsSum / _bmlRunN).toStringAsFixed(1)),
      if (_bexN > 0)
        'bex_score': double.parse((_bexScoreSum / _bexN).toStringAsFixed(3)),
      if (_bexN > 0)
        'bex_prec': double.parse((_bexPrecSum / _bexN).toStringAsFixed(3)),
      if (_nConfEmaN > 0)
        'nconf': double.parse((_nConfEmaSum / _nConfEmaN).toStringAsFixed(3)),
      if (_dConfN > 0)
        'dconf': double.parse((_dConfSum / _dConfN).toStringAsFixed(3)),
      if (_dBpmN > 0)
        'dbpm': double.parse((_dBpmSum / _dBpmN).toStringAsFixed(1)),
      // The native estimate the arbiter is choosing for or against. Once the
      // arbiter leaves native, avg_bpm follows dbpm and their ratio is 1.0 by
      // construction, so without nbpm no guard on the native source can be
      // evaluated from telemetry at all.
      if (_nBpmN > 0)
        'nbpm': double.parse((_nBpmSum / _nBpmN).toStringAsFixed(1)),
      if (_pBpmN > 0)
        'pbpm': double.parse((_pBpmSum / _pBpmN).toStringAsFixed(1)),
      if (_bkN > 0) ..._bankStats(),
      if (_pllN >= 4)
        'pll_sd': double.parse(_circSd(_pllCos / _pllN, _pllSin / _pllN)
            .toStringAsFixed(3)),
      // sl_i10/50/90 intensity; sl_s/m/l share of bars per jump size;
      // sl_chg size changes; sl_hard / sl_soft shown swaps by transition.
      if (_slI.isNotEmpty) ..._slStats(),
      if (_slHard + _slSoft > 0) ...{'sl_hard': _slHard, 'sl_soft': _slSoft},
      // sls1/2/4 share of bars at stride 1/2/4; sls_chg stride changes.
      if (_sls.any((v) => v > 0)) ..._slsStats(),
      // evidence_gate: share of resolved beats per state + confirmation rate.
      if (_egBeats > 0) ..._egStats(),
      // eg_nm near misses; eg_nm_off / eg_nm_abs their mean offsets (ms).
      if (_egNear > 0) ...{
        'eg_nm': _egNear,
        'eg_nm_off': double.parse((_egNearSum / _egNear).toStringAsFixed(1)),
        'eg_nm_abs': double.parse((_egNearAbsSum / _egNear).toStringAsFixed(1)),
      },
      if (_egWhy.isNotEmpty) 'eg_why': Map<String, int>.from(_egWhy),
      // hear {path: [n, onset, regular]}; hear_miss = swaps with no onset in
      // the heard window; hoff10/50/90 signed onset-to-beat offsets (ms).
      if (_hear.isNotEmpty) ..._hearStats(),
      if (_blPs.isNotEmpty) 'bl_ps': Map<String, int>.from(_blPs),
      if (_blSw.isNotEmpty) 'bl_sw': Map<String, int>.from(_blSw),
      // pll_frz share of frames with native conf < 0.3; pll_r50 PLL / published.
      if (_pllConfN > 0)
        'pll_frz': double.parse((_pllFrozenN / _pllConfN).toStringAsFixed(2)),
      if (_pllRatio.isNotEmpty) 'pll_r50': _median3(_pllRatio),
      if (_weakDroughtN > 0) 'wkd': _weakDroughtN,
      // Tempo dwell guard activity in this window (2026-07-10).
      if (_dwlHoldCum - _dwlHoldPrev > 0) 'dwl_hold': _dwlHoldCum - _dwlHoldPrev,
      if (_dwlCommitCum - _dwlCommitPrev > 0)
        'dwl_commit': _dwlCommitCum - _dwlCommitPrev,
      if (_dwlBypCum - _dwlBypPrev > 0) 'dwl_byp': _dwlBypCum - _dwlBypPrev,
      // §15.40, and §13-d: emitted whenever the guard HELD at all this
      // window, zeros included. "it never let go" and "the mechanism was
      // not there" are different facts, and only the first is a reading.
      if (_dwlHoldCum - _dwlHoldPrev > 0 || _dwlRelCum > 0)
        'dwl_rel': _dwlRelCum - _dwlRelPrev,
      // The device's OWN measured mic->emit latency. Absent means the device
      // never reported a usable AudioTimestamp, and that absence is the answer:
      // nothing upstream is being latency-compensated, so the fire lead is the
      // only correction there is. Present means it IS compensated, and a fire
      // lead of the same size is correcting the same error twice.
      if (_captureLatencyMs > 0)
        'cap_lat': double.parse(_captureLatencyMs.toStringAsFixed(1)),
      // Screen brightness telemetry (2026-07-07): mean applied fraction.
      if (_brtN > 0)
        'brt': double.parse((_brtSum / _brtN).toStringAsFixed(2)),
      if (_brtVals.isNotEmpty) ..._pcts('brt', _brtVals),
      if (_bpVals.isNotEmpty) ..._pcts('bp', _bpVals),
      // clar_10/50/90 pulse clarity; dh {stride: n} the density it chose
      // (bl_dh_rate shadow level since 2026-10-04: '1' tempo, '2' half, '4' bar, '8' two bars, 'n' = no full window yet; before that v2 strides, '0' = hold).
      if (_clarVals.isNotEmpty) ..._pcts('clar', _clarVals),
      if (_dh.isNotEmpty) 'dh': Map<String, int>.from(_dh),
      // Effective native direct-onset gate (2026-07-12).
      if (_osfGateN > 0)
        'osf_gate': double.parse((_osfGateSum / _osfGateN).toStringAsFixed(3)),
      // Native octave demotions in this window (2026-07-30).
      if (_octHalvesCum - _octHalvesPrev > 0)
        'oct': _octHalvesCum - _octHalvesPrev,
      // HalfTempoGuard (2026-08-13).
      if (_htgActCum - _htgActPrev > 0) 'htg': _htgActCum - _htgActPrev,
      if (_htgActiveN > 0)
        'htg_pct':
            double.parse((_htgActiveN / _htgFrames).toStringAsFixed(2)),
      if (_htgParityN > 0)
        'htg_hi': double.parse((_htgHiSum / _htgParityN).toStringAsFixed(2)),
      if (_htgParityN > 0)
        'htg_lo': double.parse((_htgLoSum / _htgParityN).toStringAsFixed(2)),
      if (_leadN > 0)
        'lead': double.parse((_leadSum / _leadN).toStringAsFixed(1)),
      if (_lagN > 0)
        'lag': double.parse((_lagSum / _lagN).toStringAsFixed(1)),
      // Musical section shares + drop edges (2026-09-06). Steady is the
      // remainder, so an empty set of keys means the section machinery never
      // left steady in this window.
      if (_secBuildN > 0)
        'sec_bu': double.parse((_secBuildN / _secFrames).toStringAsFixed(2)),
      if (_secDropN > 0)
        'sec_dr': double.parse((_secDropN / _secFrames).toStringAsFixed(2)),
      if (_secBreakN > 0)
        'sec_br': double.parse((_secBreakN / _secFrames).toStringAsFixed(2)),
      if (_dropEdges > 0) 'drops': _dropEdges,
      // Pre-gain level span — what a gain-blind section detector would see.
      if (_rawRmsN > 0)
        'raw_rms': double.parse((_rawRmsSum / _rawRmsN).toStringAsFixed(4)),
      if (_rawRmsN > 0) 'raw_min': double.parse(_rawRmsMin.toStringAsFixed(4)),
      if (_rawRmsN > 0) 'raw_max': double.parse(_rawRmsMax.toStringAsFixed(4)),
    }, nowMs: nowMs);

    _prevAvgRms = avgRms;
    _octHalvesPrev = _octHalvesCum;
    _htgActPrev = _htgActCum;
    _dwlHoldPrev   = _dwlHoldCum;
    _dwlRelPrev    = _dwlRelCum;
    _dwlCommitPrev = _dwlCommitCum;
    _dwlBypPrev    = _dwlBypCum;
    _resetAccumulators();
    _lastBeatSampleMs = nowMs;
  }

  // ── Finish ────────────────────────────────────────────────────────────────

  /// Returns the complete event list ready to be stored as `events jsonb` in
  /// Supabase.  The list is flat and human-readable — no compression.
  ///
  /// Each event has at minimum:
  ///   `t`  — ms since session start
  ///   `e`  — event type string
  List<Map<String, dynamic>> finish({int? peakBpmOverride}) {
    if (!isStarted) return [];
    final nowMs = _nowMs();

    // Flush any remaining beat data accumulated since last periodic flush.
    if (_bpmCount > 0 || _beatCount > 0 || _confCount > 0) {
      _flushBeatSample(nowMs);
    }

    final elapsedMs = nowMs >= _startMs! ? nowMs - _startMs! : 0;
    final durationS = (elapsedMs / 1000).round();
    // Write session_end directly, bypassing the event cap — SQL queries rely on
    // this marker to detect complete sessions and measure total duration.
    if (_events.isEmpty || _events.last['e'] != 'session_end') {
      _events.add({
        't': elapsedMs,
        'e': 'session_end',
        'duration_s': durationS,
        // §13-b and §2b, in two fields that can be read next to each other.
        if (_firstLockedMs >= 0) 'lock_ms': _firstLockedMs,
        if (_bexFirstStableMs >= 0) 'bex_first_ms': _bexFirstStableMs,
        if (_holdMaxMs > 0)
          'bex_hold_max_s': double.parse((_holdMaxMs / 1000).toStringAsFixed(1)),
        if (_sessionSwapGapsMs.isNotEmpty)
          'sgap_ms_p50': _medianOf(_sessionSwapGapsMs),
        if (_qualityProfile.isNotEmpty) 'quality_profile': _qualityProfile,
        if (_profileDowngrades > 0) 'profile_downgrades': _profileDowngrades,
      });
    }

    return List.unmodifiable(_events);
  }

  /// Count one successful swap by trigger path.
  ///
  /// Aggregated and flushed inside [beat_sample] every 10 s — no per-swap
  /// event spam. Path keys are intentionally 2-char to stay cheap:
  ///   P0 (force), P1 (pre-schedule), P2 (PLL beat edge),
  ///   fw (flywheel fallback), pl (heuristic pulse), fe (freeze escape),
  ///   sw (silence-wake), gr (groove fallback).
  ///
  /// [kind] distinguishes what visually changed: 'swap' (full colour swap,
  /// default), 'pulse' (brightness pulse) or 'colour' (colour-only change).
  /// Only non-default kinds are written to drought/burst events.
  // ── §11.6 Where in the BAR the colour landed, parked and unparked ────────
  //
  // The session of 2026-09-14 measured 22.7 % of swaps on the downbeat against
  // the ~25 % of chance and the ~50 % a correctly anchored stride 2 would give.
  // Two mechanisms could produce that — a broken anchor, or the phase guard
  // re-emitting a parked swap at a moment that is no longer the downbeat — and
  // the telemetry could not tell them apart, because it had counts and not a
  // DISTRIBUTION. A six-segment correlation said "two separate mechanisms",
  // which is a likelihood, not a finding.
  //
  // Four slots, twice: unparked and parked. A correctly anchored stride 2 puts
  // everything in slots 0 and 2 of `swap_bar`. If `swap_bar` is anchored and
  // `swap_bar_pg` is flat, the guard is what destroys it; if both are flat, the
  // anchor never worked. One session settles it.
  final List<int> _swapBar = <int>[0, 0, 0, 0];
  final List<int> _swapBarPg = <int>[0, 0, 0, 0];

  /// One swap, with the beat of the bar it landed on and whether the phase
  /// guard had parked it. [beatInBar] is 0-based; anything outside 0..3 is
  /// dropped rather than folded, because a fold would invent a position.
  void logSwapBar(int beatInBar, {required bool parked}) {
    if (!isStarted) return;
    if (beatInBar < 0 || beatInBar > 3) return;
    (parked ? _swapBarPg : _swapBar)[beatInBar]++;
  }

  /// [timed] false (Flash keep-alive `fxk`, issue-116): counted as a change,
  /// but kept out of the swap gaps (`sgap`, `swap_interval_cv`) and the
  /// drought / burst checks — it fires at
  /// an arbitrary phase on an untrusted grid, so it says nothing about rhythm.
  void logSwap(String path, {String kind = 'swap', bool timed = true}) {
    if (!isStarted) return;
    _swapPaths[path] = (_swapPaths[path] ?? 0) + 1;
    _log({
      'e': 'swap',
      'p': path,
      if (kind != 'swap') 'kind': kind,
    });

    // ── Anomaly detection (per-swap, rate-limited) ──────────────────────────
    final nowMs = _nowMs();

    // Untimed (Flash keep-alive): no drought / burst / gap — the real-swap
    // clock is left alone, so a keep-alive every 1.5 s cannot spam droughts.
    if (!timed) {
      _noteVisualEvent(nowMs);
      return;
    }

    // Drought: if previous swap was >8s ago, emit a swap_drought with the gap.
    // First swap of session is excluded (_lastSwapMs < 0). Drought captures
    // "missed swap" candidates where the algorithm went quiet on stable music.
    if (_lastSwapMs >= 0) {
      final gapMs = nowMs - _lastSwapMs;
      if (gapMs >= _droughtThresholdMs) {
        _log({
          'e': 'swap_drought',
          'gap_ms': gapMs,
          'p': path,   // path that broke the drought
          if (kind != 'swap') 'kind': kind,
        }, nowMs: nowMs);
      }
    }

    // Burst: ≥5 swaps in a sliding 1-second window. Suppressed for 2s after
    // emit so transitions don't spam the log. Captures over-fire during gladke
    // tranzicije (smooth song transitions) where the detector keeps swapping.
    if (_burstWindowStartMs < 0 ||
        nowMs - _burstWindowStartMs > _burstWindowMs) {
      _burstWindowStartMs = nowMs;
      _burstCountInWindow = 1;
    } else {
      _burstCountInWindow++;
      if (_burstCountInWindow >= _burstThreshold &&
          (_lastBurstEmitMs < 0 ||
              nowMs - _lastBurstEmitMs > _burstSuppressMs)) {
        _log({
          'e': 'swap_burst',
          'n': _burstCountInWindow,
          'win_ms': nowMs - _burstWindowStartMs,
          'p': path,
          if (kind != 'swap') 'kind': kind,
        }, nowMs: nowMs);
        _lastBurstEmitMs = nowMs;
      }
    }

    if (_lastSwapMs >= 0) {
      _swapGapsMs.add(nowMs - _lastSwapMs);
      // The session-wide list survives the window flush: the median at the end
      // is the one number the owner reads by hand against the record's tempo.
      _sessionSwapGapsMs.add(nowMs - _lastSwapMs);
    }
    _lastSwapMs = nowMs;
    _noteVisualEvent(nowMs);
  }

  /// One thing the eye saw: a colour swap or a brightness pulse. See the
  /// [_visualEvents] field comment for why both count as one kind.
  void _noteVisualEvent(int nowMs) {
    if (_lastVisualMs >= 0) _visualGapsMs.add(nowMs - _lastVisualMs);
    _lastVisualMs = nowMs;
    _visualEvents++;
  }

  /// SP2: record one shared-grid swap boundary crossing on this device, for the
  /// cross-device synchronisation metric. Logged on *every* client whenever the
  /// scheduler crosses a swap interval — independent of the `grid_sync_enabled`
  /// kill switch — so a dark-launch build captures the baseline spread before
  /// the grid ever drives the screen.
  ///
  /// The join key across devices is (`ep`, `si`); `host` is the shared-clock
  /// instant this device computed for the crossing (localMs − clock offset), so
  /// the spread of `host` over all devices for one (`ep`,`si`) ≈ the real-world
  /// simultaneity error. `local` is this device's own wall clock for debugging.
  void logGridSwap({
    required int localMs,
    required int hostMs,
    required int epoch,
    required int swapIndex,
  }) {
    if (!isStarted) return;
    _log({
      'e': 'grid_swap',
      'host': hostMs,
      'local': localMs,
      'ep': epoch,
      'si': swapIndex,
    });
  }

  /// SP2 diagnostic: periodic snapshot of the client grid pipeline so we can see
  /// — on a dark-launch build — *which* gate blocks grid_swap telemetry when no
  /// crossings are logged. Emitted at low rate (~every 3 s) from the client.
  ///   ck   — clock ready (1/0)        off  — clock offset ms (client−host)
  ///   rtt  — clock round-trip ms      sch  — scheduler ready (1/0)
  ///   seed — grid seed index (-1 = unset)
  ///   age  — ms since last grid descriptor update (-1 = never)
  ///   ticks— syncTicks received since session start
  ///   eff  — current effect is a SwapEffect (1/0)
  void logGridDiag({
    required bool clockReady,
    required double offsetMs,
    required double rttMs,
    required bool schedReady,
    required int seedIndex,
    required int gridAgeMs,
    required int syncTicks,
    required bool effSwap,
    String? clockSource,
    int? clockErrMs,
    double? beatConf,
  }) {
    if (!isStarted) return;
    _log({
      'e': 'grid_diag',
      'ck': clockReady ? 1 : 0,
      'off': offsetMs.round(),
      'rtt': rttMs.round(),
      'sch': schedReady ? 1 : 0,
      'seed': seedIndex,
      'age': gridAgeMs,
      'ticks': syncTicks,
      'eff': effSwap ? 1 : 0,
      // issue-23 (sync_tel_enabled): src 'ts2' | 'ow'; err = ts2 rtt/2, -1
      // for one-way (its bias is the unseen min one-way delay); bconf = the
      // host's beat confidence.
      'src': ?clockSource,
      'err': ?clockErrMs,
      if (beatConf != null) 'bconf': double.parse(beatConf.toStringAsFixed(2)),
    });
  }

  /// issue-23 (sync_tel_enabled): group sync context — role, Wi-Fi Aware
  /// support, Wi-Fi locks held, click tone, and (issue-100) `room`: which
  /// channels the room or the guest's discovery brought up (see RoomStatus).
  /// Model and OS are already on the app_sessions row. Logged at session start
  /// and when it changes.
  void logSyncContext(Map<String, Object?> ctx) {
    if (!isStarted) return;
    _log({'e': 'sync_ctx', ...ctx});
  }

  /// issue-23: the [SyncTelemetry] session summary. Written directly into
  /// [_events] (like `session_end`) with monotonic elapsed `t` so a long show
  /// that fills the protected reserve lane never loses its final summary.
  void logSyncSummary(Map<String, dynamic> summary) {
    if (_startMs == null) return;
    final ts = _nowMs();
    final t = ts >= _startMs! ? ts - _startMs! : 0;
    _events.add({
      'e': 'sync_sum',
      ...summary,
      't': t,
    });
  }

  /// issue-106: acoustic-lag session summary of a group guest (`alag_*`).
  /// Written directly into [_events] like [logSyncSummary], so it does not
  /// depend on sync telemetry being enabled.
  void logAcousticLag(Map<String, Object> summary) {
    if (_startMs == null || summary.isEmpty) return;
    final ts = _nowMs();
    final t = ts >= _startMs! ? ts - _startMs! : 0;
    _events.add({'e': 'alag', ...summary, 't': t});
  }

  /// issue-128: hardware torch latency (p50/p95), call rate and stuck-state
  /// session summary (`torch_sum`). Written directly into [_events] like
  /// [logSyncSummary] so long shows never drop it.
  void logTorchSummary(Map<String, Object> summary) {
    if (_startMs == null || summary.isEmpty) return;
    final ts = _nowMs();
    final t = ts >= _startMs! ? ts - _startMs! : 0;
    _events.add({'e': 'torch_sum', ...summary, 't': t});
  }

  /// Count one blocked swap candidate by block reason. See class header for
  /// reason keys. Aggregated like [logSwap] — no per-event log entry.
  // ── GridEngine metrics (§13). Empty until the engine is wired ───────────
  //
  // Declared now, filled in B6. A metric that appears in the same release as
  // the behaviour it measures has no A arm: there is no window where the old
  // path was running and the number was already being recorded. These ship
  // ahead of the engine so the baseline and the shadow run come from the same
  // build.

  /// Which state the grid was in, in frames, keyed by GridMode.name.
  final Map<String, int> _gridModeFrames = <String, int>{};
  int _gridEpochs = 0;
  int _gridReanchors = 0;
  int _gridRuptures = 0;

  /// Measured audio-to-photon latency (§10.1), ms. 0 = never measured.
  double _latencyCalMs = 0;

  /// Share of frames where the brightness target was above the device cap
  /// (§18.2). Without it there is no way to tell how much of the room is not
  /// at the intended level.
  int _brightnessFrames = 0;
  int _brightnessCappedFrames = 0;

  // ── Shadow-mode metrics (§13). The grid computes, nothing is drawn ───────
  //
  // The point of the shadow run: one field session yields the baseline of the
  // OLD path AND what the grid would have done on the same audio, from the same
  // build, without a single changed pixel.

  final List<int> _shadowGapsMs = <int>[];
  int _shadowSwaps = 0;
  final List<int> _shadowBar = <int>[0, 0, 0, 0];

  /// Where in the BEAT the shadow grid's own swaps landed — the question
  /// `shadow_cv` cannot answer. Same eight bins as `sphase`.
  final List<int> _shadowPhaseBuckets = <int>[0, 0, 0, 0, 0, 0, 0, 0];
  final Map<String, int> _shadowPg = <String, int>{};
  final List<int> _shadowPgMs = <int>[];
  final Map<String, int> _shadowModeFrames = <String, int>{};
  int _shadowEpochs = 0;

  /// SIGNED ms from the nearest shadow tick to the instant each ACTUAL swap was
  /// have produced, ms. The one number that says whether the old path was
  /// already near the grid or somewhere else entirely.
  final List<int> _shadowPhaseMs = <int>[];

  /// Seconds from the first audio frame to the shadow grid's first GRID_LOCK.
  /// -1 until it happens; it may never happen, and that is a result.
  double _shadowLockS = -1;

  /// One frame of shadow state. Cheap on purpose — called at the analysis rate.
  /// Epochs the shadow grid minted, and how many of those MOVED the phase.
  /// Cumulative from the engine; the window emits the delta.
  void logShadowMints(int mints, int phaseMints) {
    if (!isStarted) return;
    _shadowMintCum = mints;
    _shadowPhaseMintCum = phaseMints;
  }

  void logShadowFrame({
    required String mode,
    required int epochId,
    double? lockAfterS,
  }) {
    if (!isStarted) return;
    _shadowModeFrames[mode] = (_shadowModeFrames[mode] ?? 0) + 1;
    if (epochId != _lastShadowEpochId) {
      if (_lastShadowEpochId >= 0) _shadowEpochs++;
      _lastShadowEpochId = epochId;
    }
    if (lockAfterS != null && _shadowLockS < 0) _shadowLockS = lockAfterS;
  }

  int _lastShadowEpochId = -1;
  int _shadowMintCum = 0;
  int _shadowMintPrev = 0;
  int _shadowPhaseMintCum = 0;
  int _shadowPhaseMintPrev = 0;

  /// One swap the shadow grid would have made, with the LIVE bar counter's
  /// position for the frame it fell on. A negative [beatInBar], or one outside
  /// 0..3, is dropped rather than folded — a fold would invent a position.
  ///
  /// Called for EVERY shadow swap, including the first of the session, which
  /// has no gap to report and is still a swap.
  void logShadowSwap(int gapMs, {int beatInBar = -1, double? beatPhase}) {
    if (!isStarted) return;
    _shadowSwaps++;
    if (gapMs > 0) _shadowGapsMs.add(gapMs);
    if (beatInBar >= 0 && beatInBar <= 3) _shadowBar[beatInBar]++;
    // Bucketed with the SAME rule as the live path's `sphase`, deliberately:
    // two histograms of "where in the beat" built on two rules are not a
    // comparison. See [logSwapPhase] — this is that code, on purpose.
    if (beatPhase != null && beatPhase.isFinite) {
      var p = beatPhase % 1.0;
      if (p < 0) p += 1.0;
      _shadowPhaseBuckets[(p * 8).floor().clamp(0, 7)]++;
    }
  }

  /// What the shadow grid would have done at an instant the live path blocked.
  ///
  /// [verdict] is `tick`, `quiet` or `nogrid`; [distMs] is the distance to the
  /// nearest shadow tick, or negative when there is no ticking grid. The
  /// distance is kept only where there IS one — a -1 averaged into a median is
  /// the sentinel-as-a-number error (§15.32).
  void logShadowBlock(String verdict, int distMs) {
    if (!isStarted) return;
    _shadowPg[verdict] = (_shadowPg[verdict] ?? 0) + 1;
    if (distMs >= 0) _shadowPgMs.add(distMs);
  }

  /// Signed ms from the shadow grid's nearest tick to an ACTUAL swap.
  ///
  /// No `abs()`. The previous version took one here and another in the shadow
  /// runner, and between them they turned the one question the shadow run
  /// exists to answer — do the two paths agree on phase — into a number that
  /// pure geometry reproduces.
  void logShadowPhase(int deltaMs) {
    if (!isStarted) return;
    _shadowPhaseMs.add(deltaMs);
  }

  /// Close the 10 s window now.
  ///
  /// Test seam. The flush is wall-clock throttled, so without it nothing can
  /// check the distinction the reset block depends on: a per-window counter
  /// must be cleared and a session fact — the first lock, the measured latency
  /// — must not. That distinction is invisible inside a single window, which is
  /// the only window a unit test can otherwise reach.
  @visibleForTesting
  void flushWindowForTest() {
    if (!isStarted) return;
    _flushBeatSample(_nowMs());
  }

  /// One frame of the real grid, once it is drawing (stage C).
  void logGridFrame({required String mode, required int epochId}) {
    if (!isStarted) return;
    _gridModeFrames[mode] = (_gridModeFrames[mode] ?? 0) + 1;
    if (epochId != _lastGridEpochId) {
      if (_lastGridEpochId >= 0) _gridEpochs++;
      _lastGridEpochId = epochId;
    }
  }

  int _lastGridEpochId = -1;

  void logGridReanchor() {
    if (isStarted) _gridReanchors++;
  }

  void logGridRupture() {
    if (isStarted) _gridRuptures++;
  }

  /// The quality profile in force, and how many times it was downgraded.
  ///
  /// A CONFOUNDER, recorded so the baseline can be segmented by it — not a
  /// judgement about the device. A downgrade changes `featureHz` and the buffer
  /// size, so two sessions on the same phone in different profiles are two
  /// different pipelines, and averaging them hides whichever effect is being
  /// measured. Battery level got exactly this treatment (QUERIES.md Q9) after
  /// it turned out to be doing the same thing to the swap-interval numbers.
  ///
  /// The downgrade trigger itself is wrong on one platform (§15.26, G-18) and
  /// is deliberately NOT being fixed yet: changing which devices run which
  /// profile while the A arm is being collected would put two configurations
  /// into one baseline.
  void logQualityProfile({required String profile, required int downgrades}) {
    if (!isStarted) return;
    _qualityProfile = profile;
    _profileDowngrades = downgrades;
  }

  String _qualityProfile = '';
  int _profileDowngrades = 0;

  /// The measured audio-to-photon lead (§10.1), in ms.
  ///
  /// One guard, at emission, not two. A `ms > 0` test here as well would be a
  /// second route to the same effect, and the mutation sweep showed what that
  /// costs: removing either one alone changed nothing, so no test could tell
  /// them apart and neither was verified (§15.24).
  void logLatencyCalibration(double ms) {
    if (isStarted) _latencyCalMs = ms;
  }

  /// §18.1-a — pulled once per window, from whoever owns the panel writes.
  ///
  /// Returns `(writes, |delta| histogram)` and clears them. A pull rather than
  /// a push so the counters reset on the same boundary as every other window
  /// metric; a push would drift by one window whenever a flush is truncated.
  (int, List<int>) Function()? brightnessDrain;

  /// issue-92 — writes `brt_max_step` shortened in this window (`brt_lim`).
  int Function()? brightnessLimitDrain;

  /// §13-d — pulled once per window, from the grid-descriptor codec.
  ///
  /// Returns `(leadsWritten, clampedOut, leadsRead, clampedIn)` and clears
  /// them. The codec is a pure wire format with no instance to hang a callback
  /// on, so the counters live on it as statics and this is the seam that keeps
  /// the logger free of an `lib/audio` import.
  (int, int, int, int) Function()? leadClampDrain;

  // ── §13.4 Every drawn event carries its own size ─────────────────────────
  //
  // `_visualGapsMs` mixed colour swaps and brightness pulses into one list and
  // misled two separate analyses: a 9 ms "gap" was a pulse next to a swap, and
  // 87 % of windows looked like WCAG breaches that were not. Splitting out
  // `_swapGapsMs` cured that one case. The rule cures all of them: whatever
  // changes pixels records HOW BIG the change was and WHICH path made it, and
  // the filtering happens at analysis time.
  //
  // Size is WCAG relative luminance, the same quantity `fl_delta_l` is set in,
  // so a count and a threshold can finally be compared.

  /// Luminance step at or above which a change counts as a general flash. Set
  /// from the live `FlashLimiter` so the two never drift apart.
  double drawFlashThreshold = 0.10;

  double? _lastDrawnL;
  int _drawChanges = 0;
  double _drawMaxDl = 0.0;
  final List<int> _drawDlHist = <int>[0, 0, 0, 0];
  final Map<String, int> _drawFlashSrc = <String, int>{};

  /// One frame's worth of drawn colour, as its WCAG relative luminance, tagged
  /// with the path that produced it ('swap', 'pulse', 'grp', …).
  ///
  /// Called on EVERY painted frame, not only on changes: the size of a step is
  /// only defined against what was on screen the frame before, and deciding
  /// "nothing changed" is this method's job, not the caller's (§15.29).
  void logDrawn(double luminance, String source) {
    if (!isStarted) return;
    final prev = _lastDrawnL;
    _lastDrawnL = luminance;
    if (prev == null) return;
    final dl = (luminance - prev).abs();
    if (dl <= 0.0) return;
    _drawChanges++;
    if (dl > _drawMaxDl) _drawMaxDl = dl;
    if (dl < 0.02) {
      _drawDlHist[0]++;
    } else if (dl < 0.10) {
      _drawDlHist[1]++;
    } else if (dl < 0.25) {
      _drawDlHist[2]++;
    } else {
      _drawDlHist[3]++;
    }
    if (dl >= drawFlashThreshold) {
      _drawFlashSrc[source] = (_drawFlashSrc[source] ?? 0) + 1;
    }
  }

  /// One rendered frame, and whether the brightness target hit the device cap.
  void logBrightnessFrame({required bool capped}) {
    if (!isStarted) return;
    _brightnessFrames++;
    if (capped) _brightnessCappedFrames++;
  }

  /// Share of a window spent in each state, rounded to 2 decimals.
  ///
  /// The single most important number of the shadow run: mostly LOCK means the
  /// grid had a tempo to stand on and the rework is solving the stated problem;
  /// mostly COAST means the grid is coasting on a guess and the real problem is
  /// tempo detection, which this rework does not touch.
  static Map<String, double>? _modeRatio(Map<String, int> frames) {
    final total = frames.values.fold<int>(0, (a, b) => a + b);
    if (total == 0) return null;
    return <String, double>{
      for (final e in frames.entries)
        e.key: double.parse((e.value / total).toStringAsFixed(2)),
    };
  }

  void logSwapBlocked(String reason) {
    if (!isStarted) return;
    _swapBlocks[reason] = (_swapBlocks[reason] ?? 0) + 1;

    final nowMs = _nowMs();
    if (_lastSwapBlockedEmitMs < 0 ||
        (nowMs - _lastSwapBlockedEmitMs) >= 250 ||
        (reason != _lastSwapBlockedReason &&
            (nowMs - _lastSwapBlockedEmitMs) >= 100)) {
      _lastSwapBlockedEmitMs = nowMs;
      _lastSwapBlockedReason = reason;
      _log({
        'e': 'swap_blocked',
        'r': reason,
      }, nowMs: nowMs);
    }
  }

  /// The effective colour stride changed. Marks the current window so
  /// `swap_interval_cv` can be read without mistaking a deliberate cadence
  /// change for jitter. After GridEngine this is an epoch change.
  /// A BarCadence transition event (2026-09-26): `coast_start`, `coast_end`
  /// {ms, how: same|new|expired}, `antiphase_flip` {r, v, why}, `prior_lock`
  /// {bpm}, `bl_regular` {ms: loss of the grid → four regular swaps again}.
  /// Logged as its own event and counted into the window's `bl_ev`.
  void logBarEvent(String event, Map<String, Object> fields) {
    _barEvents[event] = (_barEvents[event] ?? 0) + 1;
    _log({'e': event, ...fields});
  }

  void logOnsetPhase(double diff, double conf, bool trusted) {
    _opDiff.add(diff);
    _opConf.add(conf);
    if (trusted) _opTrusted++;
  }

  /// PLL phase (0 = its beat) at a BarCadence swap. The swaps follow a smooth
  /// flywheel, so the spread of the PLL phase there is the PLL's own wobble.
  void logPllPhase(double phase) {
    _pllCos += cos(2 * pi * phase);
    _pllSin += sin(2 * pi * phase);
    _pllN++;
  }

  /// Beat presence of one closed bar (BeatPresence).
  void logBeatPresence(double v) {
    if (v.isFinite) _bpVals.add(v);
  }

  /// One pulse-clarity measurement and the stride it asks for (null before
  /// a full window).
  void logDensity(double clarity, int? stride) {
    if (clarity.isFinite) _clarVals.add(clarity);
    final k = stride?.toString() ?? 'n';
    _dh[k] = (_dh[k] ?? 0) + 1;
  }

  /// `<key>_10`, `<key>_50`, `<key>_90` of [v].
  static Map<String, double> _pcts(String key, List<double> v) {
    final s = List<double>.of(v)..sort();
    double q(double f) =>
        double.parse(s[((s.length - 1) * f).round()].toStringAsFixed(2));
    return {'${key}_10': q(0.1), '${key}_50': q(0.5), '${key}_90': q(0.9)};
  }

  /// 0 = 1, 1 = 2x, 2 = 1/2, 3 = 3:2 or 2:3, 4 = 4:3 or 3:4, 5 = other
  /// (each ±4 %). Bank tempo over published tempo.
  static int bankRatioClass(double r) {
    bool near(double m) => (r / m - 1).abs() <= 0.04;
    if (near(1)) return 0;
    if (near(2)) return 1;
    if (near(0.5)) return 2;
    if (near(1.5) || near(2 / 3)) return 3;
    if (near(4 / 3) || near(0.75)) return 4;
    return 5;
  }

  Map<String, num> _bankStats() {
    double r(num v, int d) => double.parse(v.toStringAsFixed(d));
    return {
      'bank_bpm': r(_bkBpmSum / _bkN, 1),
      'bank_conf': r(_bkConfSum / _bkN, 2),
      for (var i = 0; i < 6; i++)
        ['bk_r1', 'bk_r2', 'bk_rh', 'bk_r32', 'bk_r43', 'bk_ro'][i]:
            r(_bkRatio[i] / _bkN, 2),
    };
  }

  static double _circSd(double c, double s) {
    final r = sqrt(c * c + s * s).clamp(1e-9, 1.0);
    return sqrt(-2 * log(r)) / (2 * pi);
  }

  /// One closed bar from SectionLevel. [sizeIndex] 0 small, 1 medium, 2 large.
  void logSectionBar(double intensity, int sizeIndex) {
    if (!intensity.isFinite || sizeIndex < 0 || sizeIndex > 2) return;
    _slI.add(intensity);
    _slSize[sizeIndex]++;
    if (_slLastSize >= 0 && sizeIndex != _slLastSize) _slChanges++;
    _slLastSize = sizeIndex;
  }

  /// One closed bar's stride (1, 2 or 4 beats; shadow while sl_stride off).
  void logStrideBar(int stride) {
    final k = switch (stride) { 1 => 0, 2 => 1, 4 => 2, 8 => 3, _ => -1 };
    if (k >= 0) _sls[k]++;
  }

  /// One resolved beat of the evidence gate. [stateIndex] 0 A, 1 B, 2 C, 3 D;
  /// [confirmed] = an onset was heard in the window around the predicted beat.
  ///
  /// [missOffsetMs]: for an unconfirmed beat, the nearest regular onset (NaN
  /// when none within 4x the window). [reason]: the gate's reason code;
  /// `init` (gate off) is not counted.
  void logEgBeat(int stateIndex, bool confirmed,
      {double missOffsetMs = double.nan, String reason = 'init'}) {
    if (stateIndex < 0 || stateIndex > 3) return;
    _egState[stateIndex]++;
    _egBeats++;
    if (confirmed) _egConfirmed++;
    if (!confirmed && missOffsetMs.isFinite) {
      _egNear++;
      _egNearSum += missOffsetMs;
      _egNearAbsSum += missOffsetMs.abs();
    }
    if (reason != 'init') _egWhy[reason] = (_egWhy[reason] ?? 0) + 1;
  }

  /// One BarCadence swap resolved against what was heard. [path] `in` / `fw`
  /// / `co`; [offsetMs] NaN when no onset was within the search window.
  void logSwapHearing(String path, bool onset, bool regular, double offsetMs,
      [double regularOffsetMs = double.nan]) {
    final c = _hear.putIfAbsent(path, () => [0, 0, 0]);
    c[0]++;
    if (onset) c[1]++;
    if (regular) c[2]++;
    if (offsetMs.isFinite) _hearOff.add(offsetMs);
    if (regularOffsetMs.isFinite) _hearRegOff.add(regularOffsetMs);
  }

  /// One committed BarCadence swap: its phase source and stride reason.
  void logBlSwap(String phaseSrc, String strideWhy) {
    _blPs[phaseSrc] = (_blPs[phaseSrc] ?? 0) + 1;
    if (strideWhy.isNotEmpty) _blSw[strideWhy] = (_blSw[strideWhy] ?? 0) + 1;
  }

  Map<String, Object> _hearStats() {
    var miss = 0;
    for (final c in _hear.values) {
      miss += c[0] - c[1];
    }
    final v = List<double>.of(_hearOff)..sort();
    final w = List<double>.of(_hearRegOff)..sort();
    double q(double f) =>
        double.parse(v[((v.length - 1) * f).round()].toStringAsFixed(0));
    double qr(double f) =>
        double.parse(w[((w.length - 1) * f).round()].toStringAsFixed(0));
    return {
      'hear': {for (final e in _hear.entries) e.key: List<int>.of(e.value)},
      'hear_miss': miss,
      if (v.isNotEmpty) ...{
        'hoff10': q(0.1),
        'hoff50': q(0.5),
        'hoff90': q(0.9),
        'hoff_n': v.length,
      },
      // hoffr*: the same against the nearest REGULAR onset — the field
      // phase measure (a bare onset edge is near chance on field material).
      if (w.isNotEmpty) ...{
        'hoffr10': qr(0.1),
        'hoffr50': qr(0.5),
        'hoffr90': qr(0.9),
        'hoffr_n': w.length,
      },
    };
  }

  static double _median3(List<double> xs) {
    final v = List<double>.of(xs)..sort();
    return double.parse(v[v.length ~/ 2].toStringAsFixed(3));
  }

  /// `eg_state` {from, to} — A/B/C/D as single letters.
  void logEgState(String from, String to) =>
      logBarEvent('eg_state', {'from': from, 'to': to});

  Map<String, num> _egStats() {
    double r(int v) => double.parse((v / _egBeats).toStringAsFixed(2));
    return {
      'eg_a': r(_egState[0]),
      'eg_b': r(_egState[1]),
      'eg_c': r(_egState[2]),
      'eg_d': r(_egState[3]),
      'eg_cf': r(_egConfirmed),
      'eg_n': _egBeats,
    };
  }

  /// `sl_stride_chg` {from, to, lvl: s|m|l}.
  void logStrideChange(int from, int to, String level) {
    _slsChg++;
    logBarEvent('sl_stride_chg', {'from': from, 'to': to, 'lvl': level});
  }

  Map<String, num> _slsStats() {
    final n = _sls[0] + _sls[1] + _sls[2] + _sls[3];
    double r(int v) => double.parse((v / n).toStringAsFixed(2));
    return {
      'sls1': r(_sls[0]),
      'sls2': r(_sls[1]),
      'sls4': r(_sls[2]),
      'sls8': r(_sls[3]),
      'sls_chg': _slsChg,
    };
  }

  /// Every shown swap: hard cut or crossfade (what sl_jump renders / would).
  void logJumpSwap(bool hard) => hard ? _slHard++ : _slSoft++;

  Map<String, num> _slStats() {
    double r(double v) => double.parse(v.toStringAsFixed(2));
    final v = List<double>.of(_slI)..sort();
    double q(double f) => v[((v.length - 1) * f).round()];
    final n = v.length;
    return {
      'sl_i10': r(q(0.1)),
      'sl_i50': r(q(0.5)),
      'sl_i90': r(q(0.9)),
      'sl_s': r(_slSize[0] / n),
      'sl_m': r(_slSize[1] / n),
      'sl_l': r(_slSize[2] / n),
      'sl_chg': _slChanges,
    };
  }

  void logOnsetCandidates(Map<String, double> conf) {
    conf.forEach((k, v) => (_opCand[k] ??= <double>[]).add(v));
  }

  Map<String, double> _opStats() {
    double r(double v, int d) => double.parse(v.toStringAsFixed(d));
    final c = List<double>.of(_opConf)..sort();
    final d = List<double>.of(_opDiff)..sort();
    double q(List<double> v, double f) => v[((v.length - 1) * f).round()];
    final n = d.length;
    final mean = d.reduce((a, b) => a + b) / n;
    final variance =
        d.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) / n;
    return {
      'op_c10': r(q(c, 0.1), 2),
      'op_c50': r(q(c, 0.5), 2),
      'op_c90': r(q(c, 0.9), 2),
      'op_hi': r(c.where((x) => x >= 3).length / c.length, 2),
      'op_d': r(q(d, 0.5), 3),
      'op_dsd': r(sqrt(variance), 3),
      'op_t': r(_opTrusted / n, 2),
    };
  }

  void logCadenceChange() {
    if (!isStarted) return;
    _cadenceChanges++;
  }

  /// How long this client has been in follower mode without a fresh host
  /// packet, in seconds. Keeps the window maximum.
  ///
  /// Answers one question and changes nothing: a client whose grid has gone
  /// stale past `_gridCoastMs` (30 s) keeps `followerMode = true` with no
  /// `applyHostSwap` arriving, so it can sit on one colour. The fix belongs
  /// with GridEngine — under it the correct behaviour is "carry the epoch on,
  /// then fall back to a local GridEngine", not "switch to the reactive path
  /// we are deleting". So measure first: if the field never approaches 30 s,
  /// the bug is theoretical and waiting costs nothing.
  void logFollowerStale(double seconds) {
    if (!isStarted || !seconds.isFinite || seconds <= 0) return;
    if (seconds > _followerStaleMaxS) _followerStaleMaxS = seconds;
  }

  /// Record the beat-grid phase (0–1) at which a swap fired, for the
  /// swap-phase consistency histogram. [isDownbeat] is the bar-counter's view
  /// of whether this beat is the (anchored) musical downbeat. Aggregated into
  /// [beat_sample]; see [_swapPhaseBuckets] for interpretation.
  void logSwapPhase(double phase, {bool isDownbeat = false, String snrBucket = 'mid'}) {
    if (!isStarted) return;
    var p = phase % 1.0;
    if (p < 0) p += 1.0;
    var bucket = (p * 8).floor();
    if (bucket < 0) bucket = 0;
    if (bucket > 7) bucket = 7;
    _swapPhaseBuckets[bucket]++;
    _swapPhaseErr.add(p <= 0.5 ? p : 1.0 - p);
    (_swapPhaseBySnr[snrBucket] ?? _swapPhaseBySnr['mid']!)[bucket]++;
    if (isDownbeat) {
      _swapOnDownbeat++;
    } else {
      _swapOffDownbeat++;
    }
  }

  /// Count a low-tier HOLD that skipped a predicted grid beat (a swap candidate
  /// rejected by off-beat discipline). Aggregated into [beat_sample] as
  /// `swap_hold_<bucket>`; a proxy for "missed beats" in low-SNR passages.
  void logSwapHold({String snrBucket = 'mid'}) {
    if (!isStarted) return;
    final key = _swapHoldBySnr.containsKey(snrBucket) ? snrBucket : 'mid';
    _swapHoldBySnr[key] = _swapHoldBySnr[key]! + 1;
  }

  @visibleForTesting
  Map<String, List<int>> debugSwapPhaseSnapshot() => _swapPhaseBySnr;
  @visibleForTesting
  int debugHoldCount(String bucket) => _swapHoldBySnr[bucket] ?? 0;
  @visibleForTesting
  void debugAddSwapGap(int gapMs) => _swapGapsMs.add(gapMs);
  @visibleForTesting
  void debugAddVisualGap(int gapMs) => _visualGapsMs.add(gapMs);

  /// Log an adaptive threshold change (from AdaptiveBeatThreshold).
  void logThresholdAdaptation({
    required double newThreshold,
    required String direction,
    required int totalBeats,
  }) {
    _log({
      'e': 'thresh_adapt',
      'thresh': double.parse(newThreshold.toStringAsFixed(3)),
      'dir': direction,
      'beats': totalBeats,
    });
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  /// Log microphone saturation start (gain pinned at floor ≥3s).
  void logSaturationStart() => _log({'e': 'saturation_start'});

  /// Log microphone saturation end (gain recovered above floor).
  void logSaturationEnd() => _log({'e': 'saturation_end'});

  void _resetAccumulators() {
    _bpmSum    = 0; _bpmCount  = 0; _beatCount = 0;
    _liveConfSum = 0; _liveConfCount = 0;
    _accCycle = 0; _accConSum = 0; _accConN = 0;
    _accVerdictFrames = 0; _accFrames = 0;
    _confSum   = 0; _confCount = 0; _minConf   = 1.0;
    _goodBeats = 0; _badBeats  = 0;
    _rmsSum    = 0; _rmsCount  = 0;
    _gainSum   = 0; _gainCount = 0;
    _threshSum = 0; _threshCount = 0;
    _lockedN   = 0; _driftingN = 0; _searchingN = 0;
    _clusters  = 0; _cwStart   = -1; _cwBeats   = 0;
    _swapPaths.clear(); _swapBlocks.clear();
    for (var i = 0; i < 4; i++) {
      _swapBar[i] = 0;
      _swapBarPg[i] = 0;
    }
    for (var i = 0; i < _swapPhaseBuckets.length; i++) {
      _swapPhaseBuckets[i] = 0;
    }
    _swapOnDownbeat = 0; _swapOffDownbeat = 0;
    for (final list in _swapPhaseBySnr.values) {
      for (var i = 0; i < list.length; i++) {
        list[i] = 0;
      }
    }
    _swapHoldBySnr.updateAll((key, value) => 0);
    _beatPulses = 0;
    // _lastVisualMs is NOT cleared: the gap across a window boundary is real.
    _visualEvents = 0; _visualGapsMs.clear(); _swapGapsMs.clear();
    _cadenceChanges = 0;
    _barEvents.clear();
    _opDiff.clear();
    _opCand.clear();
    _opConf.clear();
    _opTrusted = 0;
    _followerStaleMaxS = 0.0;
    // Per-window GridEngine counters. `_shadowLockS` and `_latencyCalMs` are
    // NOT cleared: both are session facts, not window facts, and a lock that
    // happened in window 1 did not stop having happened in window 2.
    _gridModeFrames.clear();
    _shadowModeFrames.clear();
    _gridEpochs = 0; _gridReanchors = 0; _gridRuptures = 0;
    _shadowEpochs = 0;
    _shadowGapsMs.clear();
    _shadowPhaseMs.clear();
    _shadowSwaps = 0;
    for (var i = 0; i < 4; i++) {
      _shadowBar[i] = 0;
    }
    for (var i = 0; i < 8; i++) {
      _shadowPhaseBuckets[i] = 0;
    }
    _shadowPg.clear();
    _shadowMintPrev = _shadowMintCum;
    _shadowPhaseMintPrev = _shadowPhaseMintCum;
    _shadowPgMs.clear();
    _brightnessFrames = 0; _brightnessCappedFrames = 0;
    _bcConfirmPrev = _bcConfirmCum; _bcMissPrev = _bcMissCum;
    _bcConfNatPrev = _bcConfNatCum; _bcConfOsfPrev = _bcConfOsfCum;
    _drawChanges = 0; _drawMaxDl = 0.0; _drawFlashSrc.clear();
    for (var i = 0; i < _drawDlHist.length; i++) {
      _drawDlHist[i] = 0;
    }
    _swapPhaseErr.clear();
    _gridOffSumMs = 0; _gridOffN = 0;
    _gridOffMin = 0; _gridOffMax = 0; _gridOffSumSq = 0;
    _uGridOffSumMs = 0; _uGridOffN = 0;
    _uGridOffMin = 0; _uGridOffMax = 0; _uGridOffSumSq = 0;
    _srcFrames = 0; _srcNativeN = 0;
    _srcBexN = 0; _bexStableN = 0; _bexHeldN = 0; _bexN = 0;
    _bexBpmSum = 0; _bexScoreSum = 0; _bexPrecSum = 0;
    _bmlN = 0; _bmlBpmSum = 0; _bmlRunN = 0; _bmlRunMsSum = 0;
    _nConfEmaSum = 0; _nConfEmaN = 0;
    _dConfSum = 0; _dConfN = 0;
    _dBpmSum = 0; _dBpmN = 0;
    _nBpmSum = 0; _nBpmN = 0;
    _pBpmSum = 0; _pBpmN = 0;
    _bkBpmSum = 0; _bkConfSum = 0; _bkN = 0; _bkRatio.fillRange(0, 6, 0);
    _pllCos = 0; _pllSin = 0; _pllN = 0;
    _slI.clear(); _slSize.fillRange(0, 3, 0); _slChanges = 0;
    _slHard = 0; _slSoft = 0;
    _sls.fillRange(0, 4, 0); _slsChg = 0;
    _egState.fillRange(0, 4, 0); _egBeats = 0; _egConfirmed = 0;
    _egNear = 0; _egNearSum = 0; _egNearAbsSum = 0; _egWhy.clear();
    _hear.clear(); _hearOff.clear(); _hearRegOff.clear();
    _blPs.clear(); _blSw.clear();
    _pllFrozenN = 0; _pllConfN = 0; _pllRatio.clear();
    _weakDroughtN = 0;
    _brtSum = 0; _brtN = 0; _brtVals.clear(); _bpVals.clear();
    _clarVals.clear(); _dh.clear();
    _osfGateSum = 0; _osfGateN = 0;
    _htgFrames = 0; _htgActiveN = 0;
    _htgHiSum = 0; _htgLoSum = 0; _htgParityN = 0;
    _leadSum = 0; _leadN = 0; _lagSum = 0; _lagN = 0;
    _secFrames = 0; _secBuildN = 0; _secDropN = 0; _secBreakN = 0;
    _dropEdges = 0;
    _rawRmsSum = 0; _rawRmsN = 0; _rawRmsMin = 0; _rawRmsMax = 0;
  }

  /// Count one brightness-only beat pulse (colour withheld by the stride).
  /// Aggregated into beat_sample 'pulses' — deliberately NOT routed through
  /// [logSwap] so drought/burst detection keeps measuring real colour swaps.
  void logBeatPulse() {
    if (!isStarted) return;
    _beatPulses++;
    _noteVisualEvent(_nowMs());
  }

  /// Record one grid-vs-music offset sample (ms). Positive = the musical onset
  /// arrived before the next grid beat (grid late). Aggregated into
  /// beat_sample as 'goff' (mean) + 'goff_n' (sample count).
  void logGridOffset(double offsetMs) {
    if (!isStarted) return;
    if (_gridOffN == 0) {
      _gridOffMin = offsetMs;
      _gridOffMax = offsetMs;
    } else {
      if (offsetMs < _gridOffMin) _gridOffMin = offsetMs;
      if (offsetMs > _gridOffMax) _gridOffMax = offsetMs;
    }
    _gridOffSumMs += offsetMs;
    _gridOffSumSq += offsetMs * offsetMs;
    _gridOffN++;
  }

  /// Record one effect-independent grid-offset sample (ms) from
  /// [GridOffsetProbe]. Same sign convention as [logGridOffset]; aggregated
  /// into beat_sample as `ugoff*`. Additive — does not affect the goff path.
  void logUniversalGridOffset(double offsetMs) {
    if (!isStarted) return;
    if (_uGridOffN == 0) {
      _uGridOffMin = offsetMs;
      _uGridOffMax = offsetMs;
    } else {
      if (offsetMs < _uGridOffMin) _uGridOffMin = offsetMs;
      if (offsetMs > _uGridOffMax) _uGridOffMax = offsetMs;
    }
    _uGridOffSumMs += offsetMs;
    _uGridOffSumSq += offsetMs * offsetMs;
    _uGridOffN++;
  }

  /// Population standard deviation from running sum + sum-of-squares.
  double _stdDev(double sum, double sumSq, int n) {
    if (n < 2) return 0.0;
    final mean = sum / n;
    final variance = (sumSq / n) - (mean * mean);
    return variance > 0 ? sqrt(variance) : 0.0;
  }

  /// Emit the SwapQualityMonitor's aggregated session blob as a single event.
  /// [blob] is the monitor's `toTelemetry()` output (already carries its own
  /// `e: 'swap_quality'` type). No-op when null/empty so a disabled monitor
  /// writes nothing. Called once at session end, before [finish].
  void logSwapQuality(Map<String, dynamic>? blob) {
    if (!isStarted || blob == null || blob.isEmpty) return;
    _log(Map<String, dynamic>.from(blob));
  }

  /// Ground truth from the person watching: "it looks wrong right now".
  /// Telemetry is aggregated into 10 s windows, so without a human timestamp
  /// there is nothing to align a verbal report ("it drifted after a while")
  /// against. Fired from the visualizer's existing long-press.
  void logMark() {
    if (!isStarted) return;
    _log({'e': 'mark'});
  }

  void _resetSwapAnomalyState() {
    _lastSwapMs = -1;
    _burstWindowStartMs = -1;
    _burstCountInWindow = 0;
    _lastBurstEmitMs = -1;
  }

  void _log(Map<String, dynamic> entry, {int? nowMs}) {
    if (_startMs == null) return;
    final ts = nowMs ?? _nowMs();
    final t = ts >= _startMs! ? ts - _startMs! : 0;
    final ev0 = entry['e'] as String?;
    if (ev0 != null && _detailEvents.contains(ev0)) {
      if (_detailCount >= _maxDetailEvents) {
        if (!_detailCapEmitted) {
          _events.add({'t': t, 'e': 'detail_cap_reached', 'n': _maxDetailEvents});
          _detailCapEmitted = true;
        }
        return;
      }
      _detailCount++;
      entry['t'] = t;
      _events.add(entry);
      return;
    }
    if (_normalCount >= _maxEvents) {
      if (!_capReachedEmitted) {
        _events.add({'t': t, 'e': 'cap_reached', 'n': _maxEvents});
        _capReachedEmitted = true;
      }
      final ev = entry['e'] as String?;
      if (ev != null && protectedCapEvents.contains(ev)) {
        final used = _pastCapByType[ev] ?? 0;
        final budget =
            ev == 'beat_sample' ? _sampleReserve : _protectedPerType;
        if (used < budget) {
          entry['t'] = t;
          _events.add(entry);
          _pastCapByType[ev] = used + 1;
        }
      }
      return;
    }
    _normalCount++;
    entry['t'] = t;
    _events.add(entry);
  }
}
