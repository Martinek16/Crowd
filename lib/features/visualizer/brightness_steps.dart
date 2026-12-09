/// §18.1-a — screen brightness in STEPS, not continuously.
///
/// **The problem this replaces.** The continuous tracker recomputes a target
/// every 100 ms and *writes* it every 100 ms — up to 600 panel writes a minute.
/// Each write is `alpha * gap` with `alpha = 0.05`, so once the level has
/// converged every write moves the panel by nothing: measured on SM-G780G
/// (Android 14, 1.6.1+43) the panel value sat at 0.1729–0.1739 across 120 reads
/// over 14.7 s — 99.2 % of consecutive reads identical, max step 0.001, against
/// a panel whose own resolution is 1/255 = 0.0039. The system applies its own
/// ramp on top of the app's (§18.7), so two smoothings compound on a target
/// that never stops moving.
///
/// **The inversion.** The value STANDS until it has a reason to move:
///
/// ```
/// every 100 ms:
///   candidate = the level `level01` falls into, AFTER hysteresis
///   if candidate != current AND dwell has elapsed:  start a ramp
///   otherwise:                                      nothing
/// ```
///
/// "Nothing" means no write, no correction, no micro-move. That is not an
/// optimisation — it is the definition of the stepped mode, and the only way
/// the system ramp has nothing to chase.
///
/// **Levels.** `brt_levels` values spread over the usable range, the lowest at
/// `brt_level_low` of it: N = 4, low = 0.35 gives 0.35 / 0.567 / 0.783 / 1.0 of
/// the span between the caller's floor and ceiling.
///
/// **The write gate is separate from the stepping on purpose.** [admit] is the
/// single place a panel write is counted, and BOTH modes go through it, so
/// `brt_writes_min` has an A arm to compare against. Without that the A/B would
/// be "the new mode writes 70 times a minute" against no number at all.
///
/// Pure Dart: no Flutter, no `DateTime.now()`, all time injected.
library;

import 'dart:math' as math;

class BrightnessSteps {
  // ── Config, with compile-time defaults that are safe alone (§12.6) ────────

  /// Off by default: the continuous path stays live until an A/B says
  /// otherwise. The write gate below runs in BOTH modes regardless, because a
  /// baseline nobody measured is not a baseline.
  bool _stepped = false;

  /// How many discrete levels the range is cut into.
  int _levels = kDefaultLevels;

  /// Where the lowest level sits, as a fraction of the floor→ceiling span.
  double _levelLow = kDefaultLevelLow;

  /// Dead band around every edge, in `level01` units. Up and down do not share
  /// a boundary, so a level sitting exactly on an edge cannot oscillate.
  double _hysteresis = kDefaultHysteresis;

  /// Minimum time on a level before another move is allowed.
  int _dwellMs = kDefaultDwellMs;

  /// Duration of the move between two adjacent levels.
  int _rampMs = kDefaultRampMs;

  /// A write is skipped when the new value is within this of the last one
  /// actually written.
  double _writeEps = kDefaultWriteEps;

  /// `brt_max_step` (issue-92, dark): the most one write may move the panel,
  /// up or down. 0 = off. SPEC R3 allows 0.08 within 100 ms; on 1.0.0+151
  /// (iPhone 12, session 80fc6fa3) the brt_env drop boost wrote up to +0.35 in
  /// one update (225 steps > 0.08), because the boost runs with `dt * 3` and a
  /// stalled update clock lets `dt` reach 1000 ms. Capping the write catches
  /// every writer at the one place they all pass through.
  double _maxStep = 0.0;

  static const int kDefaultLevels = 4;
  static const double kDefaultLevelLow = 0.35;
  static const double kDefaultHysteresis = 0.08;
  static const int kDefaultDwellMs = 12000;
  static const int kDefaultRampMs = 3000;
  static const double kDefaultWriteEps = 0.005;

  /// Every remote key this module reads. Reported by `remote_cfg.miss`.
  static const List<String> configKeys = <String>[
    'brt_stepped',
    'brt_levels',
    'brt_level_low',
    'brt_hysteresis',
    'brt_dwell_ms',
    'brt_ramp_ms',
    'brt_write_eps',
    'brt_max_step',
  ];

  bool get stepped => _stepped;
  int get levels => _levels;
  double get levelLow => _levelLow;
  double get hysteresis => _hysteresis;
  int get dwellMs => _dwellMs;
  int get rampMs => _rampMs;
  double get writeEps => _writeEps;
  double get maxStep => _maxStep;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final st = (cfg['brt_stepped'] as num?)?.toDouble();
    if (st != null) _stepped = st >= 0.5;
    final lv = (cfg['brt_levels'] as num?)?.toInt();
    if (lv != null) _levels = lv.clamp(2, 8);
    final lo = (cfg['brt_level_low'] as num?)?.toDouble();
    if (lo != null) _levelLow = lo.clamp(0.05, 0.95);
    final hy = (cfg['brt_hysteresis'] as num?)?.toDouble();
    if (hy != null) _hysteresis = hy.clamp(0.0, 0.30);
    final dw = (cfg['brt_dwell_ms'] as num?)?.toInt();
    if (dw != null) _dwellMs = dw.clamp(0, 60000);
    final rp = (cfg['brt_ramp_ms'] as num?)?.toInt();
    if (rp != null) _rampMs = rp.clamp(0, 10000);
    final we = (cfg['brt_write_eps'] as num?)?.toDouble();
    if (we != null) _writeEps = we.clamp(0.0, 0.10);
    final ms = (cfg['brt_max_step'] as num?)?.toDouble();
    if (ms != null) _maxStep = ms <= 0 ? 0.0 : ms.clamp(0.01, 0.50);
  }

  // ── Stepping ─────────────────────────────────────────────────────────────

  int _index = -1;
  int _lastMoveMs = 0;
  double _rampFrom = 0.0;
  int _rampStartMs = 0;

  /// Index currently held, or -1 before the first call.
  int get index => _index;

  /// The value the panel should be at now, or null when [stepped] is off and
  /// the caller should use its own continuous target.
  ///
  /// [level01] is the smoothed energy, 0..1. [floor] and [ceiling] are the
  /// caller's already-capped bounds — this module never decides how bright the
  /// screen may get, only when it is allowed to change.
  double? target({
    required int nowMs,
    required double level01,
    required double floor,
    required double ceiling,
  }) {
    if (!_stepped) return null;
    final span = ceiling - floor;
    final wanted = _indexFor(level01);

    if (_index < 0) {
      // First call: land on the level, no ramp. There is nothing to ramp from
      // and a 3 s fade up from zero at session start reads as a fault.
      _index = wanted;
      _lastMoveMs = nowMs;
      final v = _valueAt(_index, floor, span);
      _rampFrom = v;
      _rampStartMs = nowMs;
      return v;
    }

    if (wanted != _index && nowMs - _lastMoveMs >= _dwellMs) {
      _rampFrom = _currentRampValue(nowMs, floor, span);
      _index = wanted;
      _rampStartMs = nowMs;
      _lastMoveMs = nowMs;
    }
    return _currentRampValue(nowMs, floor, span);
  }

  /// Level the energy falls into, with hysteresis applied against the level
  /// currently held. Edges are evenly spaced in `level01`: with N levels the
  /// edge into level i is i/N.
  ///
  /// Moving UP needs `level01 >= edge + h/2`, moving DOWN needs
  /// `level01 < edge - h/2`, so the two directions never share a boundary and
  /// a signal resting on an edge cannot flip.
  int _indexFor(double level01) {
    final l = level01.clamp(0.0, 1.0);
    final half = _hysteresis / 2.0;
    var i = 0;
    for (var k = 1; k < _levels; k++) {
      final edge = k / _levels;
      if (_index < 0) {
        if (l >= edge) i = k;
      } else if (k > _index) {
        if (l >= edge + half) i = k;
      } else {
        if (l >= edge - half) i = k;
      }
    }
    return i;
  }

  double _valueAt(int i, double floor, double span) {
    if (_levels <= 1) return floor + span;
    final frac = _levelLow +
        (1.0 - _levelLow) * (i / (_levels - 1));
    return floor + span * frac;
  }

  double _currentRampValue(int nowMs, double floor, double span) {
    // _rampTo is recomputed from the live floor/span so a battery-tier change
    // under our feet moves the held value with it instead of stranding it at a
    // number from the old cap.
    final to = _valueAt(_index, floor, span);
    if (_rampMs <= 0) return to;
    final dt = nowMs - _rampStartMs;
    if (dt >= _rampMs) return to;
    final t = (dt / _rampMs).clamp(0.0, 1.0);
    return _rampFrom + (to - _rampFrom) * t;
  }

  // ── The write gate, and the only place writes are counted ────────────────

  double? _lastWritten;
  int _writes = 0;
  int _limited = 0;

  /// [value] moved at most `brt_max_step` from the last written value. Off
  /// (0) or before the first write: [value] unchanged. Counted in [limited].
  double limit(double value) {
    final prev = _lastWritten;
    if (_maxStep <= 0 || prev == null) return value;
    // A cap at or under the write gate would never be admitted and the panel
    // would stand still: the step is at least twice `brt_write_eps`.
    final step = math.max(_maxStep, 2 * _writeEps);
    final v = value.clamp(prev - step, prev + step).toDouble();
    if (v != value) _limited++;
    return v;
  }

  /// Writes [limit] shortened since the last [drainLimited].
  int get limited => _limited;

  int drainLimited() {
    final n = _limited;
    _limited = 0;
    return n;
  }
  final List<int> _dHist = <int>[0, 0, 0, 0];

  /// True when [value] is far enough from the last written value to be worth a
  /// `setApplicationScreenBrightness` call. Records the write when it returns
  /// true — call it exactly once per intended write, and only write when it
  /// says so.
  ///
  /// The first value of a session always passes: there is no previous write to
  /// be near, and treating "no previous" as "no change" would hide the one
  /// write that sets the screen (§15.29).
  bool admit(double value) {
    final prev = _lastWritten;
    if (prev != null) _bucket((value - prev).abs());
    if (prev != null && (value - prev).abs() <= _writeEps) return false;
    _writes++;
    _lastWritten = value;
    return true;
  }

  /// Bucket edges are `eps`, `10 * eps`, `30 * eps` — at the default
  /// `brt_write_eps = 0.005` that is 0.005 / 0.05 / 0.15.
  ///
  /// The FIRST edge sits exactly on `brt_write_eps` so bucket 0 is precisely
  /// "offered and too small to write". Fixed edges would have hidden that
  /// class: with an edge at 0.01 a rejected 0.004 and an admitted 0.009 land in
  /// the same bucket and the one number that says whether the rule is working
  /// cannot be read off. Tying the edges to eps also keeps them ordered when
  /// eps is moved for an A/B.
  ///
  /// Every OFFERED value is bucketed, admitted or not. Counting only the
  /// admitted ones makes bucket 0 empty by construction — the histogram would
  /// then be unable to show the case the whole rule exists to prevent.
  void _bucket(double d) {
    final e = _writeEps > 0 ? _writeEps : 1e-9;
    if (d <= e) {
      _dHist[0]++;
    } else if (d < 10 * e) {
      _dHist[1]++;
    } else if (d < 30 * e) {
      _dHist[2]++;
    } else {
      _dHist[3]++;
    }
  }

  /// Panel writes since the last drain.
  int get writes => _writes;

  /// `|delta|` of every OFFERED value against the last one written, bucketed
  /// at `eps / 10·eps / 30·eps`. Bucket 0 is "too small to write" and is the
  /// one that answers whether the rule holds.
  ///
  /// The MEAN would be small even while the system makes 600 micro-moves a
  /// minute — the exact case §18.1-a forbids — so the distribution is the
  /// measurement and the mean is not (§15.29).
  List<int> get deltaHist => List<int>.unmodifiable(_dHist);

  /// Read and clear the window counters. Returns `(writes, histogram)`.
  (int, List<int>) drain() {
    final w = _writes;
    final h = List<int>.from(_dHist);
    _writes = 0;
    for (var i = 0; i < _dHist.length; i++) {
      _dHist[i] = 0;
    }
    return (w, h);
  }

  /// Clears the stepping state AND the write memory. Called when the effect
  /// resets; the panel is about to be driven from scratch.
  void reset() {
    _index = -1;
    _lastMoveMs = 0;
    _rampFrom = 0.0;
    _rampStartMs = 0;
    _lastWritten = null;
    _writes = 0;
    for (var i = 0; i < _dHist.length; i++) {
      _dHist[i] = 0;
    }
  }

  /// Upper bound on the writes one move of [travel] can cost.
  ///
  /// NOT `rampMs / tickMs`. [admit] compares against the last value actually
  /// WRITTEN, not against the previous tick, so a skipped tick's deviation
  /// accumulates and the next write happens as soon as the total movement
  /// passes `brt_write_eps`. The cost of a move is therefore set by how FAR it
  /// goes, not how long it takes: `travel / eps`, and the sampling rate and the
  /// ramp duration do not enter it at all.
  ///
  /// That is the property that makes the ramp safe to write as plain
  /// interpolation — §18.1-a worried that a smoothly sampled ramp would turn
  /// the stepped mode back into the continuous one, and it does not, because
  /// the gate is cumulative. Measured: a 0.1875 -> 0.35 move at eps 0.005 costs
  /// 31 writes however finely it is sampled.
  int writeBudget(double travel) =>
      _writeEps <= 0 ? 1 << 30 : math.max(1, (travel.abs() / _writeEps).ceil());
}
