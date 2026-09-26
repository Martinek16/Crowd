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

import 'dart:convert';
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

  // Transition signals (2026-09-26): how fast does the colour re-adapt when
  // the music changes under it? Each writes a `<name>.truth.json` sidecar with
  // the true grid AFTER the transition, which `analyze_probe.dart --truth`
  // turns into `readapt_ms`. Transition at 45 s; breaks are 8 s of silence.
  List<Hit> plain(Bar b) => [Hit.kick(b.beat)];
  List<Hit> openhat(Bar b) => [Hit.kick(b.beat), Hit.openHat(b.beat + 0.5)];
  List<Hit> hats16(Bar b) => [
        Hit.kick(b.beat),
        for (var i = 1; i < 4; i++) Hit.hat(b.beat + i * 0.25),
      ];
  List<Hit> house(Bar b) => [
        Hit.kick(b.beat),
        Hit.openHat(b.beat + 0.5),
        Hit.bass(b.beat + 0.5),
        if (b.beatInBar == 1 || b.beatInBar == 3) Hit.clap(b.beat),
      ];
  double fadeOut(double t) => t < 45 ? 1 : (t >= 53 ? 0 : (53 - t) / 8);
  double fadeIn(double t) => t < 45 ? 0 : (t >= 53 ? 1 : (t - 45) / 8);
  final transitions = <String, Mix>{
    // Beatmatched crossfade: same grid, the pattern changes under it.
    't1_128_xfade': Mix([
      Seg(0, 53, 128, 0, openhat, gain: fadeOut),
      Seg(45, 90, 128, 0, house, gain: fadeIn),
    ], transitionS: 45, bpmAfter: 128, beat0After: 0),
    // Hard cut, small tempo step, new phase.
    't2_124_jump128': Mix([
      Seg(0, 45, 124, 0, openhat),
      Seg(45, 90, 128, 45 + 0.37 * 60 / 128, hats16),
    ], transitionS: 45, bpmAfter: 128, beat0After: 45 + 0.37 * 60 / 128),
    // Hard cut across the stride threshold, new phase.
    't3_128_jump148': Mix([
      Seg(0, 45, 128, 0, plain),
      Seg(45, 90, 148, 45.2, plain),
    ], transitionS: 45, bpmAfter: 148, beat0After: 45.2),
    // 8 s break, the beat returns on the SAME grid.
    't4_128_break': Mix([
      Seg(0, 45, 128, 0, house),
      Seg(53, 90, 128, 0, house),
    ], transitionS: 53, bpmAfter: 128, beat0After: 0),
    // 8 s break, a different track at 100 BPM.
    't5_128_break100': Mix([
      Seg(0, 45, 128, 0, house),
      Seg(53, 90, 100, 53.3, openhat),
    ], transitionS: 53, bpmAfter: 100, beat0After: 53.3),
    // Octave-hold signals (2026-09-26, session d5b04e8a): a busy first half
    // that may pull the tempo measure onto the 8th-note rate (2x), then plain
    // quarter-note music at the same tempo. The truth is the quarter grid.
    'x1_100_busy8': Mix([
      Seg(0, 45, 100, 0, (b) => [
            Hit.kick(b.beat),
            Hit.kick(b.beat + 0.5, gain: 0.85),
            Hit.hat(b.beat + 0.25),
            Hit.hat(b.beat + 0.75),
            if (b.beatInBar == 1 || b.beatInBar == 3) Hit.clap(b.beat),
          ]),
      Seg(45, 90, 100, 0, plain),
    ], transitionS: 45, bpmAfter: 100, beat0After: 0),
    'x2_104_eighths': Mix([
      Seg(0, 45, 104, 0, (b) => [
            Hit.kick(b.beat),
            Hit.kick(b.beat + 0.5, gain: 0.95),
            Hit.bass(b.beat + 0.5),
          ]),
      Seg(45, 90, 104, 0, openhat),
    ], transitionS: 45, bpmAfter: 104, beat0After: 0),
    'x3_96_rolls': Mix([
      Seg(0, 45, 96, 0, (b) => [
            Hit.kick(b.beat),
            Hit.kick(b.beat + 0.5),
            for (var i = 0; i < 4; i++) Hit.hat(b.beat + i * 0.25),
          ]),
      Seg(45, 90, 96, 0, house),
    ], transitionS: 45, bpmAfter: 96, beat0After: 0),
    // Dynamics signals (2026-09-26, SectionLevel): the tempo never changes,
    // only the level / density / low end. `sections` in the truth file is
    // what a listener would call the parts; the colour-jump size should
    // follow them and hold still inside each one.
    //
    // Groove → 8-bar build-up (clap roll doubling every 2 bars, the whole
    // mix high-passed 20 → 900 Hz so the kick drains away) → drop with bass.
    'd1_128_builddrop': Mix([
      Seg(0, 30, 128, 0, (b) => [
            Hit.kick(b.beat, gain: 0.6),
            Hit.openHat(b.beat + 0.5, gain: 0.3),
          ]),
      Seg(30, 45, 128, 0, (b) {
        final bar = (b.beat - 64) ~/ 4; // 0..7
        final per = 1 << (bar ~/ 2); // 1, 2, 4, 8 claps per beat
        final g = 0.25 + 0.06 * bar;
        return [
          Hit.kick(b.beat, gain: 0.6),
          for (var i = 0; i < per; i++) Hit.clap(b.beat + i / per, gain: g),
        ];
      }, highPassHz: (t) => 20 * pow(45, (t - 30) / 15).toDouble()),
      Seg(45, 90, 128, 0, (b) => [
            ...house(b),
            Hit.bass(b.beat, gain: 0.6),
            Hit.bass(b.beat + 0.5, gain: 0.6),
          ]),
    ], transitionS: 45, bpmAfter: 128, beat0After: 0, sections: const [
      [0, 30, 'groove'], [30, 45, 'buildup'], [45, 90, 'drop'],
    ]),
    // Full groove → a calm stretch (soft kick, hats) → full groove again.
    'd2_120_calm': Mix([
      Seg(0, 30, 120, 0, house),
      Seg(30, 60, 120, 0, (b) => [
            Hit.kick(b.beat, gain: 0.2),
            Hit.hat(b.beat + 0.5, gain: 0.15),
          ]),
      Seg(60, 90, 120, 0, house),
    ], transitionS: 60, bpmAfter: 120, beat0After: 0, sections: const [
      [0, 30, 'loud'], [30, 60, 'calm'], [60, 90, 'loud'],
    ]),
    // Verse / chorus contrast: quiet and loud alternate on the same grid.
    'd3_124_contrast': Mix([
      Seg(0, 30, 124, 0, (b) => [
            Hit.kick(b.beat, gain: 0.35),
            Hit.hat(b.beat + 0.5, gain: 0.12),
          ]),
      Seg(30, 60, 124, 0, (b) => [
            ...house(b),
            Hit.bass(b.beat, gain: 0.5),
          ]),
      Seg(60, 75, 124, 0, (b) => [
            Hit.kick(b.beat, gain: 0.35),
            Hit.hat(b.beat + 0.5, gain: 0.12),
          ]),
      Seg(75, 90, 124, 0, (b) => [
            ...house(b),
            Hit.bass(b.beat, gain: 0.5),
          ]),
    ], transitionS: 30, bpmAfter: 124, beat0After: 0, sections: const [
      [0, 30, 'quiet'], [30, 60, 'loud'], [60, 75, 'quiet'], [75, 90, 'loud'],
    ]),
  };
  transitions.forEach((name, mix) {
    final path = '${dir.path}/$name.wav';
    File(path).writeAsBytesSync(_wav(mix.render()));
    File('${dir.path}/$name.truth.json').writeAsStringSync(jsonEncode({
      'transition_ms': mix.transitionS * 1000,
      'bpm_after': mix.bpmAfter,
      'beat0_after_ms': mix.beat0After * 1000,
      'bpm_before': mix.segs.first.bpm,
      'beat0_before_ms': mix.segs.first.beat0S * 1000,
      if (mix.sections != null) 'sections': mix.sections,
    }));
    stdout.writeln('$path  transition at ${mix.transitionS}s -> ${mix.bpmAfter} BPM');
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

/// One stretch of a transition signal: [bpm] with a beat at [beat0S], played
/// from [startS] to [endS] with an optional time-varying [gain] (crossfades).
class Seg {
  Seg(this.startS, this.endS, this.bpm, this.beat0S, this.hitsForBeat,
      {this.gain, this.highPassHz});

  /// Time-varying one-pole high-pass over this segment only (a filter
  /// sweep); null = unfiltered.
  final double Function(double tS)? highPassHz;

  final double startS;
  final double endS;
  final double bpm;
  final double beat0S;
  final List<Hit> Function(Bar) hitsForBeat;
  final double Function(double tS)? gain;
}

class Mix {
  Mix(this.segs,
      {required this.transitionS,
      required this.bpmAfter,
      required this.beat0After,
      this.sections});

  /// `[startS, endS, label]` per part, for the dynamics signals.
  final List<List<Object>>? sections;

  final List<Seg> segs;
  final double transitionS;
  final double bpmAfter;
  final double beat0After;

  Float64List render() {
    final total = _sampleRate * _seconds;
    final out = Float64List(total);
    for (final seg in segs) {
      final hp = seg.highPassHz;
      // A filtered segment renders into its own buffer first.
      final dst = hp == null ? out : Float64List(total);
      final beatS = 60.0 / seg.bpm;
      final first = ((seg.startS - seg.beat0S) / beatS).ceil() - 1;
      for (var b = first;; b++) {
        final beatT = seg.beat0S + b * beatS;
        if (beatT >= seg.endS) break;
        for (final hit in seg.hitsForBeat(Bar(b, b % 4))) {
          final t = seg.beat0S + hit.atBeats * beatS;
          if (t < seg.startS || t >= seg.endS) continue;
          final g = hit.gain * (seg.gain?.call(t) ?? 1.0);
          if (g <= 0) continue;
          final start = (t * _sampleRate).round();
          final voice = hit.render();
          for (var i = 0; i < voice.length; i++) {
            final at = start + i;
            if (at >= total) break;
            dst[at] += voice[i] * g;
          }
        }
      }
      if (hp != null) {
        var prevIn = 0.0, prevOut = 0.0;
        for (var i = (seg.startS * _sampleRate).floor(); i < total; i++) {
          final rc = 1 / (2 * pi * hp(i / _sampleRate));
          final a = rc / (rc + 1 / _sampleRate);
          prevOut = a * (prevOut + dst[i] - prevIn);
          prevIn = dst[i];
          out[i] += prevOut;
        }
      }
    }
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
