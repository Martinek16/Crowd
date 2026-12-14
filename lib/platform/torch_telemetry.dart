/// Pure-Dart aggregator for torch session telemetry (issue-128).
///
/// Summarises native `setTorch` → `onTorchModeChanged` (Android) /
/// `lockForConfiguration..unlock` (iOS) latency samples into p50/p95, plus
/// torch calls per minute and detected stuck/error counts.
///
/// Emitted once at session end via `SessionEventLogger.logTorchSummary` so the
/// next field session measures real hardware torch lead without changing
/// runtime behaviour.
class TorchTelemetry {
  TorchTelemetry._();

  /// Compute percentile [p] in `0..1` over a sorted copy of [samples] using
  /// nearest-rank interpolation. Returns `null` for an empty list.
  static double? percentile(List<double> samples, double p) {
    final valid = samples.where((v) => v.isFinite && v >= 0.0).toList();
    if (valid.isEmpty) return null;
    valid.sort();
    final clamped = p.clamp(0.0, 1.0);
    final idx = ((valid.length - 1) * clamped).round();
    return valid[idx];
  }

  /// Build the compact `torch_sum` telemetry map for a finished session.
  /// Returns an empty map when no torch calls occurred (non-Flash sessions).
  static Map<String, Object> buildSummary({
    required int calls,
    required int sessionDurationMs,
    required List<double> latenciesMs,
    required int nativeStuck,
    required int dartErrors,
    required int levelSteps,
  }) {
    if (calls <= 0 && latenciesMs.isEmpty && nativeStuck <= 0 && dartErrors <= 0) {
      return const <String, Object>{};
    }
    final durMin = sessionDurationMs > 0 ? sessionDurationMs / 60000.0 : 0.0;
    final cpm = durMin > 0.0 ? ((calls / durMin) * 10.0).round() / 10.0 : 0.0;
    final p50 = percentile(latenciesMs, 0.50);
    final p95 = percentile(latenciesMs, 0.95);
    final out = <String, Object>{
      't_calls': calls,
      't_cpm': cpm,
      't_stuck': nativeStuck + dartErrors,
      't_steps': levelSteps,
    };
    if (p50 != null && p95 != null) {
      out['t_lat_n'] = latenciesMs.where((v) => v.isFinite && v >= 0.0).length;
      out['t_lat_p50'] = (p50 * 10.0).round() / 10.0;
      out['t_lat_p95'] = (p95 * 10.0).round() / 10.0;
    }
    return out;
  }
}
