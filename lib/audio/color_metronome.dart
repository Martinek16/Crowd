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
  }

  /// Restart the bar phase without losing the committed stride. Called when
  /// something outside the cadence has just changed the colour (the silence
  /// wake swap), so the pattern continues from there rather than double-firing.
  void notePhaseAnchor() {
    _tickCount = 0;
  }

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
    var desired = breakdown ? breakStride : (bursting ? 1 : tempoStride);
    desired = _clampToWatchdog(desired, anchorBeatMs);

    // Shrinking for the watchdog is a safety action and skips the commitment
    // timer; every other change has to earn its place.
    _stride = _clampToWatchdog(_stride, anchorBeatMs);
    // A burst is itself a [burstMs]-long observation; making it wait out the
    // commitment timer as well would put the colour a full 9 s behind the DJ.
    if (bursting && !breakdown && desired < _stride) {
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

    if (dropBreak && dropEdge) {
      _tickCount = 0;
      return true;
    }

    _tickCount++;
    if (_tickCount % _stride == 0) return true;

    // Soft correction only: re-anchor the pattern onto a downbeat when the two
    // have drifted apart, at most once per [realignMs].
    if (isDownbeat &&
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
    final gap = (cfg['cm_min_gap_frac'] as num?)?.toDouble();
    if (gap != null) minGapFrac = gap <= 0 ? 0.0 : gap.clamp(0.50, 0.95);
  }
}
