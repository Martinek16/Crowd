import 'dart:math' show atan2, cos, sin;

import 'musical_section.dart' show MusicalSection;

/// **PARTIAL IMPLEMENTATION — the epoch model only.**
///
/// The 28 acceptance tests in `test/audio/grid_engine_test.dart` were written
/// first and were all red (spec v3.5 §14). What is implemented here is the epoch
/// model and nothing else: tests 2, 5, 23 and 25. Tempo slew, stride hysteresis,
/// phase correction, the state machine, rupture detection and the clock
/// lifecycle are still `UnimplementedError` and their tests are still red.
///
/// **Why the unimplemented members exist at all rather than the file being
/// absent.** Without the declarations the test file does not compile, and a
/// compile error takes the whole suite down instead of failing 28 tests
/// individually — which hides every other test in the project. Declaring the
/// interface is not implementing it; every body below either does the epoch
/// arithmetic or throws.
///
/// The one sentence the whole design follows (§3.1.1):
///
/// > GridEngine accepts decisions about the SIGNAL and produces decisions
/// > about TIME. There is no signal processing inside it.

/// Time signature, as far as the analyser could tell.
enum Meter { unknown, fourFour, threeFour, sixEight }

/// Grid states (§4). `gridCoastStale` is entered after 30 s of coasting and
/// only lowers the re-lock threshold — it never falls back to `hold` while
/// sound is present.
enum GridMode { hold, attack, gridLock, gridCoast, gridCoastStale }

/// Floor division. `~/` truncates toward zero in Dart, which gives the wrong
/// index for any time before the anchor and produces a doubled interval across
/// it (§15.1). Used everywhere an index is derived from a time.
int floorDiv(int a, int b) =>
    a >= 0 ? a ~/ b : -(((-a) + b - 1) ~/ b);

/// Everything the grid is allowed to know about the sound (§3.1.1).
///
/// Deliberately NOT `AnalyzedAudio`: that type drags `lib/features/`
/// dependencies into a module that has to be pure Dart, and a test would have
/// to build a whole object to express a case that uses three fields.
///
/// Defaults are load-bearing, not cosmetic. A test must be able to write
/// `GridInput(nowUs: t, bpm: 120, bpmConfidence: 0.8, beatDetected: true)` and
/// nothing else. A case that needs more than four fields to express itself is a
/// sign the interface is too complicated — say so rather than working around it.
class GridInput {
  const GridInput({
    required this.nowUs,
    this.bpm = 0,
    this.bpmConfidence = 0,
    this.snrNorm = 0,
    this.energy = 0,
    this.isSilent = false,
    this.beatDetected = false,
    this.attackDetected = false,
    this.beatInBar,
    this.meter = Meter.unknown,
    this.section = MusicalSection.steady,
    this.texturalNovelty = false,
    this.captureLatencyUs = 0,
  });

  final int nowUs;

  /// 0 means the tempo is unknown, not that it is zero.
  final double bpm;
  final double bpmConfidence;
  final double snrNorm;

  /// AGC-normalised. Used for rupture detection and silence, never for level.
  final double energy;
  final bool isSilent;

  /// A beat landed in this frame.
  final bool beatDetected;

  /// An attack per §4.3 — all four clauses already applied by the analyser,
  /// including the absolute floor. The grid does not re-derive this.
  final bool attackDetected;

  /// Null when the bar position is unknown.
  final int? beatInBar;
  final Meter meter;
  final MusicalSection section;

  /// A rupture sign, not a swap trigger (§6.3).
  final bool texturalNovelty;
  final int captureLatencyUs;
}

/// The grid as one immutable value (§3).
///
/// Every change to the grid creates a new epoch through `_newEpoch` and nowhere
/// else. An epoch is also the network message: small, absolute, idempotent —
/// accept only if `id` is greater than the current one.
class GridEpoch {
  const GridEpoch({
    required this.id,
    required this.anchorUs,
    required this.intervalUs,
    required this.parity,
    required this.strideBeats,
    required this.bpm,
    required this.mode,
  });

  /// Monotonically increasing. Higher always wins.
  final int id;

  /// Time of the FIRST tick of this epoch, in the shared clock.
  final int anchorUs;

  /// >= [GridEngine.kAbsMinIntervalUs].
  final int intervalUs;

  /// Colour at [anchorUs]: 0 = A, 1 = B.
  final int parity;
  final int strideBeats;
  final double bpm;
  final GridMode mode;

  /// Which swap index is in force at [tUs]. Pure function of time.
  int swapIndexAt(int tUs) => floorDiv(tUs - anchorUs, intervalUs);

  /// `false` = colour A, `true` = colour B. Pure function of time.
  ///
  /// Dart's `&` on a negative int works on two's complement, so `-1 & 1 == 1`
  /// and the parity stays correct on both sides of the anchor without a
  /// separate branch.
  bool isColorBAt(int tUs) => ((swapIndexAt(tUs) + parity) & 1) != 0;

  /// The first tick strictly after [tUs].
  int nextSwapUs(int tUs) =>
      anchorUs + (floorDiv(tUs - anchorUs, intervalUs) + 1) * intervalUs;
}

/// One source of time for every effect.
class GridEngine {
  /// Absolute minimum between two swaps. In code, not in configuration, and no
  /// remote flag can switch it off (§2, invariant 2).
  static const int kAbsMinIntervalUs = 334000;

  /// A new epoch may not start sooner than this (§3.1).
  static const int kScheduleAheadUs = 150000;

  /// Target interval; stride is chosen to clear it (§5.1). Remote-tunable
  /// within 400–1200 ms, which is why it is a field and not a constant.
  int _minIntervalUs = 600000;

  /// Stride set when the meter is unknown (§5.1).
  static const List<int> _strideSetDefault = <int>[1, 2];
  static const List<int> _strideSetFourFour = <int>[1, 2, 4];
  static const List<int> _strideSetThreeFour = <int>[1, 3];

  GridEpoch _epoch = const GridEpoch(
    id: 0,
    anchorUs: 0,
    intervalUs: 1000000,
    parity: 0,
    strideBeats: 1,
    bpm: 0,
    mode: GridMode.hold,
  );

  /// Time of the last tick this engine actually produced, for the absolute
  /// floor. Not the same as the last epoch's anchor: an epoch can be minted
  /// long after the tick that preceded it.
  int _lastSwapUs = -1 << 40;

  /// Which swap index is in force at [tUs]. Pure function of time.
  ///
  /// The index is numbered WITHIN an epoch, so minting a new epoch renumbers
  /// it: "the index changed" is not the same as "the colour changed". Anything
  /// asserting about what the viewer sees must use [isColorBAt] (§14).
  int swapIndexAt(int tUs) => _epoch.swapIndexAt(tUs);

  /// `false` = colour A, `true` = colour B. The viewer-facing read, and the one
  /// that survives an epoch change: parity is chosen so a new epoch never
  /// changes the colour before its first tick.
  bool isColorBAt(int tUs) => _epoch.isColorBAt(tUs);

  /// Phase inside the current interval, 0..1. For the Pulse and Flow effects.
  double phaseAt(int tUs) => throw UnimplementedError();

  GridMode get mode => throw UnimplementedError();
  double get bpm => _epoch.bpm;
  int get strideBeats => _epoch.strideBeats;
  int get intervalUs => _epoch.intervalUs;
  int get anchorUs => _epoch.anchorUs;
  double get confidence => throw UnimplementedError();

  /// Computed by the grid, never supplied to it (§3.1.2): its phaseAgreement
  /// term is the error against the grid's own phase, which no outside module
  /// can know.
  double get clarity => throw UnimplementedError();

  /// The current epoch. Also what goes on the wire.
  GridEpoch get epoch => _epoch;

  /// Measured audio-to-photon lead, used to schedule a tick early (§10.1).
  int get leadUs => throw UnimplementedError();

  /// Accessibility mode (§11.4): the device stays in the same epoch and swaps
  /// on every second tick, so it stays in step with the crowd at half rate
  /// rather than desynchronising.
  bool get reducedFlashing => throw UnimplementedError();
  set reducedFlashing(bool v) => throw UnimplementedError();

  /// The only input from audio. Does NOT return "swap now" — it updates the
  /// grid, and the grid is then read as a function of time.
  ///
  /// Currently implements only the part of §5 that the epoch model needs: pick
  /// a stride that clears the minimum interval, and when the resulting interval
  /// no longer matches the epoch, mint a new one. Tempo slew (§6.1), phase
  /// correction (§6.2), the state machine (§4) and rupture detection (§6.3) are
  /// not here yet and their tests are still red.
  void ingest(GridInput input) {
    _trackLastSwap(input.nowUs);
    if (input.bpm <= 0 || !input.bpm.isFinite) return;
    if (input.bpm < 40 || input.bpm > 220) return; // §5.3

    final beatUs = (60000000 / input.bpm).round();
    final stride = _strideFor(beatUs, input.meter);
    final wantIntervalUs = beatUs * stride;

    // The grid already runs at the wanted interval. The tolerance is what keeps
    // a 1 BPM wobble from minting an epoch per frame; the real slew rule (§6.1)
    // replaces it.
    if (_epoch.id != 0 &&
        (wantIntervalUs - _epoch.intervalUs).abs() <=
            _epoch.intervalUs * 0.02) {
      // A half/double-time reading is a STRIDE question, not a tempo question
      // (§6.1): 87 -> 174 BPM leaves the interval where it is and changes how
      // many beats it spans. The grid must not move, but it must stop claiming
      // the old tempo — so the metadata is refreshed in place, keeping the
      // anchor AND the parity, which is what "the grid does not move" means.
      if (stride != _epoch.strideBeats || (input.bpm - _epoch.bpm).abs() > 0.5) {
        _epoch = GridEpoch(
          id: _epoch.id + 1,
          anchorUs: _epoch.anchorUs,
          intervalUs: _epoch.intervalUs,
          parity: _epoch.parity,
          strideBeats: stride,
          bpm: input.bpm,
          mode: _epoch.mode,
        );
      }
      _trackPhase(input, beatUs);
      return;
    }

    _newEpoch(
      nowUs: input.nowUs,
      intervalUs: wantIntervalUs,
      strideBeats: stride,
      bpm: input.bpm,
    );
    _phaseErrors.clear();
  }

  // ── Phase (§6.2) ──────────────────────────────────────────────────────────

  /// Signed phase errors of the last beats against the grid, folded to
  /// (-0.5, 0.5]. Positive means the beat arrived AFTER the grid expected it.
  final List<double> _phaseErrors = <double>[];
  static const int _phaseWindow = 8;

  /// Hard re-anchors are rationed: at most one per 10 s (§6.2).
  int _lastReanchorUs = -1 << 40;

  /// A correction must never land inside this window before a tick, or the tick
  /// could jump backwards or fire twice (§6.2).
  static const int _correctionBlackoutUs = 100000;

  /// Since when the tempo estimate has been trustworthy. A hard re-anchor
  /// needs 2 s of it (§6.2) — without that gate a spinback, a stutter or the
  /// first beat after a gap moves the whole grid, which is exactly what §6.3
  /// says must NOT happen.
  int _confidentSinceUs = -1 << 40;
  static const double _phaseConfFloor = 0.6;

  void _trackPhase(GridInput input, int beatUs) {
    if (_epoch.id == 0) return;

    if (input.bpmConfidence >= _phaseConfFloor) {
      if (_confidentSinceUs < 0) _confidentSinceUs = input.nowUs;
    } else {
      _confidentSinceUs = -1 << 40;
      _phaseErrors.clear();
      return;
    }
    if (!input.beatDetected) return;

    // Measure against the BEAT grid, not the swap interval: at stride 2 the
    // swap happens every other beat, but every beat still carries phase.
    final sinceAnchor = input.nowUs - _epoch.anchorUs;
    var frac = (sinceAnchor % beatUs) / beatUs;
    if (frac > 0.5) frac -= 1.0; // fold to (-0.5, 0.5]

    _phaseErrors.add(frac);
    while (_phaseErrors.length > _phaseWindow) {
      _phaseErrors.removeAt(0);
    }
    // A full window, not a partial one: a brief disturbance must not be able
    // to move the grid before the evidence is in.
    if (_phaseErrors.length < _phaseWindow) return;

    final e = _circularMean(_phaseErrors);
    final absE = e.abs();
    if (absE < 0.04) return; // noise (§6.2)

    // Never touch the grid close to a tick.
    final nextTick = _epoch.nextSwapUs(input.nowUs);
    if (nextTick - input.nowUs < _correctionBlackoutUs) return;

    if (absE > 0.35) {
      // Hard re-anchor. Rationed, needs 2 s of trustworthy tempo behind it, and
      // costs exactly one uneven interval.
      if (input.nowUs - _confidentSinceUs < 2000000) return;
      if (input.nowUs - _lastReanchorUs < 10000000) return;
      _lastReanchorUs = input.nowUs;
      _phaseErrors.clear();
      // Anchor on the beat we just heard, one interval ahead so the colour on
      // screen does not change before its time.
      _newEpoch(
        nowUs: input.nowUs,
        intervalUs: _epoch.intervalUs,
        strideBeats: _epoch.strideBeats,
        bpm: _epoch.bpm,
        startUs: input.nowUs + _epoch.intervalUs,
      );
      return;
    }

    // Proportional nudge, capped at 4 % of the period per beat.
    final capUs = (_epoch.intervalUs * 0.04).round();
    var shiftUs = (e * beatUs).round();
    if (shiftUs > capUs) shiftUs = capUs;
    if (shiftUs < -capUs) shiftUs = -capUs;
    if (shiftUs == 0) return;

    // The floor applies to a nudge too. Moving the anchor backwards pulls the
    // next tick towards the swap that just happened, and 4 % of a 667 ms
    // interval is 27 ms — enough to breach 334 ms if the previous swap was
    // close. Clamp the shift rather than skip the correction.
    final tickAfterShift = nextTick + shiftUs;
    if (tickAfterShift - _lastSwapUs < kAbsMinIntervalUs) {
      shiftUs = _lastSwapUs + kAbsMinIntervalUs - nextTick;
      if (shiftUs >= 0) return;
    }

    _epoch = GridEpoch(
      id: _epoch.id + 1,
      anchorUs: _epoch.anchorUs + shiftUs,
      intervalUs: _epoch.intervalUs,
      parity: _epoch.parity,
      strideBeats: _epoch.strideBeats,
      bpm: _epoch.bpm,
      mode: _epoch.mode,
    );
    _phaseErrors.clear();
  }

  /// Mean of angles, so +0.49 and -0.49 average to +/-0.5 rather than to 0.
  static double _circularMean(List<double> xs) {
    var sx = 0.0;
    var sy = 0.0;
    for (final x in xs) {
      final a = x * 2 * 3.141592653589793;
      sx += cos(a);
      sy += sin(a);
    }
    return atan2(sy, sx) / (2 * 3.141592653589793);
  }

  /// Smallest stride from the allowed set whose interval clears
  /// [_minIntervalUs]; the largest in the set if none does (§5.1).
  int _strideFor(int beatUs, Meter meter) {
    final set = switch (meter) {
      Meter.fourFour => _strideSetFourFour,
      Meter.threeFour => _strideSetThreeFour,
      Meter.sixEight => _strideSetThreeFour,
      Meter.unknown => _strideSetDefault,
    };
    for (final n in set) {
      if (beatUs * n >= _minIntervalUs) return n;
    }
    return set.last;
  }

  /// **The only place `anchorUs` or `intervalUs` ever change** (§3.1).
  ///
  /// Three guarantees at once: the colour on screen does not change before its
  /// time, the next swap lands where it should, and the gap between them is
  /// safe. The parity is chosen so the epoch's first tick shows the OPPOSITE
  /// colour to whatever is showing now — an epoch whose anchor repeated the
  /// current colour would silently drop a swap.
  void _newEpoch({
    required int nowUs,
    required int intervalUs,
    required int strideBeats,
    required double bpm,
    int? startUs,
  }) {
    final safeInterval =
        intervalUs < kAbsMinIntervalUs ? kAbsMinIntervalUs : intervalUs;

    var start = startUs ?? (nowUs + kScheduleAheadUs);
    if (start < nowUs + kScheduleAheadUs) start = nowUs + kScheduleAheadUs;
    if (start - _lastSwapUs < kAbsMinIntervalUs) {
      start = _lastSwapUs + kAbsMinIntervalUs;
    }
    // The outgoing epoch has a tick already scheduled. A new epoch that starts
    // before it silently deletes that tick, which is the "takes effect only at
    // the next tick" rule in §14 test 4 — and the shape a dropped swap takes.
    if (_epoch.id != 0) {
      final pending = _epoch.nextSwapUs(nowUs);
      if (start < pending) start = pending;
    }

    final showingB = _epoch.id == 0 ? false : _epoch.isColorBAt(nowUs);
    // parity is the colour AT the anchor, and the anchor is a tick, so it must
    // be the opposite of what is showing.
    final parity = showingB ? 0 : 1;

    _epoch = GridEpoch(
      id: _epoch.id + 1,
      anchorUs: start,
      intervalUs: safeInterval,
      parity: parity,
      strideBeats: strideBeats,
      bpm: bpm,
      mode: _epoch.mode,
    );
  }

  /// Remembers when the shown colour last changed, so [_newEpoch] can keep the
  /// absolute floor across an epoch boundary — the one place where a naive
  /// implementation produces two swaps in quick succession.
  /// Colour, not index: the index is renumbered by every new epoch, so tracking
  /// it would record a swap the viewer never saw and then refuse a real one
  /// 334 ms later.
  bool _lastColorB = false;
  bool _seeded = false;

  void _trackLastSwap(int nowUs) {
    final b = _epoch.isColorBAt(nowUs);
    if (!_seeded) {
      _lastColorB = b;
      _seeded = true;
      return;
    }
    if (b != _lastColorB) {
      _lastSwapUs = nowUs;
      _lastColorB = b;
    }
  }

  /// Adopt an epoch received from the host. Accepted only when
  /// `e.id > epoch.id` (§3.2) — which is what makes out-of-order and duplicate
  /// packets a non-problem without any extra logic.
  void applyEpoch(GridEpoch e) {
    if (e.id <= _epoch.id) return;
    _epoch = e;
    _seeded = false;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final minMs = (cfg['grid_min_interval_ms'] as num?)?.toInt();
    if (minMs != null) _minIntervalUs = minMs.clamp(400, 1200) * 1000;
  }

  void reset() {
    _epoch = const GridEpoch(
      id: 0,
      anchorUs: 0,
      intervalUs: 1000000,
      parity: 0,
      strideBeats: 1,
      bpm: 0,
      mode: GridMode.hold,
    );
    _lastSwapUs = -1 << 40;
    _lastColorB = false;
    _seeded = false;
    _phaseErrors.clear();
    _lastReanchorUs = -1 << 40;
    _confidentSinceUs = -1 << 40;
  }
}
