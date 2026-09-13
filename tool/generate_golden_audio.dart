// Generates the synthetic half of the golden corpus.
//
// Run:  dart run tool/generate_golden_audio.dart
// Out:  test/assets/*.wav  (gitignored — 48 kHz mono 16-bit, ~5.8 MB per minute)
//
// Everything here is deterministic: one seed, no wall clock, no network. Two
// runs produce byte-identical files, which is what test 30 of the spec's §14
// ("100 repeats of the same WAV → identical hash") needs in order to mean
// anything.
//
// WHAT THESE ARE GOOD FOR, AND WHAT THEY ARE NOT
//
// Good for: grid, tempo, stride, phase, state transitions, rupture detection,
// the held-note negative case. Those depend on the *timing* of events, which
// synthesis reproduces exactly.
//
// Not good for: anything that depends on how a real room and a real recording
// chain smear a transient. These files have no reflections, no compression, no
// mic colouration and an effectively infinite SNR, so the pipeline's SNR gate,
// AutoGain and noise-floor estimator are never exercised. A test that is green
// here can still be wrong on a phone in a hall.
//
// Specifically NOT a substitute for applause — see `pinkNoise` / `crowdNoise`
// below.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const int kSampleRate = 48000; // matches AudioReactivePlugin.kt
const String kOutDir = 'test/assets';

void main(List<String> args) {
  final dir = Directory(kOutDir);
  if (!dir.existsSync()) dir.createSync(recursive: true);

  write('click_128.wav', clickTrack(bpm: 128, seconds: 60));
  write('click_174.wav', clickTrack(bpm: 174, seconds: 60));
  write('click_68.wav', clickTrack(bpm: 68, seconds: 60));
  write('tempo_ramp_126_130.wav',
      tempoRamp(fromBpm: 126, toBpm: 130, seconds: 30));
  write('cut_128_to_174.wav', hardCut());
  write('held_tone_30s.wav', heldTone(seconds: 30));
  write('rubato.wav', rubato());
  write('silence_30s.wav', List<double>.filled(kSampleRate * 30, 0.0));
  write('crowd_noise_30s.wav', crowdNoise(seconds: 30));
  write('spinback.wav', spinback());

  stdout.writeln('Done. ${dir.absolute.path}');
}

// ── Sources ─────────────────────────────────────────────────────────────────

/// One percussive event: a low thump plus a broadband transient.
///
/// The shape matters more than the sound. A mathematical impulse rises and
/// falls inside a single analysis frame (hop is 512/48000 = 10.67 ms), which is
/// sharper than any real drum and would let an attack detector pass on a rule
/// no real material can satisfy.
///
/// The attack is 15 ms so it spans more than one hop. Note what that implies:
/// a DRY, close-miked kick genuinely rises inside a single 10.67 ms frame, so
/// the spec's §4.3 rule "rise >= 2 frames" would reject sharp percussion
/// outright. 15 ms is a drum with a little room on it — playable for the rule
/// as written, and a deliberate choice rather than an accident. Flagged for
/// §16: either the rule needs a smaller hop, or "rise >= 2 frames" needs to
/// become "does not plateau".
///
/// The low sine matters too: `bands[1]` (60–250 Hz) drives the native bass veto,
/// and a click with no bass content would be vetoed for reasons that have
/// nothing to do with what the test is checking.
void renderHit(List<double> buf, int atSample, Random rng, {double gain = 0.9}) {
  const attackMs = 15.0;
  const decayMs = 60.0;
  final attackN = (attackMs * kSampleRate / 1000).round();
  final totalN = ((attackMs + decayMs * 4) * kSampleRate / 1000).round();
  final decayTau = decayMs * kSampleRate / 1000;

  for (var i = 0; i < totalN; i++) {
    final idx = atSample + i;
    if (idx < 0 || idx >= buf.length) continue;
    final env = i < attackN
        ? i / attackN
        : exp(-(i - attackN) / decayTau);
    final t = idx / kSampleRate;
    // 62 Hz body with a fast pitch drop — a kick's first cycle.
    final body = sin(2 * pi * (62 + 90 * exp(-i / (decayTau * 0.25))) * t);
    // Broadband transient, decaying four times faster than the body.
    final crack = (rng.nextDouble() * 2 - 1) * exp(-i / (decayTau * 0.25));
    buf[idx] += gain * env * (0.75 * body + 0.35 * crack);
  }
}

List<double> clickTrack({required double bpm, required int seconds}) {
  final rng = Random(1000 + bpm.round());
  final buf = List<double>.filled(kSampleRate * seconds, 0.0);
  final periodS = 60.0 / bpm;
  for (var beat = 0;; beat++) {
    final at = (beat * periodS * kSampleRate).round();
    if (at >= buf.length) break;
    // Downbeat accent every 4 beats — gives AccentProfile something real.
    renderHit(buf, at, rng, gain: beat % 4 == 0 ? 1.0 : 0.7);
  }
  return buf;
}

/// Linear BPM ramp. The grid is expected to slew through this without a single
/// uneven interval (spec §6.1: under 3 % deviation, slew <= 2 BPM/s).
List<double> tempoRamp({
  required double fromBpm,
  required double toBpm,
  required int seconds,
}) {
  final rng = Random(2026);
  final buf = List<double>.filled(kSampleRate * seconds, 0.0);
  var t = 0.0;
  var beat = 0;
  while (t < seconds) {
    final bpm = fromBpm + (toBpm - fromBpm) * (t / seconds);
    renderHit(buf, (t * kSampleRate).round(), rng,
        gain: beat % 4 == 0 ? 1.0 : 0.7);
    t += 60.0 / bpm;
    beat++;
  }
  return buf;
}

/// DJ cut: 20 s at 128, 400 ms of silence, 20 s at 174. Exactly one uneven
/// interval is allowed, aligned with the cut (spec §6.3).
List<double> hardCut() {
  final a = clickTrack(bpm: 128, seconds: 20);
  final gap = List<double>.filled((0.4 * kSampleRate).round(), 0.0);
  final b = clickTrack(bpm: 174, seconds: 20);
  return <double>[...a, ...gap, ...b];
}

/// A sustained note with a slow tremolo — the key NEGATIVE case. The spec
/// demands zero swaps across 30 s of this ("plato ni napad", §4.3).
///
/// Tremolo depth is deliberately shallow (12 %) and slow (3.5 Hz). Push the
/// depth up and each tremolo peak becomes a legitimate onset, at which point
/// the file stops testing what it claims to test.
List<double> heldTone({required int seconds}) {
  final buf = List<double>.filled(kSampleRate * seconds, 0.0);
  const f0 = 220.0; // A3, with harmonics so it is not a bare sine
  for (var i = 0; i < buf.length; i++) {
    final t = i / kSampleRate;
    final trem = 1.0 - 0.12 * (0.5 - 0.5 * cos(2 * pi * 3.5 * t));
    // Slow 1.5 s fade-in so the note's own start is not a cliff edge.
    final onset = (t / 1.5).clamp(0.0, 1.0);
    buf[i] = 0.55 *
        trem *
        onset *
        (sin(2 * pi * f0 * t) +
            0.4 * sin(2 * pi * f0 * 2 * t) +
            0.2 * sin(2 * pi * f0 * 3 * t)) /
        1.6;
  }
  return buf;
}

/// Free-time attacks at the IOIs the spec names (§14 test 12): 700, 1400, 500,
/// 2100 ms, repeated. ATTACK state, one swap per attack, nothing during the
/// 2100 ms of silence.
List<double> rubato() {
  final rng = Random(7);
  const iois = <int>[700, 1400, 500, 2100];
  final buf = List<double>.filled(kSampleRate * 30, 0.0);
  var tMs = 500;
  var i = 0;
  while (true) {
    final at = (tMs * kSampleRate / 1000).round();
    if (at >= buf.length) break;
    renderHit(buf, at, rng, gain: 0.85);
    tMs += iois[i % iois.length];
    i++;
  }
  return buf;
}

/// Pink noise plus a Poisson train of short claps.
///
/// **Plain pink noise is NOT an applause substitute** and should not be used as
/// one. Applause is a dense stochastic train of sharp transients: its flux
/// envelope has high variance and is full of peaks. Stationary pink noise has a
/// flat, low-variance flux envelope. A clarity estimator tuned to reject the
/// second will happily accept the first, and the calibration in §16.9 would
/// come out backwards.
///
/// So this adds ~14 claps per second at random times and amplitudes on top of
/// the noise floor. That is much closer in flux statistics, and it is still not
/// the real thing — no hall, no crowd correlation, no rhythmic clapping. Use
/// this as a "loud, broadband, no beat" negative control; use a real recording
/// for the clarity weights.
List<double> crowdNoise({required int seconds}) {
  final rng = Random(31337);
  final buf = List<double>.filled(kSampleRate * seconds, 0.0);

  // Pink-ish: sum of octave-spaced one-pole filtered white noise.
  final states = List<double>.filled(6, 0.0);
  for (var i = 0; i < buf.length; i++) {
    final w = rng.nextDouble() * 2 - 1;
    var sum = 0.0;
    for (var b = 0; b < states.length; b++) {
      final a = 1.0 - pow(0.5, b + 1).toDouble();
      states[b] = a * states[b] + (1 - a) * w;
      sum += states[b];
    }
    buf[i] = 0.22 * sum / states.length;
  }

  // Claps: short, bright, no bass — deliberately unlike renderHit's kick.
  final clapsPerSecond = 14.0;
  var t = 0.0;
  while (t < seconds) {
    final at = (t * kSampleRate).round();
    final n = (0.012 * kSampleRate).round();
    final gain = 0.25 + rng.nextDouble() * 0.45;
    for (var i = 0; i < n && at + i < buf.length; i++) {
      final env = exp(-i / (0.0025 * kSampleRate));
      buf[at + i] += gain * env * (rng.nextDouble() * 2 - 1) * 0.6;
    }
    // Exponential inter-arrival — a Poisson process, not a grid.
    t += -log(1 - rng.nextDouble()) / clapsPerSecond;
  }
  return buf;
}

/// 800 ms of decelerating playback and back to speed. The spec is explicit that
/// this must NOT be read as a rupture (§6.3, "kaj NI prelom").
List<double> spinback() {
  final src = clickTrack(bpm: 128, seconds: 12);
  final out = List<double>.filled(src.length, 0.0);
  final spinStart = (6.0 * kSampleRate).round();
  final spinN = (0.8 * kSampleRate).round();

  for (var i = 0; i < spinStart; i++) {
    out[i] = src[i];
  }
  // Read pointer slows from 1.0x to 0.15x, then snaps back.
  var read = spinStart.toDouble();
  for (var i = 0; i < spinN; i++) {
    final rate = 1.0 - 0.85 * (i / spinN);
    final idx = read.floor();
    if (idx >= 0 && idx + 1 < src.length && spinStart + i < out.length) {
      final frac = read - idx;
      out[spinStart + i] = src[idx] * (1 - frac) + src[idx + 1] * frac;
    }
    read += rate;
  }
  for (var i = spinStart + spinN; i < out.length; i++) {
    out[i] = src[i];
  }
  return out;
}

// ── WAV writing ─────────────────────────────────────────────────────────────

void write(String name, List<double> samples) {
  final path = '$kOutDir/$name';
  File(path).writeAsBytesSync(encodeWav(samples));
  final s = (samples.length / kSampleRate).toStringAsFixed(1);
  stdout.writeln('  $name  ${s}s  ${peak(samples).toStringAsFixed(3)} peak');
}

double peak(List<double> s) {
  var p = 0.0;
  for (final v in s) {
    final a = v.abs();
    if (a > p) p = a;
  }
  return p;
}

/// 16-bit PCM mono. Peak-normalised to -3 dBFS so every file arrives at the
/// pipeline at a comparable level — AutoGain would otherwise be the variable
/// under test instead of the grid.
Uint8List encodeWav(List<double> samples) {
  final p = peak(samples);
  final scale = p > 0 ? (0.708 / p) : 1.0; // -3 dBFS
  final data = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i] * scale * 32767).round().clamp(-32768, 32767);
    data.setInt16(i * 2, v, Endian.little);
  }
  final pcm = data.buffer.asUint8List();

  final header = ByteData(44);
  void tag(int off, String s) {
    for (var i = 0; i < s.length; i++) {
      header.setUint8(off + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  header.setUint32(16, 16, Endian.little); // PCM chunk size
  header.setUint16(20, 1, Endian.little); // format = PCM
  header.setUint16(22, 1, Endian.little); // channels
  header.setUint32(24, kSampleRate, Endian.little);
  header.setUint32(28, kSampleRate * 2, Endian.little); // byte rate
  header.setUint16(32, 2, Endian.little); // block align
  header.setUint16(34, 16, Endian.little); // bits
  tag(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);

  return Uint8List.fromList(<int>[...header.buffer.asUint8List(), ...pcm]);
}
