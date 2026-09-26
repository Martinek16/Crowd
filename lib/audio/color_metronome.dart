/// Metronomic colour cadence: one swap every N grid beats (2026-08-16).
///
/// The colour rate used to be decided inside the chain's FIRE branch —
/// evidence-first, i.e. swap whenever a fire passes a stride test plus a
/// tempo-relative minimum gap (`se_color_min_gap_frac`). Two defects follow
/// from that design and both were measured in session `c3de9c15` (1.4.7,
/// 30 min, radio, SM-G780G):
///
///  * **Bursts.** 62 `swap_burst` events (3 swaps inside one second), every one
///    tagged path `uc`. At 111 BPM the 0.55-beat min gap is 300 ms, so a second
///    swap is legal 300 ms after the first — which is exactly the ~330 ms
///    spacing observed. Swaps per beat came out at 0.576, i.e. neither every
///    beat nor every other one.
///  * **Holes.** When the onset detector dries up the chain withholds the
///    colour (`se_ucm_pulse_only`) and the show freezes on one colour for
///    several seconds while the brightness keeps pulsing.
///
/// This module replaces only the RATE decision. It counts grid beats and says
/// yes on every `stride`-th one, so by construction there is exactly one swap
/// per `stride` beats — no min-gap test can be violated and no evidence
/// drought can withhold the colour. It does not detect a beat and it is not a
/// timebase: the caller feeds it [UnifiedBeatChain]'s already lead-shifted
/// `due` tick.
///
/// The stride is COMMITTED, not instantaneous. The measured grid moves 6.66 BPM
/// between consecutive 10 s windows on locked audio (max 75.4, with non-octave
/// jumps like 99.8 → 129.7 that `TempoOctaveArbiter` does not cover), so a
/// stride read straight off the current BPM would flip with it. A new stride is
/// adopted only after its condition has held for [strideHoldMs], and the
/// tempo threshold itself is hysteretic — smoothing the BPM alone would just
/// re-import the same flapping one level down.
///
/// Dark launch: [enabled] is false, [onTick] then always returns false and the
/// caller keeps the legacy gauntlet.
library;

/// Beats between colour swaps for a wanted wall-clock interval, clamped 1–4.
/// 0 ms (or an unusable tempo) means the caller keeps its own stride rule.
///
/// This is the "constant perceived rate" law: the eye judges a light show in
/// seconds, not in beats, so at 90 BPM one beat is close enough to a second
/// and at 150 BPM two are. Snapping to a whole number of beats is what keeps
/// the change on the tempo instead of drifting through it.
int targetStride({required double targetMs, required double beatMs}) {
  if (targetMs <= 0 || !beatMs.isFinite || beatMs <= 0) return 0;
  return (targetMs / beatMs).round().clamp(1, 4);
}

class ColorMetronome {
  /// cm_enabled. While false the module is inert and reports nothing.
  bool enabled = false;

  /// cm_slow_ms. Beat length at or above which the colour changes on every
  /// beat; below it, on every other one. 400 ms ≈ 150 BPM.
  double slowMs = 400;

  /// cm_stride_hold_ms. How long a different stride must stay wanted before it
  /// is adopted. This is what makes the colour immune to a grid that re-phases
  /// underneath it.
  double strideHoldMs = 5000;

  /// cm_break_stride. Stride during a breakdown — rarer, but still in rhythm.
  /// Never zero: the show must not stop.
  int breakStride = 4;

  /// cm_burst_ms. A genuine sustained acceleration (DJ ramp) lasting this long
  /// forces stride 1 regardless of how fast the music got.
  double burstMs = 4000;

  /// cm_min_conf. Below this tempo confidence the metronome is not the rate
  /// authority and the caller falls back to the evidence-first path.
  double minConf = 0.5;

  /// cm_drop_break. Allows one out-of-pattern swap on a drop / section change.
  bool dropBreak = true;

  /// cm_evidence_gate. A pattern beat only swaps the colour if it carries a
  /// real onset; otherwise the colour HOLDS and the pattern re-phases onto the
  /// first beat that does. false = off, fire on the pattern alone — the
  /// behaviour through 1.6.4.
  ///
  /// [weakOsfKnee] already reads the same evidence but only as a rolling share,
  /// so it answers "is this passage weak" and never "is THIS beat empty".
  /// Session cece6014 (2026-09-22, 524 windows) shows why that is not enough:
  /// the clarity EMA sat at 0.85 for the whole session — never near the 0.5 knee
  /// — while ~15 % of individual ticks carried no onset, and the swap rate was
  /// flat at 1.73–1.85 per window across every quartile of `bass_ratio`. The
  /// cadence was equally busy over a bass-led chorus and a vocal-led one.
  ///
  /// **Deliberately unbounded** (owner decision 2026-09-22): no beat count and
  /// no [maxHoldMs] yield. A bounded version was built first and measured on
  /// three traces — even a one-beat bound produced 3-beat gaps, which is the
  /// cadence he had just rejected. The rule is the one already in the project
  /// doc: no evidence ⇒ hold, a colour that stands still beats one that moves
  /// at the wrong moment. The colour watchdog outside this module remains the
  /// only floor, so the screen still cannot freeze.
  bool evidenceGate = false;

  /// cm_accent. Hand the RATE to [AccentProfile] whenever it has a verdict: the
  /// colour then changes on the beat that carries the main drum, every
  /// `accentCycle` beats, instead of on `round(targetMs / beatMs)`.
  ///
  /// Session `0d5a1cae` is what this answers: `sdb` = 2 against `sob` = 351, so
  /// 0.6 % of colours landed on a downbeat while `sphase` showed the phase was
  /// fine (70 % in buckets 5-7). The cadence knew when a beat was, never which
  /// beat mattered. Separate from `ap_enabled` on purpose: that one only starts
  /// MEASURING, so a session can report the verdict in telemetry before any
  /// colour moves because of it.
  ///
  /// No verdict (flat material, a pad, an intro) falls straight back to the
  /// target/tempo stride below — the module never blocks the colour.
  bool useAccent = false;

  /// cm_min_gap_frac. Shortest gap between two colour swaps, as a fraction of
  /// the anchor beat. 0 = off (legacy: every tick the chain reports is trusted
  /// to be a whole beat).
  ///
  /// The module counts ticks, not time, so it is only as even as the tick
  /// stream. `UnifiedBeatChain` deduplicates its `due` flag with a refractory
  /// of half a beat, which lets two ticks arrive 0.5 beat apart whenever the
  /// grid re-phases backwards — the colour then shows for a moment and is gone.
  /// Measured in session 66ebfcf9 (1.4.8): 53 of 318 locked windows carried
  /// MORE ticks than the window had beats, up to 1.65×, worst where the onset
  /// quality was poor (bad 10.9 vs good 5.0 per window at ~90 BPM). A tick
  /// inside the gap is treated as spurious and does not advance the bar phase.
  double minGapFrac = 0.0;

  /// cm_quiet_gain_knee. Auto-gain factor above which the room counts as quiet
  /// or distant and the cadence drops to every other beat. 0 = off.
  ///
  /// Loudness is invisible everywhere downstream of AutoGain: session a8440b2b
  /// (59 min, 1.4.9) held `avg_rms` at 0.240–0.297 across four fifths of its
  /// windows while the gain ranged 1.94–8.00, so `presence` reads full in a
  /// quiet room and the presence damper never engages. Bucketed by gain, the
  /// same session swapped 0.88 colours per beat at gain 2.20 and 1.26 at gain
  /// 4.15 — the cadence ran FASTER exactly where the evidence was weakest.
  ///
  /// The stride, not the gap, carries this: `minGapFrac` clamps below one beat
  /// by construction, so it cannot express "every other beat", and the stride
  /// already owns hysteresis ([strideHoldMs]) and the watchdog clamp.
  double quietGainKnee = 0.0;

  /// cm_weak_osf_knee. Share of recent grid beats that must carry a real onset
  /// for the cadence to run at full rate. Below it the stride floor rises to 2.
  /// 0 = off.
  ///
  /// The stride is picked from tempo alone, and tempo confidence survives a
  /// calm passage on the flywheel, so the metronome keeps swapping at full rate
  /// on material where nothing corroborates the beat. Session aa03a84c
  /// (2026-09-06, 1.4.9, 28 min, 165 locked windows) bucketed by the share of
  /// beats whose onset cleared the gate:
  ///
  ///     good ratio   n    cm/beat   total/beat
  ///     0.34        35     0.67       1.03
  ///     0.85        36     0.40       0.64
  ///
  /// i.e. the colour moved FASTEST where the beat was least audible. This is
  /// the direct measurement of that; [quietGainKnee] is a room-level proxy for
  /// the same failure.
  double weakOsfKnee = 0.0;

  /// cm_target_ms. Wanted wall-clock interval between colour swaps. When set,
  /// the stride is [targetStride] and nothing else: the tempo band, the quiet
  /// and weak-evidence floors and the acceleration burst all stop touching the
  /// rate. 0 = off, keep the four-rule stack.
  ///
  /// The four rules were each right on their own and together produced a rate
  /// nobody could predict — 2.37 visual events/s on 1.4.9, one every 0.42 s.
  /// A breakdown still uses [breakStride] and the watchdog clamp still applies:
  /// those are a musical event and a safety floor, not cadence opinions.
  double targetMs = 0.0;

  /// Share of recent ticks that carried a corroborating onset. Seeded on the
  /// first tick so a session never opens in the damped state.
  double _clarity = 1.0;
  int _clarityN = 0;

  /// Ticks of evidence required before [weakOsfKnee] may damp anything.
  static const int _clarityMinTicks = 8;

  /// ~8 ticks of memory. Short enough to follow a section change, long enough
  /// that two missed beats do not halve the cadence.
  static const double _clarityAlpha = 0.12;

  /// Smoothing of the anchor tempo, applied once per beat. 0.06 ≈ 16 beats.
  /// Used only to PICK the stride, never as a timebase.
  double anchorAlpha = 0.06;

  /// Minimum spacing between two downbeat re-alignments. `beat_clock.dart:756`
  /// rotates the bar labels on every bass-accent re-anchor, so an unlimited
  /// realign would chatter the phase instead of stabilising it.
  double realignMs = 4000;

  /// Longest silence the cadence may impose, i.e. 80 % of the colour
  /// watchdog's 7 s. Past it the watchdog would fire an off-grid swap and
  /// desynchronise the bar phase — the metronome yields to it instead.
  double maxHoldMs = 5600;

  /// A single-step tempo change larger than this is a detector jump, not an
  /// acceleration, and must not feed the burst clock.
  static const double _jumpFrac = 0.08;

  /// Tolerated dip inside a rising run before the burst clock restarts.
  static const double _riseTolFrac = 0.01;

  /// Total tempo gain required over [burstMs] for a run to count as a ramp.
  static const double _burstGainFrac = 0.03;

  double _anchorBpm = 0;
  int _stride = 1;
  int _candidate = 0;
  double _candidateSinceMs = -1;
  int _tickCount = 0;
  double _lastRealignMs = -1;
  double _prevBpm = 0;
  double _riseSinceMs = -1;
  double _riseBaseBpm = 0;
  double _riseTopBpm = 0;
  double _riseTopMs = -1;
  double _lastTickMs = -1;
  bool _active = false;

  /// True when the last tick found the metronome in charge of the colour rate.
  /// While false the caller must run its own cadence — the module is either
  /// disabled, unlocked or below [minConf].
  bool get active => _active;

  /// Beats between colour swaps as currently committed. Telemetry (`cm_str`).
  int get stride => _stride;

  /// Smoothed tempo the stride is chosen from. Telemetry / tests.
  double get anchorBpm => _anchorBpm;

  /// Running share of ticks with a corroborating onset. Telemetry / tests.
  double get clarity => _clarity;

  /// True once enough ticks have been seen AND the corroborated share sits
  /// below [weakOsfKnee]. The metronome damps itself on this; the evidence
  /// path (`uc`) reads the same flag so both cadences agree on what "the beat
  /// is not really audible" means.
  bool get weakEvidence =>
      weakOsfKnee > 0 && _clarityN >= _clarityMinTicks && _clarity < weakOsfKnee;

  void reset() {
    _anchorBpm = 0;
    _stride = 1;
    _candidate = 0;
    _candidateSinceMs = -1;
    _tickCount = 0;
    _lastRealignMs = -1;
    _prevBpm = 0;
    _riseSinceMs = -1;
    _riseBaseBpm = 0;
    _riseTopBpm = 0;
    _riseTopMs = -1;
    _lastTickMs = -1;
    _active = false;
    _clarity = 1.0;
    _clarityN = 0;
  }

  /// Restart the bar phase without losing the committed stride. Called when
  /// something outside the cadence has just changed the colour (the silence
  /// wake swap), so the pattern continues from there rather than double-firing.
  void notePhaseAnchor() {
    _tickCount = 0;
  }

  /// `cm_stride_two`. The cadence becomes a tempo THRESHOLD with hysteresis
  /// instead of a division of a fixed millisecond target, and the stride is
  /// clamped to {1, 2} — never 3, never 4.
  ///
  /// The owner's rule, in his words: *"first beat, no waiting; if too fast,
  /// every second; never third or fourth."* What `cm_target_ms` = 1100 does
  /// instead is `round(1100 / beatMs)` clamped 1–4, with nothing from the music
  /// in it — measured on session ea389196 (428 gaps, 144.3 BPM): 1 beat 8.4 %,
  /// 2 beats 19.4 %, **3 beats 29.9 %, 4 beats 33.6 %**. 72 % of gaps are three
  /// beats or longer, i.e. the configuration systematically does the thing he
  /// says is wrong.
  ///
  /// Clamping alone does not fix it: `round(1100 / beatMs) = 1` needs a beat
  /// longer than 733 ms, i.e. below 82 BPM, so a clamped target would be stride
  /// 2 for everything above 82 BPM — the *other* thing he does not want. The
  /// target has to go, and with it gone the two rules it silences come back:
  /// `dropBreak` and the downbeat realign are both gated on `target <= 0`.
  ///
  /// Both existing hysteresis levers then do the work the target was bypassing
  /// — the `slowMs * 1.08 / 0.92` dead band and [strideHoldMs]. That is a
  /// different mechanism from the 2026-09-12 failure, which was a **rounding
  /// boundary** landing inside the material under a drifting anchor; a
  /// threshold with a dead band and a commitment timer is not a repeat of it.
  bool strideTwoOnly = false;

  /// Feed exactly one grid beat. Returns true when THIS beat is a colour-swap
  /// beat.
  ///
  /// [dropEdge] must be latched by the caller across the frames between two
  /// ticks: a drop rarely lands on the tick frame itself, and swapping off the
  /// grid for it would look worse than swapping one beat late.
  bool onTick({
    required double nowMs,
    required double bpm,
    required bool locked,
    required double bpmConf,
    required bool isDownbeat,
    required bool breakdown,
    required bool dropEdge,
    double gainFactor = 1.0,
    bool onsetConfirmed = true,
    int accentCycle = 0,
    int accentPhase = -1,
  }) {
    if (!enabled) {
      _active = false;
      return false;
    }
    if (!locked || !bpm.isFinite || bpm <= 0 || bpmConf < minConf) {
      _active = false;
      return false;
    }
    _active = true;

    _anchorBpm =
        _anchorBpm <= 0 ? bpm : _anchorBpm + anchorAlpha * (bpm - _anchorBpm);
    final anchorBeatMs = 60000.0 / _anchorBpm;

    _updateBurst(nowMs: nowMs, bpm: bpm);
    final bursting = _riseSinceMs >= 0 &&
        (nowMs - _riseSinceMs) >= burstMs &&
        _riseTopBpm >= _riseBaseBpm * (1 + _burstGainFrac);

    // Hysteresis band around the fast/slow boundary: going back to every beat
    // needs a clearly slower tempo than dropping to every other one did.
    final tempoStride = _stride >= 2
        ? (anchorBeatMs >= slowMs * 1.08 ? 1 : 2)
        : (anchorBeatMs <= slowMs * 0.92 ? 2 : 1);
    final observed = onsetConfirmed ? 1.0 : 0.0;
    _clarity = _clarityN == 0
        ? observed
        : _clarity + _clarityAlpha * (observed - _clarity);
    if (_clarityN < _clarityMinTicks) _clarityN++;

    // A quiet room or a passage where the beat is not corroborated raises the
    // stride floor, but never over a burst or a breakdown: those are musical
    // events the cadence must follow.
    final quiet = quietGainKnee > 0 &&
        gainFactor.isFinite &&
        gainFactor >= quietGainKnee;
    // cm_stride_two removes the target entirely rather than clamping its
    // result: the target's boundary is a rounding edge in milliseconds, and
    // clamping it would pin the stride at 2 for every tempo above 82 BPM.
    final target = strideTwoOnly
        ? 0
        : targetStride(targetMs: targetMs, beatMs: anchorBeatMs);
    var desired = breakdown
        ? breakStride
        : (target > 0 ? target : (bursting ? 1 : tempoStride));
    if (strideTwoOnly && desired > 2) desired = 2;
    if (target <= 0 &&
        (quiet || weakEvidence) &&
        !breakdown &&
        !bursting &&
        desired < 2) {
      desired = 2;
    }
    desired = _clampToWatchdog(desired, anchorBeatMs);

    // Shrinking for the watchdog is a safety action and skips the commitment
    // timer; every other change has to earn its place.
    _stride = _clampToWatchdog(_stride, anchorBeatMs);
    // A burst is itself a [burstMs]-long observation; making it wait out the
    // commitment timer as well would put the colour a full 9 s behind the DJ.
    if (target > 0 && _tickCount == 0) {
      // Nothing has been counted yet, so there is no pattern to protect: adopt
      // the target at once instead of running the first strideHoldMs at every
      // beat. The target is a function of the tempo, not of evidence, so the
      // commitment timer below has nothing to weigh.
      _stride = desired;
      _candidate = 0;
      _candidateSinceMs = -1;
    } else if (target <= 0 && bursting && !breakdown && desired < _stride) {
      _stride = desired;
      _candidate = 0;
      _candidateSinceMs = -1;
    } else if (desired == _stride) {
      _candidate = 0;
      _candidateSinceMs = -1;
    } else if (desired != _candidate) {
      _candidate = desired;
      _candidateSinceMs = nowMs;
    } else if (nowMs - _candidateSinceMs >= strideHoldMs) {
      _stride = desired;
      _candidate = 0;
      _candidateSinceMs = -1;
    }

    // A tick that lands well inside the previous one's beat cannot be a whole
    // beat later — it is the grid re-phasing under us. Drop it entirely rather
    // than counting it, so the bar phase keeps measuring real beats. Gating on
    // the last accepted TICK, not the last swap, matters at stride >= 2: a
    // spurious tick on a withheld beat would otherwise still advance the
    // counter and move the whole pattern off the grid.
    if (minGapFrac > 0 &&
        _lastTickMs >= 0 &&
        nowMs - _lastTickMs < minGapFrac * anchorBeatMs) {
      return false;
    }
    _lastTickMs = nowMs;

    // ── Accent ownership ────────────────────────────────────────────────────
    // A verdict from AccentProfile answers the question the stride cannot:
    // WHICH of the beats is the one the ear is waiting for. Taken only while
    // the whole group still fits inside the watchdog's max hold — beyond that
    // the safety floor would cut the pattern mid-cycle and the colour would
    // land on an arbitrary beat anyway, which is the failure this replaces.
    if (useAccent &&
        accentCycle > 0 &&
        accentPhase >= 0 &&
        accentCycle * anchorBeatMs <= maxHoldMs) {
      _stride = strideTwoOnly && accentCycle > 2 ? 2 : accentCycle;
      _tickCount = 0;
      return accentPhase == 0;
    }

    // Both exceptions below insert a colour change between two pattern ticks,
    // which is exactly the uneven gap `cm_target_ms` exists to remove: with a
    // target the interval IS the effect, so a drop and a downbeat are events the
    // cadence rides through rather than reacts to.
    if (dropBreak && dropEdge && target <= 0) {
      _tickCount = 0;
      return true;
    }

    _tickCount++;
    if (_tickCount % _stride == 0) {
      // Undoing the count re-phases the pattern onto the first beat that does
      // carry evidence, instead of waiting out a whole silent cycle for the
      // sake of a grid the music has stopped agreeing with.
      if (evidenceGate && !onsetConfirmed) {
        _tickCount--;
        return false;
      }
      return true;
    }

    // Soft correction only: re-anchor the pattern onto a downbeat when the two
    // have drifted apart, at most once per [realignMs].
    if (target <= 0 &&
        isDownbeat &&
        (_lastRealignMs < 0 || nowMs - _lastRealignMs >= realignMs)) {
      _lastRealignMs = nowMs;
      _tickCount = 0;
      return true;
    }
    return false;
  }

  int _clampToWatchdog(int stride, double anchorBeatMs) {
    var s = stride;
    while (s > 1 && s * anchorBeatMs > maxHoldMs) {
      s--;
    }
    return s;
  }

  void _updateBurst({required double nowMs, required double bpm}) {
    final jumped =
        _prevBpm > 0 && (bpm - _prevBpm).abs() > _prevBpm * _jumpFrac;
    _prevBpm = bpm;
    if (jumped || _riseSinceMs < 0) {
      _restartRise(nowMs, bpm);
      return;
    }
    if (bpm > _riseTopBpm) {
      _riseTopBpm = bpm;
      _riseTopMs = nowMs;
      return;
    }
    // The run gave up — either it fell back, or it stopped climbing. A plateau
    // must end the run too, otherwise the tempo the DJ accelerated TO would
    // stay tagged as an acceleration for the rest of the track.
    if (bpm < _riseTopBpm * (1 - _riseTolFrac) ||
        nowMs - _riseTopMs > burstMs * 0.5) {
      _restartRise(nowMs, bpm);
    }
  }

  void _restartRise(double nowMs, double bpm) {
    _riseSinceMs = nowMs;
    _riseBaseBpm = bpm;
    _riseTopBpm = bpm;
    _riseTopMs = nowMs;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['cm_enabled'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final slow = (cfg['cm_slow_ms'] as num?)?.toDouble();
    if (slow != null) slowMs = slow.clamp(250.0, 900.0);
    final hold = (cfg['cm_stride_hold_ms'] as num?)?.toDouble();
    if (hold != null) strideHoldMs = hold.clamp(0.0, 30000.0);
    final brk = (cfg['cm_break_stride'] as num?)?.toDouble();
    if (brk != null) breakStride = brk.clamp(1.0, 8.0).round();
    final burst = (cfg['cm_burst_ms'] as num?)?.toDouble();
    if (burst != null) burstMs = burst.clamp(500.0, 20000.0);
    final conf = (cfg['cm_min_conf'] as num?)?.toDouble();
    if (conf != null) minConf = conf.clamp(0.0, 1.0);
    final drop = (cfg['cm_drop_break'] as num?)?.toDouble();
    if (drop != null) dropBreak = drop >= 0.5;
    final ev = (cfg['cm_evidence_gate'] as num?)?.toDouble();
    if (ev != null) evidenceGate = ev >= 0.5;
    final gap = (cfg['cm_min_gap_frac'] as num?)?.toDouble();
    if (gap != null) minGapFrac = gap <= 0 ? 0.0 : gap.clamp(0.50, 0.95);
    final knee = (cfg['cm_quiet_gain_knee'] as num?)?.toDouble();
    if (knee != null) quietGainKnee = knee <= 0 ? 0.0 : knee.clamp(2.5, 6.0);
    final osf = (cfg['cm_weak_osf_knee'] as num?)?.toDouble();
    if (osf != null) weakOsfKnee = osf <= 0 ? 0.0 : osf.clamp(0.10, 0.90);
    final acc = (cfg['cm_accent'] as num?)?.toDouble();
    if (acc != null) useAccent = acc >= 0.5;
    // Tempo-threshold cadence, {1,2} only. Dark launch OFF.
    final s2 = (cfg['cm_stride_two'] as num?)?.toDouble();
    if (s2 != null) strideTwoOnly = s2 >= 0.5;
    final tgt = (cfg['cm_target_ms'] as num?)?.toDouble();
    if (tgt != null) targetMs = tgt <= 0 ? 0.0 : tgt.clamp(400.0, 3000.0);
  }
}
