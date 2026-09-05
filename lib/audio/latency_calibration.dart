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
    this.detected = 0,
    this.reason = '',
    this.spreadOnlyFailure = false,
    this.debug = '',
  });

  /// Median loopback latency after outlier rejection (ms).
  final double medianMs;

  /// Robust spread of the kept samples (1.4826 × MAD, ≈ σ for normal noise).
  final double spreadMs;

  /// Samples surviving outlier rejection.
  final int kept;

  /// Clicks played by the native side.
  final int played;

  /// Onsets the native detector found in the recording. Far below [played]
  /// means the speaker was not heard; far above means the room was noisy.
  /// Healthy [detected] with [kept] at 0 points at the pairing, not the audio.
  final int detected;

  /// HAL-reported input latency during calibration (ms), -1 if unavailable.
  final double halLatencyMs;

  /// True when the measurement is trustworthy enough to persist.
  final bool ok;

  /// Which gate(s) refused the run, ready to show; empty when [ok].
  final String reason;

  /// Only the click-to-click agreement gate failed: enough clicks were
  /// detected and the median is a plausible latency, so the run is worth
  /// showing to a tester who can accept it by eye.
  final bool spreadOnlyFailure;

  /// Raw per-click nearest-onset deltas, for reading a failed run by eye:
  /// agreeing numbers mean the pairing gate is wrong, scattered numbers mean
  /// the detector is, and a short list means the mic never heard the speaker.
  final String debug;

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
    int detected = 0,
    double halLatencyMs = -1.0,
    int minKept = 6,
    double maxSpreadMs = 15.0,
    String debug = '',
  }) {
    final finite =
        samples.where((s) => s.isFinite && s > 0 && s < 500).toList()..sort();
    if (finite.length < minKept) {
      return LatencyCalibrationStats(
        medianMs: 0,
        spreadMs: 0,
        kept: finite.length,
        played: played,
        detected: detected,
        halLatencyMs: halLatencyMs,
        ok: false,
        reason: 'only ${finite.length}/$played clicks matched, need $minKept '
            '($detected onsets heard)',
        debug: debug,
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
    final tooFew = keptList.length < minKept;
    final tooWide = spread > maxSpreadMs;
    final implausible = keptMed < 5.0 || keptMed > 400.0;
    final fails = <String>[
      if (tooFew)
        'only ${keptList.length}/$played clicks kept (need $minKept)',
      if (tooWide)
        'clicks disagree by ±${spread.toStringAsFixed(1)} ms '
            '(max ${maxSpreadMs.toStringAsFixed(0)})',
      if (implausible)
        'median ${keptMed.toStringAsFixed(1)} ms is not a plausible latency',
    ];
    return LatencyCalibrationStats(
      medianMs: keptMed,
      spreadMs: spread,
      kept: keptList.length,
      played: played,
      detected: detected,
      halLatencyMs: halLatencyMs,
      ok: fails.isEmpty,
      reason: fails.join('; '),
      spreadOnlyFailure: tooWide && !tooFew && !implausible,
      debug: debug,
    );
  }

  /// Pairs played clicks with detected onsets (both in one timebase, ms) and
  /// returns one latency per click.
  ///
  /// A greedy left-to-right walk cannot do this: the first missed click makes
  /// every later detection pair with the wrong click, and the resulting
  /// samples still look like plausible latencies. Measured on a SM-G780G, that
  /// produced 254 ms ± 81 ms — a median inflated by mispairs, not a device
  /// property.
  ///
  /// Instead every (click, onset) delta votes into a [binMs] histogram; the
  /// heaviest bin plus its neighbours is the true lag, because only the real
  /// pairing repeats across clicks. Each click then keeps the single onset
  /// within [tolMs] of that consensus, so a missed click drops out and a stray
  /// noise burst is simply never voted for.
  static List<double> matchLatencies(
    List<double> clickMs,
    List<double> onsetMs, {
    double minMs = 3.0,
    // Just below the 380 ms minimum click spacing: a longer lag is
    // indistinguishable from the NEXT click arriving early, and voting for both
    // aliases lets the wrong one win.
    double maxMs = 370.0,
    double binMs = 5.0,
    double tolMs = 20.0,
  }) {
    final votes = <int, int>{};
    for (final c in clickMs) {
      for (final o in onsetMs) {
        final d = o - c;
        if (d < minMs || d > maxMs) continue;
        final b = (d / binMs).floor();
        votes[b] = (votes[b] ?? 0) + 1;
      }
    }
    if (votes.isEmpty) return const <double>[];
    var bestBin = 0;
    var bestScore = -1;
    votes.forEach((b, n) {
      // Score with the neighbours so a peak straddling a bin edge is not split.
      final score = n + (votes[b - 1] ?? 0) + (votes[b + 1] ?? 0);
      if (score > bestScore) {
        bestScore = score;
        bestBin = b;
      }
    });
    final centre = (bestBin + 0.5) * binMs;

    final out = <double>[];
    for (final c in clickMs) {
      double? best;
      for (final o in onsetMs) {
        final d = o - c;
        if (d < minMs || d > maxMs || (d - centre).abs() > tolMs) continue;
        if (best == null || (d - centre).abs() < (best - centre).abs()) {
          best = d;
        }
      }
      if (best != null) out.add(best);
    }
    return out;
  }

  /// Every click's delta to its NEAREST onset, unfiltered — the one view that
  /// separates the three ways this can fail. Agreeing numbers mean the pairing
  /// rejected a good run; scattered numbers mean the onset detector is at
  /// fault; a short list means the mic never heard the speaker.
  static String rawDeltas(List<double> clickMs, List<double> onsetMs) {
    if (clickMs.isEmpty || onsetMs.isEmpty) {
      return 'c=${clickMs.length} o=${onsetMs.length}';
    }
    final deltas = <int>[];
    for (final c in clickMs) {
      var best = onsetMs.first - c;
      for (final o in onsetMs) {
        if ((o - c).abs() < best.abs()) best = o - c;
      }
      deltas.add(best.round());
    }
    return 'o=${onsetMs.length} d=${deltas.join(",")}';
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
    final clicks = _msList(res['clickDacMs']);
    final onsets = _msList(res['onsetMs']);
    return LatencyCalibrationStats.fromSamples(
      LatencyCalibrationStats.matchLatencies(clicks, onsets),
      played: (res['played'] as num?)?.toInt() ?? 0,
      detected: (res['detected'] as num?)?.toInt() ?? 0,
      halLatencyMs: (res['halLatencyMs'] as num?)?.toDouble() ?? -1.0,
      debug: LatencyCalibrationStats.rawDeltas(clicks, onsets),
    );
  }

  static List<double> _msList(Object? raw) => raw is List
      ? raw.whereType<num>().map((n) => n.toDouble()).toList()
      : const <double>[];
}
