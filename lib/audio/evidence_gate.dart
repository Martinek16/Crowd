/// `evidence_gate` (2026-09-27): LISTENING decides, prediction only assists.
///
/// Owner on +87 (c32d49a6, 245093c0, c480f155): the app "does not tell the
/// difference". ~48 % of the time `bp_50` was under 0.2 — no regular beat
/// audible — while the clock read `locked` and the colour changed 15.9–18.2
/// times per 10 s window, against 17.5–19.5 with a beat. Flywheel, coast,
/// `bl_steady_gain` and the tempo holds had given prediction all the
/// authority, and nothing in the chain ever said "I do not hear it, so I
/// stop".
///
/// This module is that sentence. On every PREDICTED beat it asks one question:
/// was a beat actually heard near it? "Near" is plus/minus [windowMs] (60–80
/// ms) around the predicted instant. The answer is per beat, counted over the
/// last bar, with no 8-bar smoothing: a breakdown must be recognised inside a
/// couple of bars, not half a minute.
///
/// WHAT COUNTS AS HEARD, and why it is not a raw onset. The brief asked for a
/// rising edge of the native OSF in the window. Measured on the 2def916a
/// replay, that is at CHANCE level: the OSF edge rate is 81–224 per minute
/// whether the drums are there or not (minutes 0–3 of Levels 105–196, minutes
/// 9–15 of the One More Time vocal 96–179), so with a 140 ms window on a
/// ~470 ms beat, 0.62–0.91 of every bar's beats are "confirmed" in EVERY
/// minute of the set — including the ones the owner complained about. It
/// cannot separate anything. What does separate, on the same trace, is
/// REGULARITY: [BeatPresence.regularEdge] — an onset one or two of its own
/// periods after the last regular one, with the one before regular too — runs
/// 0.58–0.66 per bar with drums and 0.06–0.16 without. So the confirmation is
/// a REGULAR onset in the window, and the module is fed
/// [BeatPresence.regularEdge] rather than a bare threshold crossing.
///
/// States, by beats since the last confirmation (a bar = 4 beats):
///
/// * **A `hears`** — at least [confirmsPerBar] confirmations in the last bar,
///   or two in a row. Everything normal.
/// * **B `filling`** — up to [fillBeats] beats (about 2 bars) with nothing
///   confirmed. Carry on unchanged: this is a fill or a one-bar hole, and
///   reacting to it would be the flapping the cadence work removed.
/// * **C `noBeat`** — more than [fillBeats]. The stride goes to [calmStride]
///   (two bars, bar-aligned), the tempo freezes (`bp_tempo_hold`, which runs
///   its own copy of the presence in the analyzer — enable both together) and
///   the brightness target is scaled by [dim].
/// * **D `quiet`** — more than [quietBeats] beats (about 8 bars), or silence.
///   The colour STANDS STILL; only the brightness keeps moving. A deliberate
///   exception to the never-freeze mandate, which covers music with a beat:
///   the watchdog must not fire in D, because a rescue swap in a silent room
///   is the artefact, not the rescue.
///
/// Return is immediate: two confirmations in a row put it back in A, and the
/// caller snaps the grid phase onto the heard beats ([takeSnap]) instead of
/// carrying the flywheel's guess across the hole.
///
/// Pure Dart, injected time.
enum EgState { hears, filling, noBeat, quiet }

class EvidenceGate {
  /// `evidence_gate`. Off ⇒ the state is always [EgState.hears] and every
  /// output is the neutral one.
  bool enabled = false;

  /// Half-width of the confirmation window around a predicted beat (ms).
  double windowMs = 70;

  /// Confirmations in the last bar that mean "hears".
  int confirmsPerBar = 2;

  /// Beats without a confirmation still treated as a fill (B).
  int fillBeats = 8;

  /// Beats without a confirmation that mean silence (D).
  int quietBeats = 32;

  /// Stride (beats) while in C — two bars.
  int calmStride = 8;

  /// Beats at the start of a session during which "nothing confirmed yet" is
  /// treated as A rather than as a breakdown.
  int coldStartBeats = 12;

  /// Gaps that must agree before a C/D stretch ends — 3 means four onsets,
  /// about three beats. Measured on the field replays: 2 was fast (t5 +2.2 s)
  /// but churned, because an a cappella has quasi-regular onsets too
  /// (c32d49a6: 80 C/D entries, swaps only −21 %). At 3 the return is still
  /// inside the owner's 3 s budget (t5 +2.8 s) and the churn halves
  /// (59 entries, −30 %).
  int returnOnsets = 3;

  /// How much two successive onset gaps may differ and still be one chain.
  double chainTol = 0.12;

  /// Shortest gap that can be a beat (ms) — [BeatPresence]'s own floor.
  double chainMinGapMs = 300;

  /// Longest gap between two regular onsets that still counts as a chain (ms)
  /// — [BeatPresence]'s own period ceiling.
  double chainMaxGapMs = 1000;

  /// Section intensity under which the room counts as QUIET, so D is allowed.
  /// [SectionLevel.intensity] is normalised with 0.5 = "as usual".
  ///
  /// The brief asked for "under the median of the last ~60 s". Measured: that
  /// cannot work, and it is the same trap that killed `sl_stride` — a rolling
  /// median follows whatever is happening, so a long quiet stretch lifts its
  /// own reference and stops being quiet (in the unit sim the median moved from
  /// 0.5 to 0.15 within 40 beats of a 0.15 breakdown and D became unreachable),
  /// and "below the median" is true half the time by construction. An absolute
  /// bar on a signal that is ALREADY normalised against a 30 s baseline is the
  /// comparison the median was reaching for.
  double quietIntensity = 0.4;

  /// Brightness multiplier in C and D.
  double dim = 0.7;

  /// How long the room has to stay under the silence floor before D is called
  /// on silence alone (ms). NOT per frame: c1_140_plain is a bare kick with
  /// nothing between the hits, so a single quiet frame is the norm in real
  /// music — keying D on it made the gate flicker A→D→A on every beat and cost
  /// the trace all 103 of its BarCadence swaps.
  double silenceMs = 1500;

  EgState _state = EgState.hears;
  final List<double> _onsets = <double>[];
  final List<double> _pending = <double>[];
  final List<bool> _bar = <bool>[];
  int _sinceConfirm = 0;
  int _streak = 0;
  int _beats = 0;
  int _confirmed = 0;
  bool _snap = false;
  bool _silent = false;
  double _lastLoudMs = -1;
  double _intensity = 0.5;
  int _regularRun = 0;
  double _lastOnsetMs = -1;
  double _prevGapMs = 0;
  double _heardPeriodMs = 0;
  // True from the moment C or D is entered until A is reached again. The way
  // back out of D runs through B (one confirmation is not two), so keying the
  // snap on the PREVIOUS state alone never armed it.
  bool _deaf = false;

  // ── Attribution (2026-09-28, logging only) ────────────────────────────────
  // The +93 field session sat in C for 54 % of its length while bpm_conf was
  // 0.85, presence 1.00 and the clock locked. Nothing in the telemetry could
  // say WHICH test failed, because the gate does not block a swap — it changes
  // the stride, so `blk` stayed empty. These record the decision itself.

  /// Why the state is what it is, as of the last [_recompute]. One of:
  /// `a_bar` (confirmations in the bar), `a_streak`, `a_chain` (the grid-free
  /// way home), `a_cold` (cold start), `b_fill`, `c_deaf` (deaf, and one
  /// confirmation does not undo it), `c_miss`, `d_silent`, `d_quiet`.
  String lastReason = 'init';

  /// How each reason has fired since [resetCounters]. Small and bounded: nine
  /// keys, no history.
  final Map<String, int> reasonCounts = <String, int>{};

  /// The signed distance from the last UNCONFIRMED predicted beat to the
  /// nearest regular onset (ms, positive = onset after the beat), NaN when
  /// there was no onset near enough to name. This is the number that separates
  /// "the room went quiet" from "the window is in the wrong place": a
  /// systematic offset larger than [windowMs] misses every beat while the
  /// drums are plainly there.
  double lastMissOffsetMs = double.nan;

  int _missNear = 0;
  double _missOffSum = 0;
  double _missOffAbsSum = 0;

  /// Unconfirmed beats that HAD a regular onset within 4x[windowMs] — a miss
  /// by placement, not by silence.
  int get nearMisses => _missNear;

  /// Mean signed and absolute offset of those, in ms. NaN with no samples.
  double get missOffsetMeanMs => _missNear == 0 ? double.nan : _missOffSum / _missNear;
  double get missOffsetAbsMeanMs =>
      _missNear == 0 ? double.nan : _missOffAbsSum / _missNear;

  /// Clears the counters a telemetry window owns. The STATE is untouched —
  /// this is a readout, not a reset.
  void resetCounters() {
    reasonCounts.clear();
    _missNear = 0;
    _missOffSum = 0;
    _missOffAbsSum = 0;
  }

  void _note(String reason) {
    lastReason = reason;
    reasonCounts[reason] = (reasonCounts[reason] ?? 0) + 1;
  }

  EgState get state => enabled ? _state : EgState.hears;

  /// Beats resolved and beats confirmed (telemetry).
  int get beats => _beats;
  int get confirmedBeats => _confirmed;
  int get beatsSinceConfirm => _sinceConfirm;

  /// C and D: the tempo should not move.
  bool get holdTempo =>
      enabled && (_state == EgState.noBeat || _state == EgState.quiet);

  /// D: no colour change at all, watchdog included.
  bool get colourFrozen => enabled && _state == EgState.quiet;

  /// Stride the gate asks for, null = the normal tempo rule.
  int? get strideOverride =>
      enabled && _state == EgState.noBeat ? calmStride : null;

  /// Brightness multiplier. Dim in D and in a QUIET C; 1.0 in a loud C, so a
  /// build-up or riser brightens with the music instead of being held down.
  double get brightnessScale {
    if (!enabled) return 1.0;
    if (_state == EgState.quiet) return dim;
    if (_state == EgState.noBeat) return roomQuiet ? dim : 1.0;
    return 1.0;
  }

  /// Is the room quiet enough for D? See [quietIntensity].
  bool get roomQuiet => _intensity < quietIntensity;

  /// The section intensity the gate last saw (telemetry).
  double get intensity => _intensity;

  /// The beat period the last two regular onsets implied (ms), 0 when there is
  /// no chain. What the caller re-seeds the grid from on the way back to A.
  double get heardPeriodMs => _heardPeriodMs;

  /// One-shot: the gate has just come back to A out of C or D, so the caller
  /// should snap the grid phase onto what it heard rather than carry the
  /// flywheel's guess. Clears on read.
  bool takeSnap() {
    final s = _snap;
    _snap = false;
    return s;
  }

  void reset() {
    _state = EgState.hears;
    _onsets.clear();
    _pending.clear();
    _bar.clear();
    _sinceConfirm = 0;
    _streak = 0;
    _snap = false;
    _silent = false;
    _lastLoudMs = -1;
    _deaf = false;
    _regularRun = 0;
    _lastOnsetMs = -1;
    _prevGapMs = 0;
    _heardPeriodMs = 0;
    _intensity = 0.5;
    lastReason = 'init';
    lastMissOffsetMs = double.nan;
    resetCounters();
  }

  /// One frame. [isBeat] marks a PREDICTED beat at [nowMs];
  /// [regularOnset] is [BeatPresence.regularEdge] for this frame. Returns true
  /// when a beat resolved this frame (its window closed), i.e. when the state
  /// may have moved.
  bool onFrame({
    required double nowMs,
    required bool regularOnset,
    required bool silent,
    required bool isBeat,
    double intensity = 0.5,
    bool onsetEdge = false,
  }) {
    if (!silent) _lastLoudMs = nowMs;
    _silent = _lastLoudMs >= 0 && nowMs - _lastLoudMs >= silenceMs;
    if (intensity.isFinite) _intensity = intensity;
    if (regularOnset && !silent) _onsets.add(nowMs);
    // The chain that carries the way back to A, measured here so it does not
    // wait for BeatPresence to rebuild a period after a break.
    if (onsetEdge && !silent) {
      final gap = _lastOnsetMs < 0 ? -1.0 : nowMs - _lastOnsetMs;
      if (gap >= chainMinGapMs && gap <= chainMaxGapMs) {
        if (_prevGapMs > 0 && (gap / _prevGapMs - 1).abs() <= chainTol) {
          _regularRun++;
          _heardPeriodMs = gap;
        } else {
          _regularRun = 1;
        }
        _prevGapMs = gap;
      } else {
        // Too fast to be a beat, or a hole: neither continues a chain.
        _regularRun = 0;
        _prevGapMs = 0;
        _heardPeriodMs = 0;
      }
      _lastOnsetMs = nowMs;
    } else if (_lastOnsetMs >= 0 && nowMs - _lastOnsetMs > chainMaxGapMs) {
      _regularRun = 0;
      _prevGapMs = 0;
      _heardPeriodMs = 0;
    }
    while (_onsets.isNotEmpty && nowMs - _onsets.first > 2000) {
      _onsets.removeAt(0);
    }
    if (isBeat) _pending.add(nowMs);

    var resolved = false;
    while (_pending.isNotEmpty && nowMs >= _pending.first + windowMs) {
      final t = _pending.removeAt(0);
      _resolve(t);
      resolved = true;
    }
    // Silence takes effect without waiting for a beat that will never come.
    _recompute();
    return resolved;
  }

  void _resolve(double beatMs) {
    final hit = _onsets.any((o) => (o - beatMs).abs() <= windowMs);
    _beats++;
    if (hit) {
      _confirmed++;
      _streak++;
      _sinceConfirm = 0;
      lastMissOffsetMs = double.nan;
    } else {
      _streak = 0;
      _sinceConfirm++;
      // How far the nearest regular onset was. Searched out to 4x the window
      // so a beat that missed by placement is distinguishable from one that
      // missed because nothing was played.
      var nearest = double.nan;
      for (final o in _onsets) {
        final d = o - beatMs;
        if (d.abs() > 4 * windowMs) continue;
        if (nearest.isNaN || d.abs() < nearest.abs()) nearest = d;
      }
      lastMissOffsetMs = nearest;
      if (!nearest.isNaN) {
        _missNear++;
        _missOffSum += nearest;
        _missOffAbsSum += nearest.abs();
      }
    }
    _bar.add(hit);
    while (_bar.length > 4) {
      _bar.removeAt(0);
    }
  }

  void _recompute() {
    if (!enabled) {
      _state = EgState.hears;
      return;
    }
    final inBar = _bar.where((b) => b).length;
    final EgState next;
    if (_silent) {
      next = EgState.quiet;
      _note('d_silent');
    } else if (_deaf && _regularRun >= returnOnsets) {
      // The grid-free way home: the prediction belongs to the previous song,
      // the heard onsets do not. Checked BEFORE the confirmation rules so a
      // new tempo never has to wait for the old grid to line up with it.
      next = EgState.hears;
      _note('a_chain');
      // The old accounting belonged to the previous song. Without voiding it
      // the very next frame fell straight back through the C test and the
      // state flapped C→A→C at ~20 Hz (t5_128_break100 at 28.6 s). The heard
      // chain IS this bar's evidence, so it is written in as such — one bar of
      // grace, after which the normal rules decide on the new grid.
      _sinceConfirm = 0;
      _streak = confirmsPerBar;
      _bar
        ..clear()
        ..addAll(List<bool>.filled(confirmsPerBar, true));
    } else if (_confirmed == 0 && _beats < coldStartBeats) {
      // Cold start: nothing has been confirmed YET, which is not the same as
      // "the drums stopped". BeatPresence needs ~6 onsets before it has a
      // period and two regular ones in a row before it calls anything regular,
      // so the first beats of a session are unconfirmable — a1_128 went to C
      // at 2.8 s and lost 80 % of its swaps to it. Bounded, so a session that
      // never confirms anything (speech) still leaves A.
      next = EgState.hears;
      _note('a_cold');
    } else if (_sinceConfirm > quietBeats && roomQuiet) {
      // D needs the room to be quiet as well. Loud and beat-less is a build-up
      // or a riser: that stays in C, where the colour still moves every two
      // bars and the brightness is free to follow the intensity up.
      next = EgState.quiet;
      _note('d_quiet');
    } else if (inBar >= confirmsPerBar || _streak >= 2) {
      next = EgState.hears;
      _note(inBar >= confirmsPerBar ? 'a_bar' : 'a_streak');
    } else if (_deaf) {
      // Once it has stopped hearing, ONE confirmation does not undo it — the
      // way back is two in a row (or two in the bar), as above. Without this,
      // the 2def916a One More Time vocal (confirmation rate 0.05) spent half
      // its beats back in B, because each lucky hit handed out another two
      // bars of "carry on".
      next = EgState.noBeat;
      _note('c_deaf');
    } else if (_sinceConfirm <= fillBeats) {
      next = EgState.filling;
      _note('b_fill');
    } else {
      next = EgState.noBeat;
      _note('c_miss');
    }
    if (next == EgState.noBeat || next == EgState.quiet) {
      _deaf = true;
    } else if (next == EgState.hears && _deaf) {
      _deaf = false;
      _snap = true;
    }
    _state = next;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['evidence_gate'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final w = (cfg['eg_window_ms'] as num?)?.toDouble();
    if (w != null) windowMs = w.clamp(30.0, 150.0);
    final c = (cfg['eg_confirm_min'] as num?)?.toDouble();
    if (c != null) confirmsPerBar = c.clamp(1.0, 4.0).round();
    final q = (cfg['eg_quiet_beats'] as num?)?.toDouble();
    if (q != null) quietBeats = q.clamp(8.0, 128.0).round();
    final s = (cfg['eg_stride'] as num?)?.toDouble();
    if (s != null) calmStride = s.clamp(2.0, 16.0).round();
    final cs = (cfg['eg_cold_beats'] as num?)?.toDouble();
    if (cs != null) coldStartBeats = cs.clamp(0.0, 32.0).round();
    final d = (cfg['eg_dim'] as num?)?.toDouble();
    if (d != null) dim = d.clamp(0.3, 1.0);
    final sm = (cfg['eg_silence_ms'] as num?)?.toDouble();
    if (sm != null) silenceMs = sm.clamp(200.0, 10000.0);
    final ro = (cfg['eg_return_onsets'] as num?)?.toDouble();
    if (ro != null) returnOnsets = ro.clamp(1.0, 6.0).round();
    final ct = (cfg['eg_chain_tol'] as num?)?.toDouble();
    if (ct != null) chainTol = ct.clamp(0.02, 0.3);
    final qi = (cfg['eg_quiet_i'] as num?)?.toDouble();
    if (qi != null) quietIntensity = qi.clamp(0.0, 0.9);
    // `eg_fill_beats` is NOT parsed here: it lives in the central registry
    // (DspParams.egFillBeats) so `remote_cfg n` counts it and the owner can
    // shorten the entry into C without a build. The caller assigns it.
    // D must stay reachable only after C.
    if (quietBeats <= fillBeats) quietBeats = fillBeats + 1;
  }
}
