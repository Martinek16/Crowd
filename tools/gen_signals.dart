// Generates the reference test signals used by the on-device beat probe.
//
//   dart run tools/gen_signals.dart
//
// Writes 90 s, 44.1 kHz, 16-bit mono WAVs into tools/signals/. The files are
// deliberately not committed (see tools/signals/.gitignore) — regenerate them
// instead, the output is bit-deterministic.
//
// Every signal keeps the kick on the beat, so the probe's "% of swaps within
// +/-60 ms of a kick" is directly the share of swaps on the true beat. The
// off-beat content (open hat, bass) is what has historically pulled the grid
// half a beat out, which is why B1/B3 exist.

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

// 48 kHz, which is what AudioReactivePlugin captures at. The golden-file path
// adopts the WAV's rate rather than resampling, so matching it here keeps a
// file run and a microphone run on identical hop timing.
const _sampleRate = 48000;
const _seconds = 90;

void main() {
  final dir = Directory('tools/signals');
  dir.createSync(recursive: true);

  final signals = <String, Track>{
    'a1_128_accent': Track(128, (b) => [
          Hit.kick(b.beat, gain: b.beatInBar == 0 ? 1.0 : 0.6),
        ]),
    'a3_128_plain': Track(128, (b) => [Hit.kick(b.beat)]),
    'b1_128_openhat': Track(128, (b) => [
          Hit.kick(b.beat),
          Hit.openHat(b.beat + 0.5),
        ]),
    'b2_128_hats16': Track(128, (b) => [
          Hit.kick(b.beat),
          for (var i = 1; i < 4; i++) Hit.hat(b.beat + i * 0.25),
        ]),
    'b3_124_house': Track(124, (b) => [
          Hit.kick(b.beat),
          Hit.openHat(b.beat + 0.5),
          Hit.bass(b.beat + 0.5),
          if (b.beatInBar == 1 || b.beatInBar == 3) Hit.clap(b.beat),
        ]),
    'c1_140_plain': Track(140, (b) => [Hit.kick(b.beat)]),
    'c2_174_plain': Track(174, (b) => [Hit.kick(b.beat)]),
  };

  signals.forEach((name, track) {
    final path = '${dir.path}/$name.wav';
    final pcm = track.render();
    _assertKickBandIsOnTheBeat(name, track.bpm, pcm);
    File(path).writeAsBytesSync(_wav(pcm));
    stdout.writeln('$path  ${track.bpm} BPM  ${_seconds}s');
  });

  // Negative controls. A confirmation window widens what counts as evidence,
  // so the arms have to be shown material that must NOT lock as well as
  // material that must. Speech is generated separately (Windows SAPI) and
  // re-wrapped by [_tileWav] — it is the only one of the three with a real
  // spectral envelope.
  for (final e in <String, Float64List Function()>{
    'n1_silence': () => Float64List(_sampleRate * _seconds),
    'n2_pink': _pink,
  }.entries) {
    final path = '${dir.path}/${e.key}.wav';
    File(path).writeAsBytesSync(_wav(e.value()));
    stdout.writeln('$path  control  ${_seconds}s');
  }

  // Kept in a subdirectory: run_golden.sh globs *.wav in tools/signals and
  // would otherwise capture the raw 17 s source as a ninth signal.
  final speechSrc = File('${dir.path}/src/n3_speech_src.wav');
  if (speechSrc.existsSync()) {
    final path = '${dir.path}/n3_speech.wav';
    File(path).writeAsBytesSync(_wav(_tileWav(speechSrc.readAsBytesSync())));
    stdout.writeln('$path  control  ${_seconds}s');
  } else {
    stdout.writeln('${speechSrc.path} missing — skipping n3_speech');
  }
}

/// Voss-McCartney pink noise at a room-plausible level. Fixed seed so a
/// regenerated file is byte-identical.
Float64List _pink() {
  final rnd = Random(20260921);
  const rows = 16;
  final row = List<double>.filled(rows, 0.0);
  var running = 0.0;
  var counter = 0;
  final out = Float64List(_sampleRate * _seconds);
  for (var i = 0; i < out.length; i++) {
    counter++;
    for (var r = 0; r < rows; r++) {
      if (counter & (1 << r) != 0) {
        running -= row[r];
        row[r] = rnd.nextDouble() * 2 - 1;
        running += row[r];
        break;
      }
    }
    out[i] = (running / rows) * 0.60;
  }
  return out;
}

/// Reads the PCM of any 16-bit mono WAV (SAPI writes extra chunks, so the
/// `data` chunk is located rather than assumed at offset 44) and repeats it
/// until the standard length.
Float64List _tileWav(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  var at = 12;
  var start = -1;
  var len = 0;
  while (at + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(at, at + 4));
    final size = view.getUint32(at + 4, Endian.little);
    if (id == 'data') {
      start = at + 8;
      len = size;
      break;
    }
    at += 8 + size + (size.isOdd ? 1 : 0);
  }
  if (start < 0) throw StateError('no data chunk');
  final src = Float64List(len ~/ 2);
  for (var i = 0; i < src.length; i++) {
    src[i] = view.getInt16(start + i * 2, Endian.little) / 32767.0;
  }
  final out = Float64List(_sampleRate * _seconds);
  for (var i = 0; i < out.length; i++) {
    out[i] = src[i % src.length];
  }
  return out;
}

/// The probe detects a kick as a rise of bands 0+1. If the hats or the clap
/// leaked into that range, the probe would report a kick on the "and" and the
/// whole half-beat measurement would be meaningless. Check it here, once, on
/// the same evidence the probe uses: a low-passed envelope rise.
void _assertKickBandIsOnTheBeat(String name, int bpm, Float64List pcm) {
  const hop = 512; // ~11.6 ms, close to the app's frame rate
  final frames = pcm.length ~/ hop;
  final env = Float64List(frames);
  var lp = 0.0;
  for (var f = 0; f < frames; f++) {
    var sum = 0.0;
    for (var i = 0; i < hop; i++) {
      // One-pole low pass at ~180 Hz, then rectify: a stand-in for bands 0+1.
      lp += 0.025 * (pcm[f * hop + i] - lp);
      sum += lp.abs();
    }
    env[f] = sum / hop;
  }

  final beatFrames = _sampleRate * 60.0 / bpm / hop;
  var onBeat = 0.0;
  var offBeat = 0.0;
  for (var f = 1; f < frames; f++) {
    final rise = max(0.0, env[f] - env[f - 1]);
    final phase = (f / beatFrames) % 1.0;
    final dist = min(phase, 1 - phase);
    if (dist < 0.12) {
      onBeat += rise;
    } else if ((phase - 0.5).abs() < 0.12) {
      offBeat += rise;
    }
  }
  final ratio = offBeat > 0 ? onBeat / offBeat : double.infinity;
  // B3's off-beat bass is genuinely inside bands 0+1 — that is the point of the
  // signal. The bar is only against GROSS leakage, where the probe could no
  // longer tell the beat from the "and" at all. The analysis script separates
  // the two by rise amplitude, so a 3x margin is enough.
  if (ratio < 3.0) {
    throw StateError('$name: kick band rise is not on the beat '
        '(on=${onBeat.toStringAsFixed(1)} off=${offBeat.toStringAsFixed(1)}) '
        '— the off-beat voices leak into bands 0+1');
  }
  stdout.writeln('  kick-band on/off ratio ${ratio.toStringAsFixed(1)}x');
}

class Bar {
  Bar(this.beat, this.beatInBar);

  /// Beat index from the start of the track.
  final int beat;

  /// 0..3 position inside the bar.
  final int beatInBar;
}

class Hit {
  Hit(this.atBeats, this.render, this.gain);

  Hit.kick(num atBeats, {double gain = 1.0})
      : this(atBeats.toDouble(), _kick, gain);
  Hit.hat(num atBeats, {double gain = 0.30})
      : this(atBeats.toDouble(), _hat, gain);
  Hit.openHat(num atBeats, {double gain = 0.45})
      : this(atBeats.toDouble(), _openHat, gain);
  Hit.clap(num atBeats, {double gain = 0.55})
      : this(atBeats.toDouble(), _clap, gain);
  Hit.bass(num atBeats, {double gain = 0.40})
      : this(atBeats.toDouble(), _bass, gain);

  final double atBeats;
  final List<double> Function() render;
  final double gain;
}

class Track {
  Track(this.bpm, this.hitsForBeat);

  final int bpm;
  final List<Hit> Function(Bar) hitsForBeat;

  Float64List render() {
    final total = _sampleRate * _seconds;
    final out = Float64List(total);
    final beatSamples = _sampleRate * 60.0 / bpm;
    final beats = (total / beatSamples).ceil();

    for (var b = 0; b < beats; b++) {
      for (final hit in hitsForBeat(Bar(b, b % 4))) {
        final start = (hit.atBeats * beatSamples).round();
        final voice = hit.render();
        for (var i = 0; i < voice.length; i++) {
          final at = start + i;
          if (at >= total) break;
          out[at] += voice[i] * hit.gain;
        }
      }
    }

    // Leave headroom rather than clipping: a clipped kick has a flat top and
    // the band-energy rise the probe measures would be understated.
    var peak = 0.0;
    for (final s in out) {
      peak = max(peak, s.abs());
    }
    if (peak > 0) {
      final k = 0.89 / peak;
      for (var i = 0; i < out.length; i++) {
        out[i] *= k;
      }
    }
    return out;
  }
}

// ── Voices ───────────────────────────────────────────────────────────────────
// Fixed seed per voice so a regenerated file is byte-identical to the old one.

List<double> _kick() {
  const ms = 320;
  final n = _sampleRate * ms ~/ 1000;
  final out = List<double>.filled(n, 0.0);
  var phase = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / _sampleRate;
    final f = 45.0 + 110.0 * exp(-t / 0.018); // pitch drop 155 -> 45 Hz
    phase += 2 * pi * f / _sampleRate;
    final env = exp(-t / 0.085);
    final click = exp(-t / 0.0012) * 0.25;
    out[i] = sin(phase) * env + click;
  }
  return out;
}

List<double> _bass() {
  const ms = 200;
  final n = _sampleRate * ms ~/ 1000;
  final out = List<double>.filled(n, 0.0);
  for (var i = 0; i < n; i++) {
    final t = i / _sampleRate;
    out[i] = sin(2 * pi * 82.0 * t) * exp(-t / 0.055);
  }
  return out;
}

List<double> _hat() => _noise(70, 0.008, 4);
List<double> _openHat() => _noise(260, 0.075, 7);

List<double> _clap() {
  final body = _noise(220, 0.055, 11);
  // Three short pre-echoes, the classic 909 clap smear.
  for (final d in [0, 9, 18]) {
    final burst = _noise(26, 0.006, 13 + d);
    for (var i = 0; i < burst.length; i++) {
      final at = (d * _sampleRate ~/ 1000) + i;
      if (at < body.length) body[at] += burst[i] * 0.7;
    }
  }
  return body;
}

/// White noise put through a one-pole high pass so the hats do not leak into
/// bands 0+1 — otherwise the probe's kick detector would fire on them.
List<double> _noise(int ms, double decay, int seed) {
  final rnd = Random(seed);
  final n = _sampleRate * ms ~/ 1000;
  final out = List<double>.filled(n, 0.0);
  var prevIn = 0.0;
  var prevOut = 0.0;
  const a = 0.96; // ~ 270 Hz corner, applied twice below
  for (var i = 0; i < n; i++) {
    final x = rnd.nextDouble() * 2 - 1;
    prevOut = a * (prevOut + x - prevIn);
    prevIn = x;
    out[i] = prevOut * exp(-(i / _sampleRate) / decay);
  }
  // Second pass steepens the roll-off to ~12 dB/oct.
  prevIn = 0.0;
  prevOut = 0.0;
  for (var i = 0; i < n; i++) {
    final x = out[i];
    prevOut = a * (prevOut + x - prevIn);
    prevIn = x;
    out[i] = prevOut;
  }
  return out;
}

// ── WAV container ────────────────────────────────────────────────────────────

Uint8List _wav(Float64List samples) {
  const bitsPerSample = 16;
  const channels = 1;
  final dataBytes = samples.length * 2;
  final bytes = BytesBuilder();

  void str(String s) => bytes.add(s.codeUnits);
  void u32(int v) => bytes.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
  void u16(int v) => bytes.add(Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little));

  str('RIFF');
  u32(36 + dataBytes);
  str('WAVE');
  str('fmt ');
  u32(16);
  u16(1); // PCM
  u16(channels);
  u32(_sampleRate);
  u32(_sampleRate * channels * bitsPerSample ~/ 8);
  u16(channels * bitsPerSample ~/ 8);
  u16(bitsPerSample);
  str('data');
  u32(dataBytes);

  final pcm = Uint8List(dataBytes);
  final view = pcm.buffer.asByteData();
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    view.setInt16(i * 2, v, Endian.little);
  }
  bytes.add(pcm);
  return bytes.toBytes();
}
