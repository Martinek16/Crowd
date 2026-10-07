import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_features.dart';

void main() {
  // Float32 has ~7 decimal digits of precision — use relaxed epsilon.
  const eps = 1e-5;

  AudioFeatures makeFeatures({
    double env = 0.5,
    double onset = 0.3,
    List<double>? bands,
    double rms = 0.4,
    double peak = 0.8,
    double centroid = 0.6,
  }) {
    return AudioFeatures(
      env: env,
      onset: onset,
      bands: bands ?? [0.1, 0.2, 0.3, 0.4, 0.5, 0.6],
      rms: rms,
      peak: peak,
      timestamp: 0,
      spectralCentroid: centroid,
    );
  }

  group('AudioFeatures wire format — 44 bytes', () {
    test('toRawBytes produces exactly 44 bytes', () {
      final f = makeFeatures();
      expect(f.toRawBytes().length, 44);
    });

    test('toRawBytesInto writes 44 bytes into pre-allocated buffer', () {
      final f = makeFeatures();
      final buf = Uint8List(61); // SyncTick size — larger than needed
      f.toRawBytesInto(buf);
      // toRawBytes() and toRawBytesInto() must produce same first 44 bytes
      final direct = f.toRawBytes();
      for (int i = 0; i < 44; i++) {
        expect(buf[i], direct[i], reason: 'byte $i differs');
      }
    });

    test('fromRawBytes roundtrip preserves all fields', () {
      final original = makeFeatures();
      final bytes = original.toRawBytes();
      final restored = AudioFeatures.fromRawBytes(bytes);

      expect(restored.env, closeTo(original.env, eps));
      expect(restored.onset, closeTo(original.onset, eps));
      expect(restored.rms, closeTo(original.rms, eps));
      expect(restored.peak, closeTo(original.peak, eps));
      expect(restored.spectralCentroid, isNotNull);
      expect(restored.spectralCentroid!, closeTo(original.spectralCentroid!, eps));

      for (int i = 0; i < 6; i++) {
        expect(
          restored.bands[i],
          closeTo(original.bands[i], eps),
          reason: 'band[$i] differs',
        );
      }
    });

    test('fromRawBytes with all-zero bytes returns zero features', () {
      final f = AudioFeatures.fromRawBytes(Uint8List(44));
      expect(f.env, 0.0);
      expect(f.onset, 0.0);
      expect(f.rms, 0.0);
      expect(f.peak, 0.0);
      expect(f.bands, List.filled(6, 0.0));
    });

    test('fromRawBytes returns zero features when bytes < 44', () {
      final f = AudioFeatures.fromRawBytes(Uint8List(43));
      expect(f.env, 0.0);
      expect(f.rms, 0.0);
    });

    test('fromRawBytes with empty bytes returns zero features', () {
      final f = AudioFeatures.fromRawBytes(Uint8List(0));
      expect(f.env, 0.0);
    });

    test('wire format layout: env at offset 0, onset at 4, bands at 8..32', () {
      const f = AudioFeatures(
        env: 1.0,
        onset: 2.0,
        bands: [3.0, 4.0, 5.0, 6.0, 7.0, 8.0],
        rms: 9.0,
        peak: 10.0,
        timestamp: 0,
        spectralCentroid: 11.0,
      );
      final bytes = f.toRawBytes();
      final floats = Float32List.sublistView(bytes);
      expect(floats[0], closeTo(1.0, eps));  // env
      expect(floats[1], closeTo(2.0, eps));  // onset
      expect(floats[2], closeTo(3.0, eps));  // band0 sub_bass
      expect(floats[7], closeTo(8.0, eps));  // band5 treble
      expect(floats[8], closeTo(9.0, eps));  // rms
      expect(floats[9], closeTo(10.0, eps)); // peak
      expect(floats[10], closeTo(11.0, eps)); // centroid
    });

    test('missing spectralCentroid uses 0.5 default in wire format', () {
      final f = AudioFeatures(
        env: 0.0,
        onset: 0.0,
        bands: List.filled(6, 0.0),
        rms: 0.0,
        peak: 0.0,
        timestamp: 0,
        spectralCentroid: null,
      );
      final bytes = f.toRawBytes();
      final floats = Float32List.sublistView(bytes);
      expect(floats[10], closeTo(0.5, eps)); // default centroid
    });

    test('bands shorter than 6 pads with zeros', () {
      const f = AudioFeatures(
        env: 0.0,
        onset: 0.0,
        bands: [0.9, 0.8], // only 2 bands
        rms: 0.0,
        peak: 0.0,
        timestamp: 0,
      );
      final bytes = f.toRawBytes();
      final floats = Float32List.sublistView(bytes);
      expect(floats[2], closeTo(0.9, eps));
      expect(floats[3], closeTo(0.8, eps));
      expect(floats[4], 0.0);
      expect(floats[5], 0.0);
      expect(floats[6], 0.0);
      expect(floats[7], 0.0);
    });
  });

  group('AudioFeatures.fromMap', () {
    test('parses all fields correctly', () {
      final f = AudioFeatures.fromMap({
        'env': 0.5,
        'onset': 0.3,
        'bands': [0.1, 0.2, 0.3, 0.4, 0.5, 0.6],
        'rms': 0.4,
        'peak': 0.8,
        't': 12345,
        'spectralCentroid': 0.6,
        'spectralFlux': 0.7,
      });
      expect(f.env, 0.5);
      expect(f.onset, 0.3);
      expect(f.rms, 0.4);
      expect(f.peak, 0.8);
      expect(f.timestamp, 12345);
      expect(f.spectralCentroid, 0.6);
      expect(f.spectralFlux, 0.7);
      expect(f.bands.length, 6);
    });

    test('handles missing fields with safe defaults', () {
      final f = AudioFeatures.fromMap({});
      expect(f.env, 0.0);
      expect(f.onset, 0.0);
      expect(f.rms, 0.0);
      expect(f.peak, 0.0);
      expect(f.timestamp, 0);
      expect(f.spectralCentroid, isNull);
      expect(f.spectralFlux, isNull);
      expect(f.bands, List.filled(6, 0.0));
      expect(f.nativeKick, isNull, reason: 'no kick key = older build / iOS');
    });

    test('native kick (issue-31): int or double, kickAgeMs ignored', () {
      expect(AudioFeatures.fromMap({'kick': 0.42, 'kickAgeMs': 11}).nativeKick,
          0.42);
      expect(AudioFeatures.fromMap({'kick': 1}).nativeKick, 1.0);
      expect(AudioFeatures.fromMap({'kick': null}).nativeKick, isNull);
    });
  });

  group('AudioFeatures.bands3 helper', () {
    test('averages 6 bands into 3', () {
      final f = makeFeatures(bands: [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]);
      final b3 = f.bands3;
      expect(b3.length, 3);
      expect(b3[0], closeTo(0.1, eps)); // (0.0 + 0.2) / 2
      expect(b3[1], closeTo(0.5, eps)); // (0.4 + 0.6) / 2
      expect(b3[2], closeTo(0.9, eps)); // (0.8 + 1.0) / 2
    });

    test('clamps averaged values to [0, 1]', () {
      // Edge: bands that average above 1.0 are clamped
      final f = makeFeatures(bands: [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]);
      for (final v in f.bands3) {
        expect(v, lessThanOrEqualTo(1.0));
        expect(v, greaterThanOrEqualTo(0.0));
      }
    });

    test('returns original bands when fewer than 6', () {
      const f = AudioFeatures(
        env: 0,
        onset: 0,
        bands: [0.3, 0.5, 0.7],
        rms: 0,
        peak: 0,
        timestamp: 0,
      );
      expect(f.bands3, [0.3, 0.5, 0.7]);
    });
  });

  group('AudioFeatures.zero()', () {
    test('all numeric fields are zero', () {
      final f = AudioFeatures.zero();
      expect(f.env, 0.0);
      expect(f.onset, 0.0);
      expect(f.rms, 0.0);
      expect(f.peak, 0.0);
      expect(f.bands, List.filled(6, 0.0));
      expect(f.spectralCentroid, isNull);
    });
  });
}
