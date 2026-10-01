import 'dart:typed_data';
import '../audio/audio_analyzer.dart';
import '../common/models.dart' show EffectStyle;
import 'supabase_service.dart';

/// Collects DSP telemetry during a session for opted-in beta testers.
///
/// Works for both host (local microphone) and client (received sync data) —
/// [onAudioFrame] is called from the same [_onAnalyzedData] handler in both
/// roles, so network-quality metrics (packet loss) are captured automatically.
///
/// Sampling strategy:
///   • Every audio frame → accumulate into 2-second window averages
///   • Every 2 s → flush window to a snapshot row (max 150 = 5 min)
///   • On session end → send aggregate + full snapshot batch to Supabase
///
/// All methods are no-ops when the user has not opted in.
abstract final class BetaTelemetryService {
  // ── State ──────────────────────────────────────────────────────────────────
  static bool _optIn = false;
  static String _sessionId = '';
  static DateTime? _sessionStart;

  // Session-level frame counter (used by shouldShowRating)
  static int _frameCount = 0;

  // 2-second rolling window
  static int _winFrames = 0;
  static int _winBpmFrames = 0;
  static double _winBpmSum = 0;
  static double _winConfSum = 0;
  static double _winEnergySum = 0;
  static double _winRmsSum = 0;
  static final Float64List _winBands = Float64List(6); // pre-alloc, zeroed per window
  static double _winCentroidSum = 0;
  static double _winAgcSum = 0;
  static int _winBeatCount = 0;
  static int _lastSnapshotMs = 0;

  // Context metrics window (new — matches AudioContextTracker outputs)
  static double _winMusicConfSum = 0;
  static double _winOnsetDensitySum = 0;
  static double _winHprSum = 0;
  static double _winNoveltySum = 0;
  static double _winRmsRangeSum = 0;
  static int _winTransitionCount = 0;
  static int _winFadeFrames = 0;
  static final List<int> _winBeatStateCounts = [0, 0, 0]; // locked/drifting/searching
  static String _winLastRecommended = '';

  // Session-level aggregates (for post-session summary row)
  static int _sessAllFrames = 0;
  static double _sessMusicConfSum = 0;
  static double _sessOnsetDensitySum = 0;
  static double _sessHprSum = 0;
  static double _sessNoveltySum = 0;
  static double _sessPeakNovelty = 0;
  static int _sessTransitionCount = 0;
  static int _sessFadeFrames = 0;
  static int _sessEffectSwitches = 0;
  static final Map<String, int> _sessRecommendedHistogram = {};
  static EffectStyle? _prevRecommendedEffect;

  // Snapshot buffer — flushed to Supabase at session end
  static final List<Map<String, dynamic>> _snapshots = [];

  // ── Control ────────────────────────────────────────────────────────────────

  /// Called when user toggles the beta improvement switch mid-session.
  static void setOptIn(bool v) => _optIn = v;

  /// Call at the start of every visualizer session.
  /// [optIn] is read once here; use [setOptIn] if the user toggles mid-session.
  /// [role] is captured for telemetry correlation ('solo' / 'host' / 'client').
  static String _role = 'solo';
  static void startSession(String sessionId, {required bool optIn, String? role}) {
    _optIn = optIn;
    _sessionId = sessionId;
    _sessionStart = DateTime.now();
    _frameCount = 0;
    _snapshots.clear();
    _lastSnapshotMs = DateTime.now().millisecondsSinceEpoch;
    _role = role ?? 'solo';
    _resetWindow();
    _resetSessionAggregates();
  }

  static void _resetWindow() {
    _winFrames = 0; _winBpmFrames = 0; _winBpmSum = 0;
    _winConfSum = 0; _winEnergySum = 0; _winRmsSum = 0;
    _winBands.fillRange(0, 6, 0.0);
    _winCentroidSum = 0; _winAgcSum = 0; _winBeatCount = 0;
    _winMusicConfSum = 0; _winOnsetDensitySum = 0; _winHprSum = 0;
    _winNoveltySum = 0; _winRmsRangeSum = 0;
    _winTransitionCount = 0; _winFadeFrames = 0;
    _winBeatStateCounts[0] = 0;
    _winBeatStateCounts[1] = 0;
    _winBeatStateCounts[2] = 0;
  }

  // ── Frame accumulation (~40 Hz, zero-alloc hot path) ──────────────────────

  /// Call on every [AnalyzedAudio] frame — works for both host and client roles.
  static void onAudioFrame(AnalyzedAudio audio) {
    if (!_optIn || _sessionId.isEmpty) return;
    _frameCount++;

    // Window accumulators (no allocations)
    _winFrames++;
    if (audio.bpm > 0) { _winBpmSum += audio.bpm; _winBpmFrames++; }
    _winConfSum += audio.bpmConfidence;
    _winEnergySum += audio.energyLevel;
    _winRmsSum += audio.raw.rms;
    final b = audio.raw.bands;
    for (int i = 0; i < 6 && i < b.length; i++) { _winBands[i] += b[i]; }
    _winCentroidSum += audio.spectralCentroid;
    _winAgcSum += audio.gainFactor;
    if (audio.isBeat) _winBeatCount++;

    // Context metrics accumulation (AudioContextTracker outputs)
    _winMusicConfSum += audio.musicConfidence;
    _winOnsetDensitySum += audio.onsetDensity;
    _winHprSum += audio.hpr;
    _winNoveltySum += audio.spectralNovelty;
    _winRmsRangeSum += audio.rmsDynamicRange;
    if (audio.transitionEvent) _winTransitionCount++;
    if (audio.fadingOut) _winFadeFrames++;
    // Beat state histogram: 0=locked, 1=drifting, 2=searching
    _winBeatStateCounts[audio.beatClockState.index.clamp(0, 2)]++;
    if (audio.recommendedEffect != null) {
      _winLastRecommended = audio.recommendedEffect!.name;
    }

    // Session-level roll-up (for post-session summary row)
    _sessAllFrames++;
    _sessMusicConfSum += audio.musicConfidence;
    _sessOnsetDensitySum += audio.onsetDensity;
    _sessHprSum += audio.hpr;
    _sessNoveltySum += audio.spectralNovelty;
    if (audio.spectralNovelty > _sessPeakNovelty) {
      _sessPeakNovelty = audio.spectralNovelty;
    }
    if (audio.transitionEvent) _sessTransitionCount++;
    if (audio.fadingOut) _sessFadeFrames++;
    if (audio.recommendedEffect != null) {
      final name = audio.recommendedEffect!.name;
      _sessRecommendedHistogram[name] =
          (_sessRecommendedHistogram[name] ?? 0) + 1;
      // Count actual effect switches (rising edge of recommendation change).
      if (_prevRecommendedEffect != audio.recommendedEffect) {
        if (_prevRecommendedEffect != null) _sessEffectSwitches++;
        _prevRecommendedEffect = audio.recommendedEffect;
      }
    }

    // Flush snapshot every 2 s, hard cap at 150 rows (5 min of data)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastSnapshotMs >= 2000 && _snapshots.length < 150) {
      _flushWindow(nowMs);
    }
  }

  static void _flushWindow(int nowMs) {
    if (_winFrames == 0) return;
    final n = _winFrames.toDouble();
    final tS = _sessionStart != null
        ? (nowMs - _sessionStart!.millisecondsSinceEpoch) ~/ 1000
        : 0;
    // Dominant beat state in this window (0=locked, 1=drifting, 2=searching)
    int dominantBeatState = 0;
    for (int i = 1; i < 3; i++) {
      if (_winBeatStateCounts[i] > _winBeatStateCounts[dominantBeatState]) {
        dominantBeatState = i;
      }
    }
    _snapshots.add({
      't_s': tS,
      'bpm': _r1(_winBpmFrames > 0 ? _winBpmSum / _winBpmFrames : 0.0),
      'bpm_conf': _r3(_winConfSum / n),
      'is_beat_pct': _r3(_winBeatCount / n),
      'energy': _r3(_winEnergySum / n),
      'rms': _r3(_winRmsSum / n),
      'bands': [for (int i = 0; i < 6; i++) _r3(_winBands[i] / n)],
      'centroid': _r3(_winCentroidSum / n),
      'agc_gain': _r3(_winAgcSum / n),
      // Context metrics (AudioContextTracker) — enable retrospective analysis
      // of effect-switching quality on vocal/ambient/quiet music.
      'music_conf': _r3(_winMusicConfSum / n),
      'onset_density': _r3(_winOnsetDensitySum / n),
      'hpr': _r3(_winHprSum / n),
      'novelty': _r3(_winNoveltySum / n),
      'rms_range': _r3(_winRmsRangeSum / n),
      'transitions': _winTransitionCount,
      'fade_pct': _r3(_winFadeFrames / n),
      'beat_state': dominantBeatState,
      if (_winLastRecommended.isNotEmpty) 'effect_rec': _winLastRecommended,
    });
    _lastSnapshotMs = nowMs;
    _resetWindow();
  }

  // ── Session end ────────────────────────────────────────────────────────────

  /// Fire-and-forget at the end of a session (safe to call from dispose).
  ///
  /// [packetLossCount] and [totalPackets] are only meaningful for clients;
  /// pass both as 0 for solo / host sessions.
  static Future<void> stopSession({
    int packetLossCount = 0,
    int totalPackets = 0,
  }) async {
    if (!_optIn || _sessionId.isEmpty) return;
    final sid = _sessionId;

    // Flush remaining window data
    if (_winFrames > 0) _flushWindow(DateTime.now().millisecondsSinceEpoch);

    // Build session-level summary (AudioContextTracker aggregates).
    // These enable cross-session analysis of effect-switching quality.
    final Map<String, dynamic> summary = _buildSessionSummary();

    // Send DSP time series + session summary in a single upsert
    if (_snapshots.isNotEmpty) {
      await SupabaseService.sendBetaDspBatch(
        sessionId: sid,
        snapshots: List.from(_snapshots),
        role: _role,
        packetLossCount: packetLossCount,
        totalPackets: totalPackets,
        summary: summary,
      );
      _snapshots.clear();
    }

    _resetSessionAggregates();
  }

  /// Build the compact session summary sent to Supabase at session end.
  /// Contains aggregate context metrics used to evaluate the auto-effect
  /// selector's behaviour on real-world material.
  static Map<String, dynamic> _buildSessionSummary() {
    final n = _sessAllFrames > 0 ? _sessAllFrames.toDouble() : 1.0;
    return {
      'frames': _sessAllFrames,
      'music_conf_avg': _r3(_sessMusicConfSum / n),
      'onset_density_avg': _r3(_sessOnsetDensitySum / n),
      'hpr_avg': _r3(_sessHprSum / n),
      'novelty_avg': _r3(_sessNoveltySum / n),
      'novelty_peak': _r3(_sessPeakNovelty),
      'transitions': _sessTransitionCount,
      'fade_pct': _r3(_sessFadeFrames / n),
      'effect_switches': _sessEffectSwitches,
      'effect_histogram': Map<String, int>.from(_sessRecommendedHistogram),
    };
  }

  static void _resetSessionAggregates() {
    _sessAllFrames = 0;
    _sessMusicConfSum = 0;
    _sessOnsetDensitySum = 0;
    _sessHprSum = 0;
    _sessNoveltySum = 0;
    _sessPeakNovelty = 0;
    _sessTransitionCount = 0;
    _sessFadeFrames = 0;
    _sessEffectSwitches = 0;
    _sessRecommendedHistogram.clear();
    _prevRecommendedEffect = null;
  }

  // ── Rating ─────────────────────────────────────────────────────────────────

  /// Returns true if a post-session rating prompt should be shown.
  /// Requires opt-in, an active session ID, and at least 10 frames of data
  /// (prevents showing the prompt for accidental/very short sessions).
  static bool get shouldShowRating =>
      _optIn && _sessionId.isNotEmpty && _frameCount > 10;

  /// Send a star rating (1–5) with optional free-text comment.
  static Future<void> sendRating(int rating, {String? comment}) async {
    if (_sessionId.isEmpty) return;
    await SupabaseService.sendSessionRating(
      sessionId: _sessionId,
      rating: rating,
      comment: comment,
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  static double _r1(double v) => (v * 10).roundToDouble() / 10;
  static double _r3(double v) => (v * 1000).roundToDouble() / 1000;
}
