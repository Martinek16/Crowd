/// Colour decision → rendered frame, measured on the device (2026-09-30).
///
/// Replaces the eval's unmeasured 35 ms "decision to screen" constant. Why not
/// Android `Window.FrameMetrics`: Flutter draws into its own SurfaceView, and
/// FrameMetrics only reports the Android view tree's frames, which do not
/// contain Flutter's pixels. Flutter's own `FrameTiming` does: for every frame
/// it gives the build start (engine clock) and the rasterizer finish in wall
/// time. A decision belongs to the first frame whose build starts after it, and
/// its latency is that frame's raster finish minus the decision.
///
/// What this does NOT see: raster finish → scan-out (the compositor takes the
/// buffer at the next vsync; reported as one refresh period next to the
/// samples) and the panel's own response (a documented constant in
/// tools/eval/scoring.json). Pure Dart; times come in, nothing reads a clock.
class DisplayLatencyMeter {
  /// A decision older than this with no frame is dropped (screen not drawing).
  static const int staleUs = 1000000;
  static const int maxPending = 64;

  final List<int> _pending = [];
  final List<int> _samplesUs = [];
  final List<int> _ageMs = [];

  /// How old the audio frame was when the decision was made: decision wall
  /// time minus the frame's (capture-compensated) timestamp. Capture latency
  /// the timestamp does not cover + native → Dart delivery. The part of the
  /// path before the frame the display samples above cannot see.
  void frameAge(int ms) {
    if (ms >= 0 && ms <= 2000) _ageMs.add(ms);
  }

  /// Median and 95th percentile of [frameAge], ms, or null.
  ({double p50, double p95})? ageStats() {
    if (_ageMs.isEmpty) return null;
    final s = List<int>.of(_ageMs)..sort();
    double at(double q) => s[((s.length - 1) * q).round()].toDouble();
    return (p50: at(0.5), p95: at(0.95));
  }

  /// Wall-clock µs (DateTime.now().microsecondsSinceEpoch) of a colour decision.
  void decision(int wallUs) {
    if (_pending.length < maxPending) _pending.add(wallUs);
  }

  /// One rendered frame. [buildStartWallUs] / [rasterFinishWallUs] in wall µs.
  void frame({required int buildStartWallUs, required int rasterFinishWallUs}) {
    while (_pending.isNotEmpty && _pending.first <= buildStartWallUs) {
      final d = _pending.removeAt(0);
      final lat = rasterFinishWallUs - d;
      if (lat >= 0 && lat <= staleUs) _samplesUs.add(lat);
    }
  }

  int get samples => _samplesUs.length;

  /// Median and 95th percentile in ms, or null without samples.
  ({double p50, double p95})? stats() {
    if (_samplesUs.isEmpty) return null;
    final s = List<int>.of(_samplesUs)..sort();
    double at(double q) => s[((s.length - 1) * q).round()] / 1000.0;
    return (p50: at(0.5), p95: at(0.95));
  }
}
