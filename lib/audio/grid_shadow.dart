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
  final AttackDetector _attacks = AttackDetector();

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
  final List<GridTraceFrame> _pending = <GridTraceFrame>[];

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
    'atk_enabled',
    'atk_floor',
    'atk_median_mult',
    'atk_decay_frac',
  ];

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final v = (cfg['grid_shadow'] as num?)?.toDouble();
    if (v != null) _flag = v >= 0.5;
    _attacks.applyRemoteConfig(cfg);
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

    _pending.add(frame);
    if (_pending.length <= AttackDetector.lookaheadFrames) return null;
    final due = _pending.removeAt(0);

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
    );
  }

  /// How far the REAL path's swap fell from the nearest tick the shadow grid
  /// would have produced, in ms. Null when there is no shadow grid to compare
  /// against.
  ///
  /// The one number that says whether the old path was already close to a grid
  /// or somewhere else entirely — and the only one that needs both paths alive
  /// at once, which is why the shadow run has to happen before the switch and
  /// not after it.
  int? onActualSwap() {
    if (!enabled || _lastFrameUs < 0 || engine.epoch.id == 0) return null;
    final e = engine.epoch;
    // No grid to measure against when the shadow epoch does not tick — a
    // one-shot from ATTACK, or a frozen grid (§15.34).
    final iv = e.intervalUs;
    final next = e.nextSwapUs(_lastFrameUs);
    if (iv == null || iv <= 0 || next == null) return null;
    final prev = e.lastSwapUsAt(_lastFrameUs);
    final toPrev = (_lastFrameUs - prev).abs();
    final toNext = (next - _lastFrameUs).abs();
    return ((toPrev < toNext ? toPrev : toNext) / 1000).round();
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
}
