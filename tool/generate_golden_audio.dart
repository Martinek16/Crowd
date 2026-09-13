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
  final opts = _Options.parse(args);
  final dir = Directory(kOutDir);
  if (!dir.existsSync()) dir.createSync(recursive: true);

  final sources = <String, List<double> Function()>{
    'click_128': () => clickTrack(bpm: 128, seconds: 60),
    'click_174': () => clickTrack(bpm: 174, seconds: 60),
    'click_68': () => clickTrack(bpm: 68, seconds: 60),
    'tempo_ramp_126_130': () =>
        tempoRamp(fromBpm: 126, toBpm: 130, seconds: 30),
    'cut_128_to_174': hardCut,
    'held_tone_30s': () => heldTone(seconds: 30),
    'rubato': rubato,
    'silence_30s': () => List<double>.filled(kSampleRate * 30, 0.0),
    'crowd_noise_30s': () => crowdNoise(seconds: 30),
    'spinback': spinback,
  };

  for (final entry in sources.entries) {
    final clean = entry.value();
    for (final room in opts.rooms) {
      final withRoom =
          room == null ? clean : convolve(clean, roomImpulseResponse(room));
      for (final snrDb in opts.snrs) {
        final out = snrDb == null
            ? withRoom
            : addNoiseAtSnr(withRoom, snrDb, seed: entry.key.length * 7919);
        write('${entry.key}${_suffix(room, snrDb)}.wav', out);
      }
    }
  }

  stdout.writeln('Done. ${dir.absolute.path}');
}

String _suffix(RoomPreset? room, double? snrDb) {
  final r = room == null ? '' : '_${room.name}';
  final n = snrDb == null ? '' : '_snr${snrDb.round()}';
  return '$r$n';
}

/// `--room` (clean + every preset), `--room=club`, `--snr=30,15,6`.
/// No flags reproduces the original clean corpus exactly, so the existing tests
/// and any already-captured traces are unaffected.
class _Options {
  _Options(this.rooms, this.snrs);

  final List<RoomPreset?> rooms;
  final List<double?> snrs;

  static _Options parse(List<String> args) {
    var rooms = <RoomPreset?>[null];
    var snrs = <double?>[null];

    for (final a in args) {
      if (a == '--room') {
        rooms = <RoomPreset?>[null, ...RoomPreset.values];
      } else if (a.startsWith('--room=')) {
        rooms = <RoomPreset?>[
          for (final n in a.substring(7).split(','))
            RoomPreset.values.firstWhere((r) => r.name == n.trim()),
        ];
      } else if (a == '--snr') {
        snrs = <double?>[null, 30.0, 15.0, 6.0];
      } else if (a.startsWith('--snr=')) {
        snrs = <double?>[
          for (final n in a.substring(6).split(',')) double.parse(n.trim()),
        ];
      } else if (a == '--help' || a == '-h') {
        stdout.writeln('usage: dart run tool/generate_golden_audio.dart '
            '[--room[=small,club,hall]] [--snr[=30,15,6]]');
        exit(0);
      } else {
        stderr.writeln('unknown argument: $a');
        exit(2);
      }
    }
    return _Options(rooms, snrs);
  }
}

// ── Room and noise ──────────────────────────────────────────────────────────

/// Room sizes. Each is a piece of geometry, not a taste setting: the numbers
/// that matter downstream are the EARLY REFLECTION delays, because those decide
/// whether the 70 ms echo dedup in the spec is the right value. Measured by
/// `tool/measure_attack_robustness.dart`.
enum RoomPreset { small, club, hall }

/// Physical layout behind each preset, in metres: a listener holding a phone
/// [micDistance] from the PA, [sideWall] from the nearest side wall, [backWall]
/// behind them.
///
/// Reflection delay = extra path length / 343 m/s. The back wall is the one
/// that decides the dedup question: its echo arrives at `2 * backWall / 343`,
/// which passes 70 ms as soon as the wall is more than ~12 m away. A club does
/// not reach that. A hall does.
/// [drrDb] is the direct-to-reverberant ratio: how much louder the direct sound
/// is than the diffuse tail, in dB. It is the parameter that decides how hard
/// the room actually is, and it has to be set deliberately — the first version
/// of this file used an arbitrary tail amplitude and produced a cathedral, with
/// the direct transient 24 dB below the peak.
({
  double micDistance,
  double sideWall,
  double backWall,
  double rt60,
  double drrDb
}) _roomGeometry(RoomPreset p) => switch (p) {
      RoomPreset.small => (
          micDistance: 3.0,
          sideWall: 2.5,
          backWall: 4.0,
          rt60: 0.4,
          drrDb: 6.0,
        ),
      RoomPreset.club => (
          micDistance: 4.0,
          sideWall: 4.0,
          backWall: 8.0,
          rt60: 1.2,
          drrDb: 0.0,
        ),
      RoomPreset.hall => (
          micDistance: 6.0,
          sideWall: 9.0,
          backWall: 22.0,
          rt60: 2.0,
          drrDb: -3.0,
        ),
    };

/// Speed of sound at 20 degrees C.
const double kSpeedOfSound = 343.0;

/// Discrete early reflections of [p] as (delayMs, gain) pairs. Public so the
/// measurement tool can state what it expects to find before it looks.
List<({double delayMs, double gain})> roomReflections(RoomPreset p) {
  final g = _roomGeometry(p);
  final direct = g.micDistance;

  ({double delayMs, double gain}) tap(double pathM, double absorption) => (
        delayMs: 1000.0 * (pathM - direct) / kSpeedOfSound,
        // 1/r spreading plus one surface absorption.
        gain: (direct / pathM) * absorption,
      );

  // Image-source paths for a single bounce off each surface. Source 2.0 m high,
  // mic 1.2 m, ceiling 3.5 m.
  final floor = sqrt(direct * direct + 3.2 * 3.2);
  final ceiling = sqrt(direct * direct + 4.6 * 4.6);
  final side = sqrt(direct * direct + 4 * g.sideWall * g.sideWall);
  final back = direct + 2 * g.backWall;

  return <({double delayMs, double gain})>[
    tap(floor, 0.7),
    tap(ceiling, 0.6),
    tap(side, 0.55),
    tap(back, 0.45),
  ];
}

/// Room impulse response: direct sound, discrete early reflections, then an
/// exponentially decaying noise tail.
///
/// A pure decaying-noise IR — the obvious implementation — has no distinct
/// early reflections at all, only a diffuse tail. It would sound plausible and
/// answer nothing: the question the corpus exists to settle is whether one hit
/// arrives twice, far enough apart to beat the echo dedup, and only discrete
/// taps can produce that.
List<double> roomImpulseResponse(RoomPreset p, {int seed = 4242}) {
  final g = _roomGeometry(p);
  final rng = Random(seed);
  final taps = roomReflections(p);
  final tailN = (g.rt60 * kSampleRate).round();
  final maxDelayN =
      (taps.map((t) => t.delayMs).reduce(max) * kSampleRate / 1000).ceil();
  final ir = List<double>.filled(max(tailN, maxDelayN) + 1, 0.0);

  ir[0] = 1.0; // direct sound
  for (final t in taps) {
    final n = (t.delayMs * kSampleRate / 1000).round();
    if (n < ir.length) ir[n] += t.gain;
  }

  // Diffuse tail: noise under an exponential envelope reaching -60 dB at RT60,
  // starting after the last discrete tap so the two do not smear together.
  // Built at unit amplitude first, then scaled to hit the preset's DRR against
  // the unit direct impulse.
  final decay = log(1000.0) / (g.rt60 * kSampleRate);
  final tail = List<double>.filled(ir.length, 0.0);
  var tailEnergy = 0.0;
  for (var i = maxDelayN; i < ir.length; i++) {
    tail[i] = (rng.nextDouble() * 2 - 1) * exp(-decay * (i - maxDelayN));
    tailEnergy += tail[i] * tail[i];
  }
  if (tailEnergy > 0) {
    // E_direct is 1.0 (the unit impulse), so the target tail energy is simply
    // 10^(-drr/10).
    final targetEnergy = pow(10.0, -g.drrDb / 10.0).toDouble();
    final k = sqrt(targetEnergy / tailEnergy);
    for (var i = maxDelayN; i < ir.length; i++) {
      ir[i] += tail[i] * k;
    }
  }
  return ir;
}

/// In-place radix-2 complex FFT. [re] and [im] must be the same power-of-two
/// length. [inverse] runs the conjugate transform and scales by 1/n.
///
/// Written out rather than pulled from a package because it is used by two
/// offline tools and nothing that ships, and because the measurement tool has
/// to match `AudioReactivePlugin.kt`'s window and size exactly — a package with
/// its own normalisation convention would be one more thing to reconcile.
void fft(List<double> re, List<double> im, {bool inverse = false}) {
  final n = re.length;
  if (n <= 1) return;

  // Bit-reversal permutation.
  for (var i = 1, j = 0; i < n; i++) {
    var bit = n >> 1;
    for (; j & bit != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      var t = re[i];
      re[i] = re[j];
      re[j] = t;
      t = im[i];
      im[i] = im[j];
      im[j] = t;
    }
  }

  for (var len = 2; len <= n; len <<= 1) {
    final ang = 2 * pi / len * (inverse ? 1 : -1);
    final wRe = cos(ang);
    final wIm = sin(ang);
    for (var i = 0; i < n; i += len) {
      var curRe = 1.0;
      var curIm = 0.0;
      for (var j = 0; j < len ~/ 2; j++) {
        final uRe = re[i + j];
        final uIm = im[i + j];
        final vRe = re[i + j + len ~/ 2] * curRe - im[i + j + len ~/ 2] * curIm;
        final vIm = re[i + j + len ~/ 2] * curIm + im[i + j + len ~/ 2] * curRe;
        re[i + j] = uRe + vRe;
        im[i + j] = uIm + vIm;
        re[i + j + len ~/ 2] = uRe - vRe;
        im[i + j + len ~/ 2] = uIm - vIm;
        final nextRe = curRe * wRe - curIm * wIm;
        curIm = curRe * wIm + curIm * wRe;
        curRe = nextRe;
      }
    }
  }

  if (inverse) {
    for (var i = 0; i < n; i++) {
      re[i] /= n;
      im[i] /= n;
    }
  }
}

int _nextPow2(int v) {
  var n = 1;
  while (n < v) {
    n <<= 1;
  }
  return n;
}

/// Overlap-add FFT convolution, trimmed back to the input length.
///
/// The naive O(n*m) version was the first thing written here and it was not
/// slow, it was unusable: the hall preset is a 96 000-sample impulse response
/// against 2.9 M samples of audio, i.e. 2.8e11 multiply-adds for one file.
/// This is the same result in seconds.
List<double> convolve(List<double> x, List<double> h) {
  if (x.isEmpty || h.isEmpty) return List<double>.from(x);

  final fftSize = _nextPow2(h.length * 2);
  final blockLen = fftSize - h.length + 1;

  final hRe = List<double>.filled(fftSize, 0.0);
  final hIm = List<double>.filled(fftSize, 0.0);
  for (var i = 0; i < h.length; i++) {
    hRe[i] = h[i];
  }
  fft(hRe, hIm);

  final out = List<double>.filled(x.length + h.length, 0.0);
  final bRe = List<double>.filled(fftSize, 0.0);
  final bIm = List<double>.filled(fftSize, 0.0);

  for (var start = 0; start < x.length; start += blockLen) {
    final end = min(start + blockLen, x.length);
    for (var i = 0; i < fftSize; i++) {
      bRe[i] = (start + i < end) ? x[start + i] : 0.0;
      bIm[i] = 0.0;
    }
    fft(bRe, bIm);
    for (var i = 0; i < fftSize; i++) {
      final r = bRe[i] * hRe[i] - bIm[i] * hIm[i];
      final m = bRe[i] * hIm[i] + bIm[i] * hRe[i];
      bRe[i] = r;
      bIm[i] = m;
    }
    fft(bRe, bIm, inverse: true);
    for (var i = 0; i < fftSize && start + i < out.length; i++) {
      out[start + i] += bRe[i];
    }
  }

  return out.sublist(0, x.length);
}

/// Adds pink noise at the given signal-to-noise ratio in dB, measured as
/// `20*log10(rmsSignal / rmsNoise)` over the whole file.
///
/// Pink rather than white because venue noise is: crowd murmur, HVAC and stage
/// hum all fall off with frequency. White noise puts most of its energy in the
/// treble, where the OSF's mel weighting barely looks, and the gate would come
/// out looking far more robust than it is.
List<double> addNoiseAtSnr(List<double> x, double snrDb, {int seed = 99}) {
  final rng = Random(seed);
  final noise = pinkNoise(x.length, rng);

  final sigRms = rms(x);
  final noiseRms = rms(noise);
  if (sigRms <= 0 || noiseRms <= 0) return List<double>.from(x);

  final k = (sigRms / pow(10.0, snrDb / 20.0)) / noiseRms;
  return <double>[for (var i = 0; i < x.length; i++) x[i] + noise[i] * k];
}

double rms(List<double> x) {
  var s = 0.0;
  for (final v in x) {
    s += v * v;
  }
  return sqrt(s / x.length);
}

List<double> pinkNoise(int n, Random rng) {
  final states = List<double>.filled(6, 0.0);
  final out = List<double>.filled(n, 0.0);
  for (var i = 0; i < n; i++) {
    final w = rng.nextDouble() * 2 - 1;
    var sum = 0.0;
    for (var b = 0; b < states.length; b++) {
      final a = 1.0 - pow(0.5, b + 1).toDouble();
      states[b] = a * states[b] + (1 - a) * w;
      sum += states[b];
    }
    out[i] = sum / states.length;
  }
  return out;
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
List<double> heldTone({required int seconds, double tremoloDepth = 0.12}) {
  final buf = List<double>.filled(kSampleRate * seconds, 0.0);
  const f0 = 220.0; // A3, with harmonics so it is not a bare sine
  for (var i = 0; i < buf.length; i++) {
    final t = i / kSampleRate;
    final trem =
        1.0 - tremoloDepth * (0.5 - 0.5 * cos(2 * pi * 3.5 * t));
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

  final pink = pinkNoise(buf.length, rng);
  for (var i = 0; i < buf.length; i++) {
    buf[i] = 0.22 * pink[i];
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
