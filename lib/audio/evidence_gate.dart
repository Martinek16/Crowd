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
  // True from the moment C or D is entered until A is reached again. The way
  // back out of D runs through B (one confirmation is not two), so keying the
  // snap on the PREVIOUS state alone never armed it.
  bool _deaf = false;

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

  double get brightnessScale =>
      enabled && (_state == EgState.noBeat || _state == EgState.quiet)
          ? dim
          : 1.0;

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
  }) {
    if (!silent) _lastLoudMs = nowMs;
    _silent = _lastLoudMs >= 0 && nowMs - _lastLoudMs >= silenceMs;
    if (regularOnset && !silent) _onsets.add(nowMs);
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
    } else {
      _streak = 0;
      _sinceConfirm++;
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
    } else if (_confirmed == 0 && _beats < coldStartBeats) {
      // Cold start: nothing has been confirmed YET, which is not the same as
      // "the drums stopped". BeatPresence needs ~6 onsets before it has a
      // period and two regular ones in a row before it calls anything regular,
      // so the first beats of a session are unconfirmable — a1_128 went to C
      // at 2.8 s and lost 80 % of its swaps to it. Bounded, so a session that
      // never confirms anything (speech) still leaves A.
      next = EgState.hears;
    } else if (_sinceConfirm > quietBeats) {
      next = EgState.quiet;
    } else if (inBar >= confirmsPerBar || _streak >= 2) {
      next = EgState.hears;
    } else if (_deaf) {
      // Once it has stopped hearing, ONE confirmation does not undo it — the
      // way back is two in a row (or two in the bar), as above. Without this,
      // the 2def916a One More Time vocal (confirmation rate 0.05) spent half
      // its beats back in B, because each lucky hit handed out another two
      // bars of "carry on".
      next = EgState.noBeat;
    } else if (_sinceConfirm <= fillBeats) {
      next = EgState.filling;
    } else {
      next = EgState.noBeat;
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
    final f = (cfg['eg_fill_beats'] as num?)?.toDouble();
    if (f != null) fillBeats = f.clamp(2.0, 32.0).round();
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
    // D must stay reachable only after C.
    if (quietBeats <= fillBeats) quietBeats = fillBeats + 1;
  }
}
