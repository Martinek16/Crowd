import 'dart:math';

/// Bar-locked colour cadence (`cm_bar_lock`, 2026-09-24).
///
/// **One rule for WHEN the colour changes**, replacing the stack that decided
/// it before: the chain's lead-shifted `due`, ColorMetronome's stride, the
/// phase-guard park and its two release triggers, the parity patch. The owner's
/// complaint — "it loses the rhythm of the swaps while the tempo stands still"
/// — is that stack disagreeing with itself:
///
/// * Fleet, 1.6.2–1.6.3 (30+ sessions, cs2 off): locked swap gaps were 2 beats
///   ~30 %, 3 beats ~33 %, 4+ beats ~30 % — no pattern at all, because
///   `cm_target_ms` = 1100 is 2.35 beats at 128 BPM.
/// * Fleet, 1.6.4–1.6.6 (cs2 on): windows mixing 1- and 2-beat gaps at steady
///   tempo went from 1–5 % to 14–79 %.
/// * Offline golden a3_128 (cs2 off): gaps 1 beat 43 %, 2 beats 47 %. 75 % of
///   commits were parks; the metronome tick lands at grid phase ~0.6–0.77, so
///   almost every swap is parked, and a park is released either at the window
///   opening or at the next `isBeat` edge — sometimes the same beat, sometimes
///   the next one. A 2,2,2 cadence becomes 1,3 / 3,1.
///
/// This module reads the grid PHASE directly: the fire point one lead before
/// the edge (`1 − lead/beatMs`) is observed once per beat, so there is nothing
/// to park. It does not fire ON the observation, though — the published grid
/// re-phases by up to ±0.3 beat per beat (golden b1_128: swap gaps alternating
/// 1.32 / 1.68 beats at a steady 128 BPM), and a colour that follows that
/// wobble is the uneven rhythm itself. A flywheel owns the instant instead:
/// period from the smoothed tempo, phase pulled toward each observed crossing
/// by [phaseGain], so the grid steers it without shaking it.
///
/// Every Nth beat is a colour swap; N ∈ {1, 2} is chosen from a smoothed tempo with a dead band and a commitment timer, and the
/// pattern is aligned to the bar only when it (re)starts — never realigned
/// mid-pattern, because a realign IS an uneven gap.
///
/// Pure Dart, injected time. Sign convention: `phase` is the grid phase in
/// [0, 1), 0 = on the beat; `leadMs` > 0 fires before the edge.
class BarCadence {
  /// Below this smoothed tempo: every beat. Owner: "first beat, no waiting".
  double slowBpm = 120;

  /// Below this: genuinely slow tracks (e.g. < 90). Swap every 2nd beat so it doesn't feel too busy. 0 = off.
  double verySlowBpm = 0.0;

  /// Above this: every second beat. "If too fast, every second; never third."
  double fastBpm = 140;

  /// How long a different stride must be wanted before it is adopted.
  double holdMs = 8000;

  /// Anchor tempo smoothing per beat. 0.06 ≈ 16 beats.
  double anchorAlpha = 0.06;

  /// Share of each observed phase error the flywheel takes. 0.15 ≈ a
  /// 6-beat time constant: ±0.3-beat grid wobble leaves ~±0.05.
  double phaseGain = 0.15;

  /// Share of each observed phase error folded into the PERIOD. Without it a
  /// grid running 1.5 % faster than the reported BPM leaves the flywheel a
  /// steady 41 ms late (3 %: 80 ms) — slip per beat divided by [phaseGain].
  /// ≈ phaseGain² / 4, critically damped.
  double freqGain = 0.006;

  /// `bl_kick_gain`: share of each HEARD kick's error the flywheel takes.
  /// 0 = off — the grid alone steers, as on 1.6.7+75. The grid follows the
  /// PLL, not the ear: beat probe on 40c5a600 (+75) put the swaps +6 ms from
  /// the heard kick at 126 BPM, but −56 ms at 124, +117 ms at 114 and 43 % on
  /// the "and" at 151. Kicks steer the phase; the grid keeps tempo and start.
  double kickGain = 0;

  /// Grid phase gain while kicks are steering (a kick was accepted within
  /// [_kickHoldMs]). Default 0: two references with an integral term settle
  /// halfway between them (a grid 117 ms off left the swaps 59 ms off), so
  /// while the ear has evidence the grid only supplies the tempo.
  double gridGainWithKicks = 0;

  /// Half-width (beats) of the kick peak a kick must belong to before it
  /// may steer. The peak — not the flywheel — decides what counts: a fixed
  /// window around the flywheel either cannot reach a grid 0.23 beat off
  /// (+117 ms at 114 BPM, 40c5a600) or, wide enough to, has a second
  /// equilibrium between a kick and an off-beat bass (golden
  /// b3_124_house.dev0: 186 kicks on the beat, 185 on the "and", swaps
  /// trapped at +0.25 beat = +123 ms).
  double kickWindow = 0.1;

  // ── Transitions (2026-09-26), all dark: 0 / false = the +76 behaviour ──
  //
  // Golden transition traces (tools/gen_signals.dart t1–t5, readapt_ms on
  // 1.6.7): crossfade 5.9 s, 124→128 8.8 s, 128→148 10.7 s, break same
  // tempo 1.6 s, break → 100 BPM 15.5 s. Part of it is the grid itself; the
  // rest is this module resetting on `searching` and gliding at 16-beat
  // tempo / 6-beat phase time constants that are right INSIDE a song.

  /// `bl_coast_ms`: on `searching` (or a frame gap) keep the flywheel running
  /// on the last tempo for this long instead of resetting. 0 = off.
  double coastMs = 0;

  /// Tempo agreement on the grid's return that continues the coasted
  /// flywheel; outside it the flywheel re-seeds from the grid at once.
  static const double _coastTempoTol = 0.06;

  /// `bl_acq_beats`: after a re-seed or a phase error > 0.25 beat, use the
  /// acquisition gains for this many beats, then ramp linearly back over as
  /// many again. 0 = off.
  int acqBeats = 0;

  /// `bl_acq_phase_gain` / `bl_acq_tempo_alpha`: the acquisition gains.
  double acqPhaseGain = 0.5;
  double acqTempoAlpha = 0.25;

  /// `bl_jump_pct` / `bl_jump_beats`: a tempo more than this % off the anchor
  /// for this many beats in a row re-seeds at once (replaces the 8 % / 4-beat
  /// snap). 0 = off.
  double jumpPct = 0;
  int jumpBeats = 3;

  /// `bl_jump_min_conf`: the jump rule only counts while the owner reports a
  /// locked/drifting clock at or above this confidence (onFrame `jumpAllowed`).
  /// And the counted beats must agree with each other within 1 %: a real cut
  /// steps to a steady new tempo, a fake lock on speech wanders (golden
  /// n3_speech is "locked" at confidence 0.85 — the same as music — so the
  /// confidence gate alone cannot keep the jump rule off it).
  double jumpMinConf = 0.8;

  /// `bl_stride_per_song` / `bl_stride_split`: choose the stride only at a
  /// (re)seed — below the split every beat, at or above every second — and
  /// never change it inside a song. No dead band. Off = tempo thresholds with
  /// dead band and hold, as before.
  bool stridePerSong = false;
  double strideSplit = 128;

  /// `bl_stride_cap` (0/1, 2026-09-28, dark) + `bl_stride_cap_bpm` (170):
  /// every beat up to [capBpm], every second beat above it. Replaces the 120/140 thresholds and
  /// their dead-band first pick (`band0`), which put 130–140 BPM on every
  /// second beat although the tempo was right (2b6e9cd5: native bank and bex
  /// both 133–134, stride 2 in 95 % of windows). The owner asked for 180 BPM
  /// (≈ 3 swaps/s); 170 is the default because the flywheel fires on the
  /// nearest frame, and at 178 BPM 15–35 % of gaps fall under the 334 ms
  /// safety floor (10–23 ms frames), which then drops those swaps; up to
  /// 172 BPM none do. Back to
  /// every beat only below `cap − [capBand]`, so a tempo sitting on the cap
  /// cannot flap. Takes precedence over [stridePerSong]; an override
  /// ([strideOverride]) still wins.
  bool strideCap = false;
  double capBpm = 170;
  static const double capBand = 8;

  /// `bl_prefer_stride_2` (2026-11-01, issue-47): Prefer stride 2 across standard
  /// music tempos (>= [preferStride2MinBpm], default 75 BPM). Eliminates 120-170
  /// swaps/minute strobe flicker in typical pop, rock, and EDM tracks.
  bool preferStride2 = false;
  double preferStride2MinBpm = 75.0;

  /// `bl_octave_stride` (2026-12-18, issue-137, dark): an octave flip of the
  /// published tempo changes the stride, not the visual period. Field session
  /// 003b105e (build 166, Basic 7.6/10): 200 -> 100 -> 200 seven times in
  /// 6 min, each one a different swap rate — the strideCap path took
  /// 200@2 -> 100@1 (seamless), the tempo rule then wanted 100@2 after
  /// [holdMs] (rate halves, bar re-align), and 100@2 -> 200 had no seamless
  /// path, so the 8 % snap re-seeded at 200@2 (rate doubles, re-align).
  /// On: a flip to 2x doubles the stride (2 -> 4), a flip to 0.5x halves it
  /// (4 -> 2, 2 -> 1) on a beat both patterns share; the beat count is
  /// rescaled, never restarted, and the tempo rule holds the stride while the
  /// tempo sits an octave away from where the stride was chosen. A re-seed
  /// (new song, coast end on a new tempo, reset) forgets the octave.
  bool octaveStride = false;

  /// Octave of the anchor relative to where the stride was chosen:
  /// 0 = there, +1 = double, −1 = half. Only moves with [octaveStride].
  int _octave = 0;
  double _lastSwapMs = -1; // last swap instant (any path), for the 0.5x step

  /// `bl_accent_cadence` (Issue 47): use AccentProfile cycle (N in {2, 3, 4, 6})
  /// and phase to steer cadence stride and commit alignment when accent contrast
  /// is confident.
  bool accentCadence = false;

  /// Contrast threshold required to trust AccentProfile cycle (default 1.35).
  double minAccentContrast = 1.35;

  /// `bl_src_consistency` / `bl_src_tol`: the phase BarCadence follows is the
  /// native PLL's, the tempo is the arbiter's. When the two disagree by more
  /// than [srcTol] and not by an octave (2:1 / 1:2 ±3 %), the PLL is running
  /// at a different tempo and its phase rotates against the cadence — golden
  /// t1/t2: the native bank locks 85 BPM (= 128 × 2/3) after the cut while the
  /// arbiter holds ~128. The owner then passes `pllTrusted: false` and the
  /// flywheel ignores the grid's phase (it runs on the arbiter tempo, like a
  /// coast). Off = trust the grid always, as before.
  bool srcConsistency = false;
  double srcTol = 0.03;

  /// `bl_steady_gain` (2026-09-27, dark): a heavier flywheel inside a steady
  /// song. Owner on 63f72239: "the rhythm is even, but swaps are sometimes
  /// early / late" — at 0.15 the flywheel takes 15 % of every grid wobble
  /// (pll_sd 0.19–0.22 beat in the field). Once the published tempo has
  /// held within ±1 % for 8 bars, the phase gain glides over 4 bars from
  /// [phaseGain] to [steadyPhaseGain] (the frequency gain with it, ∝ gain²,
  /// so the loop stays critically damped). A tempo change or a > 0.25-beat
  /// error three times in a row puts it straight back.
  bool steadyGain = false;
  double steadyPhaseGain = 0.04;
  double _steadyRef = 0;
  int _steadyBeats = 0;
  int _steadyBigErr = 0;

  /// `bl_snap_hold_freq` (2026-10-03, dark, work/issue-16.md): a snap
  /// ([snapNextObservation], gain 1) moves the phase only and leaves
  /// [_periodAdjMs] alone on that observation. Without it the frequency update
  /// is scaled by (g / [phaseGain])² while [steadyWeight] > 0 — 44× for a
  /// snap — so one phase step became a period error: eval replay
  /// real_fotf_edm_detection_mode at 26.0 s, e = +211 ms, period adjust
  /// 6.27 → 23.66 ms (+5 %, clamped), swaps sliding ~20 ms/beat for 20 s.
  /// Corpus (78 traces, live 1.6.7 config): 89 snaps moved the period by
  /// ≥ 1 % on 33 tracks. Loop gains unchanged; every normal observation
  /// still feeds the integral. Off = bit-identical to before.
  bool snapHoldFreq = false;

  /// 0 = normal gains, 1 = fully steady.
  double get steadyWeight {
    if (!steadyGain || _steadyBeats < 32) return 0;
    return ((_steadyBeats - 32) / 16).clamp(0.0, 1.0);
  }

  void _steadyObserve(double bpm, double e, double period) {
    if (!steadyGain) return;
    if (_steadyRef > 0 && (bpm / _steadyRef - 1).abs() <= 0.01) {
      _steadyBeats++;
    } else {
      _steadyRef = bpm;
      _steadyBeats = 0;
    }
    _steadyBigErr = e.abs() > 0.25 * period ? _steadyBigErr + 1 : 0;
    if (_steadyBigErr >= 3) {
      _steadyBeats = 0;
      _steadyRef = bpm;
      _steadyBigErr = 0;
    }
  }

  /// `sl_stride` (2026-09-26): the stride follows [strideOverride] (the
  /// section level: 1 loud, 4 quiet, null = the tempo rule) and changes only
  /// where a bar opens. Off = the tempo rule restarts the pattern as before.
  bool sectionStride = false;

  /// `fe_steady_tempo_guard` (issue-170, dark): keep the [symmetryGuard]
  /// 1x <-> 2x step while [sectionStride] is only on because of
  /// `fe_steady_pace`. Set by ShowClock.
  bool get guardInSection => _guardInSection;
  set guardInSection(bool on) {
    _guardInSection = on;
    if (!on) _sectionOct = 0;
  }

  bool _guardInSection = false;

  /// Octave step the guard is holding against the section override: −1 the
  /// tempo halved (override / 2), +1 it doubled (override x 2), 0 none.
  int _sectionOct = 0;
  int? strideOverride;

  /// `bl_dh_rate_cap_ms` (0 = off): an override stride is halved while its
  /// gap at the ANCHOR tempo exceeds this — the caller's tempo can be a frame
  /// old, an octave off, or mid-jump (work/issue-18.md review).
  double overrideCapMs = 0;

  /// `calm_enabled` (PulseState, 2026-09-30): no pulse is heard. The flywheel
  /// keeps the tempo it has and swaps every 4th beat, switching where a bar
  /// opens — "in calm parts change slower on tempo" (owner). Leaving calm
  /// restarts the stride from the tempo rule at once, re-aligned to the bar.
  bool calm = false;
  bool _wasCalm = false;

  /// The next observed grid crossing is taken whole (gain 1): the phase
  /// source just became trustworthy after a stretch of coasting on a guess.
  /// [phaseOnly]: that observation leaves [_periodAdjMs] alone whatever
  /// [snapHoldFreq] says — a side flip (`bl_pr`, PhaseResolver) is a pure
  /// phase step and must never wind the period integral (work/issue-16.md).
  void snapNextObservation({bool phaseOnly = false}) {
    _snapNext = true;
    _snapPhaseOnly = _snapPhaseOnly || phaseOnly;
  }

  /// `bl_symmetry_guard` (Issue 45): when true, an external swap (e.g. drop hit or watchdog)
  /// pushes the next scheduled beat by at least 1 beat interval so that Color 2
  /// is not immediately swapped back on a sub-beat fraction.
  bool symmetryGuard = false;

  /// Called when an external swap (e.g. drop hit 'blh', wake 'wk', or watchdog 'wd')
  /// flips the display colour outside of BarCadence's normal scheduled crossing.
  ///
  /// Prevents the rapid sub-beat flicker: if the next scheduled beat crossing [_nextMs]
  /// is closer than one beat period (or stride interval), it is pushed forward so
  /// the new colour gets its full, equal display duration (50/50 duty cycle).
  void noteExternalSwap(double nowMs, {double? bpm}) {
    _lastSwapMs = nowMs; // read only by the bl_octave_stride 0.5x guard
    if (_masterCounting) {
      // The change belongs to the nearest beat; the pace counts on from there.
      if (_stride == 0) {
        _externalAnchor = true;
      } else {
        final toNext = _nextMs - nowMs;
        _count = toNext < 0.5 * 60000.0 / _anchorBpm ? -1 : 0;
      }
      return;
    }
    if (!symmetryGuard) return;
    final effectiveBpm = (bpm != null && bpm > 0 && bpm.isFinite)
        ? bpm
        : (_anchorBpm > 0 ? _anchorBpm : 120.0);
    final period = 60000.0 / effectiveBpm;
    final lead = _leadMs > 0 ? _leadMs : 0.0;

    final minNextMs = nowMs + period * 0.85 - lead;
    if (_nextMs < minNextMs) {
      _nextMs = nowMs + period - lead;
    }
    _count = 0;
    _beatsSinceSwap = 0;
    _externalAnchor = true;
  }

  /// Pure test for the gate above. [pllBpm] native, [arbiterBpm] published.
  /// False = the two tempi disagree and the ratio is not an octave.
  static bool tempiAgree(double pllBpm, double arbiterBpm, double tol) {
    if (!(pllBpm > 0) || !(arbiterBpm > 0)) return true;
    final r = pllBpm / arbiterBpm;
    if ((r - 1).abs() <= tol) return true;
    if ((r / 2 - 1).abs() <= 0.03 || (r * 2 - 1).abs() <= 0.03) return true;
    return false;
  }

  static const double _kickHoldMs = 2000;
  static const int _bins = 20;
  static const double _histDecay = 0.93; // per kick, ≈ 14-kick memory
  static const int _histKicks = 24;
  static const double _minPeak = 3.0;

  /// Beats in a row the tempo must sit > [_snapFrac] off the anchor before the
  /// anchor snaps to it (octave flip, new track) instead of gliding.
  static const int _snapBeats = 4;
  static const double _snapFrac = 0.08;

  /// A crossing closer than this to the previous one (in beats) is the grid
  /// re-phasing under us, not a new beat.
  static const double _minEdgeBeats = 0.6;

  double _anchorBpm = 0;
  int _stride = 0;
  int _tempoStride = 0;
  int _candidate = 0;
  double _candidateSinceMs = -1;
  double _prevQ = -1;
  double _lastEdgeMs = -1;
  double _nextMs = -1;
  double _periodAdjMs = 0;
  double _lastKickUsedMs = -1;

  /// Where the recent kicks landed relative to the flywheel beat (beats,
  /// −0.5 … 0.5), newest last — the "where is the beat HEARD" memory. Kept as
  /// positions, not a fixed histogram, so that when the flywheel moves every
  /// remembered kick moves with it; a histogram left in the old frame keeps
  /// pointing at where the peak WAS and stops the correction short (41 ms).
  final List<double> _kickFracs = <double>[];

  double _prevFrameMs = -1;
  double _frameMs = 0;
  int _offBeats = 0;
  int _count = 0;
  int _beatsSinceSwap = 0;
  bool _externalAnchor = false;
  bool _coasting = false;
  bool _snapNext = false;
  bool _snapPhaseOnly = false;
  int _acqLeft = 0;
  int _jumpCount = 0;
  double _jumpFirstBpm = 0;
  bool _jumpOk = true;
  int _bigErr = 0; // consecutive CONSISTENT grid errors > 0.25 beat
  double _lastBigErrMs = 0;

  /// Increments on every (re)seed — a new song as far as the cadence is
  /// concerned. The owner re-arms the anti-phase test on a change.
  int get seeds => _seeds;
  int _seeds = 0;

  /// Every end of a coast (grid back, or a frame gap), and whether the grid
  /// came back on a different tempo (re-seeded) — for `coast_end`.
  int get resumes => _resumes;
  int _resumes = 0;
  bool get lastResumeNewSong => _lastResumeNew;
  bool _lastResumeNew = false;

  /// True while the flywheel has a tempo and a next beat — i.e. can coast.
  bool get running => _nextMs >= 0 && _anchorBpm > 0;

  /// Where the flywheel says the grid phase is now (0 = the beat), given the
  /// same [leadMs] it fires with; null when not running. The coasted phase
  /// the anti-phase test breaks a tie with.
  double? flywheelPhase(double nowMs, double leadMs) {
    if (!running) return null;
    final period = _period(_anchorBpm);
    if (period <= 0) return null;
    final fire = 1.0 - leadMs / period;
    var ph = (fire - (_nextMs - nowMs) / period) % 1.0;
    if (ph < 0) ph += 1.0;
    return ph;
  }

  /// Acquisition weight: 1 for [acqBeats] beats, then linear back to 0.
  double get _acqW {
    if (acqBeats <= 0 || _acqLeft <= 0) return 0;
    return _acqLeft >= acqBeats ? 1.0 : _acqLeft / acqBeats;
  }

  double get _phaseGainNow => phaseGain + (acqPhaseGain - phaseGain) * _acqW;
  double get _tempoAlphaNow =>
      anchorAlpha + (acqTempoAlpha - anchorAlpha) * _acqW;

  void _startAcquisition() {
    if (acqBeats > 0) _acqLeft = 2 * acqBeats;
  }

  /// New song: tempo from the grid now, stride re-chosen and re-aligned on
  /// the next beat, fast gains.
  void _reseed(double bpm) {
    _seeds++;
    _octave = 0;
    _sectionOct = 0;
    _anchorBpm = bpm;
    _periodAdjMs = 0;
    _stride = 0;
    _tempoStride = 0;
    _beatsSinceSwap = 0;
    _externalAnchor = false;
    _steadyBeats = 0;
    _steadyRef = 0;
    _steadyBigErr = 0;
    _candidate = 0;
    _candidateSinceMs = -1;
    _offBeats = 0;
    _jumpCount = 0;
    _startAcquisition();
  }

  /// Beats between colour swaps; 0 until the first beat was seen.
  int get stride => _stride;

  /// Underlying tempo-rule stride before any section/density override.
  int get tempoStride => _tempoStride;

  /// Every flywheel beat so far (grid, free run and coast) and the instant of
  /// the last one: its fire target plus the lead it was fired with, i.e.
  /// where the beat itself is expected to be heard.
  int get beats => _beats;
  double get lastBeatMs => _lastBeatMs;
  int _beats = 0;
  double _lastBeatMs = -1;
  double _leadMs = 0;

  void _noteBeat(double targetMs) {
    _beats++;
    _lastBeatMs = targetMs + _leadMs;
  }

  /// Why [stride] is what it is, as of the last beat (telemetry only):
  /// `ovr` [strideOverride] (evidence gate / section level), `song` chosen per
  /// song, `slow` under [slowBpm], `fast` over [fastBpm], `band` kept inside
  /// the dead band, `band0` picked inside it at a (re)start — the case that
  /// puts 130–140 BPM on every second beat; with [strideCap] on: `cap1`
  /// under the cap, `cap2` over it, `capband` kept at 2 just under it.
  String get strideWhy => _strideWhy;
  String _strideWhy = '';

  /// The next fire instant (ms; the beat minus the lead), −1 when not
  /// scheduled. Read-only, for ShowClock.nextBeatMs.
  double get nextFireMs => _nextMs;

  /// When the grid phase last crossed the fire point (ms), −1 before the
  /// first. The flywheel fires on its own between crossings.
  double get lastObservedMs => _lastEdgeMs;

  /// Smoothed tempo the stride is chosen from.
  double get anchorBpm => _anchorBpm;

  /// The period integral (ms added to the anchor period). Read-only, for
  /// tests that assert a phase-only snap leaves it alone.
  double get periodAdjMs => _periodAdjMs;

  /// Clear all evidence. Called by the owner on a state regression.
  void reset() {
    _masterBeat = -1;
    _masterCounting = false;
    _anchorBpm = 0;
    _octave = 0;
    _sectionOct = 0;
    _lastSwapMs = -1;
    _stride = 0;
    _wasCalm = false;
    _tempoStride = 0;
    _steadyBeats = 0;
    _steadyRef = 0;
    _steadyBigErr = 0;
    _candidate = 0;
    _candidateSinceMs = -1;
    _prevQ = -1;
    _lastEdgeMs = -1;
    _nextMs = -1;
    _periodAdjMs = 0;
    _lastKickUsedMs = -1;
    _kickFracs.clear();
    _prevFrameMs = -1;
    _frameMs = 0;
    _offBeats = 0;
    _count = 0;
    _beatsSinceSwap = 0;
    _externalAnchor = false;
    _coasting = false;
    _snapNext = false;
    _snapPhaseOnly = false;
    _acqLeft = 0;
    _jumpCount = 0;
    _bigErr = 0;
    _strideWhy = '';
  }

  /// Run on the last tempo with no grid (`bl_coast_ms`). Returns true when
  /// this frame is a colour-swap instant. The stride pattern keeps counting,
  /// so a break that returns on the same grid resumes the same cadence.
  bool coast(double nowMs) {
    if (coastMs <= 0 || !running || _stride <= 0) return false;
    _coasting = true;
    _prevQ = -1;
    if (_prevFrameMs >= 0) {
      final d = (nowMs - _prevFrameMs).clamp(0.0, 100.0);
      _frameMs = _frameMs <= 0 ? d : _frameMs + 0.1 * (d - _frameMs);
    }
    _prevFrameMs = nowMs;
    if (nowMs + _frameMs / 2 < _nextMs) return false;
    _noteBeat(_nextMs);
    _count++;
    _beatsSinceSwap++;
    _advancePast(nowMs, _period(_anchorBpm));
    final swap = _count % _stride == 0;
    if (swap) _beatsSinceSwap = 0;
    if (swap) _lastSwapMs = nowMs;
    return swap;
  }

  /// Next beat strictly after [nowMs], in whole periods — the phase survives
  /// a stall or a silent gap instead of restarting at "now".
  void _advancePast(double nowMs, double period) {
    _nextMs += period;
    if (_nextMs <= nowMs && period > 0) {
      _nextMs += period * ((nowMs - _nextMs) / period).floor() + period;
    }
  }

  /// Forget the phase track only (lock paused) — the pattern and the tempo
  /// survive, so a short dropout resumes the same cadence.
  /// The beat is doubtful (`scg_enabled`): the calm stride under the master
  /// clock, whatever Basic's own calm state says.
  bool slow = false;

  // The master clock's beat number seen last (-1 = none yet).
  int _masterBeat = -1;
  bool _masterCounting = false;
  int _besideBar = 0;

  /// One frame led by the master clock (issue-175): it says when a beat is,
  /// nothing here moves it; only which beat is a change is decided. [beat] is
  /// the clock's beat number, [msToNext] until it goes up by one, [barPos] the
  /// place in the bar of that beat (-1 unknown). True = change now.
  bool onMaster({
    required double nowMs,
    required int beat,
    required double bpm,
    required double msToNext,
    required double leadMs,
    required int barPos,
    required bool barSure,
    required int beatsPerBar,
  }) {
    if (!(bpm > 0)) return false;
    _leadMs = leadMs;
    _anchorBpm = bpm;
    _periodAdjMs = 0;
    _nextMs = nowMs + msToNext;
    _lastEdgeMs = nowMs;
    if (_masterBeat < 0 || !_masterCounting) {
      if (!_masterCounting) _seeds++;
      _masterCounting = true;
      _besideBar = 0;
      _stride = 0;
      _externalAnchor = false;
      _masterBeat = beat;
      return false;
    }
    if (beat <= _masterBeat) return false;
    final passed = beat - _masterBeat;
    _masterBeat = beat;
    _noteBeat(nowMs);
    final target = _masterStride(bpm);
    if (_stride == 0) {
      _stride = target;
      // Straight away on the first beat: a start that waits for the right half
      // of the bar is half a second later.
      _count = _externalAnchor ? 1 : 0;
      _externalAnchor = false;
    } else {
      _count += passed;
      final bar = max(beatsPerBar > 0 ? beatsPerBar : 4, max(target, _stride));
      if (target != _stride && _count % bar == 0) _stride = target;
      // Changes belong on the first beat of the bar: moved there after four
      // bars beside it, because the move itself is one uneven step.
      if (barSure && _count % _stride != barPos % _stride) {
        _besideBar += passed;
        if (_besideBar >= 16) {
          _count = barPos;
          _besideBar = 0;
        }
      } else {
        _besideBar = 0;
      }
    }
    final swap = _count % _stride == 0;
    if (swap) _lastSwapMs = nowMs;
    return swap;
  }

  /// Beats per change: the shared pace, slower in calm music, never every beat
  /// above [masterHalfBpm] (light flashes would come near the safety limit).
  static const double masterHalfBpm = 166;
  int _masterStride(double bpm) {
    if (calm || slow) {
      _strideWhy = 'calm';
      return 4 * 60000 / bpm <= 4500 ? 4 : 2;
    }
    _strideWhy = strideOverride != null ? 'ovr' : 'smc';
    final want = strideOverride ?? (preferStride2 ? 2 : 1);
    return bpm > masterHalfBpm ? max(2, want) : max(1, want);
  }

  void stopMaster() {
    _masterCounting = false;
    pause();
  }

  void pause() {
    _prevQ = -1;
    _nextMs = -1;
  }

  /// Feed one frame. Returns true when THIS frame is a colour-swap instant.
  ///
  /// [beatInBar] is the bar position of the CURRENT beat (0-based, −1 unknown);
  /// the swap fires just before the NEXT one, so that is the one aligned.
  bool onFrame({
    required double nowMs,
    required double phase,
    required double bpm,
    required double leadMs,
    int beatInBar = -1,
    int beatsPerBar = 4,
    bool jumpAllowed = true,
    bool pllTrusted = true,
    int accentCycle = 0,
    int accentPhase = -1,
    double accentContrast = 0.0,
  }) {
    _jumpOk = jumpAllowed;
    _leadMs = leadMs.isFinite ? leadMs : 0.0;
    if (!bpm.isFinite || bpm <= 0 || !phase.isFinite) {
      _prevQ = -1;
      return false;
    }
    final beatMs = 60000.0 / bpm;
    // A frame gap (the rms gate returns early on silent frames) is a coast
    // too: the grid comes back from a break and must be checked.
    if (coastMs > 0 && _prevFrameMs >= 0 && nowMs - _prevFrameMs > 1000) {
      _coasting = true;
    }
    // Frame interval, smoothed. Both the observation and the fire happen on a
    // frame, so without it the flywheel settles one whole frame LATE: field
    // session cdcd0f32 (1.6.7+74) landed its swaps at grid phase 0.0–0.37
    // where the lead aims at ~0.83, and a 43 ms-frame simulation reproduces
    // +39 ms of pure quantisation bias.
    if (_prevFrameMs >= 0) {
      final d = (nowMs - _prevFrameMs).clamp(0.0, 100.0);
      _frameMs = _frameMs <= 0 ? d : _frameMs + 0.1 * (d - _frameMs);
    }
    _prevFrameMs = nowMs;
    final fire = (1.0 - (leadMs.isFinite ? leadMs : 0.0) / beatMs).clamp(
      0.5,
      1.0,
    );
    var q = (phase - fire) % 1.0;
    if (q < 0) q += 1.0;
    final prev = _prevQ;
    _prevQ = q;
    // The fire point is where q wraps from the top of the beat to the bottom.
    // Both sides are required well away from the middle, so a backward phase
    // jump (grid re-phase) cannot read as a crossing.
    var observed = prev >= 0 && prev > 0.75 && q < 0.25;
    if (observed &&
        _lastEdgeMs >= 0 &&
        nowMs - _lastEdgeMs < _minEdgeBeats * beatMs) {
      observed = false;
    }
    if (observed) _lastEdgeMs = nowMs;

    if (_coasting) {
      _coasting = false;
      _resumes++;
      _lastResumeNew =
          _anchorBpm <= 0 || (bpm / _anchorBpm - 1).abs() > _coastTempoTol;
      if (_nextMs >= 0 && _anchorBpm > 0) {
        final p = _period(_anchorBpm);
        if (_nextMs < nowMs && p > 0) {
          _nextMs += p * ((nowMs - _nextMs) / p).ceil();
        }
      }
      if (_anchorBpm <= 0 || (bpm / _anchorBpm - 1).abs() > _coastTempoTol) {
        // A different song: re-seed from the grid's first estimate, now.
        _reseed(bpm);
        _nextMs = nowMs + (1.0 - q) * beatMs;
        _snapNext = false;
        _snapPhaseOnly = false;
        return false;
      }
      // Same tempo: keep the flywheel; the phase error below decides whether
      // it needs the fast gear.
    }

    if (_nextMs < 0) {
      if (observed) {
        _noteBeat(nowMs);
        final swap = _onBeat(
          nowMs,
          bpm,
          phase,
          beatInBar,
          beatsPerBar,
          accentCycle: accentCycle,
          accentPhase: accentPhase,
          accentContrast: accentContrast,
        );
        _nextMs = nowMs + 60000.0 / _anchorBpm;
        if (swap) _lastSwapMs = nowMs;
        return swap;
      }
      // Schedule the first fire point from the phase itself rather than
      // waiting to SEE a crossing: a grid that stalls right after the lock
      // (golden n2_pink.sal3 — locked at 140 BPM, published phase frozen at
      // ~0.07 for 80 s) would otherwise never start the flywheel, and with
      // the chain in a weak drought the watchdog defers too: a dead screen.
      _nextMs = nowMs + (1.0 - q) * beatMs;
      return false;
    }

    final period = _period(bpm);
    if (observed && !pllTrusted) {
      // The grid is a PLL at another tempo: its crossings are not beats of
      // this song. Keep the flywheel's own phase (bl_src_consistency).
      _bigErr = 0;
    } else if (observed) {
      // Error against the nearest flywheel edge: the upcoming one, or the one
      // that already fired if the grid arrived late. The crossing is dated
      // back to where the phase actually passed the fire point (q beats ago),
      // not to the frame that noticed it.
      var e = (nowMs - q * beatMs) - _nextMs;
      if (e < -period / 2) e += period;
      final kicksSteer =
          kickGain > 0 &&
          _lastKickUsedMs >= 0 &&
          nowMs - _lastKickUsedMs < _kickHoldMs;
      // A real phase move persists; the wobble of a house grid alternates
      // (golden t4: firing the fast gear on every single > 0.25-beat error
      // made the flywheel follow the wobble, gaps 832–1024 ms at stride 2).
      // Two in a row, within 0.1 beat of each other: a jump to a new phase
      // repeats itself, an alternating wobble does not. A sign-only test cost
      // 10–17 points of cadence on golden a3.sal3 / n3_speech; three in a row
      // missed a 0.35-beat jump entirely (the glide got under 0.25 first).
      if (e.abs() > 0.25 * period) {
        final consistent =
            _bigErr > 0 && (e - _lastBigErrMs).abs() < 0.1 * period;
        _bigErr = consistent ? _bigErr + 1 : 1;
        _lastBigErrMs = e;
        if (acqBeats > 0 && _bigErr >= 2) {
          _startAcquisition();
          _bigErr = 0;
        }
      } else {
        _bigErr = 0;
      }
      _steadyObserve(bpm, e, period);
      final sw = _acqW > 0 ? 0.0 : steadyWeight;
      final g = _snapNext
          ? 1.0
          : (kicksSteer
                ? gridGainWithKicks
                : _phaseGainNow + (steadyPhaseGain - _phaseGainNow) * sw);
      final snapped = _snapNext;
      final phaseOnly = _snapPhaseOnly;
      _snapNext = false;
      _snapPhaseOnly = false;
      _move(g * e, period);
      // bl_snap_hold_freq: a snap is a phase step, not period evidence.
      // A phase-only snap (PhaseResolver flip) is one regardless of config.
      if (!kicksSteer && !(snapped && (snapHoldFreq || phaseOnly))) {
        // ∝ gain²: the same damping at the heavier phase gain.
        final r = phaseGain > 0 && sw > 0 ? g / phaseGain : 1.0;
        _periodAdjMs = (_periodAdjMs + freqGain * r * r * e).clamp(
          -0.05 * period,
          0.05 * period,
        );
      }
    }
    // Fire on the frame nearest the target, not the first one after it.
    if (nowMs + _frameMs / 2 < _nextMs) return false;
    _noteBeat(_nextMs);
    final swap = _onBeat(
      nowMs,
      bpm,
      phase,
      beatInBar,
      beatsPerBar,
      accentCycle: accentCycle,
      accentPhase: accentPhase,
      accentContrast: accentContrast,
    );
    // A stall longer than a beat (frame gap) must not fire a catch-up burst.
    // With coasting on, whole periods keep the phase through the gap; off, the
    // +76 behaviour (restart one period from now) is kept bit for bit.
    if (coastMs > 0) {
      _advancePast(nowMs, _period(bpm));
    } else {
      _nextMs += _period(bpm);
      if (_nextMs <= nowMs) _nextMs = nowMs + _period(bpm);
    }
    if (swap) _lastSwapMs = nowMs;
    return swap;
  }

  /// Feed one heard kick (a bass onset at [nowMs]). The kick is where the BEAT
  /// is heard; the flywheel fires [leadMs] before it.
  ///
  /// Every kick lands in a phase memory. A kick steers only if it belongs to
  /// the one clear peak (within [kickWindow]). So a lone kick train is
  /// followed wherever it is — also half a beat away — while a kick plus an
  /// off-beat bass (two peaks) leaves the phase to the grid.
  void onKick({required double nowMs, required double leadMs}) {
    if (kickGain <= 0 || _nextMs < 0 || _anchorBpm <= 0) return;
    final period = _period(_anchorBpm);
    var e = nowMs - (_nextMs + leadMs);
    e = e - period * (e / period).roundToDouble();
    final frac = e / period; // −0.5 … 0.5

    _kickFracs.add(frac);
    if (_kickFracs.length > _histKicks) _kickFracs.removeAt(0);
    final hist = List<double>.filled(_bins, 0);
    var w = 1.0;
    for (var k = _kickFracs.length - 1; k >= 0; k--) {
      hist[((_kickFracs[k] + 0.5) * _bins).floor().clamp(0, _bins - 1)] += w;
      w *= _histDecay;
    }

    var top = 0.0;
    for (final h in hist) {
      if (h > top) top = h;
    }
    if (top < _minPeak) return;
    // Circular local maxima close to the top. Two of them more than 0.2 beat
    // apart = the kicks do not say where the beat is (a kick plus an off-beat
    // bass, golden b3_124_house: choosing between them — by the grid, or by
    // holding the first — swung or trapped the swaps, on-beat 99 → 27-61 %).
    // Then the kicks abstain and the grid steers alone.
    double? target;
    for (var i = 0; i < _bins; i++) {
      final h = hist[i];
      if (h < 0.7 * top) continue;
      if (h < hist[(i + _bins - 1) % _bins] || h < hist[(i + 1) % _bins]) {
        continue;
      }
      final c = (i + 0.5) / _bins - 0.5;
      if (target != null && _circ(c - target).abs() > 0.2) return;
      if (target == null || h == top) target = c;
    }
    if (target == null || _circ(frac - target).abs() > kickWindow) return;

    _move(kickGain * e, period);
    _periodAdjMs = (_periodAdjMs + freqGain * e).clamp(
      -0.05 * period,
      0.05 * period,
    );
    _lastKickUsedMs = nowMs;
  }

  static double _circ(double x) => x - x.roundToDouble();

  /// Shift the flywheel by [deltaMs] and every remembered kick with it.
  void _move(double deltaMs, double period) {
    _nextMs += deltaMs;
    final d = deltaMs / period;
    for (var k = 0; k < _kickFracs.length; k++) {
      _kickFracs[k] = _circ(_kickFracs[k] - d);
    }
  }

  double _period(double bpm) =>
      60000.0 / (_anchorBpm > 0 ? _anchorBpm : bpm) + _periodAdjMs;

  bool _onBeat(
    double nowMs,
    double bpm,
    double phase,
    int beatInBar,
    int beatsPerBar, {
    int accentCycle = 0,
    int accentPhase = -1,
    double accentContrast = 0.0,
  }) {
    if (_acqLeft > 0) _acqLeft--;
    if (octaveStride &&
        !calm &&
        !_wasCalm &&
        !sectionStride &&
        _anchorBpm > 0 &&
        _stride > 0) {
      final r = _octaveStep(nowMs, bpm, phase, beatInBar, beatsPerBar);
      if (r != null) return r;
    }
    // Seamless 1x <-> 2x octave transition when symmetryGuard + strideCap are active:
    // If BeatClock flips by 2x (e.g. 89 -> 178 BPM) or 0.5x (178 -> 89 BPM),
    // the visual swap period (stride * beatMs) is unchanged (~674 ms). Switching
    // anchorBpm and stride together on the main swap beat preserves exact visual
    // phase without waiting jumpBeats or causing a 1.5-beat reseed hitch.
    if (symmetryGuard &&
        strideCap &&
        !calm &&
        (!sectionStride || guardInSection) &&
        _anchorBpm > 0 &&
        _stride > 0) {
      final isOctaveDouble = _stride == 1 &&
          bpm > capBpm &&
          (bpm / (_anchorBpm * 2.0) - 1.0).abs() <= 0.06;
      final isOctaveHalf = _stride == 2 &&
          bpm < capBpm - capBand &&
          (bpm / (_anchorBpm * 0.5) - 1.0).abs() <= 0.06;
      if (isOctaveDouble) {
        if (sectionStride) _sectionOct = _sectionOct < 0 ? 0 : 1;
        _anchorBpm = bpm;
        _periodAdjMs *= 0.5;
        _stride = 2;
        _tempoStride = 2;
        _strideWhy = 'cap2';
        _count = 0;
        _jumpCount = 0;
        _offBeats = 0;
        _candidate = 0;
        _candidateSinceMs = -1;
        _externalAnchor = false;
        return true;
      }
      if (isOctaveHalf) {
        if ((_count + 1) % 2 != 0) {
          // Currently on the in-between off-beat (half a visual period after the
          // last swap): skip this off-beat and let the next half-beat land on
          // the main swap beat before halving anchorBpm.
          _jumpCount = 0;
          _offBeats = 0;
          _externalAnchor = false;
          _count++;
          return false;
        }
        if (sectionStride) _sectionOct = _sectionOct > 0 ? 0 : -1;
        _anchorBpm = bpm;
        _periodAdjMs *= 2.0;
        _stride = 1;
        _tempoStride = 1;
        _strideWhy = 'cap1';
        _count = 0;
        _jumpCount = 0;
        _offBeats = 0;
        _candidate = 0;
        _candidateSinceMs = -1;
        _externalAnchor = false;
        return true;
      }
    }
    if (jumpPct > 0) {
      if (_jumpOk &&
          _anchorBpm > 0 &&
          (bpm / _anchorBpm - 1).abs() > jumpPct / 100) {
        final steady =
            _jumpCount > 0 && (bpm / _jumpFirstBpm - 1).abs() <= 0.01;
        if (!steady) _jumpFirstBpm = bpm;
        _jumpCount = steady ? _jumpCount + 1 : 1;
        _offBeats = 0;
      } else {
        _jumpCount = 0;
        if (symmetryGuard &&
            !_jumpOk &&
            _anchorBpm > 0 &&
            (bpm / _anchorBpm - 1).abs() > _snapFrac) {
          _offBeats++;
        } else {
          _offBeats = 0;
        }
      }
      if (_jumpCount >= jumpBeats) {
        _reseed(bpm);
        _snapNext = true;
      }
    } else if (_anchorBpm > 0 && (bpm / _anchorBpm - 1).abs() > _snapFrac) {
      _offBeats++;
    } else {
      _offBeats = 0;
    }
    if (_offBeats >= _snapBeats) {
      // A new tempo, not a drift: re-choose the stride at once instead of
      // running the old one for [holdMs] (golden c2_174: 8 s of every-beat
      // at 174 BPM after an early 118 lock).
      _offBeats = 0;
      _seeds++;
      _octave = 0;
      _sectionOct = 0;
      _anchorBpm = bpm;
      _periodAdjMs = 0;
      _stride = 0;
      _tempoStride = 0;
      _externalAnchor = false;
      _steadyBeats = 0;
      _steadyRef = 0;
      _candidate = 0;
      _candidateSinceMs = -1;
    }
    // While a jump is being counted the anchor holds still: gliding toward
    // the new tempo shrinks the very deviation being counted (124 -> 128 fell
    // under 3 % after two beats and never re-seeded).
    if (!(jumpPct > 0 && _jumpCount > 0) &&
        !(symmetryGuard && _offBeats > 0)) {
      _anchorBpm = _anchorBpm <= 0
          ? bpm
          : _anchorBpm + _tempoAlphaNow * (bpm - _anchorBpm);
    }
    var restart = false;
    if (_wasCalm && !calm) {
      _stride = (sectionStride && strideOverride != null)
          ? strideOverride!
          : (_tempoStride > 0 ? _tempoStride : 0);
    }
    _wasCalm = calm;
    if (calm) {
      _strideWhy = 'calm';
      final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
      // Never-freeze: 4 beats only while they fit in 4.5 s (a slow song in
      // a quiet part goes every 2nd beat instead).
      final calmStride = 4 * 60000 / max(bpm, 1e-6) <= 4500 ? 4 : 2;
      if (_stride == 0) {
        _stride = calmStride;
        restart = true;
      } else if (_stride != calmStride && (_count + 1) % max(bpb, 4) == 0) {
        _stride = calmStride;
      }
    } else if (sectionStride) {
      // sl_stride: the tempo rule keeps its own stride (with its hold); the
      // section level may override it; either way the stride in force only
      // changes where the next beat opens a bar, so every gap is 1, 2 or 4.
      final want = _tempoWant(
        _tempoStride,
        accentCycle: accentCycle,
        accentContrast: accentContrast,
      );
      _strideWhy = strideOverride != null
          ? 'ovr'
          : _tempoWhy(
              _tempoStride,
              accentCycle: accentCycle,
              accentContrast: accentContrast,
            );
      if (_tempoStride == 0 || want == _tempoStride) {
        _tempoStride = want;
        _candidate = 0;
        _candidateSinceMs = -1;
      } else if (want != _candidate) {
        _candidate = want;
        _candidateSinceMs = nowMs;
      } else if (nowMs - _candidateSinceMs >=
          max(holdMs, 16 * 4 * 60000 / _anchorBpm)) {
        // 16 bars, not 8 s: a tempo blip (field_0926 789 s, 65 BPM for one
        // window) must not move the rate the section level holds steady.
        _tempoStride = want;
        _candidate = 0;
        _candidateSinceMs = -1;
      }
      var target = strideOverride ?? _tempoStride;
      if (guardInSection && strideOverride != null && _sectionOct != 0) {
        target = _sectionOct < 0 ? max(1, target ~/ 2) : min(8, target * 2);
      }
      if (strideOverride != null && overrideCapMs > 0 && _anchorBpm > 0) {
        // Hysteresis: a stride longer than the one in force must fit in 90 %
        // of the cap, so an anchor wobbling at the edge does not flip 4 <-> 2.
        while (target > 1 &&
            target * 60000 / _anchorBpm >
                (target > _stride && _stride > 0
                    ? 0.9 * overrideCapMs
                    : overrideCapMs)) {
          target ~/= 2;
        }
      }
      final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
      if (_stride == 0) {
        _stride = target;
        restart = true;
      } else if (target != _stride &&
          (_count + 1) % max(bpb, max(target, _stride)) == 0) {
        // Stride 8 (two bars) switches only where both patterns fire.
        _stride = target;
      }
    } else {
      // bl_octave_stride: an octave away from where the stride was chosen,
      // the stride in force IS the tempo rule's answer at that octave.
      final octHold = octaveStride && _octave != 0 && _stride > 0;
      final want = octHold
          ? _stride
          : _tempoWant(
              _stride,
              accentCycle: accentCycle,
              accentContrast: accentContrast,
            );
      _strideWhy = octHold ? 'oct' : _tempoWhy(
        _stride,
        accentCycle: accentCycle,
        accentContrast: accentContrast,
      );
      if (_stride == 0) {
        _stride = want;
        restart = true;
      } else if (want == _stride) {
        _candidate = 0;
        _candidateSinceMs = -1;
      } else if (want != _candidate) {
        _candidate = want;
        _candidateSinceMs = nowMs;
      } else if (nowMs - _candidateSinceMs >= holdMs) {
        _stride = want;
        _candidate = 0;
        _candidateSinceMs = -1;
        restart = true;
      }
    }

    _beatsSinceSwap++;
    if (restart) {
      // Align to the bar once: the beat this swap belongs to takes its bar
      // index, so stride 2 swaps on beats 1 and 3 of a 4/4 bar. Before the
      // edge (phase > 0.5, the usual lead case) that is the NEXT beat; with
      // no lead the edge has already passed and it is the current one.
      // When symmetryGuard is on and an external swap (blh/wk) just anchored
      // beat 0, this first flywheel beat is 1 beat AFTER that swap (_count = 1),
      // so stride 2 skips the off-beat and swaps on the next main beat.
      if (symmetryGuard && _externalAnchor) {
        _externalAnchor = false;
        _count = 1;
      } else if (accentCadence &&
          !calm &&
          strideOverride == null &&
          _stride == accentCycle &&
          accentCycle >= 2 &&
          accentPhase >= 0 &&
          accentContrast >= minAccentContrast) {
        _count = accentPhase;
      } else {
        final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
        final upcoming = phase > 0.5 ? beatInBar + 1 : beatInBar;
        _count = beatInBar >= 0 ? upcoming % bpb : 0;
      }
    } else {
      _externalAnchor = false;
      _count++;
      if (accentCadence &&
          !calm &&
          strideOverride == null &&
          _stride == accentCycle &&
          accentCycle >= 2 &&
          accentPhase == 0 &&
          accentContrast >= minAccentContrast &&
          _count % _stride != 0 &&
          _beatsSinceSwap >= _stride) {
        _count = 0;
      }
    }
    final swap = _count % _stride == 0;
    if (swap) _beatsSinceSwap = 0;
    return swap;
  }

  /// [octaveStride]: one octave step of the anchor on this beat, or null
  /// when [bpm] is no octave of it (or the stride cannot follow: 4 is the
  /// longest, 1 the shortest). The beat count is rescaled so the swaps keep
  /// their instants, unless the grid says the old pattern sits on the "and"
  /// of the new one — then the pattern moves by one fast beat, later (one
  /// longer gap), never a bar re-align:
  /// * 2x: every old beat is two new ones; the grid's bar position
  ///   ([beatInBar]) decides whether the old beats are the even new ones.
  /// * 0.5x: the step waits for a beat the new, slower grid has ([phase] at
  ///   its fire point), not for the old pattern's parity.
  bool? _octaveStep(
    double nowMs,
    double bpm,
    double phase,
    int beatInBar,
    int beatsPerBar,
  ) {
    final up = (bpm / (_anchorBpm * 2.0) - 1.0).abs() <= 0.06;
    final down = (bpm / (_anchorBpm * 0.5) - 1.0).abs() <= 0.06;
    if (up && _stride * 2 <= 4) {
      _count = (_count + 1) * 2;
      _beatsSinceSwap = (_beatsSinceSwap + 1) * 2;
      if (beatInBar >= 0) {
        final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
        final upcoming = (phase > 0.5 ? beatInBar + 1 : beatInBar) % bpb;
        if (upcoming.isOdd) {
          _count--;
          _beatsSinceSwap--;
        }
      }
      _stride *= 2;
      _periodAdjMs *= 0.5;
      _octave++;
    } else if (down && (_stride == 2 || _stride == 4)) {
      final beatMs = 60000.0 / bpm;
      final fire = (1.0 - _leadMs / beatMs).clamp(0.5, 1.0);
      if (_circ(phase - fire).abs() > 0.25) {
        // The slower grid has no beat here: the old in-between beat.
        _count++;
        _beatsSinceSwap++;
        _offBeats = 0;
        _jumpCount = 0;
        return false;
      }
      final c = _count + 1;
      final sinceOld = _beatsSinceSwap + 1;
      // The visual period both patterns share (old stride x old beat).
      final visualMs = _stride * 60000.0 / _anchorBpm;
      _count = c.isEven ? c ~/ 2 : (c + 1) ~/ 2;
      _beatsSinceSwap = sinceOld ~/ 2;
      _stride ~/= 2;
      _periodAdjMs *= 2.0;
      _octave--;
      // A slower grid on the old pattern's "and" would swap here, half a
      // visual period after the last swap: never shorter than 3/4 of it
      // (the old strideCap path could not either). One longer gap instead.
      if (_count % _stride == 0 &&
          _lastSwapMs >= 0 &&
          nowMs - _lastSwapMs < 0.75 * visualMs) {
        _finishOctave(bpm);
        // Next slow beat swaps: gap = sinceOld fast beats + one slow beat.
        _count--;
        _beatsSinceSwap = sinceOld ~/ 2;
        return false;
      }
    } else {
      return null;
    }
    _finishOctave(bpm);
    final swap = _count % _stride == 0;
    if (swap) _beatsSinceSwap = 0;
    return swap;
  }

  void _finishOctave(double bpm) {
    _anchorBpm = bpm;
    _tempoStride = _stride;
    _strideWhy = 'oct';
    _offBeats = 0;
    _jumpCount = 0;
    _candidate = 0;
    _candidateSinceMs = -1;
    _externalAnchor = false;
    _steadyBeats = 0;
    _steadyRef = 0;
  }

  /// The tempo rule: every beat below [slowBpm] (or every 2nd if under [verySlowBpm]), every 2nd above [fastBpm],
  /// [cur] kept in the dead band (or per song with [stridePerSong]).
  int _tempoWant(
    int cur, {
    int accentCycle = 0,
    double accentContrast = 0.0,
  }) {
    if (accentCadence &&
        accentCycle >= 2 &&
        accentCycle <= 6 &&
        accentContrast >= minAccentContrast) {
      return accentCycle;
    }
    if (preferStride2) {
      if (verySlowBpm > 0 && _anchorBpm < verySlowBpm) return 2;
      if (_anchorBpm < preferStride2MinBpm) return 1;
      return 2;
    }
    return strideCap
        ? (_anchorBpm > capBpm
            ? 2
            : (cur == 2 && _anchorBpm >= capBpm - capBand
                ? 2
                : (verySlowBpm > 0 && _anchorBpm < verySlowBpm ? 2 : 1)))
        : stridePerSong
            ? (cur > 0
                ? cur
                : (_anchorBpm < strideSplit
                    ? (verySlowBpm > 0 && _anchorBpm < verySlowBpm ? 2 : 1)
                    : 2))
            : _anchorBpm < slowBpm
                ? (verySlowBpm > 0 && _anchorBpm < verySlowBpm ? 2 : 1)
                : _anchorBpm > fastBpm
                    ? 2
                    : (cur > 0
                        ? cur
                        : (_anchorBpm < (slowBpm + fastBpm) / 2 ? 1 : 2));
  }

  /// Which branch of [_tempoWant] answered, for [strideWhy].
  String _tempoWhy(
    int cur, {
    int accentCycle = 0,
    double accentContrast = 0.0,
  }) {
    if (accentCadence &&
        accentCycle >= 2 &&
        accentCycle <= 6 &&
        accentContrast >= minAccentContrast) {
      return 'accent$accentCycle';
    }
    if (preferStride2) {
      if (verySlowBpm > 0 && _anchorBpm < verySlowBpm) return 'veryslow';
      if (_anchorBpm < preferStride2MinBpm) return 'slow';
      return 'pref2';
    }
    return strideCap
        ? (_anchorBpm > capBpm
            ? 'cap2'
            : (cur == 2 && _anchorBpm >= capBpm - capBand
                ? 'capband'
                : (verySlowBpm > 0 && _anchorBpm < verySlowBpm
                    ? 'veryslow'
                    : 'cap1')))
        : stridePerSong
            ? 'song'
            : _anchorBpm < slowBpm
                ? (verySlowBpm > 0 && _anchorBpm < verySlowBpm
                    ? 'veryslow'
                    : 'slow')
                : _anchorBpm > fastBpm
                    ? 'fast'
                    : (cur > 0 ? 'band' : 'band0');
  }

  /// Remote keys `bl_*`, each clamped.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final sg = (cfg['bl_steady_gain'] as num?)?.toDouble();
    if (sg != null) steadyGain = sg >= 0.5;
    // Type-checked, not cast: a bool/string written by hand must not throw and
    // leave every bl_* key below unapplied.
    final shfRaw = cfg['bl_snap_hold_freq'];
    final shf = shfRaw is num ? shfRaw.toDouble() : null;
    if (shf != null && shf.isFinite) snapHoldFreq = shf >= 0.5;
    final spg = (cfg['bl_steady_phase_gain'] as num?)?.toDouble();
    if (spg != null) steadyPhaseGain = spg.clamp(0.01, 0.15);
    final verySlow = (cfg['bl_very_slow_bpm'] as num?)?.toDouble();
    if (verySlow != null) verySlowBpm = verySlow.clamp(40.0, 120.0);
    final slow = (cfg['bl_slow_bpm'] as num?)?.toDouble();
    if (slow != null) slowBpm = slow.clamp(60.0, 200.0);
    final fast = (cfg['bl_fast_bpm'] as num?)?.toDouble();
    if (fast != null) fastBpm = fast.clamp(60.0, 220.0);
    if (fastBpm < slowBpm) fastBpm = slowBpm;
    final hold = (cfg['bl_hold_ms'] as num?)?.toDouble();
    if (hold != null) holdMs = hold.clamp(0.0, 60000.0);
    final gain = (cfg['bl_phase_gain'] as num?)?.toDouble();
    if (gain != null) phaseGain = gain.clamp(0.0, 1.0);
    final fGain = (cfg['bl_freq_gain'] as num?)?.toDouble();
    if (fGain != null) freqGain = fGain.clamp(0.0, 0.05);
    final kGain = (cfg['bl_kick_gain'] as num?)?.toDouble();
    if (kGain != null) kickGain = kGain.clamp(0.0, 0.5);
    final gk = (cfg['bl_grid_gain_kick'] as num?)?.toDouble();
    if (gk != null) gridGainWithKicks = gk.clamp(0.0, 1.0);
    final coast = (cfg['bl_coast_ms'] as num?)?.toDouble();
    if (coast != null) coastMs = coast.clamp(0.0, 30000.0);
    final acq = (cfg['bl_acq_beats'] as num?)?.toDouble();
    if (acq != null) acqBeats = acq.clamp(0.0, 16.0).round();
    final apg = (cfg['bl_acq_phase_gain'] as num?)?.toDouble();
    if (apg != null) acqPhaseGain = apg.clamp(0.0, 1.0);
    final ata = (cfg['bl_acq_tempo_alpha'] as num?)?.toDouble();
    if (ata != null) acqTempoAlpha = ata.clamp(0.0, 1.0);
    final jp = (cfg['bl_jump_pct'] as num?)?.toDouble();
    if (jp != null) jumpPct = jp.clamp(0.0, 20.0);
    final jb = (cfg['bl_jump_beats'] as num?)?.toDouble();
    if (jb != null) jumpBeats = jb.clamp(1.0, 8.0).round();
    final jc = (cfg['bl_jump_min_conf'] as num?)?.toDouble();
    if (jc != null) jumpMinConf = jc.clamp(0.0, 1.0);
    final sps = (cfg['bl_stride_per_song'] as num?)?.toDouble();
    if (sps != null) stridePerSong = sps >= 0.5;
    final split = (cfg['bl_stride_split'] as num?)?.toDouble();
    if (split != null) strideSplit = split.clamp(60.0, 220.0);
    final sc = (cfg['bl_src_consistency'] as num?)?.toDouble();
    if (sc != null) srcConsistency = sc >= 0.5;
    final stol = (cfg['bl_src_tol'] as num?)?.toDouble();
    if (stol != null) srcTol = stol.clamp(0.01, 0.2);
    final cap = (cfg['bl_stride_cap'] as num?)?.toDouble();
    if (cap != null) strideCap = cap >= 0.5;
    final capB = (cfg['bl_stride_cap_bpm'] as num?)?.toDouble();
    if (capB != null) capBpm = capB.clamp(100.0, 220.0);
    final kw = (cfg['bl_kick_window'] as num?)?.toDouble();
    if (kw != null) kickWindow = kw.clamp(0.05, 0.25);
    final sgGuard = (cfg['bl_symmetry_guard'] as num?)?.toDouble();
    if (sgGuard != null) symmetryGuard = sgGuard >= 0.5;
    final p2 = (cfg['bl_prefer_stride_2'] as num?)?.toDouble();
    if (p2 != null) preferStride2 = p2 >= 0.5;
    final oct = (cfg['bl_octave_stride'] as num?)?.toDouble();
    if (oct != null) {
      final on = oct >= 0.5;
      if (on != octaveStride) _octave = 0;
      octaveStride = on;
    }
    final p2Min = (cfg['bl_prefer_stride_2_min_bpm'] as num?)?.toDouble();
    if (p2Min != null) preferStride2MinBpm = p2Min.clamp(40.0, 120.0);
    final ac = (cfg['bl_accent_cadence'] as num?)?.toDouble();
    if (ac != null) accentCadence = ac >= 0.5;
    final acMin = (cfg['bl_accent_min_contrast'] as num?)?.toDouble();
    if (acMin != null) minAccentContrast = acMin.clamp(1.1, 3.0);
  }
}

/// Heard-kick detector: a rise of the two lowest bands (≈ 20–250 Hz) above
/// [threshold], with a refractory gap. Same rule as the beat probe's, so the
/// thing that steers the colour is the thing the probe scores it against.
class KickEdge {
  double threshold = 0.10;
  double refractoryMs = 120;
  double _prevE = 0;
  double _lastMs = -1;

  void reset() {
    _prevE = 0;
    _lastMs = -1;
  }

  /// True when this frame carries a kick onset.
  bool onFrame(List<double> bands, double nowMs) {
    final e = bands.length >= 2 ? bands[0] + bands[1] : 0.0;
    final rise = e - _prevE;
    _prevE = e;
    if (rise >= threshold && (_lastMs < 0 || nowMs - _lastMs >= refractoryMs)) {
      _lastMs = nowMs;
      return true;
    }
    return false;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final t = (cfg['bl_kick_thresh'] as num?)?.toDouble();
    if (t != null) threshold = t.clamp(0.02, 1.0);
  }
}
