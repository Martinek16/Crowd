import 'dart:math' show atan2, cos, sin;

import 'beat_explanation.dart';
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
    this.beatStrength = 0,
    this.attackDetected = false,
    this.attackStrength = 0,
    this.beatInBar,
    this.meter = Meter.unknown,
    this.section = MusicalSection.steady,
    this.texturalNovelty = false,
    this.captureLatencyUs = 0,
    this.minScheduleAheadUs = 0,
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

  /// Onset strength at that beat, 0–1. Only meaningful when [beatDetected].
  ///
  /// Exists for one job: §6.2.1 alignment when the metre is unknown. At
  /// stride >= 2 the grid has more than one valid phase per interval, and being
  /// on the wrong one is an INTEGER error that the continuous phase term of
  /// §6.2 reads as exactly zero. Comparing the average strength of beats that
  /// land on ticks against beats between them is the only way to tell, short of
  /// knowing the bar.
  final double beatStrength;

  /// An attack per §4.3 — all four clauses already applied by the analyser,
  /// including the absolute floor. The grid does not re-derive this.
  final bool attackDetected;

  /// How strong that attack was, 0..1, on the same scale the detector used.
  ///
  /// A new dependency on the analyser, so it is named rather than assumed
  /// (§3.1.1). It exists for ONE reason: the phase of the explanatory measure
  /// (§6.5-d). The period is purely positional and needs no strength; the phase
  /// cannot be, because kicks and hi-hats are equally numerous and half a
  /// period apart, and an unweighted phase lands on the hats.
  final double attackStrength;

  /// Null when the bar position is unknown.
  final int? beatInBar;
  final Meter meter;
  final MusicalSection section;

  /// A rupture sign, not a swap trigger (§6.3).
  final bool texturalNovelty;
  final int captureLatencyUs;

  /// No epoch may begin sooner than this from now.
  ///
  /// Set by the network layer, which is the only part that knows who is
  /// listening: 0 for solo or a host with no clients, `max(20 ms, p95_rtt / 2)`
  /// for a host with clients, higher on a bad venue network.
  ///
  /// A constraint, not a fact. The grid takes decisions about time and does not
  /// derive them from topology (§3.1.1) — handing it a client count or an RTT
  /// would put a piece of network policy inside it, and would also need an
  /// agreed value for "nobody is listening", where `max(20 ms, 0)` imposes
  /// 20 ms of delay on a device that needs none.
  final int minScheduleAheadUs;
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
    this.carriedLastSwapUs = -1 << 40,
  });

  /// Monotonically increasing. Higher always wins.
  final int id;

  /// Time of the FIRST tick of this epoch, in the shared clock.
  final int anchorUs;

  /// Time between ticks, `>= [GridEngine.kAbsMinIntervalUs]` — or **null,
  /// meaning this epoch does not tick at all** (§15.34).
  ///
  /// "Does not tick" used to be a reserved number, `1 << 40` us, held in a
  /// plain `int`. Every reader of an interval is arithmetic, and arithmetic
  /// cannot tell a marker from a measurement: the snap in `_newEpoch` asked the
  /// outgoing epoch for its next tick, got `anchor + 2^40 us`, and anchored the
  /// new grid **12.7 days** into the future. Measured on the golden click: 0
  /// swaps out of an expected 55 after the engine reached gridLock.
  ///
  /// As `null` the marker is unrepresentable as a duration, so no calculation
  /// can consume it — including the ones not written yet.
  final int? intervalUs;

  /// Whether this epoch produces ticks at all.
  bool get ticks => intervalUs != null;

  /// Colour at [anchorUs]: 0 = A, 1 = B.
  final int parity;
  final int strideBeats;
  final double bpm;
  final GridMode mode;

  /// Which swap index is in force at [tUs]. Pure function of time.
  ///
  /// A non-ticking epoch has exactly one: index 0 from its anchor onward, -1
  /// before it. That is what a one-shot IS — one change of colour, then never
  /// again — and it keeps [isColorBAt] a total function.
  int swapIndexAt(int tUs) {
    final iv = intervalUs;
    if (iv == null) return tUs >= anchorUs ? 0 : -1;
    return floorDiv(tUs - anchorUs, iv);
  }

  /// `false` = colour A, `true` = colour B. Pure function of time.
  ///
  /// Dart's `&` on a negative int works on two's complement, so `-1 & 1 == 1`
  /// and the parity stays correct on both sides of the anchor without a
  /// separate branch.
  bool isColorBAt(int tUs) => ((swapIndexAt(tUs) + parity) & 1) != 0;

  /// The first tick strictly after [tUs], or **null when there is no next
  /// tick** — an epoch that does not tick has none, and every caller has to
  /// answer that case rather than receive a number that looks like a time.
  int? nextSwapUs(int tUs) {
    final iv = intervalUs;
    if (iv == null) return null;
    return anchorUs + (floorDiv(tUs - anchorUs, iv) + 1) * iv;
  }

  /// When the colour last changed, as of [tUs]. **Derived, never tracked.**
  ///
  /// A tracked copy is updated when someone samples it — every 10 ms in the
  /// audio loop — while the real swap happens at the exact time the epoch
  /// arithmetic says. The two disagree by up to one sampling period, which is
  /// enough to let a new epoch land inside the 334 ms floor. That failure is
  /// rare, non-deterministic and only shows up in the field. See §15.17.
  ///
  /// Before the anchor there is no tick of this epoch to point at, so the value
  /// carried over from the epoch this one replaced is the answer.
  int lastSwapUsAt(int tUs) {
    if (tUs < anchorUs) return carriedLastSwapUs;
    final iv = intervalUs;
    // A non-ticking epoch changed the colour once, at its anchor.
    if (iv == null) return anchorUs;
    return anchorUs + floorDiv(tUs - anchorUs, iv) * iv;
  }

  /// The last swap of the epoch this one replaced, so [lastSwapUsAt] has an
  /// answer for times before [anchorUs].
  final int carriedLastSwapUs;
}

/// One source of time for every effect.
class GridEngine {
  /// Absolute minimum between two swaps. In code, not in configuration, and no
  /// remote flag can switch it off (§2, invariant 2).
  static const int kAbsMinIntervalUs = 334000;

  /// A new epoch may not start sooner than this (§3.1).
  static const int kScheduleAheadUs = 150000;

  /// How far the grid may sit from the tempo it hears before it re-mints.
  ///
  /// **This band is a standing BIAS, not a delay.** Measured: a 120 -> 124 ramp
  /// followed by 20 s of held 124 left the grid at 978 218 us against a true
  /// 967 742 — +1.08 % — and it stayed there for the whole hold, because 1.08 %
  /// is inside a 2 % band and nothing then asks it to move. The phase corrector
  /// hides the error by nudging every fourth interval, so nothing looks wrong
  /// while the grid quietly runs at the wrong tempo.
  ///
  /// The band was 2 % because the only alternative was minting on every frame's
  /// wobble. The evidence rule (§3.1.0-b) is what made it affordable to narrow:
  /// two beats of the same answer gates a mint whatever the band. At 0.5 % the
  /// same hold measures +0.13 %, and the ramp still mints only three epochs.
  static const double kIntervalToleranceFrac = 0.005;

  /// Largest share of the interval one nudge may move the anchor (§6.2.0).
  ///
  /// Named rather than inlined because every assertion about interval evenness
  /// has to be stated against THIS number. "No interval off by more than 25 ms"
  /// forbids a legal correction at any interval above 625 ms, which is most of
  /// them — the bound has to be `max(25 ms, kPhaseCorrFrac * interval)` or it
  /// forbids the mechanism it is testing.
  static const double kPhaseCorrFrac = 0.04;

  /// At most one hard re-anchor per this long (§6.2).
  static const int kReanchorCooldownUs = 10000000;

  /// COAST becomes STALE after this long (§4.4).
  static const int kCoastStaleUs = 30000000;

  /// Target interval before a remote value arrives (§5.1).
  static const int kDefaultMinIntervalUs = 600000;


  /// Target interval; stride is chosen to clear it (§5.1). Remote-tunable
  /// within 400–1200 ms, which is why it is a field and not a constant.
  int _minIntervalUs = kDefaultMinIntervalUs;

  /// The configured target interval, so a test can see that a remote value
  /// reached the engine rather than only reaching the database.
  int get minIntervalUs => _minIntervalUs;

  /// Stride set when the meter is unknown (§5.1).
  static const List<int> _strideSetDefault = <int>[1, 2];
  static const List<int> _strideSetFourFour = <int>[1, 2, 4];
  static const List<int> _strideSetThreeFour = <int>[1, 3];

  /// The epoch before there is a grid. Its interval is effectively infinite on
  /// purpose: a placeholder that ticks would run a phantom 1 Hz metronome from
  /// power-on, and every time before the first real anchor would read a colour
  /// off it. Before there is music there is one colour, and it does not change.
  static const GridEpoch _noGrid = GridEpoch(
    id: 0,
    anchorUs: 0,
    intervalUs: null,
    parity: 0,
    strideBeats: 1,
    bpm: 0,
    mode: GridMode.hold,
  );

  GridEpoch _epoch = _noGrid;

  /// An epoch whose anchor is still in the future. It does NOT display yet.
  ///
  /// §8.2: "an epoch with anchorUs in the future takes effect AT anchorUs, not
  /// immediately". Installing it straight away looks harmless and is not: the
  /// new epoch's arithmetic extends backwards with the NEW interval, so the
  /// colour it reports for *now* generally differs from what is on screen. The
  /// screen then flips when the epoch is installed and flips back at the
  /// anchor — two swaps, zero apart, from a change that was supposed to be
  /// invisible. That is what the §14 property test caught.
  GridEpoch? _pending;

  /// Whichever epoch actually governs [tUs].
  GridEpoch _epochAt(int tUs) {
    final p = _pending;
    return (p != null && tUs >= p.anchorUs) ? p : _epoch;
  }

  /// Which swap index is in force at [tUs]. Pure function of time.
  ///
  /// The index is numbered WITHIN an epoch, so minting a new epoch renumbers
  /// it: "the index changed" is not the same as "the colour changed". Anything
  /// asserting about what the viewer sees must use [isColorBAt] (§14).
  int swapIndexAt(int tUs) => _epochAt(tUs).swapIndexAt(tUs);

  /// `false` = colour A, `true` = colour B. The viewer-facing read, and the one
  /// that survives an epoch change: parity is chosen so a new epoch never
  /// changes the colour before its first tick.
  ///
  /// **Valid from the current epoch's anchor onward.** The engine keeps no
  /// history, so a query about a time before that is answered by extending the
  /// current epoch backwards with the current interval — arithmetic that is
  /// well defined but was never on screen. The render loop only ever asks about
  /// now, and a test that asks about the past is asking a question the grid
  /// cannot answer.
  bool isColorBAt(int tUs) {
    final e = _epochAt(tUs);
    if (!reducedFlashing) return e.isColorBAt(tUs);
    // §11.4: stay in the SAME epoch and change on every second tick. The naive
    // version — double the interval — would take the device out of step with
    // the crowd, which is worse than flashing: one phone on its own rhythm is
    // more conspicuous than one phone at half rate.
    return ((floorDiv(e.swapIndexAt(tUs), 2) + e.parity) & 1) != 0;
  }

  /// Phase inside the current interval, 0..1. For the Pulse and Flow effects.
  double phaseAt(int tUs) => throw UnimplementedError();

  GridMode get mode => _mode;
  double get bpm => epoch.bpm;
  int get strideBeats => epoch.strideBeats;
  /// Null while the grid does not tick — before the first epoch, in ATTACK,
  /// and while a hold has frozen it.
  int? get intervalUs => epoch.intervalUs;
  int get anchorUs => epoch.anchorUs;
  double get confidence => _lastConfidence;

  /// Computed by the grid, never supplied to it (§3.1.2): its phaseAgreement
  /// term is the error against the grid's own phase, which no outside module
  /// can know.
  double get clarity => _clarity;

  /// The latest decision about the grid — the pending epoch if one is waiting,
  /// otherwise the one on screen. This is what goes on the wire: the receiver
  /// applies the same "not before anchorUs" rule.
  GridEpoch get epoch => _pending ?? _epoch;

  /// Measured audio-to-photon lead, used to schedule a tick early (§10.1).
  ///
  /// `captureLatency` is the only part the device reports; the rest of the
  /// chain — analysis, render, panel — is the fixed remainder. With no measured
  /// capture latency the whole thing falls back to the documented 60 ms.
  int get leadUs => _captureLatencyUs > 0
      ? _captureLatencyUs + _pipelineLeadUs
      : kDefaultLeadUs;

  /// Everything after capture: analysis, render, panel.
  static const int _pipelineLeadUs = 20000;

  /// §10.1 fallback where capture latency is unknown.
  static const int kDefaultLeadUs = 60000;

  int _captureLatencyUs = 0;

  /// A change this large means a different audio path (§7.2) — Bluetooth
  /// connected, USB plugged in — and the grid is now that many ms off.
  static const int _latencyChangeUs = 20000;

  /// A gap this large between frames is a suspend, not a slow frame (§7.1).
  static const int _clockJumpUs = 2000000;

  int _lastInputUs = -1 << 40;

  /// Accessibility mode (§11.4): the device stays in the same epoch and swaps
  /// on every second tick, so it stays in step with the crowd at half rate
  /// rather than desynchronising.
  bool reducedFlashing = false;

  /// The only input from audio. Does NOT return "swap now" — it updates the
  /// grid, and the grid is then read as a function of time.
  ///
  /// Currently implements only the part of §5 that the epoch model needs: pick
  /// a stride that clears the minimum interval, and when the resulting interval
  /// no longer matches the epoch, mint a new one. Tempo slew (§6.1), phase
  /// correction (§6.2), the state machine (§4) and rupture detection (§6.3) are
  /// not here yet and their tests are still red.
  /// Latest floor from [GridInput.minScheduleAheadUs].
  int _minScheduleAheadUs = 0;

  void ingest(GridInput input) {
    _minScheduleAheadUs = input.minScheduleAheadUs;
    // Promote a pending epoch the moment its anchor passes.
    final p = _pending;
    if (p != null && input.nowUs >= p.anchorUs) {
      _epoch = p;
      _pending = null;
    }
    _updateState(input);
    _handleClock(input);

    if (input.nowUs - _lastExplainUs >= kExplainEveryUs) {
      _lastExplainUs = input.nowUs;
      final r = _explain.best(input.nowUs);
      if (r != null) _lastExplanation = r;
    }

    // ATTACK is the one state where the colour follows events rather than a
    // grid: each attack is its own one-shot epoch, anchored at the attack with
    // no periodic tick after it. The absolute floor still applies through
    // _newEpoch, so attacks closer than 334 ms produce one swap, not two.
    //
    // No schedule-ahead here: §4.2 says the first attack swaps the colour
    // immediately, and a 150 ms delay on a free-time event is audible as lag.
    // The 150 ms rule exists so a NETWORK epoch reaches everyone before it
    // fires, which does not apply to a local one-shot.
    // §4.2: the first attack out of silence swaps the colour immediately, even
    // though the state stays HOLD. Worst case a cough changed the colour once,
    // which is unimportant; the alternative is a room that stays on one colour
    // through the first notes of a song.
    // In HOLD the privilege belongs to an ISOLATED attack — a cough in a quiet
    // room — not to any attack that happens while the density guard is holding
    // a noisy stream. See _isolatedAttack for why the window is two seconds.
    final isolatedAttack = _isolatedAttack(input.nowUs);
    // The start-up runs at the SAME comfortable rate as the grid that follows.
    //
    // ATTACK swaps on events and the grid swaps on ticks — two deliberately
    // different behaviours — but the viewer sees one show, and a handover from
    // 2.2 swaps a second to 1.0 is a visible settling down at the exact moment
    // nobody should notice anything. Measured on the golden click: attack
    // 2.21/s against grid 1.00/s, 2.21x, on all nine traces between 1.98x and
    // 2.21x.
    //
    // The band is not a new number. It is the interval the grid itself would
    // choose for this tempo, and where no tempo is known yet, the configured
    // target the stride chooser aims at (`grid_min_interval_ms`). One lever,
    // already there, expressed in the music's own units.
    final sinceSwapUs =
        input.nowUs - _epochAt(input.nowUs).lastSwapUsAt(input.nowUs);
    final attackSwaps = input.attackDetected &&
        sinceSwapUs >= _comfortIntervalUs(input) &&
        (_mode == GridMode.attack ||
            (_mode == GridMode.hold &&
                isolatedAttack &&
                !_densityHolds(input.nowUs)));
    if (attackSwaps) {
      _newEpoch(
        nowUs: input.nowUs,
        intervalUs: null,
        strideBeats: 1,
        bpm: 0,
        startUs: input.nowUs,
        movesPhase: true,
        immediate: true,
      );
      return;
    }

    // HOLD froze the grid on purpose (§4.2-a): no beat, nothing moves. A frozen
    // epoch does not tick, so the interval test below never matches it and the
    // periodic path would mint a ticking grid on the very next frame — undoing
    // the freeze one frame after it was decided.
    //
    // This was invisible until the marker became unrepresentable (§15.34): the
    // mint DID happen, and its anchor landed 12.7 days out, so nothing ticked
    // and the hold tests passed for the wrong reason. `_thaw` mints when the
    // drums come back; nothing else needs to.
    if (_mode == GridMode.hold) return;

    if (input.bpm <= 0 || !input.bpm.isFinite) return;
    if (input.bpm < 40 || input.bpm > 220) return; // §5.3

    // What the last two beats of estimates agree on, not what this frame says.
    //
    // A real tempo estimate is noisy: on Paint It Black the standard deviation
    // was 8.4 BPM, about 6 %. "Two beats of the SAME answer" then never
    // happens — two consecutive frames agreeing inside 1 % is a coin toss — and
    // a rule that waits for it collects nothing and mints nothing. Measured on
    // a synthetic stream with that noise and a 120 -> 140 cut: the grid stayed
    // at 121 BPM for the whole 30 s after the cut, 15.7 % off the music, with
    // the narrow band and consecutive-agreement evidence.
    //
    // The median of the window is the same idea made robust: it is a statement
    // about two beats of material rather than about two frames, it is immune to
    // the outliers a click produces (60.7 where the music is 120), and it mints
    // the interval the MUSIC has, not the one the last noisy frame claimed.
    final beatUs = _medianBeatUs(input.nowUs, (60000000 / input.bpm).round());
    final stride = _strideFor(beatUs, input.meter);
    final wantIntervalUs = beatUs * stride;
    // The tempo that goes into the epoch is the median's, for the same reason.
    final medianBpm = 60000000 / beatUs;

    // The grid already runs at the wanted interval. The tolerance is what keeps
    // a 1 BPM wobble from minting an epoch per frame; the real slew rule (§6.1)
    // replaces it.
    // Compare against the latest DECISION, not the epoch on screen. A pending
    // epoch already carries the wanted interval, and comparing against the
    // displayed one re-mints it on every frame — each time 150 ms further out,
    // so it never arrives and the grid never ticks at all.
    final latest = epoch;
    final latestInterval = latest.intervalUs;

    // Minting an epoch is an EVENT, not a cadence (owner decision, 14. 9. 2026).
    // The tempo estimate on a perfectly steady click reads 120.000 in 93 % of
    // frames and something else in the rest — 67 frames at 60.7 (an octave
    // slip), a handful at 103, 110.8, 117.3. Acting on the frame that says so
    // minted 42 periodic epochs and 164 metadata bumps a minute on material
    // whose tempo never changed, and every one of them is a chance for an
    // uneven interval.
    //
    // The evidence window is in BEATS, not milliseconds: what counts as "long
    // enough to believe" is a musical quantity, and two beats of it is the
    // smallest amount that cannot be a single outlier.
    final hasEvidence = _beatsSpanUs >= kMintEvidenceBeats * beatUs;

    if (latest.id != 0 &&
        latestInterval != null &&
        (wantIntervalUs - latestInterval).abs() <=
            latestInterval * kIntervalToleranceFrac) {
      // A half/double-time reading is a STRIDE question, not a tempo question
      // (§6.1): 87 -> 174 BPM leaves the interval where it is and changes how
      // many beats it spans. The grid must not move, but it must stop claiming
      // the old tempo — so the metadata is refreshed in place, keeping the
      // anchor AND the parity, which is what "the grid does not move" means.
      if (hasEvidence &&
          (stride != latest.strideBeats ||
              (medianBpm - latest.bpm).abs() > 0.5)) {
        _epoch = GridEpoch(
          id: epoch.id + 1,
          anchorUs: _epoch.anchorUs,
          intervalUs: _epoch.intervalUs,
          parity: _epoch.parity,
          strideBeats: stride,
          bpm: medianBpm,
          mode: _epoch.mode,
          carriedLastSwapUs: _epoch.carriedLastSwapUs,
        );
      }
      // Both measure against the grid's OWN beat lattice, never against the
      // beat period just reported. A halved tempo reading (§6.1) leaves the
      // grid where it is but doubles the reported beat period, and half of the
      // grid's beats then look like a half-beat phase error — a hard re-anchor
      // triggered by exactly the octave error §6.1 exists to ignore. The
      // lattice changes only when a new epoch is minted.
      _trackPhase(input, _gridBeatUs);
      _trackAlignment(input, _gridBeatUs);
      return;
    }

    // The first grid does not wait for evidence: there is nothing on screen to
    // protect, and two beats of black at the start of a song is the cold-start
    // complaint, not the cure for it.
    if (latest.id != 0 && !hasEvidence) {
      _trackPhase(input, _gridBeatUs);
      _trackAlignment(input, _gridBeatUs);
      return;
    }

    // A CUT does not snap. Landing the new epoch on a tick of the outgoing one
    // preserves the outgoing PHASE, which is what makes a 3 % slew invisible —
    // and what puts a 128 -> 174 cut half a beat out of the new song. Measured
    // on test 16: the mint asked for 21.435 s, the snap moved it to 21.569 (a
    // tick of the old 937.5 ms grid), the phase error against the new beat was
    // -0.362, and a hard re-anchor paid for it 2.4 s later with a 334 ms
    // interval on screen.
    //
    // Measured on the BEAT and folded to the octave first (§6.1): a stride
    // change doubles the interval at the same tempo and must snap, and a
    // reading of 60.7 where the music is 120 is a slipped octave, not a
    // different song.
    final isCut = !_epoch.ticks ||
        (_foldToOctave(beatUs, _gridBeatUs) - _gridBeatUs).abs() >
            _gridBeatUs * 0.10;

    _newEpoch(
      nowUs: input.nowUs,
      intervalUs: wantIntervalUs,
      strideBeats: stride,
      bpm: medianBpm,
      startUs: _beatAlignedStart(input.nowUs + kScheduleAheadUs, beatUs),
      movesPhase: isCut,
    );
    _gridBeatUs = beatUs;
    _phaseErrors.clear();
  }

  /// The interval the grid would run at right now, for pacing the start-up.
  ///
  /// **Zero when no tempo is known**, which means no pacing at all.
  ///
  /// The criterion is "the start-up must not run much faster than the grid that
  /// follows", and where no tempo exists there is no grid rate to be faster
  /// than — the band would be a number invented for material that has none.
  /// Rubato is the case: test 12 plays attacks at 700, 1400, 500 and 2100 ms
  /// apart, and pacing those against the configured 600 ms target dropped 7 of
  /// 26 swaps, breaking §4.2's one swap per attack on exactly the material
  /// ATTACK exists for. The density guard (3/s) is what caps the pathological
  /// end of free time; this is not that guard.
  int _comfortIntervalUs(GridInput input) {
    final bpm = input.bpm;
    if (bpm < 40 || bpm > 220 || !bpm.isFinite) return 0;
    final beatUs = (60000000 / bpm).round();
    return beatUs * _strideFor(beatUs, input.meter);
  }

  /// [beatUs] moved by whole octaves onto the one nearest [refUs].
  ///
  /// Bounded at two steps each way: that covers every octave error the detector
  /// produces, and an unbounded loop on a pathological value is a hang.
  static int _foldToOctave(int beatUs, int refUs) {
    if (beatUs <= 0 || refUs <= 0) return beatUs;
    var b = beatUs;
    for (var i = 0; i < 2 && b < refUs * 0.75; i++) {
      b *= 2;
    }
    for (var i = 0; i < 2 && b > refUs * 1.5; i++) {
      b ~/= 2;
    }
    return b;
  }

  /// How long the same wanted interval has to hold before it may mint an epoch,
  /// measured in BEATS of that same tempo (§3.1, owner decision 14. 9. 2026).
  static const int kMintEvidenceBeats = 2;

  /// The median beat period over the evidence window, and the window's span.
  ///
  /// A ring of (time, beat period), pruned to `kMintEvidenceBeats` beats of
  /// history. [_beatsSpanUs] says how much history is actually in it, so a
  /// half-filled window cannot mint.
  final List<(int, int)> _beats = <(int, int)>[];
  int _beatsSpanUs = 0;

  int _medianBeatUs(int nowUs, int beatUs) {
    _beats.add((nowUs, beatUs));
    // Two beats of the tempo just reported. The window is a musical length, so
    // it is measured in the same units as the thing inside it.
    final windowUs = kMintEvidenceBeats * beatUs;
    // Keep exactly one sample OLDER than the window, the standard sliding-window
    // idiom. Dropping every old sample leaves a span that is always just under
    // the window, so `span >= window` is true only on an exact tie — which is
    // to say never, and the grid then mints nothing at all. Measured: with that
    // off-by-one every claim about following a tempo failed, the click included.
    while (_beats.length > 1 && nowUs - _beats[1].$1 >= windowUs) {
      _beats.removeAt(0);
    }
    _beatsSpanUs = nowUs - _beats.first.$1;
    final xs = <int>[for (final b in _beats) b.$2]..sort();
    return xs[xs.length ~/ 2];
  }

  /// The beat period the current grid was built on — its own lattice, not the
  /// tempo last reported. Set only where an epoch is minted.
  int _gridBeatUs = 600000;

  /// The first beat at or after [notBeforeUs], projected from the last one
  /// heard. Null while no beat has been heard at all.
  ///
  /// §3.1's 150 ms is a FLOOR on when an epoch may start, not a prescription of
  /// where its anchor goes. Anchoring at `now + 150 ms` puts the grid a sixth of
  /// a beat behind the music on a stream that was perfectly steady from the
  /// first frame, and §6.2 then spends four corrections crawling back — each one
  /// a 40 ms shortened interval, visible, on a grid that had no reason to be
  /// wrong. The anchor belongs on a beat.
  int? _beatAlignedStart(int notBeforeUs, int beatUs) {
    if (_lastBeatUs < 0) return null;
    final k = floorDiv(notBeforeUs - _lastBeatUs + beatUs - 1, beatUs);
    return _lastBeatUs + k * beatUs;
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
    // An epoch that does not tick has no phase to correct, and nothing here
    // would mean anything measured against it.
    final epochInterval = _epoch.intervalUs;
    if (epochInterval == null) return;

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
    if (nextTick == null) return;
    if (nextTick - input.nowUs < _correctionBlackoutUs) return;

    if (absE > 0.35) {
      // Hard re-anchor. Rationed, needs 2 s of trustworthy tempo behind it, and
      // costs exactly one uneven interval.
      if (input.nowUs - _confidentSinceUs < 2000000) return;
      if (input.nowUs - _lastReanchorUs < kReanchorCooldownUs) return;
      _lastReanchorUs = input.nowUs;
      _phaseErrors.clear();
      // Anchor on the beat we just heard, one interval ahead so the colour on
      // screen does not change before its time.
      //
      // **No snapping.** A hard re-anchor is a TRANSITION (§6.2.0) whose entire
      // purpose is to move the phase, and snapping the start to a tick of the
      // outgoing epoch puts the new anchor on exactly the phase we are trying
      // to leave — the correction cancels itself, every time, at any tolerance.
      // The absolute floor in the max still applies, so this costs one uneven
      // interval and nothing worse.
      _newEpoch(
        nowUs: input.nowUs,
        intervalUs: epochInterval,
        strideBeats: _epoch.strideBeats,
        bpm: _epoch.bpm,
        startUs: input.nowUs + epochInterval,
        movesPhase: true,
      );
      return;
    }

    // Proportional NUDGE (§6.2.0), not a transition: the interval and the
    // parity are untouched and the anchor moves by less than one interval, so
    // the order of ticks cannot change and a double swap is impossible. That is
    // why it does not snap to an old tick — snapping would cancel it.
    //
    // Capped at [kPhaseCorrFrac] of the period per beat.
    final capUs = (epochInterval * kPhaseCorrFrac).round();
    var shiftUs = (e * beatUs).round();
    if (shiftUs > capUs) shiftUs = capUs;
    if (shiftUs < -capUs) shiftUs = -capUs;
    if (shiftUs == 0) return;

    // The floor applies to a nudge too. Moving the anchor backwards pulls the
    // next tick towards the swap that just happened, and 4 % of a 667 ms
    // interval is 27 ms — enough to breach 334 ms if the previous swap was
    // close. Clamp the shift rather than skip the correction.
    final lastSwapUs = _epoch.lastSwapUsAt(input.nowUs);

    // A forward shift may not reach back over a tick that has ALREADY FIRED.
    //
    // §6.2's blackout protects the tick ahead; nothing protected the one just
    // behind. Moving the anchor forward by more than the time since the last
    // tick puts that tick back in the future, so the colour un-swaps and swaps
    // again — measured on the golden click as two changes 693 us apart and a
    // third 25 ms later, with the 334 ms invariant broken twice.
    //
    // The bound is the exact one, not a round number: the tick must stay in the
    // past, so the shift must stay under the time since it.
    // **Strictly less, and NOT `<=`.** The difference is not a rounding
    // preference, and the next reader is asked not to tidy it away.
    //
    // A shift that lands the tick exactly on `now` leaves it in the PAST for
    // the arithmetic that reads it: `swapIndexAt` uses floorDiv, so the index
    // increments AT the anchor and a tick at `now` has already counted. Only a
    // shift that puts it strictly after `now` un-fires it.
    //
    // `<=` forbids a correction the spec requires, and test 10 is exactly that
    // case: the deciding beat sits 37 851 us after the tick and the correction
    // is 37 851 us — the exact tie. With `<=` that test goes red with "the
    // correction never happens at all".
    if (shiftUs > 0 && input.nowUs - lastSwapUs < shiftUs) return;

    // The floor holds across a HANDOVER too. A pending epoch's anchor was
    // placed a safe distance from the outgoing epoch's last tick — and then a
    // nudge moves that tick. Measured on a drifting stream: a mint placed its
    // anchor at 25.257 s with the last old tick at 24.923 (334 ms, exactly the
    // floor), a +40 ms nudge four seconds later moved that tick to 24.963, and
    // the viewer saw two colours 294 ms apart. The nudge is dropped rather than
    // clamped: the window refills and corrects again in two beats, and a
    // correction that has to be shaved to fit is not the correction that was
    // measured.
    final pending = _pending;
    if (pending != null) {
      final tickBeforeHandover =
          _epoch.lastSwapUsAt(pending.anchorUs - 1) + shiftUs;
      if (pending.anchorUs - tickBeforeHandover < kAbsMinIntervalUs) return;
    }

    final tickAfterShift = nextTick + shiftUs;
    if (tickAfterShift - lastSwapUs < kAbsMinIntervalUs) {
      shiftUs = lastSwapUs + kAbsMinIntervalUs - nextTick;
      if (shiftUs >= 0) return;
    }

    _epoch = GridEpoch(
      id: epoch.id + 1,
      anchorUs: _epoch.anchorUs + shiftUs,
      intervalUs: _epoch.intervalUs,
      parity: _epoch.parity,
      strideBeats: _epoch.strideBeats,
      bpm: _epoch.bpm,
      mode: _epoch.mode,
      carriedLastSwapUs: lastSwapUs,
    );
    _phaseErrors.clear();
  }

  // ── Alignment (§6.2.1) ────────────────────────────────────────────────────

  /// Rolling average onset strength of beats that land ON a tick, and of beats
  /// that land between ticks. At stride 1 the two are the same set and the
  /// comparison is meaningless — which is correct, because at stride 1 there is
  /// no ambiguity to resolve.
  double _onTickStrength = 0;
  int _onTickN = 0;
  double _offTickStrength = 0;
  int _offTickN = 0;

  /// Since when the grid has looked misaligned. Needs 2 s, like a re-anchor.
  int _misalignedSinceUs = -1 << 40;
  int _lastAlignFixUs = -1 << 40;

  /// How far the grid is off, in whole beats. 0 means aligned.
  ///
  /// Two sources, in order of trust (§6.2.1):
  ///   1. [GridInput.beatInBar] with a known metre — deterministic.
  ///   2. [GridInput.beatStrength] — compare beats on ticks against beats
  ///      between them over >= 8 intervals. If the ones between are
  ///      consistently stronger, the grid is off.
  ///   3. Nothing. At stride 1 there is no ambiguity, and with too little
  ///      evidence we do not guess (§16.12).
  /// Which beat of the grid a beat EVENT is, counted from the anchor.
  ///
  /// Rounded, not floored, and the difference is not cosmetic. `floorDiv`
  /// answers "which interval contains this instant", which is the right
  /// question for a colour and the wrong one for an event: a beat that lands
  /// 27.00 beats after the anchor and the same beat after a 40 ms nudge, at
  /// 26.94, are the same beat, but floor calls them 27 and 26. At stride 2 that
  /// flips `posInStride` and the alignment check reports a full beat of error
  /// from a grid that did not move — §6.2 nudges the anchor by up to 4 % per
  /// correction, so it crosses that boundary every few seconds.
  int _beatIndexOf(int nowUs, int beatUs) =>
      floorDiv(nowUs - _epoch.anchorUs + beatUs ~/ 2, beatUs);

  int _alignErrorBeats(GridInput input, int beatUs) {
    final stride = _epoch.strideBeats;
    if (stride < 2) return 0;

    final beatIndex = _beatIndexOf(input.nowUs, beatUs);
    final posInStride = beatIndex % stride;

    // Source 1: the bar tells us directly.
    final bib = input.beatInBar;
    if (bib != null && input.meter != Meter.unknown) {
      // The tick should land on the downbeat, so the offset is how far the
      // current tick position sits from beat 0 of the bar.
      final want = bib % stride;
      return (want - posInStride) % stride;
    }

    // Source 2: strength. Only judged on a full window.
    if (_onTickN < 8 || _offTickN < 8) return 0;
    final on = _onTickStrength / _onTickN;
    final off = _offTickStrength / _offTickN;
    // A clear margin, not a coin flip: 15 % of the stronger of the two.
    if (off > on * 1.15) return 1;
    return 0;
  }

  void _trackAlignment(GridInput input, int beatUs) {
    if (!input.beatDetected || _epoch.id == 0) return;
    final stride = _epoch.strideBeats;
    if (stride < 2) return;

    final beatIndex = _beatIndexOf(input.nowUs, beatUs);
    if (beatIndex % stride == 0) {
      _onTickStrength += input.beatStrength;
      _onTickN++;
    } else {
      _offTickStrength += input.beatStrength;
      _offTickN++;
    }
    // Keep the window rolling rather than growing without bound.
    if (_onTickN > 32) {
      _onTickStrength *= 0.5;
      _onTickN ~/= 2;
    }
    if (_offTickN > 32) {
      _offTickStrength *= 0.5;
      _offTickN ~/= 2;
    }

    final err = _alignErrorBeats(input, beatUs);
    if (err == 0) {
      _misalignedSinceUs = -1 << 40;
      return;
    }
    if (_misalignedSinceUs < 0) _misalignedSinceUs = input.nowUs;
    if (input.nowUs - _misalignedSinceUs < 2000000) return;
    if (input.bpmConfidence < _phaseConfFloor) return;
    if (input.nowUs - _lastAlignFixUs < kReanchorCooldownUs) return;

    final epochInterval = _epoch.intervalUs;
    final nextTick = _epoch.nextSwapUs(input.nowUs);
    if (epochInterval == null || nextTick == null) return;

    _lastAlignFixUs = input.nowUs;
    _misalignedSinceUs = -1 << 40;
    _onTickN = 0;
    _offTickN = 0;
    _onTickStrength = 0;
    _offTickStrength = 0;

    // Shift the grid by whole beats. The phase is already right, so this must
    // not touch it: one SHORTENED interval, never a re-phase. At stride 2 and
    // 120 BPM that is 1000 -> 500 ms, comfortably over the 334 ms floor.
    _newEpoch(
      nowUs: input.nowUs,
      intervalUs: epochInterval,
      strideBeats: stride,
      bpm: _epoch.bpm,
      startUs: nextTick - err * beatUs,
      movesPhase: true,
    );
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
    /// Null mints a ONE-SHOT: an epoch that changes the colour at its anchor
    /// and never ticks again (§15.34).
    required int? intervalUs,
    required int strideBeats,
    required double bpm,
    int? startUs,
    bool movesPhase = false,
    bool immediate = false,
  }) {
    // §3.1.0-b says minting is an EVENT, and the field says it happens 18 times
    // a minute (p50 over the 1.6.2 sessions, max 72). That number alone cannot
    // say whether the grid is DISTURBED by it: a mint that only refines the
    // interval leaves the phase where it was, and a mint that moves the phase
    // is a visible step. Counting them together makes a harmless correction and
    // a jump look identical — which is the §13.4 family, an event without its
    // own size.
    _mints++;
    if (movesPhase) _phaseMints++;
    // A pending epoch has never displayed, so replacing it costs nothing and
    // keeps every constraint below measured against what is actually on screen.
    _pending = null;
    final safeInterval = intervalUs == null
        ? null
        : (intervalUs < kAbsMinIntervalUs ? kAbsMinIntervalUs : intervalUs);

    // Every constraint at once, as a max. Applying them as a sequence of `if`s
    // lets a later one undo an earlier one depending on which happens to bind;
    // a max cannot.
    //
    //   desired        what the caller asked for
    //   scheduleAhead  no epoch starts sooner than 150 ms out (§3.1)
    //   floor          334 ms after the last swap, derived not tracked (§15.17)
    //
    // §3.1 also lists `tPendingTick` — "the outgoing epoch has a tick booked,
    // starting before it deletes that tick". It is not here, because the snap
    // below already does it: `nextSwapUs(start - 1)` returns the first old tick
    // at or after `start`, and `start` is always past `now`, so the result is
    // never earlier than the next booked tick. The two were a single effect
    // reachable by two routes (§15.24), and removing either one alone left the
    // other doing the job — which is why no test could tell them apart. One
    // rule, one place.
    final tLastSwap =
        _epoch.id == 0 ? (-1 << 40) : _epoch.lastSwapUsAt(nowUs);

    // Periodic epochs take the larger of the spec floor and the network's;
    // one-shots (ATTACK) take only the network's, because the 150 ms exists so
    // a NETWORK epoch reaches everyone before it fires and a local one-shot has
    // nobody to wait for (§4.2).
    var start = startUs ?? (nowUs + kScheduleAheadUs);
    for (final bound in <int>[
      if (!immediate) nowUs + kScheduleAheadUs,
      nowUs + _minScheduleAheadUs,
      tLastSwap + kAbsMinIntervalUs,
    ]) {
      if (bound > start) start = bound;
    }

    // Snap the start UP to a tick of the outgoing epoch.
    //
    // The max above is not sufficient on its own: the old epoch keeps ticking
    // between `now` and `start`, so a start that lands, say, 40 ms after an old
    // tick produces two visible swaps 40 ms apart — the old tick, then the new
    // anchor. Measuring the floor from `now` cannot see that, because the tick
    // that breaches it has not happened yet.
    //
    // Landing exactly ON an old tick makes the handover free: every old tick up
    // to that point fires normally, the new epoch takes over at one of them,
    // and no interval is shortened.
    //
    // The discriminator is INTENT, not the name of the caller (§6.2.0): a
    // transition that PRESERVES phase — an interval change, a stride change, a
    // handover from the host — snaps; anything whose purpose is to MOVE the
    // phase must not, because the tick it would snap to is on exactly the phase
    // being left behind.
    if (_epoch.id != 0 && !movesPhase) {
      // Null when the outgoing epoch does not tick — a one-shot from ATTACK,
      // or a frozen grid. There is then nothing to land on and nothing to
      // preserve, so the start stays where the constraints put it. This is the
      // line that used to anchor the grid 12.7 days out (§15.34).
      final tick = _epoch.nextSwapUs(start - 1);
      if (tick != null) start = tick;
    }

    // The floor must be measured from the last tick the OUTGOING epoch actually
    // fires before the handover, not from the last one before `now`. The old
    // epoch keeps ticking right up to `start`, and one of those ticks can land
    // inside the floor even though the pre-`now` one did not. Snapping hides
    // this by landing exactly on a tick — a phase-moving transition, which must
    // not snap, gets no such protection and needs the check spelled out.
    //
    // Bounded loop, not `while`: pushing `start` forward can bring one further
    // old tick in front of it, but only one, because old ticks are at least one
    // floor apart to begin with.
    // Out of a one-shot there is no tick to land on, so the handover has no
    // protection except this gap — and the absolute floor is the wrong size for
    // it. Measured on the golden click at eight sub-frame offsets: the first
    // grid tick landed 334 ms after the last ATTACK swap, a visible stumble at
    // exactly the moment the viewer must notice nothing. The new epoch's own
    // interval is the right gap, because that is the rate the show is about to
    // run at.
    final minGapUs = (!_epoch.ticks && safeInterval != null)
        ? safeInterval
        : kAbsMinIntervalUs;

    if (_epoch.id != 0) {
      for (var guard = 0; guard < 4; guard++) {
        final prevTick = _epoch.lastSwapUsAt(start - 1);
        if (start - prevTick >= minGapUs) break;
        // Forward by a whole interval of the epoch being minted, not to
        // `prevTick + floor`. The clamp clears the floor and puts the anchor
        // wherever the floor happens to land — OFF the lattice this epoch was
        // built on. Measured on test 3 (90 -> 130): the clamp moved the anchor
        // 292 ms off its own beat, the phase error against the new beat read
        // 0.37, and a hard re-anchor fired 3 s later and paid a second short
        // interval. Stepping keeps the anchor on the lattice, so the handover
        // costs a LONGER interval instead of a short one and nothing is left
        // for the phase corrector to undo.
        //
        // A one-shot has no lattice to stay on, and an attack that waits a
        // whole beat is not an attack: it takes the floor.
        if (safeInterval == null) {
          start = prevTick + kAbsMinIntervalUs;
          break;
        }
        start += safeInterval;
      }

      // Whatever the steps did, invariant 2 is the law (§2): two swaps closer
      // than 334 ms are forbidden, so the last word is a clamp. This binds when
      // the outgoing epoch has the same interval as the new one — a pure
      // re-anchor — where stepping cannot change the gap at all, and §6.2
      // already says a hard re-anchor costs one uneven interval.
      final prevTick = _epoch.lastSwapUsAt(start - 1);
      if (start - prevTick < kAbsMinIntervalUs) {
        start = prevTick + kAbsMinIntervalUs;
      }
    }

    // Colour just BEFORE the handover, not at `now`: the old epoch may tick
    // several times in between, and parity has to flip against whatever is
    // actually showing when the new epoch takes over.
    final showingB = _epoch.id == 0 ? false : _epoch.isColorBAt(start - 1);
    final parity = showingB ? 0 : 1;
    final carried =
        _epoch.id == 0 ? (-1 << 40) : _epoch.lastSwapUsAt(start - 1);

    _pending = GridEpoch(
      id: epoch.id + 1,
      anchorUs: start,
      intervalUs: safeInterval,
      parity: parity,
      strideBeats: strideBeats,
      bpm: bpm,
      mode: _epoch.mode,
      carriedLastSwapUs: carried,
    );
  }

  /// Remembers when the shown colour last changed, so [_newEpoch] can keep the
  /// absolute floor across an epoch boundary — the one place where a naive
  /// implementation produces two swaps in quick succession.
  /// Adopt an epoch received from the host. Accepted only when
  /// `e.id > epoch.id` (§3.2) — which is what makes out-of-order and duplicate
  /// packets a non-problem without any extra logic.
  void applyEpoch(GridEpoch e) {
    if (e.id <= epoch.id) return;
    // Same rule as a locally minted epoch: it governs from its anchor, never
    // before. _epochAt does the rest.
    //
    // The lattice comes with the epoch. Leaving it at whatever the local audio
    // last produced makes every phase measurement against a host grid meaningless
    // — the client corrects a grid it was handed towards a beat period nobody
    // is playing.
    final iv = e.intervalUs;
    if (iv != null && e.strideBeats > 0) _gridBeatUs = iv ~/ e.strideBeats;
    _pending = e;
    if (_epoch.id == 0) _epoch = e;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _explain.applyRemoteConfig(cfg);
    final minMs = (cfg['grid_min_interval_ms'] as num?)?.toInt();
    if (minMs != null) _minIntervalUs = minMs.clamp(400, 1200) * 1000;
    final nbMs = (cfg['grid_hold_nobeat_ms'] as num?)?.toInt();
    if (nbMs != null) {
      _noBeatToHoldUs = nbMs <= 0 ? 0 : nbMs.clamp(1500, 8000) * 1000;
    }
    final hc = (cfg['grid_hold_clarity'] as num?)?.toDouble();
    if (hc != null) _holdClarityFloor = hc.clamp(0.0, 0.50);
  }

  /// The explanatory measure (§6.5), running in parallel and affecting nothing.
  final BeatExplanation _explain = BeatExplanation();

  BeatExplanationResult? _lastExplanation;
  int _lastExplainUs = -1 << 40;

  /// How often the measure is asked, which is also the floor on how fast a cut
  /// can be noticed by it (§6.5-c): 250 ms, 0.58 of a beat at 140 BPM.
  static const int kExplainEveryUs = 250000;

  /// The last answer the measure gave, or null while it has nothing to say.
  BeatExplanationResult? get explanation => _lastExplanation;

  /// What the density guard says right now, so the two can be compared on the
  /// same material without either one moving the picture.
  bool get densityHolding => _densityLatched;

  /// Every remote key this engine reads. `GridShadowRunner.configKeys` carries
  /// them to `remote_cfg.miss`.
  static const List<String> configKeys = <String>[
    ...BeatExplanation.configKeys,
    'grid_min_interval_ms',
    'grid_hold_nobeat_ms',
    'grid_hold_clarity',
  ];

  // ── Clock and lifecycle (§7) ──────────────────────────────────────────────

  /// Suspend and audio-path changes, and what each state does about them.
  ///
  /// The answer differs by state, and that is the state × clock intersection
  /// the spec does not spell out:
  ///
  /// * A **periodic** grid (`gridLock`, `gridCoast`, `gridCoastStale`) has
  ///   future ticks whose position is now wrong, so it must re-anchor.
  /// * `HOLD` is already frozen on a one-shot epoch. There is no future tick to
  ///   be wrong about, so a suspend changes nothing and no epoch is minted.
  /// * `ATTACK` is a sequence of one-shot epochs and has no future ticks
  ///   either. A latency change affects only the NEXT attack, through [leadUs].
  ///
  /// So the rule is not "a clock jump re-anchors". It is "a clock jump
  /// re-anchors a grid that is ticking", and the other two states need nothing.
  void _handleClock(GridInput input) {
    final prev = _lastInputUs;
    _lastInputUs = input.nowUs;

    final latencyChanged =
        (input.captureLatencyUs - _captureLatencyUs).abs() >= _latencyChangeUs;
    if (latencyChanged) _captureLatencyUs = input.captureLatencyUs;

    final jumped = prev > 0 && input.nowUs - prev >= _clockJumpUs;
    if (!jumped && !latencyChanged) return;

    final ticking = _mode == GridMode.gridLock ||
        _mode == GridMode.gridCoast ||
        _mode == GridMode.gridCoastStale;
    if (!ticking) return;
    // The mode can say gridLock while the epoch on screen is a one-shot. There
    // is no grid to re-anchor then, and the next periodic mint will build one.
    final epochInterval = _epoch.intervalUs;
    if (epochInterval == null) return;

    // Re-anchor onto the grid as it should be NOW, not as the stale epoch
    // believes. Not snapped: the old anchor is exactly the thing that is wrong.
    _phaseErrors.clear();
    _newEpoch(
      nowUs: input.nowUs,
      intervalUs: epochInterval,
      strideBeats: _epoch.strideBeats,
      bpm: _epoch.bpm,
      startUs: input.nowUs + epochInterval,
      movesPhase: true,
    );
  }

  // ── State machine (§4) ────────────────────────────────────────────────────

  GridMode _mode = GridMode.hold;

  bool get _wasTicking =>
      _mode == GridMode.gridLock ||
      _mode == GridMode.gridCoast ||
      _mode == GridMode.gridCoastStale;
  int _modeSinceUs = -1 << 40;
  double _clarity = 0;
  double _lastConfidence = 0;

  /// §4.1 minimum dwell per state. Without it the states flap at the boundary
  /// and the picture becomes uneven exactly where it used to be fine.
  static const Map<GridMode, int> _minDwellUs = <GridMode, int>{
    GridMode.hold: 500000,
    GridMode.attack: 4000000,
    GridMode.gridLock: 4000000,
    GridMode.gridCoast: 2000000,
    GridMode.gridCoastStale: 0,
  };

  /// Silence has to persist this long before HOLD (§4.1).
  static const int _silenceToHoldUs = 1500000;

  // ── HOLD: silence is not a fault (owner decision, 2026-09-13) ─────────────
  //
  // §4.1 draws HOLD as the state before the machine spins up. This makes it
  // also the state it RETURNS to, and fixes what happens there:
  //
  //   **When there is no beat, nothing moves. Not at 40 s, not at a minute,
  //   never. A colour change MEANS a beat.**
  //
  // The live reactive path does the opposite — its watchdog throws a colour
  // every ~7 s so the screen is never static — and that watchdog is NOT
  // touched here. This lives inside `GridEngine`, which is dark
  // (`grid_enabled = 0`), so the A/B baseline sessions A and B measure is
  // unchanged.
  //
  // Deliberately asymmetric: slow in, fast out. Entering costs seconds of
  // evidence that the music really stopped; leaving costs ONE beat, because a
  // hall that has started again must not wait.
  //
  // ACCEPTED RISK, recorded with its date: during an MC talking over a quiet
  // bed the hall stands on one colour, possibly for minutes. The owner accepts
  // this on 2026-09-13. Mitigations: the screen stays lit (§18.6 wakelock,
  // brightness follows loudness by level under §18.1-a and is NOT a swap), and
  // in group mode the organiser keeps a manual lever (§18.5).
  /// **3500 ms, and that IS the shipped default** (owner, 14. 9. 2026).
  ///
  /// It shipped at 0 while the door cost something. It did: with the grid
  /// forgetting its phase on the way into a hold, opening the door answered a
  /// drop 1.96 beats late and on beat 3 of the bar. Now that a hold keeps
  /// counting silently (§4.2-c), the same measurement is 2 swaps in a 25 s
  /// breakdown AND the drop answered 0.33 beats late, on the downbeat — the
  /// door costs nothing, so "a swap means a beat" is simply the behaviour.
  ///
  /// §12.6: the default in code is the only guaranteed value, so the correct
  /// value belongs here rather than in a column somebody has to remember to
  /// set. A remote 0 still switches it off.
  static const int kDefaultNoBeatToHoldUs = 3500000;

  /// The door never fires sooner than this many beat periods, whatever
  /// `grid_hold_nobeat_ms` says: `max(grid_hold_nobeat_ms, 4 beats)`.
  ///
  /// At 120 BPM four beats is 2 s and the millisecond floor governs. At 60 BPM
  /// it is 4 s and the beat floor governs — slow music is not punished for
  /// being slow, and the longest rest in acceptance test 12 (2.1 s) keeps a
  /// margin instead of sitting just inside the door.
  static const int kHoldMinBeats = 4;
  /// **Permanently 0, and the field is kept only to say so.**
  ///
  /// Clarity is the wrong signal for this door, and the distinction is the
  /// owner's (2026-09-13):
  ///
  /// * `clarity = 0` means **the analysis does not understand what it hears** —
  ///   noise, a distorted PA, a crowd. The music is playing and the hits ARE
  ///   there. That is COAST: keep the period from memory and keep ticking.
  /// * **no hits** means there is nothing to understand. That is HOLD.
  ///
  /// Absence of evidence is not evidence of absence, and a door keyed on
  /// clarity confuses the two.
  static const double kDefaultHoldClarityFloor = 0.0;
  int _noBeatToHoldUs = kDefaultNoBeatToHoldUs;
  double _holdClarityFloor = kDefaultHoldClarityFloor;

  /// True while HOLD was entered FROM a ticking grid, i.e. the music paused
  /// rather than never started. Only this case gets the one-beat exit; a cold
  /// start still has to earn its tempo.
  bool _heldFromGrid = false;

  /// Diagnostics. A stuck engine is not "nothing is moving" — that is the
  /// designed behaviour now — it is **beats are arriving and the epoch is not
  /// advancing**. Without the distinction the two are indistinguishable from
  /// telemetry, and the second one is a bug.
  int _holdEnters = 0;
  int _holdUs = 0;
  int _beatsInHold = 0;

  /// Times HOLD was entered this session.
  /// Epochs minted, and how many of them MOVED THE PHASE.
  ///
  /// The second number is the one that shows on screen: a mint that only
  /// adjusts the interval keeps every tick where it was.
  int get mints => _mints;
  int get phaseMints => _phaseMints;
  int _mints = 0;
  int _phaseMints = 0;

  int get holdEnters => _holdEnters;

  /// Microseconds spent in HOLD, completed spells only.
  int get holdUs => _holdUs;

  /// Beats seen while in HOLD without the engine leaving it. Non-zero for more
  /// than one input frame means the exit is not firing — a stuck engine.
  int get beatsInHold => _beatsInHold;

  /// The invariant the owner's decision rests on: in HOLD the colour is a
  /// constant. Nothing schedules, nothing catches up, nothing expires.
  bool get isHolding => _mode == GridMode.hold;
  int _silentSinceUs = -1 << 40;

  /// §4.2: the first attack out of HOLD swaps the colour but does NOT start the
  /// machine. A second attack within 3 s does. Without this every cough during
  /// an interval would spin the whole thing up.
  int _firstAttackUs = -1 << 40;
  static const int _secondAttackWindowUs = 3000000;

  /// Rolling attack times for the density guard (§4.3).
  final List<int> _attackTimes = <int>[];

  /// Sustained evidence timers for the clarity thresholds.
  int _lowClaritySinceUs = -1 << 40;
  int _highClaritySinceUs = -1 << 40;
  int _coastSinceUs = -1 << 40;

  /// Recent inter-onset intervals, for "4 coherent IOI" (§4.1).
  final List<int> _iois = <int>[];
  int _lastBeatUs = -1 << 40;
  int _lastAttackUs = -1 << 40;

  /// §4.0. Computed here and never supplied from outside: the phaseAgreement
  /// term is the error against this grid's own phase, which no other module can
  /// know (§3.1.2).
  double _computeClarity(GridInput input) {
    final e = _phaseErrors.isEmpty ? 0.5 : _circularMean(_phaseErrors).abs();
    final phaseAgreement = (1.0 - 2.0 * e).clamp(0.0, 1.0);
    return (0.45 * input.bpmConfidence +
            0.25 * input.snrNorm +
            0.30 * phaseAgreement)
        .clamp(0.0, 1.0);
  }

  /// A dense, aperiodic stream is not ATTACK material: it must produce
  /// stillness, not a grid and not a swap per attack.
  ///
  /// Asymmetric, and the asymmetry is the whole point (§4.3).
  ///
  /// A symmetric threshold flaps, and flapping here is not cosmetic: a
  /// sustained tone produces ~5.4 attacks/s, but the rate is a Poisson process,
  /// so individual seconds dip under 3 often. Each dip released the guard, §4.2
  /// promoted HOLD to ATTACK on the next two attacks, ATTACK swapped the colour
  /// on an attack, and the guard re-fired 240 ms later. Traced on the test-13
  /// fixture: HOLD -> ATTACK at 17.87 s and again at 23.12 s, each promotion
  /// costing a visible swap in the middle of a held note.
  ///
  /// Entry is about rate, exit is about quiet. They are different questions and
  /// deserve different numbers.
  static const double _densityEnterPerSecond = 3.0;
  static const double _densityExitPerSecond = 1.5;
  static const int _densityExitSustainUs = 2000000;

  bool _densityLatched = false;
  int _sparseSinceUs = -1 << 40;

  bool _densityHolds(int nowUs) {
    // Keep two seconds of history: one for the rate window, two for the
    // isolation test below.
    _attackTimes.removeWhere((t) => nowUs - t > 2000000);
    // Rate over the TWO-second window, not the one-second count.
    //
    // Attacks arrive as a Poisson process, so at a true 5.4/s the count in any
    // given second still dips to 3 or below every few seconds. Requiring the
    // one-second rate to stay above the threshold CONTINUOUSLY for a second
    // means each dip restarts the timer, and the guard took 5.2 s to latch on
    // a stream that was dense from the first moment. The wider window is the
    // smoothing; it needs no separate sustain timer.
    final rate = _attackTimes.length / 2.0;

    if (rate > _densityEnterPerSecond) {
      _densityLatched = true;
      _sparseSinceUs = -1 << 40;
    } else if (rate < _densityExitPerSecond) {
      if (_sparseSinceUs < 0) _sparseSinceUs = nowUs;
      if (nowUs - _sparseSinceUs >= _densityExitSustainUs) {
        _densityLatched = false;
      }
    } else {
      // Between the two thresholds: hold whatever we decided last.
      _sparseSinceUs = -1 << 40;
    }
    return _densityLatched;
  }

  /// True when nothing else has happened for two seconds — a cough in a quiet
  /// room, which §4.2 lets swap the colour even though the state stays HOLD.
  ///
  /// One second is not enough. A 5.9/s leakage stream off a sustained tone has
  /// a gap longer than a second every few hundred attacks, so a one-second test
  /// lets one through every half-minute — visible as a single unexplained swap
  /// in the middle of a held note, which is exactly what test 13 forbids. At two
  /// seconds the same stream yields one in roughly 140 000, while a real cough
  /// after a real pause still passes.
  bool _isolatedAttack(int nowUs) {
    for (final t in _attackTimes) {
      if (t != nowUs && nowUs - t <= 2000000) return false;
    }
    return true;
  }

  void _updateState(GridInput input) {
    _lastConfidence = input.bpmConfidence;
    _clarity = _computeClarity(input);

    if (input.attackDetected) {
      // Parallel measurement (§6.5-e): the measure runs beside the density
      // guard and changes nothing. Removing the guard waits for a captured DJ
      // trace, because the margin between gridded hi-hats (0.64) and a held
      // tone (0.49) was measured on synthetic material only.
      _explain.addAttack(
        input.nowUs,
        strength: input.attackStrength > 0 ? input.attackStrength : 1.0,
      );
      // The grid eats beat CANDIDATES, not every attack (owner, 14. 9. 2026).
      //
      // A hi-hat on eighths is a real transient and it does not move where the
      // beat is. If the grid feels it, it is eating the wrong quantity: with
      // hats counted, the density guard latched on the golden click and the
      // engine sat in HOLD for the whole track — the show ran only during the
      // breakdown, where the hats stop.
      //
      // A candidate is an attack that arrives WITH a reported beat. Where no
      // beat stream exists — free time, which is what ATTACK is for — every
      // attack counts, because there is no lattice to be a candidate for and
      // density is then the only thing that can speak at all.
      // Alive for two BEATS, not two seconds: how long a beat stream stays
      // credible is a musical length. A held tone stops the beats, and the
      // guard must see the noise that follows as dense within a beat or two,
      // not sit blind for a fixed two seconds (test 13).
      final aliveUs = 2 * _gridBeatUs;
      final beatStreamAlive = input.nowUs - _lastBeatUs <= aliveUs;
      if (!beatStreamAlive || input.beatDetected) {
        _attackTimes.add(input.nowUs);
      }
      _lastAttackUs = input.nowUs;
    }

    // Silence timer.
    if (input.isSilent || input.energy <= 0.02) {
      if (_silentSinceUs < 0) _silentSinceUs = input.nowUs;
    } else {
      _silentSinceUs = -1 << 40;
    }

    if (input.beatDetected && _mode == GridMode.hold) _beatsInHold++;

    // Inter-onset intervals, for the ATTACK -> LOCK test.
    if (input.beatDetected) {
      if (_lastBeatUs > 0) {
        _iois.add(input.nowUs - _lastBeatUs);
        while (_iois.length > 5) {
          _iois.removeAt(0);
        }
      }
      _lastBeatUs = input.nowUs;
    }

    // Clarity dwell timers.
    if (_clarity < 0.35) {
      if (_lowClaritySinceUs < 0) _lowClaritySinceUs = input.nowUs;
    } else {
      _lowClaritySinceUs = -1 << 40;
    }
    if (_clarity > 0.50) {
      if (_highClaritySinceUs < 0) _highClaritySinceUs = input.nowUs;
    } else {
      _highClaritySinceUs = -1 << 40;
    }

    final dwell = input.nowUs - _modeSinceUs;
    final minDwell = _minDwellUs[_mode] ?? 0;

    // Silence wins from any state, and is not subject to minimum dwell: a room
    // that has gone quiet is not a boundary to debounce.
    if (_silentSinceUs > 0 &&
        input.nowUs - _silentSinceUs >= _silenceToHoldUs &&
        _mode != GridMode.hold) {
      _heldFromGrid = _wasTicking;
      _enter(GridMode.hold, input.nowUs);
      return;
    }

    // No beat for long enough, OR clarity gone, and the grid stops — it does
    // not coast, and it does not throw a colour to prove it is alive. A colour
    // change means a beat (owner decision, 2026-09-13).
    //
    // Not the same test as silence: an MC over a quiet bed is loud and has no
    // beat, and that is the case this exists for. Clarity is the second door,
    // for material that is loud and rhythmically shapeless.
    // COLLISION, AND WHY THIS DOOR SHIPS CLOSED.
    //
    // The owner's decision of 2026-09-13 is "when there is no beat, nothing
    // moves — not at 40 s, not at a minute, never". Three acceptance criteria
    // in `grid_engine_test.dart` say the opposite in as many words:
    //
    //   11. clarity 0 for 60 s: keeps ticking, CV < 3 %, NEVER HOLD
    //   12. rubato: ATTACK, one swap per attack, nothing in the 2100 ms gap
    //   --. COAST becomes STALE after 30 s and NEVER falls back to HOLD
    //
    // COAST and COAST_STALE exist precisely so a grid whose evidence has
    // thinned keeps its period from memory rather than stopping. Both rules
    // are coherent; they are not compatible. So the mechanism is built and
    // tested, and `grid_hold_nobeat_ms` ships at 0. Turning it on is a
    // decision to retire those three criteria, and should be taken as one
    // rather than arrive as a side effect.
    //
    // CLARITY IS NOT A DOOR INTO HOLD, and that conflict is the same one.
    //
    // The owner's note offered "no beat for 3-4 s (or clarity below a
    // threshold)". Acceptance test 11 says the opposite in as many words:
    // "clarity 0 for 60 s: keeps ticking, CV < 3 %, never HOLD". That is what
    // COAST and COAST_STALE exist for — a grid whose evidence has thinned but
    // whose tempo is still true keeps its period from memory.
    //
    // The two cannot both hold, so only the BEAT door is wired. `grid_hold_
    // clarity` is parsed and clamped but reads as "off" at its default, so the
    // lever exists without silently overriding an acceptance criterion. Raising
    // it above 0 is a decision to retire test 11, and should be taken as one.
    // The timer runs on HITS, not on beats alone.
    //
    // `beatDetected` and `attackDetected` are different inputs, and rubato
    // material carries its hits as ATTACKS: acceptance test 12 feeds 30 s of
    // attacks with `beatDetected` false throughout. A door keyed on
    // `beatDetected` alone fires straight through it — which is what actually
    // broke test 12 the first time the door was armed, not the 2.1 s rest.
    //
    // "A colour change means a beat" read literally: in ATTACK mode the thing
    // that moves a colour IS an attack, so the thing whose absence stops the
    // colour has to be either.
    final lastHitUs = _lastBeatUs > _lastAttackUs ? _lastBeatUs : _lastAttackUs;
    final noBeatFor = input.nowUs - lastHitUs;
    final beatUsNow = input.bpm > 0 ? (60000000 / input.bpm).round() : 0;
    final doorUs = beatUsNow > 0
        ? (_noBeatToHoldUs > kHoldMinBeats * beatUsNow
            ? _noBeatToHoldUs
            : kHoldMinBeats * beatUsNow)
        : _noBeatToHoldUs;
    if (_mode != GridMode.hold &&
        ((_noBeatToHoldUs > 0 && noBeatFor >= doorUs) ||
            (_holdClarityFloor > 0 && _clarity <= _holdClarityFloor))) {
      _heldFromGrid = _wasTicking;
      _enter(GridMode.hold, input.nowUs);
      return;
    }

    // Density guard (§4.3) — also not debounced: it exists to stop a stream
    // that is already wrong from driving anything.
    if (_densityHolds(input.nowUs) && _mode != GridMode.hold) {
      _enter(GridMode.hold, input.nowUs);
      return;
    }

    if (dwell < minDwell) return;

    switch (_mode) {
      case GridMode.hold:
        // Fast exit, one beat. The drums came back; the hall must not wait for
        // 4 s of dwell or for the IOI histogram to re-agree. Only from a grid
        // we already had — a cold start still earns its tempo the slow way.
        //
        // The first colour lands on the NEXT GRID TICK, not on this frame:
        // `_newEpoch` anchors at `_beatAlignedStart(now + kScheduleAheadUs)`,
        // so the swap is scheduled onto the beat lattice rather than fired at
        // the instant the beat was noticed. Nothing is caught up — the colour
        // is a pure function of time and the missed interval simply did not
        // happen.
        if (_heldFromGrid &&
            (input.beatDetected || input.attackDetected) &&
            !input.isSilent &&
            input.bpm > 0 &&
            !_densityHolds(input.nowUs)) {
          _heldFromGrid = false;
          _enter(GridMode.gridLock, input.nowUs);
          _thaw(input);
          break;
        }
        // A confident, coherent beat stream leaves HOLD directly for the grid.
        // §4.1's diagram draws HOLD -> ATTACK -> GRID_LOCK, but a phone that
        // joins mid-song with the tempo already locked should not sit through
        // ATTACK's 4 s dwell to reach a grid it already has. ATTACK is for
        // material without a usable tempo, not a mandatory waiting room.
        //
        // When the door is armed this path needs beat evidence too, or HOLD
        // leaks straight back out: the IOI ring still holds the last five
        // intervals of the drumming that stopped, and the tempo confidence of
        // a singer over a held chord never collapses. Measured: HOLD entered
        // at 27.0 s and left again at 27.5 s, on the dwell, with no beat —
        // 53 times over one sung passage. A colour change means a beat, and
        // so does a return to the grid.
        //
        // The density door has to be honoured on the way OUT as well as on the
        // way in. It was not, and the cost is measured: on the golden click the
        // engine entered gridLock and the door threw it back to HOLD 21 ms
        // later, 750 times in 120 s, for a total of ZERO colour swaps. An exit
        // that ignores the gate that closed the door is not a state machine,
        // it is an oscillator.
        if (!_densityHolds(input.nowUs) &&
            !input.isSilent &&
            input.bpmConfidence >= 0.55 &&
            _ioisCoherent() &&
            (_noBeatToHoldUs <= 0 ||
                input.nowUs - _lastBeatUs < _noBeatToHoldUs)) {
          // NOT thawed: this is the COLD start path, which has its own
          // minting downstream. Thawing here mints a second epoch with a
          // different anchor, and acceptance test 16 counted the cost — one
          // uneven interval after a 128 -> 174 cut, from the session's very
          // first lock. `_thaw` belongs only to a hold that froze a grid.
          _enter(GridMode.gridLock, input.nowUs);
          break;
        }
        // §4.2: one attack swaps a colour but does not start the machine.
        // A second within 3 s does. Without this every cough in the interval
        // would spin the whole thing up.
        if (input.attackDetected) {
          if (input.nowUs - _firstAttackUs <= _secondAttackWindowUs) {
            _firstAttackUs = -1 << 40;
            if (!_densityHolds(input.nowUs)) {
              _enter(GridMode.attack, input.nowUs);
            }
          } else {
            _firstAttackUs = input.nowUs;
          }
        }
        break;

      case GridMode.attack:
        if (input.bpmConfidence >= 0.55 && _ioisCoherent()) {
          _enter(GridMode.gridLock, input.nowUs);
        }
        break;

      case GridMode.gridLock:
        if (_lowClaritySinceUs > 0 &&
            input.nowUs - _lowClaritySinceUs >= 2000000) {
          _coastSinceUs = input.nowUs;
          _enter(GridMode.gridCoast, input.nowUs);
        }
        break;

      case GridMode.gridCoast:
        if (_highClaritySinceUs > 0 &&
            input.nowUs - _highClaritySinceUs >= 2000000) {
          _enter(GridMode.gridLock, input.nowUs);
        } else if (input.nowUs - _coastSinceUs >= kCoastStaleUs) {
          _enter(GridMode.gridCoastStale, input.nowUs);
        }
        break;

      case GridMode.gridCoastStale:
        // Same exit as COAST, but 2 bars of coherence is enough instead of 4.
        //
        // It used to say "never falls back to HOLD while sound is present",
        // and that is now too strong: sound is not the test, HITS are. A stale
        // grid with hits arriving keeps running or re-locks; a stale grid with
        // nothing hitting it is ticking into an empty room, and the generic
        // no-hit door above takes it to HOLD. Clarity is still not a door —
        // a distorted PA is a grid nobody can HEAR, not a grid that stopped.
        if (_highClaritySinceUs > 0 &&
            input.nowUs - _highClaritySinceUs >= 2000000) {
          _enter(GridMode.gridLock, input.nowUs);
        }
        break;
    }
  }

  /// Four consecutive IOIs inside +/-12 % of their median (§4.1).
  bool _ioisCoherent() {
    if (_iois.length < 4) return false;
    final recent = _iois.sublist(_iois.length - 4);
    final sorted = List<int>.from(recent)..sort();
    final median = sorted[sorted.length ~/ 2];
    if (median <= 0) return false;
    for (final i in recent) {
      if ((i - median).abs() > median * 0.12) return false;
    }
    return true;
  }

  void _enter(GridMode m, int nowUs) {
    if (m == _mode) return;
    if (_mode == GridMode.hold) {
      _holdUs += nowUs - _modeSinceUs;
      _beatsInHold = 0;
    }
    _mode = m;
    _modeSinceUs = nowUs;
    if (m == GridMode.hold) {
      _holdEnters++;
      _beatsInHold = 0;
      _freezeGrid(nowUs);
    }
  }

  /// In HOLD the colour stands (§4.2). The grid is not "paused" — there is no
  /// such state in a model where colour is a pure function of time — so the
  /// epoch is replaced by a one-shot anchored at the last swap, which keeps the
  /// colour that is showing and never ticks again.
  /// Leaving HOLD for the grid: mint a fresh epoch on the beat lattice.
  ///
  /// [_freezeGrid] replaced the epoch with a one-shot whose interval is
  /// effectively infinite, and nothing downstream re-mints it — measured: the
  /// drums returned at 54.0 s, the mode went back to `gridLock` on that frame,
  /// and the screen never changed colour again.
  ///
  /// The anchor is `_beatAlignedStart(now + kScheduleAheadUs)`, which is what
  /// makes the first colour land on the NEXT GRID TICK rather than on the frame
  /// the beat was noticed. Nothing is caught up: the colour is a pure function
  /// of time and the intervals the hold sat through simply did not happen.
  void _thaw(GridInput input) {
    if (input.bpm <= 0) return;
    final beatUs = (60000000 / input.bpm).round();
    final stride = _strideFor(beatUs, Meter.unknown);
    // Anchored on the beat we are standing on, one interval ahead.
    //
    // NOT `_beatAlignedStart`: that helper projects from `_lastBeatUs`, and
    // across a hold it produced an anchor 12 days out (measured: 1 099 538 127
    // 776 us), so the grid never ticked again. Here the exit condition is
    // `beatDetected`, so `nowUs` IS a beat and `nowUs + interval` is on the
    // lattice by construction — no projection needed, and nothing to be stale.
    // The sleeping lattice, if the music came back at the tempo it left on.
    // Carrying on costs nothing and keeps the phase the hold was holding; the
    // first tick is simply the next one that lattice was always going to have.
    // Measured on the synthetic drop: 1.96 beats and beat 3 of the bar becomes
    // 0.34 beats and beat 1.
    final sleepIv = _sleepIntervalUs;
    final wantIv = beatUs * stride;
    final resumable = sleepIv != null &&
        (wantIv - sleepIv).abs() <= sleepIv * kIntervalToleranceFrac;

    if (resumable) {
      final floorUs = input.nowUs + kScheduleAheadUs;
      final k = floorDiv(floorUs - _sleepAnchorUs + sleepIv - 1, sleepIv);
      _newEpoch(
        nowUs: input.nowUs,
        intervalUs: sleepIv,
        strideBeats: _sleepStride,
        bpm: _sleepBpm > 0 ? _sleepBpm : input.bpm,
        startUs: _sleepAnchorUs + k * sleepIv,
        movesPhase: true,
      );
      _gridBeatUs = _sleepStride > 0 ? sleepIv ~/ _sleepStride : beatUs;
      _phaseErrors.clear();
      return;
    }

    _newEpoch(
      nowUs: input.nowUs,
      intervalUs: wantIv,
      strideBeats: stride,
      bpm: input.bpm,
      startUs: input.nowUs + wantIv,
      movesPhase: true,
    );
    _gridBeatUs = beatUs;
    _phaseErrors.clear();
  }

  /// The lattice a hold went to sleep on: period, phase and stride, kept so the
  /// grid can carry on where it left off (§4.2-c).
  ///
  /// **HOLD means DO NOT SPOIL, not FORGET.** Owner's decision, 14. 9. 2026.
  /// Measured cost of forgetting: after a 25 s breakdown the drop was answered
  /// 1.96 beats late and on beat 3 of the bar, because the grid had thrown its
  /// phase away and had to earn it again from the first beat it heard. A drop
  /// is the most important instant in a track and two beats late is worse than
  /// anything the hold was protecting.
  int? _sleepIntervalUs;
  int _sleepAnchorUs = 0;
  int _sleepStride = 1;
  double _sleepBpm = 0;

  void _freezeGrid(int nowUs) {
    if (_epoch.id == 0 && _pending == null) return;
    final showingB = isColorBAt(nowUs);
    final lastSwap = _epochAt(nowUs).lastSwapUsAt(nowUs);
    // Remember before replacing: this is the whole point of the change.
    final sleeping = _epochAt(nowUs);
    if (sleeping.ticks) {
      _sleepIntervalUs = sleeping.intervalUs;
      _sleepAnchorUs = sleeping.anchorUs;
      _sleepStride = sleeping.strideBeats;
      _sleepBpm = sleeping.bpm;
    }
    _pending = null;
    _epoch = GridEpoch(
      id: _epoch.id + 1,
      anchorUs: lastSwap,
      intervalUs: null,
      parity: showingB ? 1 : 0,
      strideBeats: 1,
      bpm: 0,
      mode: GridMode.hold,
      carriedLastSwapUs: lastSwap,
    );
  }

  void reset() {
    _epoch = _noGrid;
    _mints = 0;
    _phaseMints = 0;
    _pending = null;
    _phaseErrors.clear();
    _lastReanchorUs = -1 << 40;
    _confidentSinceUs = -1 << 40;
    _misalignedSinceUs = -1 << 40;
    _lastAlignFixUs = -1 << 40;
    _gridBeatUs = 600000;
    _sleepIntervalUs = null;
    _sleepAnchorUs = 0;
    _sleepStride = 1;
    _sleepBpm = 0;
    _beats.clear();
    _beatsSpanUs = 0;
    _captureLatencyUs = 0;
    _lastInputUs = -1 << 40;
    _minScheduleAheadUs = 0;
    _mode = GridMode.hold;
    _modeSinceUs = -1 << 40;
    _clarity = 0;
    _lastConfidence = 0;
    _silentSinceUs = -1 << 40;
    _firstAttackUs = -1 << 40;
    _attackTimes.clear();
    _explain.reset();
    _lastExplanation = null;
    _lastExplainUs = -1 << 40;
    _lowClaritySinceUs = -1 << 40;
    _highClaritySinceUs = -1 << 40;
    _coastSinceUs = -1 << 40;
    _densityLatched = false;
    _sparseSinceUs = -1 << 40;
    _iois.clear();
    _lastBeatUs = -1 << 40;
    _lastAttackUs = -1 << 40;
    _onTickN = 0;
    _offTickN = 0;
    _onTickStrength = 0;
    _offTickStrength = 0;
  }
}
