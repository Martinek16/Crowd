/// In-app loopback latency self-calibration (2026-07-07).
///
/// The native side ("calibrateLatency" on crowd/audio_reactive) plays 12
/// jittered tone bursts through the speaker, timestamps each burst's DAC
/// presentation time via AudioTrack.getTimestamp (±1 ms, same method as the
/// Android CTS loopback test) and detects the bursts in this app's own mic
/// capture. Each raw sample is the TRUE end-to-end input latency:
///   sound exists at the speaker → the app holds the audio data.
///
/// The pipeline already compensates its timestamps by the HAL-reported input
/// latency (AudioRecord.getTimestamp in updateCaptureLatency), so the value
/// worth persisting is the UNREPORTED remainder:
///   offset = median(loopback) − halLatency
/// On an honest device offset ≈ 0 and calibration changes nothing; a device
/// whose HAL under-reports gets its fire lead advanced by exactly the hidden
/// amount. The offset feeds SwapEffect.calibrationLatencyLeadMs (kill switch
/// se_lat_cal_enabled) — the goff closed loop cannot see this error because
/// grid and onsets shift together, so a constant lead term is the only place
/// it can be corrected.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pure statistics over the raw per-click latency samples — kept free of
/// platform channels so the whole decision logic is unit-testable.
class LatencyCalibrationStats {
  const LatencyCalibrationStats({
    required this.medianMs,
    required this.spreadMs,
    required this.kept,
    required this.played,
    required this.halLatencyMs,
    required this.ok,
  });

  /// Median loopback latency after outlier rejection (ms).
  final double medianMs;

  /// Robust spread of the kept samples (1.4826 × MAD, ≈ σ for normal noise).
  final double spreadMs;

  /// Samples surviving outlier rejection.
  final int kept;

  /// Clicks played by the native side.
  final int played;

  /// HAL-reported input latency during calibration (ms), -1 if unavailable.
  final double halLatencyMs;

  /// True when the measurement is trustworthy enough to persist.
  final bool ok;

  /// Unreported input latency = what the fire lead must additionally cover.
  /// A missing HAL estimate means the live pipeline compensates by 0 as
  /// well, so the full measured latency is unreported.
  double get offsetMs => medianMs - (halLatencyMs > 0 ? halLatencyMs : 0.0);

  /// Quality gates: enough clean detections, tight agreement between clicks
  /// and a physically plausible median. A noisy room or muted speaker fails
  /// here instead of poisoning the persisted offset.
  factory LatencyCalibrationStats.fromSamples(
    List<double> samples, {
    required int played,
    double halLatencyMs = -1.0,
    int minKept = 6,
    double maxSpreadMs = 15.0,
  }) {
    final finite =
        samples.where((s) => s.isFinite && s > 0 && s < 500).toList()..sort();
    if (finite.length < minKept) {
      return LatencyCalibrationStats(
        medianMs: 0,
        spreadMs: 0,
        kept: finite.length,
        played: played,
        halLatencyMs: halLatencyMs,
        ok: false,
      );
    }
    final med = _median(finite);
    final absDev = finite.map((s) => (s - med).abs()).toList()..sort();
    final mad = _median(absDev);
    // Reject beyond 3 robust sigmas, but never tighter than ±12 ms — with a
    // very tight MAD a single normal scheduling wobble must not be dropped.
    final tol = (3 * 1.4826 * mad).clamp(12.0, double.infinity);
    final keptList = finite.where((s) => (s - med).abs() <= tol).toList();
    final keptMed = _median(keptList);
    final keptDev = keptList.map((s) => (s - keptMed).abs()).toList()..sort();
    final spread = 1.4826 * _median(keptDev);
    final ok = keptList.length >= minKept &&
        spread <= maxSpreadMs &&
        keptMed >= 5.0 &&
        keptMed <= 400.0;
    return LatencyCalibrationStats(
      medianMs: keptMed,
      spreadMs: spread,
      kept: keptList.length,
      played: played,
      halLatencyMs: halLatencyMs,
      ok: ok,
    );
  }

  static double _median(List<double> sorted) {
    if (sorted.isEmpty) return 0;
    final n = sorted.length;
    return n.isOdd ? sorted[n ~/ 2] : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
  }
}

/// Persistence for the last good calibration. Only [offsetMs] is consumed by
/// the show; the rest is kept for diagnostics.
abstract final class LatencyCalibrationStore {
  static const _prefsKey = 'latency_cal_v1';

  static Future<void> save(LatencyCalibrationStats stats) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'offsetMs': stats.offsetMs,
          'medianMs': stats.medianMs,
          'halMs': stats.halLatencyMs,
          'spreadMs': stats.spreadMs,
          'kept': stats.kept,
          'atMs': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    } catch (_) {
      // Persist failures are non-fatal — the user can recalibrate.
    }
  }

  /// The persisted unreported-latency offset (ms), 0 when never calibrated.
  static Future<double> loadOffsetMs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return 0;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final v = decoded['offsetMs'];
        if (v is num && v.isFinite) return v.toDouble();
      }
    } catch (_) {}
    return 0;
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }
}

/// Runs one native loopback pass and reduces it to [LatencyCalibrationStats].
class LatencyCalibrator {
  static const _channel = MethodChannel('crowd/audio_reactive');

  /// Returns the stats of the run, or throws [PlatformException] when the
  /// native side is busy (live capture running) or fails to open the mic.
  static Future<LatencyCalibrationStats> run() async {
    final res = await _channel.invokeMethod<Map<Object?, Object?>>(
      'calibrateLatency',
    );
    if (res == null || res['ok'] != true) {
      throw PlatformException(
        code: 'CAL_FAILED',
        message: (res?['error'] as String?) ?? 'unknown',
      );
    }
    final raw = res['samplesMs'];
    final samples = raw is List
        ? raw.whereType<num>().map((n) => n.toDouble()).toList()
        : const <double>[];
    return LatencyCalibrationStats.fromSamples(
      samples,
      played: (res['played'] as num?)?.toInt() ?? 0,
      halLatencyMs: (res['halLatencyMs'] as num?)?.toDouble() ?? -1.0,
    );
  }
}
