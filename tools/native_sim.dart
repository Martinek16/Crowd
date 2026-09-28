// Offline replica of the Android native front end, fed from the golden WAVs.
//
// WHY IT EXISTS. Every other harness here replays a trace in which the native
// outputs (`nativeTempoBpm`, `nativeIsBeat`, `nativeBeatPhase`) are already
// baked. A question about the Kotlin — does the resonator bank pick a peak that
// is not there, would a kick-band phase input beat the full-band one — cannot be
// asked of a baked trace at all. This runs the same arithmetic on the same audio
// and emits a patched trace that `replay_show.dart` cannot tell from a device
// one, so a native-side change can be measured end to end without a build.
//
//   flutter test tools/native_sim.dart                       # report only
//   SAL=1.8 flutter test tools/native_sim.dart               # salience arm
//   EMIT=1 SAL=1.8 TAG=.sal flutter test tools/native_sim.dart  # patched traces
//
// FIDELITY. Ported line for line from AudioReactivePlugin.kt: 512-point Hann
// FFT at a 512-sample hop (10.667 ms), whitening on (`native_whitening_enabled`
// = 1 in the live row), superflux off, the same mel weights, the same 0.998
// running-max normalisation, the same 29 resonators with the 80-155 BPM prior,
// the same PLL. It is NOT bit-exact — Kotlin runs float32 — and the feature
// emit is resampled to the trace's own timestamps rather than re-derived.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

const _sampleRate = 48000;
const _fftSize = 512;
const _halfN = _fftSize ~/ 2;
const _hopMs = _fftSize * 1000.0 / _sampleRate;

const _signals = <String, double>{
  'a1_128_accent': 128,
  'a3_128_plain': 128,
  'b1_128_openhat': 128,
  'b2_128_hats16': 128,
  'b3_124_house': 124,
  'c1_140_plain': 140,
  'c2_174_plain': 174,
  'n1_silence': 0,
  'n2_pink': 0,
  'n3_speech': 0,
  // Transition / octave-hold signals: tempo changes inside the file, so the
  // one-number phase stats are skipped (0); scored from *.truth.json instead.
  't1_128_xfade': 0,
  't2_124_jump128': 0,
  't3_128_jump148': 0,
  't4_128_break': 0,
  't5_128_break100': 0,
  'x1_100_busy8': 0,
  'x2_104_eighths': 0,
  'x3_96_rolls': 0,
  'd1_128_builddrop': 0,
  'd2_120_calm': 0,
  'd3_124_contrast': 0,
  // Step-2 test signals (tools/splice_trace.py writes the WAV and the
  // feature trace; EMIT=1 puts the native fields of THIS audio into it).
  's1_chords_room': 0,
  's1_chords_silent': 0,
  's2_drums_enter': 0,
};

const _tempoCandidates = <double>[
  60, 65, 70, 75, 80, 85, 90, 95, 100, 105, 110,
  115, 120, 125, 130, 135, 140, 145, 150, 155, 160,
  165, 170, 175, 180, 185, 190, 195, 200,
];

/// One hop's worth of the native state, at the resolution the plugin runs at.
class Hop {
  Hop(this.tMs, this.osf, this.bpm, this.conf, this.isBeat, this.phase,
      this.kickRise, this.salience, {this.winner = 0, this.confNow = 0});

  /// The bank's raw winner and the confidence of THIS hop (not the EMA).
  final double winner;
  final double confNow;
  final double tMs;
  final double osf;
  final double bpm;
  final double conf;
  final bool isBeat;
  final double phase;
  final double kickRise;
  final double salience;
}

class NativeSim {
  NativeSim({
    this.salienceMin = 0.0,
    this.phaseFromKick = false,
    this.centre = false,
    this.injectBpm,
    this.bankV2 = false,
    this.pllKick = false,
    this.dense = false,
  }) : _cands = bankV2 && dense
            ? [for (var b = 60.0; b <= 200.0; b += _v2Step) b]
            : _tempoCandidates {
    _resonators = Float64List(_cands.length);
  }

  /// BANK=v2 (diagnosis 2026-09-26, 2def916a 3:2): 1-BPM candidates, the lag
  /// read between ring slots (linear interpolation), and a comb over 1, 2 and
  /// 3 periods instead of one. The shipped bank's 85 resonator lags 66 hops
  /// = 704 ms = 1.5 beats of 128 BPM almost exactly, while 125 / 130 lag
  /// 45 / 43 hops, each a hop off 128's 43.9 — the grid itself favours 3:2.
  final bool bankV2;

  /// pll_kick_phase: the PLL corrects its phase toward the kick-mixed bank
  /// input (needs [bankV2]) instead of the full-band OSF.
  final bool pllKick;
  static final double _v2Step =
      double.parse(Platform.environment['STEP'] ?? '2');
  static final int _v2Lags = int.parse(Platform.environment['LAGS'] ?? '3');
  static final double _v2Hyst =
      double.parse(Platform.environment['HYST'] ?? '1.25');
  var _v2Winner = -1;
  static final int _v2StableHops =
      int.parse(Platform.environment['STABLE'] ?? '188');
  var _v2StableBpm = 0.0;
  var _v2StableCount = 0;
  static final bool _v2MemBreakOnly = Platform.environment['MEMBRK'] != '0';
  static final bool _v2NoInhib = Platform.environment['INHIB'] == '0';
  var _lastWinner = 0.0;
  var _lastConfNow = 0.0;
  static final double _v2Kmix =
      double.parse(Platform.environment['KMIX'] ?? '0.7');
  var _kickMaxBank = 1e-6;
  double _normKickBank(double rise) {
    if (!_isSilent) {
      _kickMaxBank = math.max(_kickMaxBank * 0.998, math.max(rise, 1e-6));
    }
    return (rise / _kickMaxBank).clamp(0.0, 1.0);
  }

  /// Debug: summed resonator score per candidate between [dbgFrom, dbgTo].
  final Map<double, double> dbgScore = {};
  static final double dbgFrom =
      double.parse(Platform.environment['DBG_FROM'] ?? '-1');
  static final double dbgTo =
      double.parse(Platform.environment['DBG_TO'] ?? '-1');
  static final double _v2Decay =
      double.parse(Platform.environment['DECAY'] ?? '0.99');

  /// v2 with 1-BPM candidates (else the shipped 5-BPM grid).
  final bool dense;
  final List<double> _cands;

  /// `pll_tempo_inject` arm: the Dart-published tempo at time t (ms), or null
  /// / <= 0 when none. When given, the PLL period is pulled toward it at the
  /// full blend speed instead of toward the bank / memorised tempo.
  final double Function(double tMs)? injectBpm;

  /// Reject the resonator winner unless its score beats the MEAN resonator
  /// score by this factor. 0 = off, which is the shipped behaviour.
  final double salienceMin;

  /// Feed the PLL phase corrector the half-wave rectified rise of the kick band
  /// instead of the full-band OSF. Diagnosis only — not a flag.
  final bool phaseFromKick;

  /// Subtract the running osf mean before the product.
  final bool centre;

  final _hann = Float64List(_fftSize);
  final _whitePeak = Float64List(_halfN);
  final _magPrev = Float64List(_halfN);
  var _magInit = false;
  var _osfRunningMax = 0.01;
  var _isSilent = false;

  static const _ringV2 = 400; // 4.27 s: three periods at 60 BPM + margin
  late final _osfRing = Float64List(bankV2 ? _ringV2 : 180);
  var _osfRingHead = 0;
  var _osfRingCount = 0;
  late Float64List _resonators;
  var _nativeTempoBpm = 0.0;
  var _nativeTempoConf = 0.0;
  var _memorizedBpm = 0.0;
  var _memorizedOnsetCount = 0;
  var _octaveChallengeFrames = 0;

  var _pllPhase = 0.0;
  var _pllPeriodMs = 500.0;
  var _lastPllTimeMs = 0.0;
  var _lastBeatMs = -1e9;
  var _wasInBreakdown = false;
  var _silentFrames = 0;

  var _prevKickE = 0.0;
  var _lastSalience = 0.0;
  var _osfMean = 0.0;

  void _buildHann() {
    for (var i = 0; i < _fftSize; i++) {
      _hann[i] = 0.5 * (1 - math.cos(2 * math.pi * i / (_fftSize - 1)));
    }
  }

  List<Hop> run(Float64List pcm) {
    _buildHann();
    final re = Float64List(_fftSize);
    final im = Float64List(_fftSize);
    final mag = Float64List(_halfN);
    final out = <Hop>[];

    for (var start = 0; start + _fftSize <= pcm.length; start += _fftSize) {
      var rmsSum = 0.0;
      for (var i = 0; i < _fftSize; i++) {
        final s = pcm[start + i];
        rmsSum += s * s;
        re[i] = s * _hann[i];
        im[i] = 0.0;
      }
      final rms = math.sqrt(rmsSum / _fftSize);
      _isSilent = rms < 0.002; // native_silence_rms in the live row
      _silentFrames = _isSilent ? _silentFrames + 1 : 0;
      if (_silentFrames > 30) _wasInBreakdown = true;

      _fft(re, im);
      for (var i = 0; i < _halfN; i++) {
        mag[i] = math.sqrt(re[i] * re[i] + im[i] * im[i]);
      }

      final tMs = start / _sampleRate * 1000.0;
      // Band 1 of computeBands is the kick band; approximated here by the
      // 40-250 Hz bins, which is what the sub-bass + bass pair covers.
      final binHz = _sampleRate / _fftSize;
      var kickE = 0.0;
      for (var i = 1; i < _halfN; i++) {
        final f = i * binHz;
        if (f >= 40 && f <= 250) kickE += mag[i];
      }
      final kickRise = math.max(0.0, kickE - _prevKickE);
      _prevKickE = kickE;

      final osf = _melOsf(mag);
      // v2 KMIX: the bank hears the kick band too — the full-band OSF is
      // hi-hat dominated (x3_96_rolls: 16ths make 128 = 3 sixteenths the
      // strongest periodicity, 1.00 vs 96 0.75).
      final bankIn = bankV2 && _v2Kmix > 0
          ? (1 - _v2Kmix) * osf + _v2Kmix * _normKickBank(kickRise)
          : osf;
      _updateTempo(bankIn, tMs);
      // pll_kick_phase: the whole PLL (phase correction AND beat triggers)
      // hears the kick-mixed bank input. Phase-only was tried: identical PLL
      // phase, but the Dart side reads nativeIsBeat — golden on-target 44 %
      // vs 68 % with both.
      _updatePll(
          phaseFromKick
              ? _normKick(kickRise)
              : (bankV2 && pllKick ? bankIn : osf),
          tMs);

      out.add(Hop(tMs, osf, _nativeTempoBpm, _nativeTempoConf, _beatThisHop,
          _pllPhase, kickRise, _lastSalience,
          winner: _lastWinner, confNow: _lastConfNow));
      _beatThisHop = false;
    }
    return out;
  }

  var _kickMax = 1e-6;
  double _normKick(double rise) {
    if (!_isSilent) _kickMax = math.max(_kickMax * 0.998, math.max(rise, 1e-6));
    return (rise / _kickMax).clamp(0.0, 1.0);
  }

  double _melOsf(Float64List mag) {
    final cur = Float64List(_halfN);
    for (var i = 0; i < _halfN; i++) {
      final peak = math.max(mag[i], _whitePeak[i] * 0.997).clamp(1e-4, 1e9);
      _whitePeak[i] = peak;
      cur[i] = mag[i] / peak;
    }
    if (!_magInit) {
      _magInit = true;
      _magPrev.setAll(0, cur);
      return 0.0;
    }
    final binHz = _sampleRate / _fftSize;
    var osf = 0.0;
    for (var i = 1; i < _halfN; i++) {
      final f = i * binHz;
      final w = f < 200
          ? 4.0
          : f < 1000
              ? 2.0
              : f < 4000
                  ? 1.0
                  : 1.0 / math.sqrt(f / 4000);
      final d = cur[i] - _magPrev[i];
      if (d > 0) osf += d * w;
    }
    osf /= _halfN;
    _magPrev.setAll(0, cur);
    if (!_isSilent) {
      _osfRunningMax = math.max(_osfRunningMax * 0.998, math.max(osf, 0.001));
    }
    return (osf / _osfRunningMax).clamp(0.0, 1.0);
  }

  double _delayed(double lagHops) {
    final n = _osfRing.length;
    if (_osfRingCount <= lagHops + 1) return 0.0;
    final lo = lagHops.floor();
    final f = lagHops - lo;
    double at(int k) => _osfRing[(_osfRingHead - k - 1 + 3 * n) % n];
    return at(lo) * (1 - f) + at(lo + 1) * f;
  }

  void _updateTempo(double osf, double nowMs) {
    final ringN = _osfRing.length;
    _osfRing[_osfRingHead] = osf;
    _osfRingHead = (_osfRingHead + 1) % ringN;
    if (_osfRingCount < ringN) _osfRingCount++;
    _osfMean = _osfMean * 0.99 + osf * 0.01;

    var bestScore = 0.0;
    var bestIdx = -1;
    var sum = 0.0;
    for (var i = 0; i < _cands.length; i++) {
      final double product;
      if (bankV2) {
        final lag = 60000 / _cands[i] / _hopMs;
        double d(double k) {
          final v = _delayed(lag * k);
          return centre ? v - _osfMean : v;
        }
        final x = centre ? osf - _osfMean : osf;
        product = _v2Lags == 1
            ? x * d(1)
            : x * (d(1) + 0.7 * d(2) + 0.5 * d(3)) / 2.2;
      } else {
        final periodFrames = (60000 / _cands[i] / _hopMs)
            .round()
            .clamp(1, math.max(_osfRingCount - 1, 1)).toInt();
        final delayedIdx = (_osfRingHead - periodFrames - 1 + 540) % 180;
        final delayed =
            _osfRingCount > periodFrames ? _osfRing[delayedIdx] : 0.0;
        // Uncentred, every lag collects the same positive DC (E[osf]^2), so
        // noise scores as well as music. Centring leaves only the covariance.
        product = centre
            ? (osf - _osfMean) * (delayed - _osfMean)
            : osf * delayed;
      }
      _resonators[i] = math.max(
          0.0, _resonators[i] * (bankV2 ? _v2Decay : 0.94) + product);
      final prior = (_cands[i] >= 80 && _cands[i] <= 155) ? 0.20 : 0.0;
      final score = _resonators[i] * (1 + prior);
      sum += score;
      if (score > bestScore) {
        bestScore = score;
        bestIdx = i;
      }
    }

    if (nowMs >= dbgFrom && nowMs < dbgTo) {
      for (var i = 0; i < _cands.length; i++) {
        dbgScore[_cands[i]] = (dbgScore[_cands[i]] ?? 0) + _resonators[i];
      }
    }
    // v2: the previous winner keeps the crown unless beaten by [_v2Hyst].
    if (bankV2 && _v2Hyst > 1.0 && _v2Winner >= 0 && bestIdx >= 0 &&
        bestIdx != _v2Winner) {
      final prior = (_cands[_v2Winner] >= 80 && _cands[_v2Winner] <= 155)
          ? 0.20
          : 0.0;
      final keep = _resonators[_v2Winner] * (1 + prior);
      if (bestScore < keep * _v2Hyst) {
        bestIdx = _v2Winner;
        bestScore = keep;
      }
    }
    if (bankV2) _v2Winner = bestIdx;

    // Peak against the MEAN of the bank. On a periodic signal one resonator
    // runs away from the rest; on noise every resonator holds the same
    // uncentred DC, so the ratio sits just above 1 whatever the level is.
    final mean = sum / _cands.length;
    _lastSalience = mean > 0 ? bestScore / mean : 0.0;
    if (salienceMin > 0 && _lastSalience < salienceMin) {
      _nativeTempoConf = _nativeTempoConf * 0.9;
      return;
    }

    final noiseFloor = bestScore * 0.15;
    var activeScore = 0.0;
    for (var i = 0; i < _cands.length; i++) {
      final prior = (_cands[i] >= 80 && _cands[i] <= 155) ? 0.20 : 0.0;
      final score = _resonators[i] * (1 + prior);
      if (score >= noiseFloor) activeScore += score;
    }
    // v2 has ~5x the candidates, so the active share of the winner is ~5x
    // smaller for the same peak; scale it back to the shipped range.
    final confScale = 2.5 * _cands.length / _tempoCandidates.length;
    final confRaw = (activeScore > 0 && bestIdx >= 0)
        ? bestScore / activeScore * confScale
        : 0.0;
    final conf = confRaw.clamp(0.0, 1.0);
    if (bestIdx >= 0 && confRaw > 1.5 && !(bankV2 && _v2NoInhib)) {
      for (var i = 0; i < _resonators.length; i++) {
        if (i != bestIdx) _resonators[i] *= 0.75;
      }
    }
    final detectedBpm = bestIdx >= 0 ? _cands[bestIdx] : 0.0;
    _lastWinner = detectedBpm;
    _lastConfNow = conf;

    _nativeTempoConf = _nativeTempoConf * 0.9 + conf * 0.1;
    // v2 STABLE=<hops>: follow a winner that has held (±2 BPM) this long,
    // whatever the confidence (field: conf > 0.3 only ever on 128).
    var stableOk = false;
    if (bankV2 && _v2StableHops > 0 && detectedBpm > 0) {
      if ((detectedBpm - _v2StableBpm).abs() <= 2) {
        _v2StableCount++;
      } else {
        _v2StableBpm = detectedBpm;
        _v2StableCount = 0;
      }
      stableOk = _v2StableCount >= _v2StableHops;
    }
    if ((conf > 0.30 || stableOk) && detectedBpm > 0) {
      final ratio = _nativeTempoBpm > 0 ? detectedBpm / _nativeTempoBpm : 0.0;
      final octaveChallenge = _nativeTempoConf > 0.55 &&
          ((ratio >= 1.7 && ratio <= 2.3) || (ratio >= 0.43 && ratio <= 0.58));
      _octaveChallengeFrames = octaveChallenge ? _octaveChallengeFrames + 1 : 0;
      if (!octaveChallenge || _octaveChallengeFrames >= 135) {
        _nativeTempoBpm = _nativeTempoBpm == 0
            ? detectedBpm
            : _nativeTempoBpm * 0.92 + detectedBpm * 0.08;
        if (_nativeTempoConf > 0.6) _memorizedBpm = _nativeTempoBpm;
      }
    } else if (_nativeTempoConf < 0.45 &&
        _memorizedBpm > 0 &&
        // v2 MEMBRK=1: memory re-lock only right after a real break, not
        // whenever the confidence is low (on field audio: always).
        !(bankV2 && _v2MemBreakOnly && !_wasInBreakdown)) {
      if (osf > 0.35 && _osfRingCount > 5) {
        final expected = (60000 / _memorizedBpm / _hopMs)
            .round()
            .clamp(1, _osfRingCount - 1);
        final checkIdx = (_osfRingHead - expected - 1 + 3 * ringN) % ringN;
        if (_osfRing[checkIdx] > 0.3) {
          _memorizedOnsetCount++;
          if (_memorizedOnsetCount >= 2) {
            _nativeTempoBpm = _memorizedBpm;
            _nativeTempoConf = 0.55;
            _memorizedOnsetCount = 0;
          }
        } else {
          _memorizedOnsetCount = 0;
        }
      }
    }
  }

  var _beatThisHop = false;

  void _updatePll(double osf, double nowMs, {double? phaseIn}) {
    // pll_kick_phase: the phase correction (and the post-break snap) listen
    // to [phaseIn]; the beat triggers stay on the OSF, as on the phone.
    final ph = phaseIn ?? osf;
    if (_lastPllTimeMs == 0) {
      _lastPllTimeMs = nowMs;
      return;
    }
    final dt = nowMs - _lastPllTimeMs;
    _lastPllTimeMs = nowMs;

    final inj = injectBpm?.call(nowMs) ?? 0.0;
    final targetBpm = inj > 0
        ? inj
        : (_nativeTempoConf > 0.3 && _nativeTempoBpm > 0)
            ? _nativeTempoBpm
            : (_memorizedBpm > 0 ? _memorizedBpm : 0.0);
    if (targetBpm > 0) {
      final targetPeriod = 60000 / targetBpm;
      final blend = inj > 0
          ? 0.04
          : (_nativeTempoConf > 0.3 ? 0.04 * _nativeTempoConf : 0.002);
      _pllPeriodMs = _pllPeriodMs * (1 - blend) + targetPeriod * blend;
    }
    if (_pllPeriodMs > 0) _pllPhase = (_pllPhase + dt / _pllPeriodMs) % 1.0;

    if (ph > 0.35) {
      if (_wasInBreakdown && ph > 0.55 && _nativeTempoConf > 0.4) {
        _pllPhase = 0;
        _wasInBreakdown = false;
        _beatThisHop = true;
        _lastBeatMs = nowMs;
      } else {
        final phaseError = _pllPhase < 0.5 ? -_pllPhase : 1.0 - _pllPhase;
        _pllPhase = (_pllPhase + phaseError * ph * 0.30).clamp(0.0, 1.0);
      }
    }

    final refractory = math.max(_pllPeriodMs * 0.60, 280.0);
    if (osf > 0.55 && nowMs - _lastBeatMs > refractory) {
      _beatThisHop = true;
      _lastBeatMs = nowMs;
    }
    if (_pllPhase < 0.10 &&
        _nativeTempoConf > 0.45 &&
        nowMs - _lastBeatMs > refractory) {
      _beatThisHop = true;
      _lastBeatMs = nowMs;
    }
  }

  static void _fft(Float64List re, Float64List im) {
    final n = re.length;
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
      final ang = -2 * math.pi / len;
      final wr = math.cos(ang), wi = math.sin(ang);
      for (var i = 0; i < n; i += len) {
        var cr = 1.0, ci = 0.0;
        for (var k = 0; k < len ~/ 2; k++) {
          final ur = re[i + k], ui = im[i + k];
          final vr = re[i + k + len ~/ 2] * cr - im[i + k + len ~/ 2] * ci;
          final vi = re[i + k + len ~/ 2] * ci + im[i + k + len ~/ 2] * cr;
          re[i + k] = ur + vr;
          im[i + k] = ui + vi;
          re[i + k + len ~/ 2] = ur - vr;
          im[i + k + len ~/ 2] = ui - vi;
          final ncr = cr * wr - ci * wi;
          ci = cr * wi + ci * wr;
          cr = ncr;
        }
      }
    }
  }
}

Float64List _readWav(File f) {
  final b = f.readAsBytesSync();
  final d = ByteData.sublistView(b);
  var pos = 12;
  var dataOff = -1, dataLen = 0, bits = 16, channels = 1;
  while (pos + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(pos, pos + 4));
    final size = d.getUint32(pos + 4, Endian.little);
    if (id == 'fmt ') {
      channels = d.getUint16(pos + 10, Endian.little);
      bits = d.getUint16(pos + 22, Endian.little);
    } else if (id == 'data') {
      dataOff = pos + 8;
      dataLen = size;
      break;
    }
    pos += 8 + size + (size.isOdd ? 1 : 0);
  }
  if (dataOff < 0 || bits != 16) throw StateError('unsupported wav ${f.path}');
  final n = dataLen ~/ 2 ~/ channels;
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    out[i] = d.getInt16(dataOff + i * 2 * channels, Endian.little) / 32768.0;
  }
  return out;
}

/// Median absolute phase error against the known true beat, and the circular
/// concentration of that error.
(double, double) _phaseStats(List<Hop> hops, double bpm) {
  final beatMs = 60000.0 / bpm;
  final errs = <double>[];
  for (final h in hops) {
    if (h.conf < 0.45) continue;
    var e = (h.phase - (h.tMs % beatMs) / beatMs) % 1.0;
    if (e >= 0.5) e -= 1.0;
    errs.add(e);
  }
  if (errs.isEmpty) return (double.nan, 0);
  var c = 0.0, s = 0.0;
  for (final e in errs) {
    c += math.cos(2 * math.pi * e);
    s += math.sin(2 * math.pi * e);
  }
  errs.sort();
  return (errs[errs.length ~/ 2], math.sqrt(c * c + s * s) / errs.length);
}

/// True tempo at [tMs] from the truth sidecar (before / after the
/// transition), or the constant tempo of a plain signal.
double Function(double) _truth(String name, double plain) {
  final f = File('tools/signals/$name.truth.json');
  if (!f.existsSync()) return (_) => plain;
  final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
  final tr = (j['transition_ms'] as num).toDouble();
  final before = (j['bpm_before'] as num?)?.toDouble() ??
      (j['bpm_after'] as num).toDouble();
  final after = (j['bpm_after'] as num).toDouble();
  return (t) => t < tr ? before : after;
}

/// Share of hops (after 5 s, conf > 0.3) whose bank tempo is right (±3 %,
/// octaves allowed) and whose tempo is a 3:2 / 2:3 of the truth.
(double, double, int) _bankScore(List<Hop> hops, double Function(double) truth) {
  var n = 0, ok = 0, three = 0;
  for (final h in hops) {
    if (h.tMs < 5000 || h.bpm <= 0) continue;
    final tb = truth(h.tMs);
    if (tb <= 0) continue;
    n++;
    final r = h.bpm / tb;
    bool near(double m) => (r / m - 1).abs() <= 0.03;
    if (near(1) || near(2) || near(0.5)) ok++;
    if (near(1.5) || near(2 / 3) || near(0.75) || near(4 / 3)) three++;
  }
  return n == 0 ? (0, 0, 0) : (ok / n, three / n, n);
}

void main() {
  test('field audio: bank v1 vs v2 per 10 s (WAV=<file>)', () {
    final path = Platform.environment['WAV'];
    if (path == null) return;
    final pcm = _readWav(File(path));
    final hv1 = NativeSim().run(pcm);
    final hv2 = NativeSim(
            bankV2: true,
            dense: true,
            centre: Platform.environment['CENTRE'] == '1')
        .run(pcm);
    final dump = Platform.environment['DUMP'];
    if (dump != null) {
      final sb = StringBuffer();
      for (var i = 0; i < hv1.length && i < hv2.length; i += 47) {
        final a = hv1[i], b = hv2[i];
        sb.writeln(jsonEncode({
          't': a.tMs.round(),
          'b1': a.bpm, 'c1': a.conf, 'w1': a.winner, 'k1': a.confNow,
          'b2': b.bpm, 'c2': b.conf, 'w2': b.winner, 'k2': b.confNow,
        }));
      }
      File(dump).writeAsStringSync(sb.toString());
    }
    String med(List<Hop> hs, double a, double b) {
      final v = hs
          .where((h) => h.tMs >= a && h.tMs < b && h.bpm > 0)
          .map((h) => h.bpm)
          .toList()
        ..sort();
      return v.isEmpty ? '  -  ' : v[v.length ~/ 2].toStringAsFixed(0).padLeft(5);
    }

    stdout.writeln('   t      v1    v2   (bank tempo median per 10 s)');
    for (var t = 0.0; t < pcm.length / _sampleRate * 1000; t += 10000) {
      stdout.writeln('${(t / 1000).toStringAsFixed(0).padLeft(5)}s '
          '${med(hv1, t, t + 10000)} ${med(hv2, t, t + 10000)}');
    }
  }, timeout: const Timeout(Duration(minutes: 60)));

  test('bank v1 vs v2 (BANKCMP=1)', () {
    if (Platform.environment['BANKCMP'] != '1') return;
    final only = (Platform.environment['SIGNALS'] ?? '').split(',')
      ..removeWhere((x) => x.isEmpty);
    var s1 = 0.0, s2 = 0.0, t1 = 0.0, t2 = 0.0, k = 0;
    for (final e in _signals.entries) {
      if (only.isNotEmpty && !only.any((o) => e.key.startsWith(o))) continue;
      final wav = File('tools/signals/${e.key}.wav');
      if (!wav.existsSync()) continue;
      final pcm = _readWav(wav);
      final truth = _truth(e.key, e.value);
      final hv1 = NativeSim().run(pcm);
      final sim2 = NativeSim(
          bankV2: true,
          dense: Platform.environment['DENSE'] != '0',
          centre: Platform.environment['CENTRE'] == '1');
      final hv2 = sim2.run(pcm);
      if (sim2.dbgScore.isNotEmpty) {
        final top = sim2.dbgScore.entries.toList()
          ..sort((x, y) => y.value.compareTo(x.value));
        final mx = top.first.value;
        stdout.writeln('  v2 scores: ${top.take(10).map((x) => '${x.key.round()}:${(x.value / mx).toStringAsFixed(2)}').join(' ')}');
        final want = [64.0, 96.0, 128.0, 130.0, 192.0];
        stdout.writeln('  v2 at: ${want.map((w) => '${w.round()}:${((sim2.dbgScore[w] ?? 0) / mx).toStringAsFixed(2)}').join(' ')}');
      }
      final a = _bankScore(hv1, truth);
      final b = _bankScore(hv2, truth);
      if (Platform.environment['HIST'] == '1') {
        String hist(List<Hop> hs) {
          final c = <int, int>{};
          final lo = double.parse(Platform.environment['FROM'] ?? '5000');
          final hi = double.parse(Platform.environment['TO'] ?? '1e9');
          for (final h in hs.where((h) => h.tMs > lo && h.tMs < hi)) {
            final k = (h.bpm / 5).round() * 5;
            c[k] = (c[k] ?? 0) + 1;
          }
          final top = c.entries.toList()..sort((x, y) => y.value - x.value);
          return top.take(4).map((x) => '${x.key}:${x.value}').join(' ');
        }
        stdout.writeln('  v1 ${hist(hv1)} | v2 ${hist(hv2)}');
      }
      if (a.$3 == 0) {
        double c(List<Hop> hs) =>
            hs.where((h) => h.tMs > 5000 && h.conf > 0.45).length /
            math.max(1, hs.where((h) => h.tMs > 5000).length);
        stdout.writeln('${e.key.padRight(18)} (control) native conf>0.45 '
            '${(100 * c(hv1)).round()}% -> ${(100 * c(hv2)).round()}%');
        continue;
      }
      stdout.writeln('${e.key.padRight(18)} right ${(100 * a.$1).round()}% -> '
          '${(100 * b.$1).round()}%   3:2 ${(100 * a.$2).round()}% -> '
          '${(100 * b.$2).round()}%');
      s1 += a.$1; s2 += b.$1; t1 += a.$2; t2 += b.$2; k++;
    }
    if (k > 0) {
      stdout.writeln('MEAN right ${(100 * s1 / k).round()}% -> '
          '${(100 * s2 / k).round()}%   3:2 ${(100 * t1 / k).round()}% -> '
          '${(100 * t2 / k).round()}%');
    }
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('native front end, offline', () {
    if (Platform.environment['BANKCMP'] == '1' ||
        Platform.environment['WAV'] != null) {
      return;
    }
    final sal = double.parse(Platform.environment['SAL'] ?? '0');
    final centre = Platform.environment['CENTRE'] == '1';
    final emit = Platform.environment['EMIT'] == '1';
    final emitKick = Platform.environment['KICK'] == '1';
    final tag = Platform.environment['TAG'] ?? '.sim';
    // INJ=<show tag>: read the published tempo per second from
    // tools/results/<name>.show.w0.25.<INJ>.jsonl and inject it into the PLL
    // (pll_tempo_inject, open-loop: the published tempo does not depend on
    // the PLL phase, only on the bank / IOI / BEX).
    final injTag = Platform.environment['INJ'];
    final only = (Platform.environment['SIGNALS'] ?? '').split(',')
      ..removeWhere((x) => x.isEmpty);

    for (final e in _signals.entries) {
      if (only.isNotEmpty && !only.any((o) => e.key.startsWith(o))) continue;
      final wav = File('tools/signals/${e.key}.wav');
      if (!wav.existsSync()) continue;
      final pcm = _readWav(wav);

      double Function(double)? inject;
      if (injTag != null) {
        final f = File('tools/results/${e.key}.show.w0.25.$injTag.jsonl');
        if (f.existsSync()) {
          final pts = <(double, double)>[];
          for (final l in f.readAsLinesSync()) {
            if (!l.contains('"e":"st"')) continue;
            final m = jsonDecode(l) as Map<String, dynamic>;
            pts.add(((m['t'] as num).toDouble(), (m['bpm'] as num).toDouble()));
          }
          inject = (t) {
            var v = 0.0;
            for (final p in pts) {
              if (p.$1 > t) break;
              v = p.$2;
            }
            return v;
          };
        }
      }
      // BANK=v2: the Kotlin nb_v2 (defaults above = the shipped constants).
      final v2 = Platform.environment['BANK'] == 'v2';
      final base = NativeSim(
              salienceMin: sal,
              centre: centre,
              injectBpm: inject,
              bankV2: v2,
              dense: v2,
              pllKick: v2 && Platform.environment['PLLKICK'] == '1')
          .run(pcm);
      final kick = NativeSim(salienceMin: sal, centre: centre, phaseFromKick: true).run(pcm);

      final salVals = base.map((h) => h.salience).where((v) => v > 0).toList()
        ..sort();
      final salMed = salVals.isEmpty ? 0.0 : salVals[salVals.length ~/ 2];
      final conf = base.where((h) => h.conf > 0.45).length / base.length;
      final bpm = base.isEmpty ? 0.0 : base.last.bpm;

      String pass(double x) =>
          '${(100 * salVals.where((v) => v >= x).length / math.max(1, salVals.length)).round()}';
      var line = '${e.key.padRight(16)} bpm=${bpm.toStringAsFixed(1)}'
          ' conf>0.45=${(100 * conf).toStringAsFixed(0)}%'
          ' salience_med=${salMed.toStringAsFixed(2)}'
          ' pass@2/2.5/3/3.5=${pass(2)}/${pass(2.5)}/${pass(3)}/${pass(3.5)}%';
      if (e.value > 0) {
        final (bm, br) = _phaseStats(base, e.value);
        final (km, kr) = _phaseStats(kick, e.value);
        line += '  osfPhase=${bm.toStringAsFixed(3)}b R=${br.toStringAsFixed(2)}'
            '  kickPhase=${km.toStringAsFixed(3)}b R=${kr.toStringAsFixed(2)}';
      }
      stdout.writeln(line);

      if (emit) _emit(e.key, emitKick ? kick : base, tag);
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}

/// Rewrites the golden trace with the simulated native fields, leaving every
/// other feature untouched, so replay_show sees one changed variable.
void _emit(String name, List<Hop> hops, String tag) {
  final src = File('tools/results/$name.golden.jsonl');
  if (!src.existsSync()) return;
  final out = StringBuffer();
  var hi = 0;
  for (final line in src.readAsLinesSync()) {
    final text = line.trim();
    if (text.isEmpty) continue;
    final map = jsonDecode(text) as Map<String, dynamic>;
    if (map['type'] != 'features') {
      out.writeln(text);
      continue;
    }
    final t = (map['t'] as num).toDouble();
    // Latch across the feature interval exactly as the plugin does: a beat in
    // either hop of the pair is reported, and the strength is the peak.
    var beat = false;
    var osf = 0.0;
    while (hi < hops.length && hops[hi].tMs <= t) {
      beat = beat || hops[hi].isBeat;
      osf = math.max(osf, hops[hi].osf);
      hi++;
    }
    final h = hops[math.min(hi, hops.length - 1)];
    map['nativeTempoBpm'] = h.bpm;
    map['nativeTempoConf'] = h.conf;
    map['nativeBeatPhase'] = h.phase;
    map['nativeIsBeat'] = beat;
    map['nativeOsf'] = osf;
    map['nativeSalience'] = h.salience;
    out.writeln(jsonEncode(map));
  }
  File('tools/results/$name$tag.golden.jsonl').writeAsStringSync(out.toString());
}
