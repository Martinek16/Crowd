import 'dart:typed_data';
import '../audio/audio_analyzer.dart';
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

  // Snapshot buffer — flushed to Supabase at session end
  static final List<Map<String, dynamic>> _snapshots = [];

  // ── Control ────────────────────────────────────────────────────────────────

  /// Called when user toggles the beta improvement switch mid-session.
  static void setOptIn(bool v) => _optIn = v;

  /// Call at the start of every visualizer session.
  /// [optIn] is read once here; use [setOptIn] if the user toggles mid-session.
  static void startSession(String sessionId, {required bool optIn}) {
    _optIn = optIn;
    _sessionId = sessionId;
    _sessionStart = DateTime.now();
    _frameCount = 0;
    _snapshots.clear();
    _lastSnapshotMs = DateTime.now().millisecondsSinceEpoch;
    _resetWindow();
  }

  static void _resetWindow() {
    _winFrames = 0; _winBpmFrames = 0; _winBpmSum = 0;
    _winConfSum = 0; _winEnergySum = 0; _winRmsSum = 0;
    _winBands.fillRange(0, 6, 0.0);
    _winCentroidSum = 0; _winAgcSum = 0; _winBeatCount = 0;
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
    });
    _lastSnapshotMs = nowMs;
    _resetWindow();
  }

  // ── Session end ────────────────────────────────────────────────────────────

  /// Fire-and-forget at the end of a session (safe to call from dispose).
  ///
  /// [packetLossCount] and [totalPackets] are only meaningful for clients;
  /// pass both as 0 for solo / host sessions.
  static Future<void> stopSession() async {
    if (!_optIn || _sessionId.isEmpty) return;
    final sid = _sessionId;

    // Flush remaining window data
    if (_winFrames > 0) _flushWindow(DateTime.now().millisecondsSinceEpoch);

    // Send DSP time series in a single batch insert
    if (_snapshots.isNotEmpty) {
      await SupabaseService.sendBetaDspBatch(
        sessionId: sid,
        snapshots: List.from(_snapshots),
      );
      _snapshots.clear();
    }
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
