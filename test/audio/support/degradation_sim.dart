// test/audio/support/degradation_sim.dart
//
// Offline distance-replay harness (Phase 8, 2026-07-27).
//
// Pure Dart transformation of a synthetic onset train into the AudioFeatures
// stream the analyzer consumes, parameterised by the three physical effects
// that actually degrade a phone mic as it moves away from the speaker:
//
//   1. REVERB SMEAR — the room's exponential tail convolved over the OSF
//      envelope. This is the mechanism that matters: onsets get LOWER and
//      WIDER while the periodicity survives intact. Parameterised by RT60
//      (ms for a 60 dB decay).
//   2. BASS ROLLOFF — small speakers / distance kill bands[0] (20–60 Hz);
//      the kick fundamental in bands[1] survives longer.
//   3. NOISE FLOOR — additive ambient energy that lifts rms and OSF between
//      onsets, collapsing SNR.
//
// Everything here is deterministic and allocation-free of any platform
// dependency: no music files, no device, no randomness beyond a seeded LCG.
// Used by the phase 2–5 replay tests to prove that the same track "close"
// and "far" keeps the tempo locked and degrades CONTINUOUSLY (no cliff).

import 'dart:math';

import 'package:crowd/audio/audio_features.dart';

/// One point on the near→far axis. All three effects scale together the way
/// they do physically, so a test can sweep a single [distance] 0..1.
class DegradationProfile {
  /// 0 = close-mic/dry, 1 = far/very reverberant.
  final double distance;

  /// Room decay time. 0 disables the smear entirely.
  final double rt60Ms;

  /// bands[0] survives at this fraction (1 = full sub-bass).
  final double bassRolloff;

  /// Additive noise floor on rms/OSF (in normalized units).
  final double noiseFloor;

  const DegradationProfile({
    required this.distance,
    required this.rt60Ms,
    required this.bassRolloff,
    required this.noiseFloor,
  });

  /// The canonical sweep: every effect scales linearly with [distance] so a
  /// test can assert continuity against a single parameter.
  ///   d=0   → dry, full sub-bass, silent room
  ///   d=1   → RT60 260 ms, 15 % sub-bass left, noise floor 0.05
  ///
  /// The RT60 range is deliberately the EARLY-REFLECTION timescale, not a
  /// concert hall's full tail: what degrades onset detection is the spread of
  /// the energy RISE (tens of ms), which is what lowers and widens the OSF
  /// peak. A tail long enough to fill a whole beat interval would model a
  /// room in which no human could hear the beat either — that is not the
  /// "2 m from the speaker" case this harness exists to replay.
  factory DegradationProfile.atDistance(double distance) {
    final d = distance.clamp(0.0, 1.0);
    return DegradationProfile(
      distance: d,
      rt60Ms: 450.0 * d,
      bassRolloff: 1.0 - 0.85 * d,
      noiseFloor: 0.05 * d,
    );
  }
}

/// Synthetic OSF train of a steady kick pattern, repeating at [bpm].
///
/// The dry signal is a NARROW spike, not a decaying envelope: nativeOsf is a
/// rectified spectral *difference*, so it fires on the attack and returns to
/// zero while the kick rings out (falling energy = negative flux = 0). The
/// default [decayMs] therefore puts essentially all the energy in one 33 ms
/// frame — matching the onset pattern the pipeline locks onto in
/// pipeline_integration_test.dart. Widening this spike is the job of
/// [reverbSmear], which is precisely what distance does.
///
/// Each frame is the INTEGRAL of the onset kernel over the frame window
/// (computed by supersampling), not a point sample of it. This matters: a
/// beat interval is not an integer number of frames (484 ms / 33.3 ms =
/// 14.52), so point-sampling a narrow impulse reads each beat at a different
/// sub-frame offset and produces an even/odd amplitude alternation — which
/// the half-tempo guard correctly folds, giving a simulator artifact that
/// looks exactly like a real 2× lock. Integrating conserves per-beat energy
/// and removes the aliasing; [decayMs] additionally spans ~2 frames so no
/// beat can fall entirely into one frame's gap.
///
/// Pure; returns [frames] samples spaced [frameMs] apart, scaled so the
/// maximum equals [peak].
List<double> synthOnsetTrain({
  required double bpm,
  required int frames,
  required double frameMs,
  double peak = 0.95,
  double decayMs = 25.0,
  int superSample = 16,
}) {
  final beatMs = 60000.0 / bpm;
  final out = List<double>.filled(frames, 0.0);
  final sub = frameMs / superSample;
  var maxV = 0.0;
  for (var i = 0; i < frames; i++) {
    var acc = 0.0;
    for (var s = 0; s < superSample; s++) {
      final t = i * frameMs + s * sub;
      acc += exp(-(t % beatMs) / decayMs);
    }
    final v = acc / superSample;
    out[i] = v;
    if (v > maxV) maxV = v;
  }
  if (maxV > 0) {
    final g = peak / maxV;
    for (var i = 0; i < frames; i++) {
      out[i] *= g;
    }
  }
  return out;
}

/// Convolve [osf] with an exponential reverb tail of the given [rt60Ms].
///
/// Implemented as the recursive form of the tail sum
/// `y[n] = x[n] + Σ_{k>=1} a^k · x[n-k]`, with `a = 10^(-3·frameMs/rt60)`
/// (a 60 dB = 10^-3 decay over RT60). The result is then rescaled so its
/// maximum matches the dry maximum: a real room does not make the loudest
/// moment louder, it fills the gaps BETWEEN onsets. That is exactly the
/// degradation the pipeline sees — the peak-to-median ratio collapses while
/// the peak positions (the periodicity) stay put.
///
/// rt60Ms <= 0 returns a copy of the input unchanged. Pure.
List<double> reverbSmear(
  List<double> osf, {
  required double rt60Ms,
  required double frameMs,
}) {
  if (rt60Ms <= 0 || osf.isEmpty) return List<double>.of(osf);
  final a = pow(10.0, -3.0 * frameMs / rt60Ms).toDouble().clamp(0.0, 0.9999);
  final out = List<double>.filled(osf.length, 0.0);
  var tail = 0.0;
  var dryMax = 0.0;
  var wetMax = 0.0;
  for (var i = 0; i < osf.length; i++) {
    if (i > 0) tail = a * (tail + osf[i - 1]);
    out[i] = osf[i] + tail;
    if (osf[i] > dryMax) dryMax = osf[i];
    if (out[i] > wetMax) wetMax = out[i];
  }
  if (wetMax > 0 && dryMax > 0) {
    final g = dryMax / wetMax;
    for (var i = 0; i < out.length; i++) {
      out[i] *= g;
    }
  }
  return out;
}

/// Deterministic low-amplitude noise (seeded LCG — no dart:math Random so
/// two runs on two machines produce identical streams). Pure per seed.
class _Lcg {
  int _s;
  _Lcg(this._s);
  /// Uniform in [0, 1).
  double next() {
    _s = (_s * 1103515245 + 12345) & 0x7FFFFFFF;
    return _s / 0x80000000;
  }
}

/// Build the analyzer input stream for one [profile].
///
/// The dry train is smeared, the bands are rolled off, and a noise floor is
/// added to both rms and OSF. Native tempo fields are deliberately left null
/// so the Dart IOI histogram + BeatClock own the tempo — that is the path the
/// degradation work (phases 2–5) actually changes.
///
/// [startMs] lets a caller concatenate segments (e.g. near, then far) on one
/// continuous timeline.
List<AudioFeatures> buildDegradedFrames({
  required DegradationProfile profile,
  double bpm = 124.0,
  int frames = 900,
  double frameMs = 1000.0 / 30.0,
  int startMs = 1000,
  int noiseSeed = 12345,
  /// Constant inter-onset activity every real mix has (hats, sustained
  /// instruments, room tone). Without it the OSF is exactly 0 between kicks,
  /// the p95/median sharpness statistic is effectively infinite at EVERY
  /// distance, and the degradation index could never move — an artifact of
  /// a signal no microphone ever sees.
  double musicalFloor = 0.06,
}) {
  final dry = synthOnsetTrain(bpm: bpm, frames: frames, frameMs: frameMs);
  final wet = reverbSmear(dry, rt60Ms: profile.rt60Ms, frameMs: frameMs);
  final rng = _Lcg(noiseSeed);
  final out = <AudioFeatures>[];

  for (var i = 0; i < frames; i++) {
    // Noise is broadband: it lifts the onset floor and the rms together.
    final n = profile.noiseFloor * (0.5 + 0.5 * rng.next());
    // Musical floor is part of the SIGNAL (present at every distance); the
    // noise floor is part of the ROOM (grows with distance).
    final osf = (wet[i] + musicalFloor + n).clamp(0.0, 1.0);
    // Envelope trails the onset — a slow follower over the wet signal.
    final env = (wet[i] * 0.6 + n + 0.15).clamp(0.0, 1.0);
    // rms is where SNR actually lives, so the direct sound must fall the way
    // it physically does: attenuated hard with distance, while the room noise
    // stays put. Getting this backwards (adding noise on top of a barely
    // attenuated signal) makes measured SNR RISE with distance — the first
    // version of this harness did exactly that and hid the whole effect.
    // Absolute level matters as much as the ratio: the analyzer's unreliable-
    // calibration fallback pins the noise floor at 0.015, so a close-mic
    // session must sit an order of magnitude above that (rms ~0.1–0.5) and a
    // far one right around it (~0.01–0.05) for SNR to mean anything.
    final directGain = 1.0 - 0.88 * profile.distance;
    final rms = ((wet[i] * 0.45 + 0.04) * directGain + n * 0.12)
        .clamp(0.0, 1.0);

    // Band split of the (already smeared) signal. bands[0] is what small
    // speakers / distance destroy; bands[1] (kick fundamental) survives.
    final b0 = (wet[i] * 0.45 * profile.bassRolloff + n * 0.3).clamp(0.0, 1.0);
    final b1 = (wet[i] * 0.35 + n * 0.3).clamp(0.0, 1.0);
    final b2 = (wet[i] * 0.20 + n * 0.4).clamp(0.0, 1.0);
    final b3 = (wet[i] * 0.12 + n * 0.5).clamp(0.0, 1.0);
    final b4 = (wet[i] * 0.08 + n * 0.5).clamp(0.0, 1.0);
    final b5 = (wet[i] * 0.05 + n * 0.5).clamp(0.0, 1.0);

    out.add(AudioFeatures(
      env: env,
      onset: osf,
      bands: [b0, b1, b2, b3, b4, b5],
      rms: rms,
      peak: (rms * 1.3).clamp(0.0, 1.0),
      timestamp: (startMs + i * frameMs).round(),
      spectralCentroid: 0.3 + 0.1 * profile.distance,
      spectralFlux: osf * 0.5,
      nativeOsf: osf,
    ));
  }
  return out;
}

/// Peak-to-median ratio of [v] — the same statistic DegradationIndex derives
/// its sharpness component from. Exposed so tests can assert that the
/// simulator really does smear (ratio falls monotonically with distance)
/// rather than trusting the transform blindly.
double peakToMedian(List<double> v) {
  if (v.isEmpty) return 0.0;
  final s = List<double>.of(v)..sort();
  final median = s[s.length ~/ 2];
  final p95 = s[((s.length - 1) * 95) ~/ 100];
  return p95 / max(median, 1e-6);
}
