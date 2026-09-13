import 'musical_section.dart' show MusicalSection;

/// **INTERFACE ONLY — no implementation yet, on purpose.**
///
/// Every body below throws. The 28 acceptance tests in
/// `test/audio/grid_engine_test.dart` are written first and must be red before
/// a single line of logic lands here (spec v3.5 §14). What exists here is the
/// interface the spec defines, so the tests compile and fail individually
/// instead of taking the whole suite down with a compile error.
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
/// Every change to the grid creates a new epoch through `newEpoch()` and
/// nowhere else. An epoch is also the network message: small, absolute,
/// idempotent — accept only if `id` is greater than the current one.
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

  /// >= kAbsMinIntervalUs.
  final int intervalUs;

  /// Colour at [anchorUs]: 0 = A, 1 = B.
  final int parity;
  final int strideBeats;
  final double bpm;
  final GridMode mode;

  /// Which swap index is in force at [tUs].
  ///
  /// Uses floor division, not truncation: `~/` rounds toward zero in Dart, so
  /// at `tUs < anchorUs` it would give the wrong index and a doubled interval
  /// at the boundary (§15.1).
  int swapIndexAt(int tUs) => throw UnimplementedError();

  /// `false` = colour A, `true` = colour B. A pure function of time.
  bool isColorBAt(int tUs) => throw UnimplementedError();

  /// The first tick strictly after [tUs].
  int nextSwapUs(int tUs) => throw UnimplementedError();
}

/// One source of time for every effect.
class GridEngine {
  /// Absolute minimum between two swaps. In code, not in configuration, and no
  /// remote flag can switch it off (§2, invariant 2).
  static const int kAbsMinIntervalUs = 334000;

  /// A new epoch may not start sooner than this (§3.1).
  static const int kScheduleAheadUs = 150000;

  /// Which swap index is in force at [tUs]. Pure function of time.
  int swapIndexAt(int tUs) => throw UnimplementedError();

  /// Phase inside the current interval, 0..1. For the Pulse and Flow effects.
  double phaseAt(int tUs) => throw UnimplementedError();

  GridMode get mode => throw UnimplementedError();
  double get bpm => throw UnimplementedError();
  int get strideBeats => throw UnimplementedError();
  int get intervalUs => throw UnimplementedError();
  int get anchorUs => throw UnimplementedError();
  double get confidence => throw UnimplementedError();

  /// Computed by the grid, never supplied to it (§3.1.2): its phaseAgreement
  /// term is the error against the grid's own phase, which no outside module
  /// can know.
  double get clarity => throw UnimplementedError();

  /// The current epoch. Also what goes on the wire.
  GridEpoch get epoch => throw UnimplementedError();

  /// Measured audio-to-photon lead, used to schedule a tick early (§10.1).
  int get leadUs => throw UnimplementedError();

  /// Accessibility mode (§11.4): the device stays in the same epoch and swaps
  /// on every second tick, so it stays in step with the crowd at half rate
  /// rather than desynchronising.
  bool get reducedFlashing => throw UnimplementedError();
  set reducedFlashing(bool v) => throw UnimplementedError();

  /// The only input from audio. Does NOT return "swap now" — it updates the
  /// grid, and the grid is then read as a function of time.
  void ingest(GridInput input) => throw UnimplementedError();

  /// Adopt an epoch received from the host. Accepted only when
  /// `e.id > epoch.id` (§3.2).
  void applyEpoch(GridEpoch e) => throw UnimplementedError();

  void applyRemoteConfig(Map<String, dynamic> cfg) =>
      throw UnimplementedError();

  void reset() => throw UnimplementedError();
}
