// Field-trace audio → a 48 kHz WAV that tools/native_sim.dart can run
// (2026-09-26). The phone writes audio_<n>.pcm (s16le mono, 16 kHz) with an
// audio_<n>.json sidecar holding the wall-clock time of its first sample; see
// AudioTrace in AudioReactivePlugin.kt.
//
//   dart run tools/field_audio_to_wav.dart <dir with audio_*.pcm> <out.wav>
//
// Files are placed on one timeline by their t0_ms (a gap becomes silence), and
// upsampled ×3 by linear interpolation: native_sim assumes the plugin's 48 kHz
// FFT. Content above 7 kHz is gone (the phone low-passes before decimating),
// which the bank does not need; the OSF loses its top octave.
// `<out>.json` gets the t0_ms of the first sample, to align with the feature
// trace (its `t`, before capture-latency compensation).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('usage: field_audio_to_wav.dart <dir> <out.wav>');
    exit(2);
  }
  final dir = Directory(args[0]);
  final parts = <(int, int, int, Uint8List)>[]; // index, t0, rate, pcm
  for (final f in dir.listSync().whereType<File>()) {
    final m = RegExp(r'audio_(\d+)\.pcm$').firstMatch(f.path);
    if (m == null) continue;
    final side = File(f.path.replaceAll('.pcm', '.json'));
    if (!side.existsSync()) continue;
    final j = jsonDecode(side.readAsStringSync()) as Map<String, dynamic>;
    parts.add((int.parse(m.group(1)!), (j['t0_ms'] as num).toInt(),
        (j['rate'] as num).toInt(), f.readAsBytesSync()));
  }
  if (parts.isEmpty) {
    stderr.writeln('no audio_*.pcm with sidecars in ${dir.path}');
    exit(1);
  }
  parts.sort((a, b) => a.$1.compareTo(b.$1));
  final rate = parts.first.$3;
  final t0 = parts.first.$2;
  final lastEnd = parts.last.$2 +
      (parts.last.$4.length ~/ 2) * 1000 ~/ rate;
  final total = ((lastEnd - t0) * rate ~/ 1000) + 1;
  final src = Int16List(total);
  for (final (_, t, _, pcm) in parts) {
    final at = (t - t0) * rate ~/ 1000;
    final v = ByteData.sublistView(pcm);
    for (var i = 0; i < pcm.length ~/ 2 && at + i < total; i++) {
      src[at + i] = v.getInt16(i * 2, Endian.little);
    }
  }
  const up = 3;
  final n = total * up;
  final out = ByteData(44 + n * 2);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      out.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  out.setUint32(4, 36 + n * 2, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  out.setUint32(16, 16, Endian.little);
  out.setUint16(20, 1, Endian.little);
  out.setUint16(22, 1, Endian.little);
  out.setUint32(24, rate * up, Endian.little);
  out.setUint32(28, rate * up * 2, Endian.little);
  out.setUint16(32, 2, Endian.little);
  out.setUint16(34, 16, Endian.little);
  str(36, 'data');
  out.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < total; i++) {
    final a = src[i], b = i + 1 < total ? src[i + 1] : src[i];
    for (var k = 0; k < up; k++) {
      out.setInt16(44 + (i * up + k) * 2, a + ((b - a) * k) ~/ up,
          Endian.little);
    }
  }
  File(args[1]).writeAsBytesSync(out.buffer.asUint8List());
  File('${args[1]}.json').writeAsStringSync(jsonEncode({'t0_ms': t0}));
  stdout.writeln('${args[1]}: ${(total / rate).toStringAsFixed(1)} s, '
      '${parts.length} files, t0_ms $t0');
}
