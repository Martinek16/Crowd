import 'dart:typed_data';

/// Audio feature data extracted from microphone input.
///
/// All values are normalized to the range [0, 1] for consistent use in visuals.
class AudioFeatures {
  /// Smoothed energy envelope (attack/release filtered).
  final double env;

  /// Onset/transient indicator (combined envelope delta + spectral flux).
  /// Spikes when there's a sudden attack in the audio.
  final double onset;

  /// 6-band energy distribution: [sub_bass, bass, low_mid, mid, high_mid, treble].
  /// sub_bass: 20-60 Hz (kick drum isolation)
  /// bass: 60-250 Hz
  /// low_mid: 250-600 Hz
  /// mid: 600-2000 Hz
  /// high_mid: 2-6 kHz
  /// treble: 6-20 kHz
  /// Each value is 0..1.
  final List<double> bands;

  /// Root-mean-square energy level.
  final double rms;

  /// Peak amplitude in the current frame.
  final double peak;

  /// Timestamp in milliseconds since epoch.
  final int timestamp;

  /// Spectral centroid — brightness of sound, computed on raw FFT bins.
  /// 0.0 = bass heavy, 1.0 = treble heavy. Log-normalized.
  /// Null if not available (legacy 3-band path).
  final double? spectralCentroid;

  /// Spectral flux — half-wave rectified change in spectrum.
  /// More robust onset detection in reverberant environments.
  /// Null if not available.
  final double? spectralFlux;

  // ── Native tempo fields (populated by native DSP, null on older builds) ──

  /// Native resonant filter bank tempo estimate (BPM). 0 = not yet detected.
  /// More stable than Dart IOI histogram — works during musical breakdowns.
  final double? nativeTempoBpm;

  /// Native tempo confidence (0–1). Low ≠ no tempo; may just be weak signal.
  final double? nativeTempoConf;

  /// Native PLL beat phase (0–1). Continuous oscillator — never freezes.
  /// 0.0 = on the beat, 0.5 = halfway between beats.
  final double? nativeBeatPhase;

  /// Beat event from native PLL (not IOI-driven). Reliable during breakdowns.
  final bool? nativeIsBeat;

  /// Mel-weighted OSF value (onset strength function). Replaces raw spectral
  /// flux for onset detection: bass/kick weighted 4× higher than hi-hat.
  final double? nativeOsf;

  /// Tempo-bank salience: winner score over the MEAN of all 29 resonators.
  /// Null on builds before 1.6.3. Pink noise ~1.1, speech ~1.8, an open-hat
  /// loop ~2.7, house ~4.1, a plain kick 10–21 — `nativeTempoConf` cannot make
  /// that split because it normalises against the active resonators only.
  final double? nativeSalience;

  /// Unclamped bass band (60–250 Hz) — telemetry only. bands[1] clamps to 1.0
  /// and saturates at loud venues; this keeps the true dynamic range.
  final double? nativeBassRaw;

  /// The native PLL's own tempo (60000 / period), 2026-09-26. Null on builds
  /// that do not publish it.
  final double? nativePllBpm;

  /// The native bank's raw winner and its confidence this hop (nb_v2
  /// telemetry, 2026-09-26). `nativeTempoBpm` is the smoothed output.
  final double? nativeBankBpm;
  final double? nativeBankConf;

  /// Native tempo staleness bit (native_stale_enabled builds, 2026-07-27):
  /// true when the resonator winner has not been re-blended (revalidated
  /// against live OSF) for > 8 s. Null on older builds or while the flag is
  /// dark — the BPM source arbiter then falls back to its local freshness
  /// heuristic.
  final bool? nativeTempoStale;

  // ── Beat This! Live (INT8 ONNX, issue-140, dark native_btl_enabled) ──────
  final double? btlBpm;
  final double? btlConf;
  final double? btlBeatAgeMs;
  final double? btlDownAgeMs;
  final double? btlRunMs;

  // ── 8x Decimation Harmonic Branch (issue-145 Phase 2, 10 Hz) ─────────────
  final double harmonicFlux;
  final double chromaEntropy;

  const AudioFeatures({
    required this.env,
    required this.onset,
    required this.bands,
    required this.rms,
    required this.peak,
    required this.timestamp,
    this.spectralCentroid,
    this.spectralFlux,
    this.nativeTempoBpm,
    this.nativeTempoConf,
    this.nativeBeatPhase,
    this.nativeIsBeat,
    this.nativeOsf,
    this.nativeSalience,
    this.nativeBassRaw,
    this.nativePllBpm,
    this.nativeBankBpm,
    this.nativeBankConf,
    this.nativeTempoStale,
    this.btlBpm,
    this.btlConf,
    this.btlBeatAgeMs,
    this.btlDownAgeMs,
    this.btlRunMs,
    this.harmonicFlux = 0.0,
    this.chromaEntropy = 0.0,
  });

  factory AudioFeatures.fromMap(Map<dynamic, dynamic> map) {
    return AudioFeatures(
      env: (map['env'] as num?)?.toDouble() ?? 0.0,
      onset: (map['onset'] as num?)?.toDouble() ?? 0.0,
      bands: _parseBands(map['bands'] as List<dynamic>?),
      rms: (map['rms'] as num?)?.toDouble() ?? 0.0,
      peak: (map['peak'] as num?)?.toDouble() ?? 0.0,
      timestamp: (map['t'] as num?)?.toInt() ?? 0,
      spectralCentroid: (map['spectralCentroid'] as num?)?.toDouble(),
      spectralFlux: (map['spectralFlux'] as num?)?.toDouble(),
      nativeTempoBpm: (map['nativeTempoBpm'] as num?)?.toDouble(),
      nativeTempoConf: (map['nativeTempoConf'] as num?)?.toDouble(),
      nativeBeatPhase: (map['nativeBeatPhase'] as num?)?.toDouble(),
      nativeIsBeat: map['nativeIsBeat'] as bool?,
      nativeOsf: (map['nativeOsf'] as num?)?.toDouble(),
      nativeSalience: (map['nativeSalience'] as num?)?.toDouble(),
      nativeBassRaw: (map['bassRaw'] as num?)?.toDouble(),
      nativePllBpm: (map['pllBpm'] as num?)?.toDouble(),
      nativeBankBpm: (map['bankBpm'] as num?)?.toDouble(),
      nativeBankConf: (map['bankConf'] as num?)?.toDouble(),
      nativeTempoStale: map['nativeTempoStale'] as bool?,
      btlBpm: (map['btlBpm'] as num?)?.toDouble(),
      btlConf: (map['btlConf'] as num?)?.toDouble(),
      btlBeatAgeMs: (map['btlBeatAgeMs'] as num?)?.toDouble(),
      btlDownAgeMs: (map['btlDownAgeMs'] as num?)?.toDouble(),
      btlRunMs: (map['btlRunMs'] as num?)?.toDouble(),
      harmonicFlux: (map['harmonicFlux'] as num?)?.toDouble() ?? 0.0,
      chromaEntropy: (map['chromaEntropy'] as num?)?.toDouble() ?? 0.0,
    );
  }

  /// Parse 6-band list from a dynamic list, avoiding intermediate Iterable allocation.
  static List<double> _parseBands(List<dynamic>? raw) {
    if (raw == null || raw.isEmpty) {
      return const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    }
    final len = raw.length;
    return [
      (raw[0] as num).toDouble(),
      len > 1 ? (raw[1] as num).toDouble() : 0.0,
      len > 2 ? (raw[2] as num).toDouble() : 0.0,
      len > 3 ? (raw[3] as num).toDouble() : 0.0,
      len > 4 ? (raw[4] as num).toDouble() : 0.0,
      len > 5 ? (raw[5] as num).toDouble() : 0.0,
    ];
  }

  /// Silent/zero features for initialization.
  factory AudioFeatures.zero() {
    return AudioFeatures(
      env: 0.0,
      onset: 0.0,
      bands: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      rms: 0.0,
      peak: 0.0,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Helper to get 3-band summary [low, mid, high] for backward compatibility.
  /// low = sub_bass + bass, mid = low_mid + mid, high = high_mid + treble.
  List<double> get bands3 {
    if (bands.length < 6) return bands;
    return [
      ((bands[0] + bands[1]) / 2).clamp(0.0, 1.0),
      ((bands[2] + bands[3]) / 2).clamp(0.0, 1.0),
      ((bands[4] + bands[5]) / 2).clamp(0.0, 1.0),
    ];
  }

  /// Serialize to raw bytes for high-frequency sync (UDP).
  /// Format [44 bytes]: [Env:F32][Onset:F32][Band0-5:F32×6][RMS:F32][Peak:F32][Centroid:F32]
  Uint8List toRawBytes() {
    final list = Float32List(11);
    _writeFloats(list);
    return list.buffer.asUint8List();
  }

  /// Zero-allocation variant — writes 44 bytes into [dest] starting at offset 0.
  /// [dest] must have length ≥ 44.
  void toRawBytesInto(Uint8List dest) {
    final view = Float32List.sublistView(dest, 0, 44);
    _writeFloats(view);
  }

  void _writeFloats(Float32List list) {
    list[0] = env;
    list[1] = onset;
    final blen = bands.length;
    for (int i = 0; i < 6; i++) {
      list[2 + i] = i < blen ? bands[i] : 0.0;
    }
    list[8] = rms;
    list[9] = peak;
    list[10] = spectralCentroid ?? 0.5;
  }

  /// Parse from raw bytes. Expects the current 44-byte format.
  static AudioFeatures fromRawBytes(Uint8List bytes) {
    if (bytes.length < 44) return AudioFeatures.zero();
    // Use ByteData.getFloat32 rather than Float32List.sublistView: the latter
    // requires the byte view to start at a 4-byte-aligned offset, but UDP
    // payloads arrive as sub-views at arbitrary offsets (binary_protocol
    // strips a 7-byte header), which would throw. getFloat32 has no alignment
    // requirement. Each field is sanitized — a malformed or hostile packet
    // could carry NaN/Inf which would silently poison the render pipeline.
    final view = ByteData.sublistView(bytes);
    double f(int offset) {
      final v = view.getFloat32(offset, Endian.little);
      if (v.isNaN || v.isInfinite) return 0.0;
      return v.clamp(0.0, 1.0);
    }
    return AudioFeatures(
      env: f(0),
      onset: f(4),
      bands: [f(8), f(12), f(16), f(20), f(24), f(28)],
      rms: f(32),
      peak: f(36),
      spectralCentroid: f(40),
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  String toString() {
    return 'AudioFeatures(env: ${env.toStringAsFixed(2)}, '
        'onset: ${onset.toStringAsFixed(2)}, '
        'bands: ${bands.map((b) => b.toStringAsFixed(2)).toList()}, '
        'rms: ${rms.toStringAsFixed(2)}, '
        'peak: ${peak.toStringAsFixed(2)}, '
        'centroid: ${spectralCentroid?.toStringAsFixed(2) ?? "n/a"})';
  }
}
