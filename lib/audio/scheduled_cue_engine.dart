import 'dart:typed_data';
import 'clock_sync.dart';

/// Scheduled cue payload representation for frame-perfect visual transitions.
///
/// Wire format: 22 bytes
/// - [0..8)   masterTimestampMs (u64): Master clock when packet was sent (for ClockSync)
/// - [8..16)  targetCueMs (u64): Master clock target instant when transition fires
/// - [16..18) bpmX10 (u16): Tempo * 10 (e.g. 1280 = 128.0 BPM) for coasting
/// - [18]     effectId (u8): Visualizer effect index (0=swap, 1=pulse, 2=strobe, etc.)
/// - [19]     paletteId (u8): Palette seed index
/// - [20..22) epoch (u16): Bumps whenever grid/show sequence changes
class ScheduledCue {
  static const int wireLength = 22;

  final int masterTimestampMs;
  final int targetCueMs;
  final double bpm;
  final int effectId;
  final int paletteId;
  final int epoch;

  const ScheduledCue({
    required this.masterTimestampMs,
    required this.targetCueMs,
    required this.bpm,
    required this.effectId,
    required this.paletteId,
    required this.epoch,
  });

  Uint8List toBytes() {
    final data = ByteData(wireLength);
    data.setUint64(0, masterTimestampMs, Endian.little);
    data.setUint64(8, targetCueMs, Endian.little);
    final clampedBpm = bpm.isFinite
        ? (bpm * 10.0).clamp(0.0, 65535.0).round()
        : 1200;
    data.setUint16(16, clampedBpm, Endian.little);
    data.setUint8(18, effectId);
    data.setUint8(19, paletteId);
    data.setUint16(20, epoch, Endian.little);
    return data.buffer.asUint8List();
  }

  static ScheduledCue? fromBytes(Uint8List bytes) {
    if (bytes.length < wireLength) return null;
    final data = ByteData.sublistView(bytes);
    final masterMs = data.getUint64(0, Endian.little);
    final targetMs = data.getUint64(8, Endian.little);
    final bpmX10 = data.getUint16(16, Endian.little);
    final effectId = data.getUint8(18);
    final paletteId = data.getUint8(19);
    final epoch = data.getUint16(20, Endian.little);

    return ScheduledCue(
      masterTimestampMs: masterMs,
      targetCueMs: targetMs,
      bpm: bpmX10 / 10.0,
      effectId: effectId,
      paletteId: paletteId,
      epoch: epoch,
    );
  }
}

/// Time-triggered cue execution engine.
///
/// Decouples visual effect timing from network packet arrival times.
/// Eliminates network jitter (5-100ms) by executing transitions at the exact
/// local time corresponding to the master's [ScheduledCue.targetCueMs].
class ScheduledCueEngine {
  /// Maximum duration to coast on grid when master packets cease arriving.
  /// Matches standard Grid / BarCadence coasting limit (4000 ms).
  static const int kMaxCoastMs = 4000;

  /// Tolerance for late-arriving packets where coasting has already stepped in.
  static const int kLateDropThresholdMs = 80;

  final ClockSync _clockSync;

  ScheduledCue? _currentCue;
  int _lastFiredEpoch = -1;
  int _lastFiredTargetMs = -1;
  int _lastCueRecvLocalMs = 0;

  // Coasting state when packets stop arriving
  double _lastBpm = 120.0;
  int _lastEffectId = 0;
  int _lastPaletteId = 0;
  int _coastNextLocalMs = 0;

  ScheduledCueEngine({ClockSync? clockSync}) : _clockSync = clockSync ?? ClockSync();

  ClockSync get clockSync => _clockSync;
  ScheduledCue? get currentCue => _currentCue;

  /// Ingest a newly arrived ScheduledCue packet from the wire.
  void onCueReceived(ScheduledCue cue, int localRecvMs) {
    // 1. Update clock synchronization via one-way master timestamp
    _clockSync.addOneWaySample(cue.masterTimestampMs, localRecvMs);

    // Guard against late-arriving cues where coasting already took over this beat
    if (_clockSync.ready) {
      final targetLocalMs = (cue.targetCueMs + _clockSync.offsetMs).round();
      if (localRecvMs - targetLocalMs > kLateDropThresholdMs &&
          cue.targetCueMs <= _lastFiredTargetMs) {
        // Already fired via coasting or previous cycle; do not re-queue
        return;
      }
    }

    _currentCue = cue;
    _lastCueRecvLocalMs = localRecvMs;
    if (cue.bpm > 0) _lastBpm = cue.bpm;
    _lastEffectId = cue.effectId;
    _lastPaletteId = cue.paletteId;
  }

  /// Emergency cancellation of pending and coasted cues (e.g. musical breakdown,
  /// sudden silence, acoustic drop, or stop command from the master console).
  ///
  /// Guarantees the visualizer immediately aborts pending scheduled flashes
  /// and ceases coasting until new cues arrive.
  void abortCue() {
    _currentCue = null;
    _coastNextLocalMs = 0;
  }

  /// Calculates milliseconds remaining until the scheduled cue fires.
  /// Returns null if no cue is pending or if the target instant has already passed.
  double? msUntilCue(int nowLocalMs) {
    if (_currentCue == null || !_clockSync.ready) return null;

    final targetLocalMs = _currentCue!.targetCueMs + _clockSync.offsetMs;
    final remaining = targetLocalMs - nowLocalMs;
    if (remaining < 0) return null;
    return remaining;
  }

  /// Evaluates whether a visual transition should trigger at the given [nowLocalMs] render frame.
  ///
  /// Returns a record `(shouldFire, effectId, paletteId)` when a transition boundary is crossed.
  /// Guaranteed to fire at most ONCE per unique scheduled cue.
  ({bool shouldFire, int effectId, int paletteId}) poll(int nowLocalMs) {
    if (_currentCue != null && _clockSync.ready) {
      final targetLocalMs = (_currentCue!.targetCueMs + _clockSync.offsetMs).round();

      // Trigger if we are at or past the target instant
      if (nowLocalMs >= targetLocalMs) {
        final isNew = _currentCue!.epoch != _lastFiredEpoch ||
            _currentCue!.targetCueMs > _lastFiredTargetMs;

        if (isNew) {
          _lastFiredEpoch = _currentCue!.epoch;
          _lastFiredTargetMs = _currentCue!.targetCueMs;

          // Prime coasting for next interval in case future packets drop
          final beatMs = 60000.0 / (_lastBpm > 0 ? _lastBpm : 120.0);
          _coastNextLocalMs = (targetLocalMs + beatMs).round();

          return (
            shouldFire: true,
            effectId: _currentCue!.effectId,
            paletteId: _currentCue!.paletteId,
          );
        }
      }
    }

    // Tier 3 Fallback: Coasting mode when network is starved
    if (_coastNextLocalMs > 0 && nowLocalMs >= _coastNextLocalMs) {
      // Check coasting timeout: stop coasting if network has been dead longer than kMaxCoastMs
      if (_lastCueRecvLocalMs > 0 && (nowLocalMs - _lastCueRecvLocalMs) > kMaxCoastMs) {
        _coastNextLocalMs = 0; // Cease coasting
        return (shouldFire: false, effectId: 0, paletteId: 0);
      }

      final beatMs = 60000.0 / (_lastBpm > 0 ? _lastBpm : 120.0);
      // Advance _lastFiredTargetMs in host time equivalent so late packets won't double-fire
      if (_clockSync.ready) {
        _lastFiredTargetMs = ((_coastNextLocalMs - _clockSync.offsetMs)).round();
      }

      while (_coastNextLocalMs <= nowLocalMs) {
        _coastNextLocalMs += beatMs.round();
      }
      return (
        shouldFire: true,
        effectId: _lastEffectId,
        paletteId: _lastPaletteId,
      );
    }

    return (shouldFire: false, effectId: 0, paletteId: 0);
  }

  void reset() {
    _currentCue = null;
    _lastFiredEpoch = -1;
    _lastFiredTargetMs = -1;
    _lastCueRecvLocalMs = 0;
    _coastNextLocalMs = 0;
    _clockSync.reset();
  }
}
