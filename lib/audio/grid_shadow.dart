import 'attack_detector.dart';
import 'audio_analyzer.dart' show AnalyzedAudio;
import 'grid_engine.dart';
import 'grid_trace.dart';

/// Runs `GridEngine` beside the live path and writes down what it WOULD have
/// done. Draws nothing.
///
/// The point is one field session doing two jobs: it yields the baseline of the
/// old path AND the grid's answer on the same audio, from the same build, with
/// no changed pixel and nothing to revert if the answer is bad. The alternative
/// is two evenings and a risk.
///
/// **Android only, and the gate is in the constructor rather than in the
/// queries.** Six things the grid depends on are different or absent on iOS
/// (§15.26, §17.7): the OSF is not whitened, so §4.3's 0.25 attack floor is not
/// calibrated there; the tempo has no octave guard, so the grid would be
/// EVENLY AND CONFIDENTLY wrong, which is the worst failure this architecture
/// has; the native timestamp is the emit instant rather than the capture
/// instant; and the capture latency is never sent, so `leadUs` cannot make up
/// for it. Shadow data from iOS would look like the grid failing when it is the
/// platform that is missing — and three weeks later someone would quote it as
/// evidence against the architecture.
///
/// A label on the field would not have held: the first aggregate query written
/// with one filter fewer puts iOS back in.
class GridShadowRunner {
  GridShadowRunner({required this.isAndroid});

  /// Injected rather than read from `Platform`, so the gate itself is testable.
  final bool isAndroid;

  final GridEngine engine = GridEngine();

  /// Forced on, and NOT gated by `atk_enabled` (§6.5-e).
  ///
  /// `atk_enabled` decides what an attack is allowed to do to the SWAPS the
  /// viewer sees. The shadow draws nothing, so there is nothing there for the
  /// flag to protect — while a shadow run with the detector off would measure a
  /// grid that cannot enter ATTACK and whose density guard never latches, and
  /// report that as the grid's answer. The same reasoning, and the same line,
  /// as the measure's own detector in `AudioAnalyzer`.
  final AttackDetector _attacks = AttackDetector()
    ..applyRemoteConfig(<String, dynamic>{'atk_enabled': 1});

  bool _flag = false;

  /// Runs only when the flag is on AND the platform can supply what the grid
  /// needs. Both, and neither on its own.
  bool get enabled => _flag && isAndroid;

  /// Frames held back so an attack lands on the frame it happened on.
  ///
  /// §4.3's fourth clause needs three frames of future, so the detector only
  /// ever confirms an attack ~32 ms after the fact. Feeding the grid live and
  /// marking the attack on the confirming frame would anchor every ATTACK epoch
  /// 32 ms late; delaying the whole input stream by the same three frames puts
  /// it back where the sound was. Nothing is drawn from this, and once it is
  /// drawn from, §3.1 schedules 150 ms ahead anyway.
  ///
  /// The live bar position travels with the frame rather than being read at the
  /// far end: the shadow frame leaving the queue is three frames older than the
  /// one arriving, and taking the newest bar counter would file every shadow
  /// swap ~64 ms away from where it happened.
  final List<({GridTraceFrame frame, int beatInBar, double beatPhase})>
      _pending = <({GridTraceFrame frame, int beatInBar, double beatPhase})>[];

  /// Measured capture latency (§10.1). 0 = never measured, which is also the
  /// value every iOS build reports — one more reason this runner is gated.
  int captureLatencyUs = 0;

  int _firstFrameUs = -1;
  double? _lockAfterS;
  bool? _lastColorB;
  int _lastShadowSwapUs = -1;
  bool _hadShadowSwap = false;

  /// Set from the previous frame so [onActualSwap] can be answered without the
  /// caller passing a time.
  int _lastFrameUs = -1;

  /// Keys this module parses under its own prefix, so `DspParams.applyMap`
  /// never counts them. Handed to `missingConfigKeys` at the call site: a
  /// column that was never created is exactly how BasicShow stayed off for
  /// months with nothing in the telemetry to say so (§12.2).
  /// Every key that something behind this runner reads. Keep it in step with
  /// the `applyRemoteConfig` calls below, because the two together are the only
  /// thing that makes a missing column visible.
  static const List<String> configKeys = <String>[
    'grid_shadow',
    'grid_min_interval_ms',
    // `atk_enabled` is deliberately absent: the shadow detector ignores it.
    'atk_floor',
    'atk_median_mult',
    'atk_decay_frac',
  ];

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final v = (cfg['grid_shadow'] as num?)?.toDouble();
    if (v != null) _flag = v >= 0.5;
    // Everything the detector can be tuned with, except the one key that would
    // switch it off.
    _attacks.applyRemoteConfig(<String, dynamic>{...cfg, 'atk_enabled': 1});
    // The engine too. Its `applyRemoteConfig` existed and `grid_min_interval_ms`
    // was in the database, and nothing joined them — the value was delivered
    // every session and read by nobody. `remote_cfg.miss` cannot catch that: it
    // proves DELIVERY, not application. A key that arrives and is never read is
    // invisible to it by construction.
    engine.applyRemoteConfig(cfg);
  }

  /// What the shadow grid did on this frame, or null when it is not running.
  ///
  /// Returned rather than logged from in here: this module computes, the caller
  /// records. Keeping the telemetry out of it is what lets the whole thing be
  /// tested without a logger, a clock or a device.
  GridShadowFrame? onAnalyzed(AnalyzedAudio a) {
    if (!enabled) return null;

    final frame = GridTraceFrame.fromAnalyzed(a, captureLatencyUs: captureLatencyUs);
    if (_firstFrameUs < 0) _firstFrameUs = frame.tUs;

    // The detector's verdict on the newest frame concerns the frame
    // `lookaheadFrames` back — the same one that leaves the queue below. The
    // two are aligned by construction and a test holds them there: an off-by-one
    // here would put every attack on the wrong frame, silently.
    final attack = _attacks.ingest(tUs: frame.tUs, osf: a.raw.nativeOsf ?? 0);

    _pending.add((
      frame: frame,
      beatInBar: a.beatInBar,
      beatPhase: a.beatPhase,
    ));
    if (_pending.length <= AttackDetector.lookaheadFrames) return null;
    final dueRec = _pending.removeAt(0);
    final due = dueRec.frame;

    engine.ingest(due.toGridInput(attackDetected: attack != null));
    _lastFrameUs = due.tUs;

    if (_lockAfterS == null &&
        engine.mode == GridMode.gridLock &&
        _firstFrameUs >= 0) {
      _lockAfterS = (due.tUs - _firstFrameUs) / 1000000.0;
    }

    // Two separate facts, and the first version conflated them: whether the
    // colour changed, and how long since the last time it did. Deriving the
    // first from the second hides every swap that has no measurable gap — which
    // is the FIRST one of every session, and a session that begins at t=0 hides
    // it twice over.
    final colorB = engine.isColorBAt(due.tUs);
    final swapped = _lastColorB != null && colorB != _lastColorB;
    var swapGapMs = -1;
    if (swapped) {
      if (_hadShadowSwap) {
        swapGapMs = ((due.tUs - _lastShadowSwapUs) / 1000).round();
      }
      _lastShadowSwapUs = due.tUs;
      _hadShadowSwap = true;
    }
    _lastColorB = colorB;

    return GridShadowFrame(
      tUs: due.tUs,
      mode: engine.mode,
      epochId: engine.epoch.id,
      swapped: swapped,
      swapGapMs: swapGapMs,
      lockAfterS: _lockAfterS,
      beatInBar: dueRec.beatInBar,
      beatPhase: dueRec.beatPhase,
    );
  }

  /// The newest audio instant the runner knows about.
  ///
  /// NOT `_lastFrameUs`: that one is `lookaheadFrames` behind by construction,
  /// and a distance measured from it carries a fixed ~64 ms bias into every
  /// comparison with the live path — 13 % of a beat at 120 BPM, which would
  /// read as the grid being late. The epoch lattice is defined at every time,
  /// so asking it about the newest frame costs nothing.
  int get _nowUs => _pending.isNotEmpty ? _pending.last.frame.tUs : _lastFrameUs;

  /// Distance in ms from [_nowUs] to the nearest tick of the shadow epoch, or
  /// null when there is no ticking grid to measure against.
  int? _nearestTickMs() {
    if (!enabled || _lastFrameUs < 0 || engine.epoch.id == 0) return null;
    final e = engine.epoch;
    final now = _nowUs;
    // No grid to measure against when the shadow epoch does not tick — a
    // one-shot from ATTACK, or a frozen grid (§15.34).
    final iv = e.intervalUs;
    final next = e.nextSwapUs(now);
    if (iv == null || iv <= 0 || next == null) return null;
    final prev = e.lastSwapUsAt(now);
    final toPrev = (now - prev).abs();
    final toNext = (next - now).abs();
    return ((toPrev < toNext ? toPrev : toNext) / 1000).round();
  }

  /// What the shadow grid would be doing at this instant, and how far its
  /// nearest tick is in ms. Null when the shadow is not running at all.
  ///
  /// Asked at every `pg` block: the phase guard parks 40 % of the live path's
  /// decisions (measured, 2026-09-15), and the point of the shadow run is to
  /// see what the grid does in exactly those instants. Three outcomes, and they
  /// are NOT the same answer:
  ///   * `tick`   — the lattice runs and a tick falls near here, so the grid
  ///                would simply swap where the live path parks;
  ///   * `quiet`  — the lattice runs and this instant is not one of its ticks,
  ///                so the grid holds for a reason of its own;
  ///   * `nogrid` — the shadow epoch does not tick at all (HOLD, one-shot), so
  ///                the grid has nothing to say here and must NOT be counted as
  ///                agreeing with the park.
  ///
  /// "Near" is an eighth of the shadow interval on either side — a quarter of
  /// the lattice. The tolerance-free number is the distance itself, reported
  /// beside the three counts precisely so the split can be re-derived.
  (ShadowVerdict, int)? blockVerdict() {
    if (!enabled) return null;
    final d = _nearestTickMs();
    if (d == null) return (ShadowVerdict.nogrid, -1);
    final iv = engine.epoch.intervalUs!;
    return (d * 1000 <= iv ~/ 8 ? ShadowVerdict.tick : ShadowVerdict.quiet, d);
  }

  /// SIGNED ms from the nearest shadow tick to the musical instant the live
  /// swap was aiming at. Null when there is no ticking shadow grid.
  ///
  /// Positive = the live swap was LATE against the shadow tick, negative =
  /// early. Both instants are on the AUDIO clock: [swapAtUs] is the stamp of
  /// the frame that caused the swap, and [appliedLeadMs] is the anticipation
  /// that went into producing it, so `swapAtUs - appliedLeadMs` is the instant
  /// the live path was actually pointing at.
  ///
  /// **This replaced an absolute, folded version, which was not a measurement
  /// (§14.-1a).** That one returned `min(|now - prev|, |next - now|)` against
  /// the newest frame at PAINT time. Three faults in one number:
  ///
  ///   * it had no sign, so "the live path is 250 ms early" and "250 ms late"
  ///     were the same reading;
  ///   * folded to the nearest tick, its range is `[0, interval/2]`, so when
  ///     the two grids run at different strides their relative phase drifts and
  ///     the field reports a distribution whose median is `interval/4` BY
  ///     GEOMETRY. Session ecdfe899 measured a mean ratio of 0.246 against the
  ///     0.250 that pure geometry predicts: the whole field was its own
  ///     denominator;
  ///   * and it compared an event in the PAINT loop against an audio-clock
  ///     instant, which are two different clocks.
  ///
  /// A number that a coin flip reproduces cannot answer the question it was
  /// built for, and explaining such a number is worse than not having it.
  int? onActualSwap({required int swapAtUs, required double appliedLeadMs}) {
    if (!enabled || _lastFrameUs < 0 || engine.epoch.id == 0) return null;
    final e = engine.epoch;
    final iv = e.intervalUs;
    if (iv == null || iv <= 0) return null;
    final aimedUs = swapAtUs - (appliedLeadMs * 1000).round();
    final next = e.nextSwapUs(aimedUs);
    if (next == null) return null;
    final prev = e.lastSwapUsAt(aimedUs);
    // The NEARER tick is the reference, but the difference keeps its sign. No
    // `abs()` on any step, here or at the far end.
    final nearest = (aimedUs - prev) <= (next - aimedUs) ? prev : next;
    return ((aimedUs - nearest) / 1000).round();
  }

  void reset() {
    engine.reset();
    _attacks.reset();
    _pending.clear();
    _firstFrameUs = -1;
    _lockAfterS = null;
    _lastColorB = null;
    _lastShadowSwapUs = -1;
    _hadShadowSwap = false;
    _lastFrameUs = -1;
  }
}

/// One frame of shadow state, for the caller to record.
class GridShadowFrame {
  const GridShadowFrame({
    required this.tUs,
    required this.mode,
    required this.epochId,
    required this.swapped,
    required this.swapGapMs,
    required this.lockAfterS,
    required this.beatInBar,
    required this.beatPhase,
  });

  final int tUs;
  final GridMode mode;
  final int epochId;

  /// The shadow colour changed on this frame. A FACT, not derived from the gap:
  /// the first swap of a session has no gap to measure and is still a swap.
  final bool swapped;

  /// Gap to the previous shadow swap, or -1 when there was no previous one.
  final int swapGapMs;

  /// Seconds from the first frame to the first GRID_LOCK, once it has happened.
  final double? lockAfterS;

  /// The LIVE beat phase at this frame, 0..1, where 0 is the beat.
  ///
  /// **The one number the shadow run was missing.** Everything else it reports
  /// says how EVEN the grid is — `shadow_cv`, `shadow_sgap` — and nothing said
  /// how close to the beat it lands. Those are different questions, and the
  /// second is the one a viewer is complaining about when they say it is not
  /// exact. A grid can be perfectly even and evenly wrong, and that reads worse
  /// than jitter because it looks deliberate.
  ///
  /// Bucketed by the logger with the SAME rule as the live path's `sphase`, so
  /// the two histograms can be laid side by side. A different bucketing would
  /// make the comparison a category error (§13-e).
  final double beatPhase;

  /// The LIVE bar counter's position for this frame, 0-based, negative when
  /// there is no bar information.
  ///
  /// The shadow grid has no bar counter of its own and must not invent one. The
  /// same counter that files the live path's swaps files the shadow's, which is
  /// the only thing that makes the two downbeat shares a comparison rather than
  /// two numbers.
  final int beatInBar;
}

/// What the shadow grid would do at one instant.
/// See [GridShadowRunner.blockVerdict].
enum ShadowVerdict { tick, quiet, nogrid }
