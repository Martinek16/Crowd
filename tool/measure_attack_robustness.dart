// Measures where the spec's attack rule breaks, against room and noise.
//
// Run:  dart run tool/measure_attack_robustness.dart
//
// Answers two questions that cannot be answered in the field without first
// shipping something, and cannot be answered by the clean corpus at all:
//
//   (a) At what SNR does attack detection start MISSING attacks, and at what
//       SNR does it start INVENTING them? Two different failures with two
//       different thresholds, and the COAST entry threshold has to sit between
//       them.
//   (b) Does a room produce a second detected onset from the first reflection,
//       and is it inside the 70 ms echo dedup the spec specifies?
//
// WHAT THIS IS NOT. The OSF below mirrors `computeMelWeightedOsf` in
// AudioReactivePlugin.kt — same Hann window, same 512-point FFT, same mel
// weights, same half-wave rectified difference, same 0.998 running-max
// normalisation, whitening on and SuperFlux off to match the live config. It is
// still a second implementation, and a second implementation of a DSP block
// always drifts from the first. That is tolerable HERE, where the output is a
// curve used to choose a threshold, and is exactly why the golden tests capture
// a feature trace from the real Kotlin pipeline instead of doing this.
//
// Read the dB numbers as "the shape of the curve and roughly where the knees
// are", not as calibrated absolutes.
import 'dart:io';
import 'dart:math';

import 'generate_golden_audio.dart';

const int kFftSize = 512; // AudioReactivePlugin.kt fftSize
const int kHop = 512; // read(fftSize) per iteration — no overlap
const double kFrameMs = 1000.0 * kFftSize / kSampleRate; // 10.667

void main(List<String> args) {
  stdout.writeln('# Attack-rule robustness\n');
  _reportRuleCases();
  _reportReflections();
  _reportDedup();
  _reportSnrCurve();
}

// ── The two cases the rule change was made for ──────────────────────────────

/// The held tone is the case that motivated dropping "rise >= 2 frames" for
/// "a fall follows". Expected: 1 attack at the note's own start, then nothing
/// for 30 s. Rubato is the positive control: one attack per struck note.
void _reportRuleCases() {
  stdout.writeln('## The two cases the v3.3 rule change was made for\n');
  stdout.writeln('| case | floor | attacks | expected |');
  stdout.writeln('|---|---|---|---|');

  final cases = <String, (List<double>, String)>{
    'held tone 30 s': (heldTone(seconds: 30), '1 (the note start), then none'),
    'rubato (21 notes)': (rubato(), 'one per struck note'),
    'silence 30 s': (List<double>.filled(kSampleRate * 30, 0.0), '0'),
    'crowd noise 30 s': (crowdNoise(seconds: 30), 'no beat to find'),
  };

  for (final e in cases.entries) {
    for (final floor in <double>[0.0, 0.25]) {
      final n = detectAttacks(osfTrace(e.value.$1), absFloor: floor).length;
      stdout.writeln('| ${e.key} | ${floor == 0 ? 'none (spec)' : floor} '
          '| $n | ${e.value.$2} |');
    }
  }
  stdout.writeln();
  _reportRawVsNormalised(cases);
}

/// Why a floor on the NORMALISED OSF cannot fix the held tone.
void _reportRawVsNormalised(Map<String, (List<double>, String)> cases) {
  stdout.writeln('### Raw OSF vs normalised, and a raw floor\n');
  stdout.writeln('| case | raw p50 | raw p95 | norm p50 | norm p95 | '
      'attacks, raw floor |');
  stdout.writeln('|---|---|---|---|---|---|');

  // Calibrate the raw floor off the click track: a real hit must stay above it.
  final clickRaw = osfTracePair(clickTrack(bpm: 128, seconds: 20))
      .map((e) => e.raw)
      .toList()
    ..sort();
  final rawFloor = clickRaw[(clickRaw.length * 0.985).floor()] * 0.15;

  for (final e in cases.entries) {
    final pair = osfTracePair(e.value.$1);
    final raw = pair.map((v) => v.raw).toList()..sort();
    final norm = pair.map((v) => v.norm).toList()..sort();
    double q(List<double> xs, double p) => xs[(xs.length * p).floor()];

    // Same rule, but gated on the raw value instead of the normalised one.
    final gated = <double>[
      for (final v in pair) v.raw >= rawFloor ? v.norm : 0.0,
    ];
    final n = detectAttacks(gated).length;

    stdout.writeln('| ${e.key} '
        '| ${q(raw, 0.5).toStringAsExponential(1)} '
        '| ${q(raw, 0.95).toStringAsExponential(1)} '
        '| ${q(norm, 0.5).toStringAsFixed(2)} '
        '| ${q(norm, 0.95).toStringAsFixed(2)} '
        '| $n |');
  }
  stdout.writeln('\nRaw floor used: ${rawFloor.toStringAsExponential(2)} '
      '(15 % of the click track\'s own p98.5 raw OSF).\n');
  _reportTremoloSweep();
}

/// The decisive experiment: is the held tone rejected when it does not wobble?
///
/// If a 0 % tremolo gives ~1 attack and 12 % gives ~180, the rule is not failing
/// on "held note" at all — it is failing on AMPLITUDE MODULATION, which a
/// rise-then-fall test cannot distinguish from a struck note because a tremolo
/// literally is rise-then-fall, repeated. That is a different problem from the
/// one the v3.3 wording was changed to solve, and no threshold fixes it.
void _reportTremoloSweep() {
  stdout.writeln('### Held tone, SuperFlux off vs on (30 s, tremolo 3.5 Hz)\n');
  stdout.writeln('`isolated` is the tone alone in the file. `after music` '
      'prepends 10 s of 128 BPM clicks and counts only attacks inside the tone, '
      'which is the realistic case: `osfRunningMax` is session-wide, set by '
      'whatever was loudest recently, and an isolated file lets it decay onto '
      'the tone\'s own noise floor. Both numbers are real; they answer '
      'different questions. Absolute floor 0.25 throughout (spec v3.4).\n');
  stdout.writeln('| depth | SF off, isolated | SF off, after music '
      '| SF **on**, isolated | SF **on**, after music |');
  stdout.writeln('|---|---|---|---|---|');

  final lead = clickTrack(bpm: 128, seconds: 10);
  final leadFrames = lead.length ~/ kHop;

  for (final d in <double>[0.0, 0.02, 0.05, 0.12, 0.25]) {
    final tone = heldTone(seconds: 30, tremoloDepth: d);
    final ctx = <double>[...lead, ...tone];
    final cells = <String>[];
    for (final sf in <bool>[false, true]) {
      final isolated =
          detectAttacks(osfTrace(tone, superflux: sf)).length;
      final after = detectAttacks(osfTrace(ctx, superflux: sf))
          .where((f) => f > leadFrames + 2)
          .length;
      cells.addAll(<String>['$isolated', '$after']);
    }
    stdout.writeln('| ${(d * 100).toStringAsFixed(0)} % '
        '| ${cells[0]} | ${cells[1]} | **${cells[2]}** | **${cells[3]}** |');
  }
  stdout.writeln();
  _reportSuperfluxCost();
}

/// SuperFlux is not free. It was retired three times for tempo reasons — the
/// register records the normalised OSF distribution halving (p95 0.42 -> 0.22)
/// and `goff_sd` going 100.7 -> 161.6 ms. Anything it fixes on the held tone has
/// to be weighed against what it costs on material that does have a beat, so
/// this measures both sides on the same corpus.
void _reportSuperfluxCost() {
  stdout.writeln('### What SuperFlux costs on material that HAS a beat\n');
  stdout.writeln('| source | SF | recall | false/s | median error | norm p95 |');
  stdout.writeln('|---|---|---|---|---|---|');

  final cases = <String, List<double>>{
    'click 128, dry': clickTrack(bpm: 128, seconds: 30),
    'click 128, club': convolve(
        clickTrack(bpm: 128, seconds: 30), roomImpulseResponse(RoomPreset.club)),
    'click 128, club + 6 dB': addNoiseAtSnr(
        convolve(clickTrack(bpm: 128, seconds: 30),
            roomImpulseResponse(RoomPreset.club)),
        6.0,
        seed: 5150),
    'click 174, dry': clickTrack(bpm: 174, seconds: 30),
  };

  for (final e in cases.entries) {
    final bpm = e.key.contains('174') ? 174.0 : 128.0;
    final truth = <int>[];
    for (var beat = 0;; beat++) {
      final smp = (beat * 60.0 / bpm * kSampleRate).round();
      if (smp >= 30 * kSampleRate) break;
      truth.add((smp / kHop).round());
    }
    for (final sf in <bool>[false, true]) {
      final pair = osfTracePair(e.value, superflux: sf);
      final norm = pair.map((v) => v.norm).toList();
      final sorted = List<double>.from(norm)..sort();
      final m = _match(truth, detectAttacks(norm), tolFrames: 2);
      stdout.writeln('| ${e.key} | ${sf ? 'on' : 'off'} '
          '| ${(100 * m.recall).toStringAsFixed(0)} % '
          '| ${(m.falsePositives / 30).toStringAsFixed(2)} '
          '| ${m.medianErrorFrames == null ? '\u2014' : '${(m.medianErrorFrames! * kFrameMs).toStringAsFixed(0)} ms'} '
          '| ${sorted[(sorted.length * 0.95).floor()].toStringAsFixed(2)} |');
    }
  }
  stdout.writeln();
  _reportDensityGuard();
}

/// The v3.4 density guard: attacks denser than 6/s sustained for >= 1 s means
/// the stream is not sparse, so it is not ATTACK material and the state machine
/// holds. Measured here as "would the guard fire, and for what fraction of the
/// signal", because a guard that fires on real rubato would be worse than the
/// problem it solves.
void _reportDensityGuard() {
  stdout.writeln('### Density guard (> 6 attacks/s sustained >= 1 s)\n');
  stdout.writeln('| source | SF | attacks/s | guard fires | % of time held |');
  stdout.writeln('|---|---|---|---|---|');

  final cases = <String, List<double>>{
    'held tone 30 s': heldTone(seconds: 30),
    'rubato': rubato(),
    'crowd noise 30 s': crowdNoise(seconds: 30),
    'click 128, dry': clickTrack(bpm: 128, seconds: 30),
    'click 174, dry': clickTrack(bpm: 174, seconds: 30),
  };

  for (final e in cases.entries) {
    for (final sf in <bool>[false, true]) {
      final frames = osfTrace(e.value, superflux: sf);
      final hits = detectAttacks(frames);
      final seconds = frames.length * kFrameMs / 1000.0;
      final held = _densityHeldFraction(hits, frames.length);
      stdout.writeln('| ${e.key} | ${sf ? 'on' : 'off'} '
          '| ${(hits.length / seconds).toStringAsFixed(1)} '
          '| ${held > 0 ? '**yes**' : 'no'} '
          '| ${(100 * held).toStringAsFixed(0)} % |');
    }
  }
  stdout.writeln();
  _reportDensityThresholdSweep();
}

/// The guard's threshold is a free parameter and 6/s was a guess. The held tone
/// measures at ~6/s, i.e. exactly ON the threshold, so the guard fires only
/// intermittently in the one case it exists for. Rubato sits at 0.8/s. The gap
/// between them is where the threshold belongs.
void _reportDensityThresholdSweep() {
  stdout.writeln('### Density threshold sweep — % of time the guard holds');
  stdout.writeln();

  final cases = <String, List<double>>{
    'held tone': heldTone(seconds: 30),
    'crowd noise': crowdNoise(seconds: 30),
    'rubato': rubato(),
    'click 128': clickTrack(bpm: 128, seconds: 30),
    'click 174': clickTrack(bpm: 174, seconds: 30),
  };
  const thresholds = <int>[2, 3, 4, 5, 6];

  stdout.write('| source | attacks/s |');
  for (final t in thresholds) {
    stdout.write(' > $t/s |');
  }
  stdout.writeln();
  stdout.write('|---|---|');
  for (final _ in thresholds) {
    stdout.write('---|');
  }
  stdout.writeln();

  for (final e in cases.entries) {
    final frames = osfTrace(e.value);
    final hits = detectAttacks(frames);
    final seconds = frames.length * kFrameMs / 1000.0;
    stdout.write('| ${e.key} | ${(hits.length / seconds).toStringAsFixed(1)} |');
    for (final t in thresholds) {
      final f = _densityHeldFraction(hits, frames.length, maxPerSecond: t);
      stdout.write(' ${(100 * f).toStringAsFixed(0)} % |');
    }
    stdout.writeln();
  }
  stdout.writeln();
}

/// Fraction of frames where a 1 s trailing window already holds more than 6
/// attacks — i.e. where the guard would have the state machine in HOLD.
double _densityHeldFraction(List<int> attackFrames, int totalFrames,
    {int maxPerSecond = 6}) {
  if (totalFrames == 0) return 0.0;
  final windowFrames = (1000.0 / kFrameMs).round();
  final set = attackFrames.toSet();
  var held = 0;
  var count = 0;
  for (var f = 0; f < totalFrames; f++) {
    if (set.contains(f)) count++;
    if (f >= windowFrames && set.contains(f - windowFrames)) count--;
    if (count > maxPerSecond) held++;
  }
  return held / totalFrames;
}

// ── (b) Reflections and the 70 ms dedup ─────────────────────────────────────

void _reportReflections() {
  stdout.writeln('## Early reflections per room (geometry, before detection)\n');
  stdout.writeln('| room | floor | ceiling | side | back wall | back > 70 ms? |');
  stdout.writeln('|---|---|---|---|---|---|');
  for (final p in RoomPreset.values) {
    final r = roomReflections(p);
    final back = r.last.delayMs;
    final cells = r
        .map((t) => '${t.delayMs.toStringAsFixed(1)} ms '
            '(${(20 * log(t.gain) / ln10).toStringAsFixed(0)} dB)')
        .join(' | ');
    stdout.writeln('| ${p.name} | $cells | '
        '${back > 70 ? '**YES**' : 'no'} |');
  }
  stdout.writeln();
}

void _reportDedup() {
  stdout.writeln('## One isolated hit: does the reflection become a second '
      'attack?\n');
  stdout.writeln('Two impulse responses per room. **taps-only** keeps the direct '
      'sound and the four discrete reflections and drops the diffuse tail, which '
      'isolates the question the 70 ms dedup actually asks. **full** is the '
      'complete room.\n');
  stdout.writeln('| room | IR | floor | detections | deltas from first |');
  stdout.writeln('|---|---|---|---|---|');

  for (final p in <RoomPreset?>[null, ...RoomPreset.values]) {
    for (final tapsOnly in <bool>[true, false]) {
      if (p == null && tapsOnly) continue;
      for (final floor in <double>[0.0, 0.25]) {
        final buf = List<double>.filled(kSampleRate * 3, 0.0);
        renderHit(buf, kSampleRate, Random(11));
        final ir = p == null
            ? null
            : (tapsOnly
                ? _tapsOnlyIr(p)
                : roomImpulseResponse(p));
        final signal = ir == null ? buf : convolve(buf, ir);

        final hits = detectAttacks(osfTrace(signal), absFloor: floor);
        final deltas = hits.isEmpty
            ? '\u2014'
            : hits
                .take(8)
                .map((f) => ((f - hits.first) * kFrameMs).toStringAsFixed(0))
                .join(', ');
        final more = hits.length > 8 ? ', \u2026' : '';
        stdout.writeln('| ${p?.name ?? 'dry'} '
            '| ${p == null ? '\u2014' : (tapsOnly ? 'taps-only' : 'full')} '
            '| ${floor == 0 ? 'none (spec)' : floor} '
            '| ${hits.length} | $deltas$more ms |');
      }
    }
  }
  stdout.writeln();
}

/// Direct sound plus the discrete reflections, no diffuse tail.
List<double> _tapsOnlyIr(RoomPreset p) {
  final taps = roomReflections(p);
  final maxN =
      (taps.map((t) => t.delayMs).reduce(max) * kSampleRate / 1000).ceil();
  final ir = List<double>.filled(maxN + 1, 0.0);
  ir[0] = 1.0;
  for (final t in taps) {
    ir[(t.delayMs * kSampleRate / 1000).round()] += t.gain;
  }
  return ir;
}

// ── (a) The SNR curve ───────────────────────────────────────────────────────

void _reportSnrCurve() {
  const bpm = 128.0;
  const seconds = 30;
  const snrs = <double?>[null, 30.0, 24.0, 18.0, 15.0, 12.0, 9.0, 6.0, 3.0, 0.0];

  stdout.writeln('## SNR sweep \u2014 click 128 BPM\n');
  stdout.writeln('`SNR` is RMS-to-RMS over the whole file, which is the '
      'conventional definition and also a misleading one for a percussive '
      'source: a click track is mostly silence, so its file RMS sits far below '
      'its transient peak. `T/N` is the transient-to-noise ratio \u2014 the peak '
      'of one hit against the noise RMS \u2014 and is what the detector '
      'actually contends with. Read the curve against that column.\n');

  for (final room in <RoomPreset?>[null, RoomPreset.club]) {
    for (final floor in <double>[0.0, 0.25]) {
      stdout.writeln('### ${room == null ? 'dry' : room.name}, '
          'absolute floor ${floor == 0 ? 'none (spec as written)' : floor}\n');
      stdout.writeln('| SNR | T/N | recall | missed | false/s | median error |');
      stdout.writeln('|---|---|---|---|---|---|');

      final clean = clickTrack(bpm: bpm, seconds: seconds);
      final withRoom =
          room == null ? clean : convolve(clean, roomImpulseResponse(room));

      final truthFrames = <int>[];
      for (var beat = 0;; beat++) {
        final s = (beat * 60.0 / bpm * kSampleRate).round();
        if (s >= clean.length) break;
        truthFrames.add((s / kHop).round());
      }

      final sigRms = rms(withRoom);
      var sigPeak = 0.0;
      for (final v in withRoom) {
        if (v.abs() > sigPeak) sigPeak = v.abs();
      }

      for (final snr in snrs) {
        final signal =
            snr == null ? withRoom : addNoiseAtSnr(withRoom, snr, seed: 5150);
        final detected = detectAttacks(osfTrace(signal), absFloor: floor);
        final m = _match(truthFrames, detected, tolFrames: 2);
        final noiseRms =
            snr == null ? 0.0 : sigRms / pow(10.0, snr / 20.0).toDouble();
        final tn = snr == null
            ? '\u221e'
            : '${(20 * log(sigPeak / noiseRms) / ln10).toStringAsFixed(0)} dB';
        stdout.writeln('| ${snr == null ? 'clean' : '${snr.round()} dB'} '
            '| $tn '
            '| ${(100 * m.recall).toStringAsFixed(0)} % '
            '| ${m.missed} / ${truthFrames.length} '
            '| ${(m.falsePositives / seconds).toStringAsFixed(2)} '
            '| ${m.medianErrorFrames == null ? '\u2014' : '${(m.medianErrorFrames! * kFrameMs).toStringAsFixed(0)} ms'} |');
      }
      stdout.writeln();
    }
  }
}

({double recall, int missed, int falsePositives, double? medianErrorFrames})
    _match(List<int> truth, List<int> detected, {required int tolFrames}) {
  final used = List<bool>.filled(detected.length, false);
  final errors = <double>[];
  var hit = 0;

  for (final t in truth) {
    var best = -1;
    var bestDist = tolFrames + 1;
    for (var i = 0; i < detected.length; i++) {
      if (used[i]) continue;
      final d = (detected[i] - t).abs();
      if (d <= tolFrames && d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    if (best >= 0) {
      used[best] = true;
      hit++;
      errors.add((detected[best] - t).toDouble());
    }
  }
  errors.sort();
  return (
    recall: truth.isEmpty ? 0.0 : hit / truth.length,
    missed: truth.length - hit,
    falsePositives: used.where((u) => !u).length,
    medianErrorFrames: errors.isEmpty ? null : errors[errors.length ~/ 2],
  );
}

// ── The rule under test (spec v3.3 §4.3) ────────────────────────────────────

/// attack(t) <=>  flux[t] is a local maximum over +/-3 frames
///            AND flux[t] > 1.6 * median(flux[t-5..t-1])
///            AND exists k in {1,2,3} : flux[t+k] < 0.5 * flux[t]
///
/// The third clause is the one that does the work. The earlier draft of the
/// spec required a rise spanning two or more frames, on the theory that speed
/// of onset separates a transient from a held note. It does not — a dry kick
/// rises inside a single 10.67 ms frame. What separates them is whether a FALL
/// follows.
///
/// [absFloor] is the first clause as of spec v3.4, and it is first because it is
/// the cheapest and removes the most. It was added after the first run of this
/// tool showed the rule firing on numerical dust in silence and on the reverb
/// tail of a single hit — both because every other clause is RELATIVE, and with
/// `median(prev) ~ 0` the test `v > 1.6 * median` admits anything at all. Pass 0
/// to measure the pre-v3.4 wording.
List<int> detectAttacks(List<double> flux, {double absFloor = 0.25}) {
  final out = <int>[];
  for (var t = 5; t < flux.length - 3; t++) {
    final v = flux[t];
    if (v <= 0 || v < absFloor) continue;

    var isLocalMax = true;
    for (var k = -3; k <= 3; k++) {
      if (k != 0 && flux[t + k] > v) {
        isLocalMax = false;
        break;
      }
    }
    if (!isLocalMax) continue;

    final prev = flux.sublist(t - 5, t)..sort();
    final median = prev[prev.length ~/ 2];
    if (v <= 1.6 * median) continue;

    var falls = false;
    for (var k = 1; k <= 3; k++) {
      if (flux[t + k] < 0.5 * v) {
        falls = true;
        break;
      }
    }
    if (falls) out.add(t);
  }
  return out;
}

// ── OSF, mirroring computeMelWeightedOsf in AudioReactivePlugin.kt ──────────

/// Raw (pre-normalisation) OSF per frame, alongside the normalised value.
///
/// The pair is the point. `computeMelWeightedOsf` divides by a running maximum
/// that decays 0.998 per frame, so the normalised value is a CONTRAST measure,
/// not a level one — when the true flux is small for long enough, the running
/// max decays down to meet it and numerical dust comes back out at full scale.
/// An absolute floor applied to the normalised value cannot see that; one
/// applied to the raw value can.
List<({double raw, double norm})> osfTracePair(
  List<double> signal, {
  bool superflux = false,
}) {
  final halfN = kFftSize ~/ 2;
  final window = <double>[
    for (var i = 0; i < kFftSize; i++)
      0.5 * (1 - cos(2 * pi * i / (kFftSize - 1))),
  ];
  final binHz = kSampleRate / kFftSize;

  final whiteningPeaks = List<double>.filled(halfN, 1e-4);
  var prev = List<double>.filled(halfN, 0.0);
  var initialised = false;
  var runningMax = 0.01;

  final out = <({double raw, double norm})>[];
  final re = List<double>.filled(kFftSize, 0.0);
  final im = List<double>.filled(kFftSize, 0.0);

  for (var start = 0; start + kFftSize <= signal.length; start += kHop) {
    for (var i = 0; i < kFftSize; i++) {
      re[i] = signal[start + i] * window[i];
      im[i] = 0.0;
    }
    fft(re, im);

    final cur = List<double>.filled(halfN, 0.0);
    for (var i = 0; i < halfN; i++) {
      final mag = sqrt(re[i] * re[i] + im[i] * im[i]);
      final peak =
          max(mag, whiteningPeaks[i] * 0.997).clamp(1e-4, double.infinity);
      whiteningPeaks[i] = peak;
      cur[i] = mag / peak;
    }

    if (!initialised) {
      initialised = true;
      prev = cur;
      out.add((raw: 0.0, norm: 0.0));
      continue;
    }

    var osf = 0.0;
    for (var i = 1; i < halfN; i++) {
      final f = i * binHz;
      final melWeight = f < 200
          ? 4.0
          : f < 1000
              ? 2.0
              : f < 4000
                  ? 1.0
                  : 1.0 / sqrt(f / 4000.0);
      // SuperFlux (Bock & Widmer, DAFx 2013): difference against the
      // MAX-FILTERED previous frame over +/-2 bins, so energy that merely
      // shifted bins — vibrato, a pitch slide, or the leakage ripple a steady
      // tone produces when the frame boundary walks through its period — does
      // not read as new onset energy. Only genuinely new energy survives.
      var prevRef = prev[i];
      if (superflux) {
        final lo = max(1, i - 2);
        final hi = min(halfN - 1, i + 2);
        for (var k = lo; k <= hi; k++) {
          if (prev[k] > prevRef) prevRef = prev[k];
        }
      }
      final delta = cur[i] - prevRef;
      if (delta > 0) osf += delta * melWeight;
    }
    osf /= halfN;
    prev = cur;

    runningMax = max(runningMax * 0.998, max(osf, 0.001));
    out.add((raw: osf, norm: (osf / runningMax).clamp(0.0, 1.0)));
  }
  return out;
}

/// Normalised onset-strength per frame. Whitening on, SuperFlux off — the live
/// config (`native_whitening_enabled` = 1, `native_superflux_enabled` = 0,
/// killed three times).
List<double> osfTrace(List<double> signal, {bool superflux = false}) =>
    osfTracePair(signal, superflux: superflux).map((e) => e.norm).toList();
