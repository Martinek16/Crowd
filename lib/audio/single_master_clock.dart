import '../core/dsp_params.dart';
import 'master_clock_feed.dart';

/// Frame-rate 2D Kalman master clock (`[phi, omega]`) with Out-Of-Sequence
/// Measurement (OOSM) fusion for `BeatMlEngine`, gated DSP kick
/// micro-locking, and modality-specific predictive fire leads (issue-145).
///
/// Replaces the fragmented v179 timing stack (`BeatClock` + `ShowClock` +
/// `BarCadence` 0.04 steady gear + 12-stage tempo overrides + frozen
/// `AdaptiveFireLead`) with one unified source of truth shared by `Basic`,
/// `Pulse`, `Flow`, and `Flash`.
///
/// Pure Dart, deterministic, injected monotonic time (`nowMs`).
class SingleMasterClock {
  /// Remote kill switch (`smc_enabled`, dark-launched OFF to preserve v173 ShowClock stability).
  bool _enabled = false;

  // Tempo bounds: 50..200 BPM in beats/sec.
  static const double minOmega = 50.0 / 60.0; // ~0.8333 Hz
  static const double maxOmega = 200.0 / 60.0; // ~3.3333 Hz
  static const double defaultOmega = 120.0 / 60.0; // 2.0 Hz

  /// Psychophysical early-visual PSS bias (screen slightly ahead of sound).
  static const double tauPssBiasSec = 0.012;

  /// Process noise std-dev on tempo rate `omega` (beats/s / sqrt(s)).
  double _sigmaOmega = 0.03;

  // 2D Kalman state:
  //   _phi: continuous beat phase (beats; integer crossings = beats).
  //   _omega: beat rate (beats / second = BPM / 60).
  double _phi = 0.0;
  double _omega = defaultOmega;

  // What the lights follow: [_phi] with every correction spread out, so a
  // change never comes more than [_slew] of a beat early or late (issue-175).
  double _out = 0.0;
  double _slew = 0.25;

  bool _kicks = true;
  double _rKick = 0.0035;

  // Measurement noise of one reading: beats^2 and (beats/s)^2.
  double _r00 = 0.001;
  double _r11 = 0.012;

  // Where the bar starts, from the model's downbeats: votes per beat of a bar.
  final List<double> _barVotes = List<double>.filled(8, 0.0);
  int _bpb = 4;

  // 2x2 symmetric error covariance P = [[p00, p01], [p01, p11]].
  double _p00 = 0.25;
  double _p01 = 0.0;
  double _p11 = 0.25;

  // Tracking state.
  bool _initialized = false;
  double _lastNowMs = -1.0;
  double _lastMeasurementMs = -1.0;
  int _fusionCount = 0;

  // Modality-specific predictive fire lead (bounded 2-speed Huber-EMA).
  double _screenLeadSec = 0.050; // + 12 ms PSS bias -> 62 ms total lead
  double _torchHalLatencySec = 0.055;
  int _screenWarmupBeats = 0;
  int _torchWarmupSamples = 0;
  final List<double> _torchSamples = <double>[];
  static const int _warmupLimit = 15;
  static const double _warmupAlpha = 0.20;
  static const double _steadyAlpha = 0.05;
  static const double _huberClipSec = 0.025; // ±25 ms innovation clip

  // Continuous screen/torch beat-crossing edge trackers.
  int _lastScreenBeatFloor = -1;
  int _lastTorchBeatFloor = -1;
  double _lastScreenEdgeMs = -10000.0;
  double _lastTorchEdgeMs = -10000.0;
  bool _screenBeatEdge = false;
  bool _torchBeatEdge = false;
  int _beatIndex = 0;

  // Diagnostic counters.
  double _lastMahalanobis = 0.0;
  int _inflationCount = 0;

  bool get enabled => _enabled;

  /// `smc_kicks`: bass hits near a beat correct the clock too.
  bool get kicks => _kicks;
  bool get initialized => _initialized;
  double get phi => _phi;
  double get omega => _omega;
  double get bpm => _omega * 60.0;
  double get beatPeriodSec => 1.0 / _omega.clamp(minOmega, maxOmega);
  double get beatPeriodMs => beatPeriodSec * 1000.0;
  double get phaseVariance => _p00;
  double get omegaVariance => _p11;
  double get screenLeadSec => _screenLeadSec;
  double get torchHalLatencySec => _torchHalLatencySec;
  double get lastMahalanobis => _lastMahalanobis;
  int get inflationCount => _inflationCount;
  int get beatIndex => _beatIndex;

  /// Continuous predicted screen phase (beats), including 12 ms PSS early bias.
  double get screenPhase => _out + _omega * screenLeadTotalSec;

  /// How long before the heard beat the screen changes (s).
  double get screenLeadTotalSec => _screenLeadSec + tauPssBiasSec;

  /// How long before the heard beat the torch is commanded (s).
  double get torchLeadTotalSec => screenLeadTotalSec + _torchHalLatencySec;

  /// The heard beat itself, without any lead (beats).
  double get beatPhaseFrac => _frac(_out);
  double get msToNextBeat => (1.0 - beatPhaseFrac) * beatPeriodMs;

  /// Number of the beat the screen / the torch has already shown.
  int get screenBeat => screenPhase.floor();
  int get torchBeat => torchPhase.floor();

  /// Position in the bar of the last heard beat, -1 while unknown.
  int get beatInBar => _barStart < 0 ? -1 : (_out.floor() - _barStart) % _bpb;

  /// The model has named the same first beat of the bar over and over.
  bool get barSure => _barStart >= 0 && _barVotes[_barStart] >= 3.0;

  int get _barStart {
    var best = 0;
    for (var i = 1; i < _bpb; i++) {
      if (_barVotes[i] > _barVotes[best]) best = i;
    }
    return _barVotes[best] < 1.5 ? -1 : best;
  }

  /// Fractional screen phase in `[0, 1)`.
  double get screenPhaseFrac => _frac(screenPhase);

  /// Continuous predicted rear-LED torch phase (beats), compensating both
  /// visual/audio lead and measured Android/iOS HAL torch turn-on latency.
  double get torchPhase =>
      _out + _omega * torchLeadTotalSec;

  /// Fractional torch phase in `[0, 1)`.
  double get torchPhaseFrac => _frac(torchPhase);

  /// True on the exact `predict()` step where `screenPhase` crossed an integer.
  bool get screenBeatEdge => _screenBeatEdge;

  /// True on the exact `predict()` step where `torchPhase` crossed an integer.
  bool get torchBeatEdge => _torchBeatEdge;

  /// Milliseconds until the next predicted screen beat crossing.
  double get msToNextScreenBeat => (1.0 - screenPhaseFrac) * beatPeriodMs;

  /// Milliseconds until the next predicted torch beat crossing.
  double get msToNextTorchBeat => (1.0 - torchPhaseFrac) * beatPeriodMs;

  /// Automatic half-time stride above 168 BPM for high-contrast beat effects
  /// (WCAG 2.2 SC 2.3.1 margin below 2.8 Hz).
  int get recommendedStride => bpm > 168.0 ? 2 : 1;

  /// True if a valid measurement was fused recently (within 8 beats or 6 s).
  bool isLocked(double nowMs) {
    if (!_initialized || _lastMeasurementMs < 0) return false;
    final staleLimitMs = (8.0 * beatPeriodMs).clamp(3000.0, 8000.0);
    return (nowMs - _lastMeasurementMs) <= staleLimitMs && _p00 < 0.12;
  }

  /// `smc_no_model_hold_ms`: how long the start waits for the model's first
  /// word before the old trackers take over ([MasterClockFeed.holding]). The
  /// iPhone's came after 3.2 s and the show started on a wrong tempo (audit
  /// 190).
  double startNoModelHoldMs = MasterClockFeed.noModelHoldMs;

  /// `smc_start_fold_bpm` (0 = off): the show does not start above this; the
  /// half is taken instead. The model named double time for the first six
  /// seconds of a show and it ran like that for fourteen (audit 190). A start
  /// too slow climbs back by the octave rule, a start too fast stays.
  double startFoldBpm = 0;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _enabled = cfgBool(cfg, 'smc_enabled') ?? _enabled;
    _kicks = cfgBool(cfg, 'smc_kicks') ?? _kicks;
    _rKick = cfgDouble(cfg, 'smc_r_kick')?.clamp(1e-4, 1.0) ?? _rKick;
    _sigmaOmega =
        cfgDouble(cfg, 'smc_sigma_w')?.clamp(0.005, 0.15) ?? _sigmaOmega;
    _r00 = cfgDouble(cfg, 'smc_r_phase')?.clamp(1e-5, 0.1) ?? _r00;
    _r11 = cfgDouble(cfg, 'smc_r_tempo')?.clamp(1e-5, 1.0) ?? _r11;
    _slew = cfgDouble(cfg, 'smc_slew')?.clamp(0.02, 0.5) ?? _slew;
    startNoModelHoldMs = cfgDouble(cfg, 'smc_no_model_hold_ms')
            ?.clamp(MasterClockFeed.noModelHoldMs, MasterClockFeed.startHoldMaxMs) ??
        startNoModelHoldMs;
    final fold = cfgDouble(cfg, 'smc_start_fold_bpm');
    if (fold != null) startFoldBpm = fold <= 0 ? 0 : fold.clamp(140.0, 200.0);
    final scrLeadMs = cfgDouble(cfg, 'smc_screen_lead_ms');
    if (scrLeadMs != null) {
      _screenLeadSec = (scrLeadMs / 1000.0).clamp(0.015, 0.110);
    }
    final torchLatMs = cfgDouble(cfg, 'smc_torch_hal_ms');
    if (torchLatMs != null) {
      _torchHalLatencySec = (torchLatMs / 1000.0).clamp(0.020, 0.180);
    }
  }

  void reset() {
    _phi = 0.0;
    _out = 0.0;
    _barVotes.fillRange(0, _barVotes.length, 0.0);
    _omega = defaultOmega;
    _p00 = 0.25;
    _p01 = 0.0;
    _p11 = 0.25;
    _initialized = false;
    _lastNowMs = -1.0;
    _lastMeasurementMs = -1.0;
    _fusionCount = 0;
    _screenWarmupBeats = 0;
    _torchWarmupSamples = 0;
    _torchSamples.clear();
    _lastScreenBeatFloor = -1;
    _lastTorchBeatFloor = -1;
    _lastScreenEdgeMs = -10000.0;
    _lastTorchEdgeMs = -10000.0;
    _screenBeatEdge = false;
    _torchBeatEdge = false;
    _beatIndex = 0;
    _lastMahalanobis = 0.0;
    _inflationCount = 0;
  }

  /// Reset Huber-EMA warmup counter after an audio route change (BT / speaker).
  void notifyAudioRouteChange() {
    _screenWarmupBeats = 0;
    _torchWarmupSamples = 0;
  }

  /// Starts on (or jumps to) a tempo with a beat heard at [beatAtMs]. The beat
  /// numbers never go back, and lights already running glide to the new place.
  void seed({
    required double bpm,
    required double beatAtMs,
    required double nowMs,
  }) {
    if (!bpm.isFinite || bpm <= 0 || !beatAtMs.isFinite || !nowMs.isFinite) {
      return;
    }
    _omega = (bpm / 60.0).clamp(minOmega, maxOmega);
    final frac = _frac(_omega * (nowMs - beatAtMs) / 1000.0);
    if (_initialized) {
      _phi = _out + _wrapHalf(frac - _frac(_out));
    } else {
      _phi = _out.ceilToDouble() + frac;
      _out = _phi;
      _lastScreenBeatFloor = screenPhase.floor();
      _lastTorchBeatFloor = torchPhase.floor();
    }
    _p00 = 0.15;
    _p01 = 0.0;
    _p11 = 0.08;
    _barVotes.fillRange(0, _barVotes.length, 0.0);
    _initialized = true;
    _lastNowMs = nowMs;
    _lastMeasurementMs = nowMs;
    _fusionCount++;
  }

  /// The beat is on the other side: the lights glide there.
  void shiftHalfBeat() {
    _phi += _phi > _out ? -0.5 : 0.5;
    _barVotes.fillRange(0, _barVotes.length, 0.0);
  }

  /// How far (beats) the clock is from a beat heard at [beatAtMs]; positive =
  /// the clock is behind it. [halfBeats]: the model names every half beat, so
  /// only the place inside the half beat counts.
  double phaseError(double beatAtMs, double nowMs, {bool halfBeats = false}) {
    final at = _phi - _omega * (nowMs - beatAtMs) / 1000.0;
    return halfBeats ? 0.5 * _wrapHalf(-_frac(2.0 * at)) : _wrapHalf(-_frac(at));
  }

  /// A downbeat the model heard at [downAtMs].
  void noteDownbeat(double downAtMs, double nowMs, int beatsPerBar) {
    if (!_initialized || !downAtMs.isFinite) return;
    final bpb = beatsPerBar.clamp(2, 8);
    if (bpb != _bpb) {
      _bpb = bpb;
      _barVotes.fillRange(0, _barVotes.length, 0.0);
    }
    final beat = (_phi - _omega * (nowMs - downAtMs) / 1000.0).round();
    for (var i = 0; i < _bpb; i++) {
      _barVotes[i] *= 0.9;
    }
    _barVotes[beat % _bpb] += 1.0;
  }

  /// Frame-rate Kalman prediction step. Advances continuous phase and covariance
  /// by `dtSec` (the error growth capped at 0.25 s; the beat itself runs on
  /// through a hole in the sound) and detects screen/torch beat edges.
  void predict(double dtSec, {double? nowMs}) {
    _screenBeatEdge = false;
    _torchBeatEdge = false;
    if (!dtSec.isFinite || dtSec <= 0.0) {
      if (nowMs != null && nowMs.isFinite) _lastNowMs = nowMs;
      return;
    }
    final dt = dtSec.clamp(0.0, 0.25);
    if (nowMs != null && nowMs.isFinite) _lastNowMs = nowMs;

    // x_{k|k-1} = F x_{k-1}
    final advance = _omega * dtSec.clamp(0.0, 10.0);
    _phi += advance;
    final reach = _slew * advance;
    _out += advance + (_phi - advance - _out).clamp(-reach, reach);

    // P_{k|k-1} = F P F^T + Q
    final q = _sigmaOmega * _sigmaOmega;
    final dt2 = dt * dt;
    final dt3 = dt2 * dt;
    final np00 = _p00 + 2.0 * dt * _p01 + dt2 * _p11 + q * (dt3 / 3.0);
    final np01 = _p01 + dt * _p11 + q * (dt2 / 2.0);
    final np11 = _p11 + q * dt;
    _p00 = np00.clamp(1e-6, 4.0);
    _p01 = np01.clamp(-2.0, 2.0);
    _p11 = np11.clamp(1e-6, 4.0);

    // Detect integer crossings on modality-specific predicted phases with a
    // sub-beat refractory guard so Kalman phase nudges never double-trigger
    // two edges inside the same beat interval.
    final minEdgeGapMs = 0.45 * beatPeriodMs;
    final edgeNowMs = (nowMs != null && nowMs.isFinite) ? nowMs : _lastNowMs;
    final scrFloor = screenPhase.floor();
    if (_lastScreenBeatFloor < 0) {
      _lastScreenBeatFloor = scrFloor;
    } else if (scrFloor > _lastScreenBeatFloor) {
      final gapOk = edgeNowMs < 0.0 || (edgeNowMs - _lastScreenEdgeMs) >= minEdgeGapMs;
      if (gapOk) {
        _screenBeatEdge = true;
        _beatIndex += (scrFloor - _lastScreenBeatFloor);
        if (edgeNowMs >= 0.0) _lastScreenEdgeMs = edgeNowMs;
      }
      _lastScreenBeatFloor = scrFloor;
    } else if (_lastScreenBeatFloor - scrFloor > 1) {
      // Large backward covariance-inflated jump: re-anchor without stalling.
      _lastScreenBeatFloor = scrFloor;
    }

    final torchFloor = torchPhase.floor();
    if (_lastTorchBeatFloor < 0) {
      _lastTorchBeatFloor = torchFloor;
    } else if (torchFloor > _lastTorchBeatFloor) {
      final gapOk = edgeNowMs < 0.0 || (edgeNowMs - _lastTorchEdgeMs) >= minEdgeGapMs;
      if (gapOk) {
        _torchBeatEdge = true;
        if (edgeNowMs >= 0.0) _lastTorchEdgeMs = edgeNowMs;
      }
      _lastTorchBeatFloor = torchFloor;
    } else if (_lastTorchBeatFloor - torchFloor > 1) {
      _lastTorchBeatFloor = torchFloor;
    }
  }

  /// Convenience step using monotonic millisecond timestamps.
  void stepTo(double nowMs) {
    if (!nowMs.isFinite) return;
    if (_lastNowMs < 0.0 || nowMs < _lastNowMs) {
      _lastNowMs = nowMs;
      return;
    }
    final dtSec = (nowMs - _lastNowMs) / 1000.0;
    predict(dtSec, nowMs: nowMs);
  }

  /// Out-Of-Sequence Measurement (OOSM) Kalman update from `BeatMlEngine`
  /// (or fallback tempo/phase tracker when BeatML is warming up).
  ///
  /// Projects current state back by `tauD = beatAgeMs / 1000 + frameDelaySec`
  /// using `H_OOSM = [[1, -tauD], [0, 1]]`, computes circular phase innovation,
  /// and applies adaptive covariance inflation when Mahalanobis `d^2 > 9.0`.
  void fuseBmlMeasurement({
    required double bpm,
    required double beatAgeMs,
    required double confidence,
    required double nowMs,
    double frameDelaySec = 0.020,
  }) {
    if (!bpm.isFinite ||
        !beatAgeMs.isFinite ||
        !confidence.isFinite ||
        !nowMs.isFinite) {
      return;
    }
    if (bpm < 45.0 || bpm > 220.0 || beatAgeMs < 0.0 || beatAgeMs > 4000.0) {
      return;
    }
    final omegaMeas = (bpm / 60.0).clamp(minOmega, maxOmega);
    final tauD = (beatAgeMs / 1000.0 + frameDelaySec).clamp(0.0, 4.0);
    final conf = confidence.clamp(0.25, 1.0);

    // Cold-start seed on first valid measurement.
    if (!_initialized) {
      _omega = omegaMeas;
      _phi = (omegaMeas * tauD);
      _out = _phi;
      _p00 = 0.04 / conf;
      _p01 = 0.0;
      _p11 = 0.02 / conf;
      _initialized = true;
      _lastNowMs = nowMs;
      _lastMeasurementMs = nowMs;
      _lastScreenBeatFloor = screenPhase.floor();
      _lastTorchBeatFloor = torchPhase.floor();
      _fusionCount = 1;
      return;
    }

    // Innovation:
    //   y_phi = wrap[-0.5, 0.5)(0 - frac(phi - omega * tauD))
    //   y_w   = omega_BeatML - omega
    final predictedAtBeat = _phi - _omega * tauD;
    _update(
      yPhi: _wrapHalf(-_frac(predictedAtBeat)),
      yW: omegaMeas - _omega,
      tauD: tauD,
      conf: conf,
      nowMs: nowMs,
    );
  }

  /// One reading [MasterClockFeed] has let through: [error] from [phaseError].
  void fusePhase({
    required double bpm,
    required double error,
    required double conf,
    required double nowMs,
    required double ageMs,
  }) {
    if (!_initialized || !bpm.isFinite || bpm <= 0) return;
    _update(
      yPhi: error,
      yW: (bpm / 60.0).clamp(minOmega, maxOmega) - _omega,
      tauD: (ageMs / 1000.0).clamp(0.0, 4.0),
      conf: conf.clamp(0.25, 1.0),
      nowMs: nowMs,
    );
  }

  void _update({
    required double yPhi,
    required double yW,
    required double tauD,
    required double conf,
    required double nowMs,
  }) {
    // Measurement noise R = diag(r00, r11), inversely scaled by confidence.
    final invConf2 = 1.0 / (conf * conf);
    final r00 = _r00 * invConf2; // ~0.05 beat std at conf=1
    final r11 = _r11 * invConf2; // ~0.04 beats/s (~2.4 BPM) std at conf=1

    // H = [[1, -tauD], [0, 1]]. Compute S = H P H^T + R.
    var s00 = _p00 - 2.0 * tauD * _p01 + tauD * tauD * _p11 + r00;
    var s01 = _p01 - tauD * _p11;
    var s11 = _p11 + r11;
    var det = s00 * s11 - s01 * s01;
    if (det <= 1e-12) return;

    // Mahalanobis distance d^2 = y^T S^-1 y.
    final d2 =
        (s11 * yPhi * yPhi - 2.0 * s01 * yPhi * yW + s00 * yW * yW) / det;
    _lastMahalanobis = d2;

    // Adaptive covariance inflation on DJ tempo jumps / post-breakdown re-entry.
    if (d2 > 9.0) {
      _p00 = (_p00 + 0.08).clamp(1e-6, 4.0);
      _p11 = (_p11 + 0.04).clamp(1e-6, 4.0);
      _inflationCount++;
      s00 = _p00 - 2.0 * tauD * _p01 + tauD * tauD * _p11 + r00;
      s01 = _p01 - tauD * _p11;
      s11 = _p11 + r11;
      det = s00 * s11 - s01 * s01;
      if (det <= 1e-12) return;
    }

    // P H^T = [[p00 - tauD * p01, p01], [p01 - tauD * p11, p11]]
    final ph00 = _p00 - tauD * _p01;
    final ph01 = _p01;
    final ph10 = _p01 - tauD * _p11;
    final ph11 = _p11;

    // S^-1 = (1/det) * [[s11, -s01], [-s01, s00]]
    final invDet = 1.0 / det;
    final si00 = s11 * invDet;
    final si01 = -s01 * invDet;
    final si11 = s00 * invDet;

    // K = (P H^T) S^-1
    final k00 = ph00 * si00 + ph01 * si01;
    final k01 = ph00 * si01 + ph01 * si11;
    final k10 = ph10 * si00 + ph11 * si01;
    final k11 = ph10 * si01 + ph11 * si11;

    // State update: x = x + K y
    _phi += k00 * yPhi + k01 * yW;
    _omega = (_omega + k10 * yPhi + k11 * yW).clamp(minOmega, maxOmega);

    // Covariance update: P = (I - K H) P
    // I - K H = [[1 - k00, k00*tauD - k01], [-k10, 1 + k10*tauD - k11]]
    final ik00 = 1.0 - k00;
    final ik01 = k00 * tauD - k01;
    final ik10 = -k10;
    final ik11 = 1.0 + k10 * tauD - k11;

    final np00 = ik00 * _p00 + ik01 * _p01;
    final np01 = ik00 * _p01 + ik01 * _p11;
    final np10 = ik10 * _p00 + ik11 * _p01;
    final np11 = ik10 * _p01 + ik11 * _p11;

    _p00 = np00.clamp(1e-6, 4.0);
    _p01 = (0.5 * (np01 + np10)).clamp(-2.0, 2.0);
    _p11 = np11.clamp(1e-6, 4.0);

    _lastMeasurementMs = nowMs;
    _fusionCount++;
  }

  /// Fast 1D DSP kick micro-lock (`H_DSP = [1, 0]`).
  ///
  /// Strictly gated to `kickStrength >= 0.45` and `|y_phi| < 0.18` beats so
  /// off-beat syncopations never pull the grid while true acoustic kicks lock
  /// micro-timing to within a few milliseconds.
  bool fuseDspKickOnset({
    required double kickStrength,
    required double nowMs,
    double onsetAgeSec = 0.0,
  }) {
    if (!_initialized ||
        !kickStrength.isFinite ||
        !nowMs.isFinite ||
        kickStrength < 0.45) {
      return false;
    }
    final age = onsetAgeSec.isFinite ? onsetAgeSec.clamp(0.0, 0.25) : 0.0;
    final yPhi = _wrapHalf(-_frac(_phi - _omega * age));
    if (yPhi.abs() >= 0.18) return false;

    final strength = kickStrength.clamp(0.45, 1.0);
    // R_kick ~ (0.045 beat)^2 at strength=1, looser at 0.45.
    final r = _rKick / (strength * strength);
    final s = _p00 + r;
    if (s <= 1e-12) return false;

    final k0 = _p00 / s;
    final k1 = _p01 / s;

    _phi += k0 * yPhi;
    _omega = (_omega + k1 * yPhi).clamp(minOmega, maxOmega);

    final np00 = (1.0 - k0) * _p00;
    final np01 = (1.0 - k0) * _p01;
    final np11 = _p11 - k1 * _p01;

    _p00 = np00.clamp(1e-6, 4.0);
    _p01 = np01.clamp(-2.0, 2.0);
    _p11 = np11.clamp(1e-6, 4.0);
    _lastMeasurementMs = nowMs;
    return true;
  }

  /// Update `screenLeadSec` via bounded 2-speed Huber-EMA.
  ///
  /// `measuredErrorMs`: positive = visual landed LATE vs onset -> increase lead;
  /// negative = visual landed EARLY -> decrease lead.
  void updateScreenLatency(double measuredErrorMs) {
    if (!measuredErrorMs.isFinite) return;
    final innovSec =
        (measuredErrorMs / 1000.0).clamp(-_huberClipSec, _huberClipSec);
    final alpha =
        _screenWarmupBeats < _warmupLimit ? _warmupAlpha : _steadyAlpha;
    _screenLeadSec = (_screenLeadSec + alpha * innovSec).clamp(0.015, 0.110);
    if (_screenWarmupBeats < _warmupLimit) _screenWarmupBeats++;
  }

  /// Update `torchHalLatencySec` from measured Android `onTorchModeChanged` or
  /// iOS `setTorchModeOn` HAL latency (in ms) via bounded 2-speed Huber-EMA.
  void updateTorchLatency(double measuredHalMs) {
    if (!measuredHalMs.isFinite || measuredHalMs < 0.0 || measuredHalMs > 500.0) {
      return;
    }
    // A busy phone reports a switch-on late, never early: the lower quarter of
    // the last eight is the torch itself.
    _torchSamples.add(measuredHalMs);
    if (_torchSamples.length > 8) _torchSamples.removeAt(0);
    final sorted = [..._torchSamples]..sort();
    final targetSec =
        (sorted[(sorted.length - 1) ~/ 4] / 1000.0).clamp(0.020, 0.180);
    final innov = (targetSec - _torchHalLatencySec)
        .clamp(-_huberClipSec, _huberClipSec);
    final alpha =
        _torchWarmupSamples < _warmupLimit ? _warmupAlpha : _steadyAlpha;
    _torchHalLatencySec =
        (_torchHalLatencySec + alpha * innov).clamp(0.020, 0.180);
    if (_torchWarmupSamples < _warmupLimit) _torchWarmupSamples++;
  }

  int get fusionCount => _fusionCount;

  static double _frac(double x) {
    final f = x - x.floorToDouble();
    return f < 0.0 ? f + 1.0 : f;
  }

  static double _wrapHalf(double x) {
    var w = x - (x + 0.5).floorToDouble();
    if (w >= 0.5) w -= 1.0;
    if (w < -0.5) w += 1.0;
    return w;
  }
}
