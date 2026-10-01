/// In-app loopback latency self-calibration (2026-07-07).
///
/// The native side ("calibrateLatency" on crowd/audio_reactive) plays 12
/// jittered tone bursts through the speaker, timestamps each burst's DAC
/// presentation time via AudioTrack.getTimestamp (±1 ms, same method as the
/// Android CTS loopback test) and detects the bursts in this app's own mic
/// capture. Each raw sample is the TRUE end-to-end input latency:
///   sound exists at the speaker → the app holds the audio data.
///
/// The pipeline already compensates its timestamps by the HAL-reported input
/// latency (AudioRecord.getTimestamp in updateCaptureLatency), so the value
/// worth persisting is the UNREPORTED remainder:
///   offset = median(loopback) − halLatency
/// On an honest device offset ≈ 0 and calibration changes nothing; a device
/// whose HAL under-reports gets its fire lead advanced by exactly the hidden
/// amount. The offset feeds SwapEffect.calibrationLatencyLeadMs (kill switch
/// se_lat_cal_enabled) — the goff closed loop cannot see this error because
/// grid and onsets shift together, so a constant lead term is the only place
/// it can be corrected.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Why a loopback run refused, derived from the native error code.
///
/// The native side refuses BEFORE it plays 6 s of clicks whenever the phone is
/// in a state the measurement cannot survive (headset route, music playing,
/// media volume that cannot be raised, a room louder than the clicks). Each one
/// needs its own sentence: "measurement failed" told the user nothing and every
/// cause has a different fix.
enum LatencyCalFailure {
  /// Output is a headset / Bluetooth speaker — the built-in speaker is needed.
  headset,

  /// Something is playing on this phone; its transients poison click pairing.
  musicPlaying,

  /// Media volume could not be raised (DND policy or fixed-volume device).
  volumeLocked,

  /// Room level above the gate, measured during the mic warmup.
  roomLoud,

  /// Clicks played but nothing louder than the room came back.
  noSignal,

  /// The mic could not be opened — another app holds it.
  micBusy,

  /// The light show is running; capture cannot be shared.
  showRunning,

  /// Anything else, including a failure of the measurement itself.
  unknown,
}

/// Maps a native error code (or a [PlatformException] code) to its cause.
LatencyCalFailure latencyCalFailureOf(String code) {
  final c = code.trim();
  if (c.startsWith('route_')) return LatencyCalFailure.headset;
  switch (c) {
    case 'music_playing':
      return LatencyCalFailure.musicPlaying;
    case 'volume_locked':
      return LatencyCalFailure.volumeLocked;
    case 'room_loud':
      return LatencyCalFailure.roomLoud;
    case 'no_signal':
      return LatencyCalFailure.noSignal;
    case 'mic_init':
    case 'mic_start':
    case 'mic_rate':
      return LatencyCalFailure.micBusy;
    case 'BUSY':
      return LatencyCalFailure.showRunning;
    default:
      return LatencyCalFailure.unknown;
  }
}

/// Pure statistics over the raw per-click latency samples — kept free of
/// platform channels so the whole decision logic is unit-testable.
class LatencyCalibrationStats {
  const LatencyCalibrationStats({
    required this.medianMs,
    required this.spreadMs,
    required this.kept,
    required this.played,
    required this.halLatencyMs,
    required this.ok,
    this.detected = 0,
    this.reason = '',
    this.spreadOnlyFailure = false,
    this.debug = '',
    this.noiseDbfs = 0,
  });

  /// Median loopback latency after outlier rejection (ms).
  final double medianMs;

  /// Robust spread of the kept samples (1.4826 × MAD, ≈ σ for normal noise).
  final double spreadMs;

  /// Samples surviving outlier rejection.
  final int kept;

  /// Clicks played by the native side.
  final int played;

  /// Onsets the native detector found in the recording. Far below [played]
  /// means the speaker was not heard; far above means the room was noisy.
  /// Healthy [detected] with [kept] at 0 points at the pairing, not the audio.
  final int detected;

  /// HAL-reported input latency during calibration (ms), -1 if unavailable.
  final double halLatencyMs;

  /// True when the measurement is trustworthy enough to persist.
  final bool ok;

  /// Which gate(s) refused the run, ready to show; empty when [ok].
  final String reason;

  /// Only the click-to-click agreement gate failed: enough clicks were
  /// detected and the median is a plausible latency, so the run is worth
  /// showing to a tester who can accept it by eye.
  final bool spreadOnlyFailure;

  /// Room level measured during the mic warmup (dBFS), 0 when not reported.
  /// The one number that says whether the ROOM, rather than the phone, is why a
  /// run came out the way it did.
  final double noiseDbfs;

  /// Raw per-click nearest-onset deltas, for reading a failed run by eye:
  /// agreeing numbers mean the pairing gate is wrong, scattered numbers mean
  /// the detector is, and a short list means the mic never heard the speaker.
  final String debug;

  /// Unreported input latency = what the fire lead must additionally cover.
  /// A missing HAL estimate means the live pipeline compensates by 0 as
  /// well, so the full measured latency is unreported.
  double get offsetMs => medianMs - (halLatencyMs > 0 ? halLatencyMs : 0.0);

  /// Quality gates: enough clean detections, tight agreement between clicks
  /// and a physically plausible median. A noisy room or muted speaker fails
  /// here instead of poisoning the persisted offset.
  factory LatencyCalibrationStats.fromSamples(
    List<double> samples, {
    required int played,
    int detected = 0,
    double halLatencyMs = -1.0,
    int minKept = 6,
    double maxSpreadMs = 15.0,
    String debug = '',
    double noiseDbfs = 0,
  }) {
    final finite =
        samples.where((s) => s.isFinite && s > 0 && s < 500).toList()..sort();
    if (finite.length < minKept) {
      return LatencyCalibrationStats(
        medianMs: 0,
        spreadMs: 0,
        kept: finite.length,
        played: played,
        detected: detected,
        halLatencyMs: halLatencyMs,
        ok: false,
        reason: 'only ${finite.length}/$played clicks matched, need $minKept '
            '($detected onsets heard)',
        debug: debug,
        noiseDbfs: noiseDbfs,
      );
    }
    final med = _median(finite);
    final absDev = finite.map((s) => (s - med).abs()).toList()..sort();
    final mad = _median(absDev);
    // Reject beyond 3 robust sigmas, but never tighter than ±12 ms — with a
    // very tight MAD a single normal scheduling wobble must not be dropped.
    final tol = (3 * 1.4826 * mad).clamp(12.0, double.infinity);
    final keptList = finite.where((s) => (s - med).abs() <= tol).toList();
    final keptMed = _median(keptList);
    final keptDev = keptList.map((s) => (s - keptMed).abs()).toList()..sort();
    final spread = 1.4826 * _median(keptDev);
    final tooFew = keptList.length < minKept;
    final tooWide = spread > maxSpreadMs;
    final implausible = keptMed < 5.0 || keptMed > 400.0;
    final fails = <String>[
      if (tooFew)
        'only ${keptList.length}/$played clicks kept (need $minKept)',
      if (tooWide)
        'clicks disagree by ±${spread.toStringAsFixed(1)} ms '
            '(max ${maxSpreadMs.toStringAsFixed(0)})',
      if (implausible)
        'median ${keptMed.toStringAsFixed(1)} ms is not a plausible latency',
    ];
    return LatencyCalibrationStats(
      medianMs: keptMed,
      spreadMs: spread,
      kept: keptList.length,
      played: played,
      detected: detected,
      halLatencyMs: halLatencyMs,
      ok: fails.isEmpty,
      reason: fails.join('; '),
      spreadOnlyFailure: tooWide && !tooFew && !implausible,
      debug: debug,
      noiseDbfs: noiseDbfs,
    );
  }

  /// Pairs played clicks with detected onsets (both in one timebase, ms) and
  /// returns one latency per click.
  ///
  /// A greedy left-to-right walk cannot do this: the first missed click makes
  /// every later detection pair with the wrong click, and the resulting
  /// samples still look like plausible latencies. Measured on a SM-G780G, that
  /// produced 254 ms ± 81 ms — a median inflated by mispairs, not a device
  /// property.
  ///
  /// Instead every (click, onset) delta votes into a [binMs] histogram; the
  /// heaviest bin plus its neighbours is the true lag, because only the real
  /// pairing repeats across clicks. Each click then keeps the single onset
  /// within [tolMs] of that consensus, so a missed click drops out and a stray
  /// noise burst is simply never voted for.
  static List<double> matchLatencies(
    List<double> clickMs,
    List<double> onsetMs, {
    double minMs = 3.0,
    // Just below the 380 ms minimum click spacing: a longer lag is
    // indistinguishable from the NEXT click arriving early, and voting for both
    // aliases lets the wrong one win.
    double maxMs = 370.0,
    double binMs = 5.0,
    double tolMs = 20.0,
  }) {
    final votes = <int, int>{};
    for (final c in clickMs) {
      for (final o in onsetMs) {
        final d = o - c;
        if (d < minMs || d > maxMs) continue;
        final b = (d / binMs).floor();
        votes[b] = (votes[b] ?? 0) + 1;
      }
    }
    if (votes.isEmpty) return const <double>[];
    var bestBin = 0;
    var bestScore = -1;
    votes.forEach((b, n) {
      // Score with the neighbours so a peak straddling a bin edge is not split.
      final score = n + (votes[b - 1] ?? 0) + (votes[b + 1] ?? 0);
      if (score > bestScore) {
        bestScore = score;
        bestBin = b;
      }
    });
    final centre = (bestBin + 0.5) * binMs;

    final out = <double>[];
    for (final c in clickMs) {
      double? best;
      for (final o in onsetMs) {
        final d = o - c;
        if (d < minMs || d > maxMs || (d - centre).abs() > tolMs) continue;
        if (best == null || (d - centre).abs() < (best - centre).abs()) {
          best = d;
        }
      }
      if (best != null) out.add(best);
    }
    return out;
  }

  /// Every click's delta to its NEAREST onset, unfiltered — the one view that
  /// separates the three ways this can fail. Agreeing numbers mean the pairing
  /// rejected a good run; scattered numbers mean the onset detector is at
  /// fault; a short list means the mic never heard the speaker.
  static String rawDeltas(List<double> clickMs, List<double> onsetMs) {
    if (clickMs.isEmpty || onsetMs.isEmpty) {
      return 'c=${clickMs.length} o=${onsetMs.length}';
    }
    final deltas = <int>[];
    for (final c in clickMs) {
      var best = onsetMs.first - c;
      for (final o in onsetMs) {
        if ((o - c).abs() < best.abs()) best = o - c;
      }
      deltas.add(best.round());
    }
    return 'o=${onsetMs.length} d=${deltas.join(",")}';
  }

  static double _median(List<double> sorted) {
    if (sorted.isEmpty) return 0;
    final n = sorted.length;
    return n.isOdd ? sorted[n ~/ 2] : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
  }
}

/// The stored measurement as the page needs it: the correction and how tight
/// the clicks agreed. The page shows both on one line, so nothing else about
/// the run is read back.
class LatencyCalSummary {
  const LatencyCalSummary({
    required this.offsetMs,
    required this.spreadMs,
    this.medianMs = -1,
    this.halMs = -1,
    this.kept = 0,
    this.played = 0,
    this.noiseDbfs = 0,
    this.measuredAt,
  });

  /// Correction applied to the fire lead (ms).
  final double offsetMs;

  /// Click-to-click agreement of that run (ms), -1 when not stored.
  final double spreadMs;

  /// Measured loopback latency (ms), -1 when not stored.
  final double medianMs;

  /// What the HAL claimed during that run (ms), -1 when unavailable.
  final double halMs;

  /// Clicks kept / played by that run, 0 when not stored.
  final int kept;
  final int played;

  /// Room level during that run (dBFS), 0 when not stored.
  final double noiseDbfs;

  /// When this successful measurement was saved, null for legacy records.
  final DateTime? measuredAt;
}

/// Persistence for the last good calibration. Only [offsetMs] is consumed by
/// the show; the rest is kept for diagnostics.
abstract final class LatencyCalibrationStore {
  static const _prefsKey = 'latency_cal_v1';

  static Future<void> save(LatencyCalibrationStats stats) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'offsetMs': stats.offsetMs,
          'medianMs': stats.medianMs,
          'halMs': stats.halLatencyMs,
          'spreadMs': stats.spreadMs,
          'kept': stats.kept,
          // Stored so the page can still explain the run after a restart: how
          // many tones came back and how loud the room was are the two facts
          // that say whether to trust the correction above them.
          'played': stats.played,
          'noiseDbfs': stats.noiseDbfs,
          'atMs': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    } catch (_) {
      // Persist failures are non-fatal — the user can recalibrate.
    }
  }

  /// Everything the page shows about the stored measurement, in one read.
  /// Null when nothing was ever measured — the page then has one state to
  /// render, not three fields to test separately.
  static Future<LatencyCalSummary?> loadSummary() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final offset = decoded['offsetMs'];
      if (offset is! num || !offset.isFinite) return null;
      double num2(Object? v, double fallback) =>
          v is num && v.isFinite ? v.toDouble() : fallback;
      return LatencyCalSummary(
        offsetMs: offset.toDouble(),
        spreadMs: num2(decoded['spreadMs'], -1),
        medianMs: num2(decoded['medianMs'], -1),
        halMs: num2(decoded['halMs'], -1),
        kept: (decoded['kept'] as num?)?.toInt() ?? 0,
        played: (decoded['played'] as num?)?.toInt() ?? 0,
        noiseDbfs: num2(decoded['noiseDbfs'], 0),
        measuredAt: switch (decoded['atMs']) {
          final num value when value.isFinite =>
            DateTime.fromMillisecondsSinceEpoch(value.toInt()).toLocal(),
          _ => null,
        },
      );
    } catch (_) {
      return null;
    }
  }

  /// The persisted unreported-latency offset (ms), 0 when never calibrated.
  static Future<double> loadOffsetMs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return 0;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final v = decoded['offsetMs'];
        if (v is num && v.isFinite) return v.toDouble();
      }
    } catch (_) {}
    return 0;
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }
}

/// Runs one native loopback pass and reduces it to [LatencyCalibrationStats].
class LatencyCalibrator {
  static const _channel = MethodChannel('crowd/audio_reactive');

  /// Returns the stats of the run, or throws [PlatformException] when the
  /// native side is busy (live capture running) or fails to open the mic.
  ///
  /// The three optional arguments exist for the §17.1 sweep and default to the
  /// shipped behaviour exactly:
  ///
  /// * [injectMs] shifts the click AUDIO by a known amount while the
  ///   bookkeeping the measurement is computed from stays put. The measured
  ///   median must move by exactly this much — slope 1.0 — which is the
  ///   instrument's only available self-check. It tests scale and linearity,
  ///   NOT absolute bias: a constant error in the output anchor sits in the
  ///   intercept and moves with the measured value, so no injection separates
  ///   it. Choose the SIGN after an un-injected run: the pairing window is
  ///   3..370 ms, so every injected median must stay inside roughly [20, 340]
  ///   or it aliases instead of failing.
  /// * [bufferBytes] / [pcmFloat] sweep the two ways this measurement's path
  ///   differed from the show's: >= 16 kB against the live
  ///   `max(minBuff, fftSize * 2)`, and pcm16 against the live preferred f32.
  ///   Expect a STEP where the HAL leaves its fast capture path, never a
  ///   proportional drift — buffer capacity adds room, not latency.
  static Future<LatencyCalibrationStats> run({
    int injectMs = 0,
    int bufferBytes = 8192 * 2,
    bool pcmFloat = false,
  }) async {
    final res = await _channel.invokeMethod<Map<Object?, Object?>>(
      'calibrateLatency',
      <String, Object?>{
        'injectMs': injectMs,
        'bufferBytes': bufferBytes,
        'pcmFloat': pcmFloat ? 1.0 : 0.0,
      },
    );
    if (res == null || res['ok'] != true) {
      final code = (res?['error'] as String?) ?? 'unknown';
      final noise = (res?['noiseDbfs'] as num?)?.toDouble();
      throw PlatformException(
        code: 'CAL_FAILED',
        message: code,
        // The measured room level is the one refusal detail worth carrying: a
        // "too loud" verdict with no number behind it cannot be checked.
        details: noise == null ? null : 'noise ${noise.toStringAsFixed(1)} dBFS',
      );
    }
    final clicks = _msList(res['clickDacMs']);
    final onsets = _msList(res['onsetMs']);
    return LatencyCalibrationStats.fromSamples(
      LatencyCalibrationStats.matchLatencies(clicks, onsets),
      played: (res['played'] as num?)?.toInt() ?? 0,
      detected: (res['detected'] as num?)?.toInt() ?? 0,
      halLatencyMs: (res['halLatencyMs'] as num?)?.toDouble() ?? -1.0,
      // The path parameters ride in `debug`, which already exists to be read
      // by eye, rather than in four new fields on the stats class. `granted`
      // differing from `req` is the one check that says whether the HAL
      // honoured the request — without it a sweep is four runs of the same
      // path under four names.
      noiseDbfs: (res['noiseDbfs'] as num?)?.toDouble() ?? 0,
      debug: '${LatencyCalibrationStats.rawDeltas(clicks, onsets)}'
          ' | inj=${(res['injectMs'] as num?)?.toInt() ?? 0}'
          ' req=${(res['reqBytes'] as num?)?.toInt() ?? -1}B'
          ' min=${(res['minBuffBytes'] as num?)?.toInt() ?? -1}B'
          ' granted=${(res['grantedFrames'] as num?)?.toInt() ?? -1}f'
          ' fmt=${res['format'] ?? '?'}',
    );
  }

  static List<double> _msList(Object? raw) => raw is List
      ? raw.whereType<num>().map((n) => n.toDouble()).toList()
      : const <double>[];
}

/// The §17.1 experiment, run by the phone on itself.
///
/// Step 0 checks the INSTRUMENT before step 1 checks a hypothesis: the click
/// audio is shifted by a known amount while the bookkeeping stays put, so the
/// measured median must move with slope 1.0 and an intercept equal to the
/// un-injected run. It tests scale and linearity, never absolute bias — a
/// constant error in the output anchor sits in the intercept and moves with the
/// measured value, and on one phone with no camera nothing separates it.
///
/// Step 1 then sweeps the two ways this measurement's path differed from the
/// show's: the capture buffer and the sample format. The prediction is a STEP
/// at the fast-capture-path boundary, never a drift proportional to the buffer
/// — capacity adds room, not latency. **If B, C and D come out proportional to
/// the buffer, the model is wrong and that is what gets reported**, not a
/// fitted explanation.
///
/// Gate: step 1 does not run if step 0 fails. An instrument that cannot measure
/// the delay it inserted itself is not measuring anything.
abstract final class LatencySweep {
  /// One pass of the whole protocol. Returns a plain-text report.
  ///
  /// [onProgress] is called with a one-line status before each run; the whole
  /// thing takes roughly `(3 + 9 + 15) x 13 s` and must not look hung.
  static Future<String> run({void Function(String)? onProgress}) async {
    final out = StringBuffer('§17.1 latency sweep\n');

    Future<LatencyCalibrationStats?> once(
      String label, {
      int injectMs = 0,
      int bufferBytes = 8192 * 2,
      bool pcmFloat = false,
    }) async {
      onProgress?.call(label);
      try {
        final s = await LatencyCalibrator.run(
          injectMs: injectMs,
          bufferBytes: bufferBytes,
          pcmFloat: pcmFloat,
        );
        out.writeln('$label  med=${s.medianMs.toStringAsFixed(1)}'
            ' spread=${s.spreadMs.toStringAsFixed(1)}'
            ' kept=${s.kept}/${s.played} det=${s.detected}'
            ' hal=${s.halLatencyMs < 0 ? 'n/a' : s.halLatencyMs.toStringAsFixed(1)}'
            '\n      ${s.debug}');
        return s.kept >= 6 ? s : null;
      } catch (e) {
        out.writeln('$label  FAILED: $e');
        return null;
      }
    }

    // ── A0: the baseline, today's path, no injection ────────────────────────
    final a0 = <double>[];
    for (var i = 0; i < 3; i++) {
      final s = await once('A0.$i inj=0 buf=16384 pcm16');
      if (s != null) a0.add(s.medianMs);
    }
    if (a0.length < 2) {
      out.writeln('\nSTOP: A0 did not produce two usable runs.');
      return out.toString();
    }
    final m0 = _median(a0);
    final a0Mad = _median(a0.map((v) => (v - m0).abs()).toList());
    out.writeln('\nM0 = ${m0.toStringAsFixed(1)} ms  '
        '(MAD ${a0Mad.toStringAsFixed(1)}, n=${a0.length})');

    // The sign of the injection is chosen AFTER M0 is known: the pairing
    // window is 3..370 ms, so an injected median outside roughly [20, 340]
    // aliases instead of failing, and the run would look like a small number
    // rather than a broken one.
    final deltas = m0 >= 180 ? <int>[-100, -50, 0] : <int>[0, 50, 100];
    out.writeln('deltas chosen for M0: $deltas'
        '  (M0+d must stay inside [20, 340])');

    // ── Step 0: slope and intercept ─────────────────────────────────────────
    final xs = <double>[];
    final ys = <double>[];
    for (final d in deltas) {
      for (var i = 0; i < 3; i++) {
        final s = await once('S0 inj=$d rep=$i');
        if (s != null) {
          xs.add(d.toDouble());
          ys.add(s.medianMs);
        }
      }
    }
    if (xs.length < 4) {
      out.writeln('\nSTOP: step 0 has too few usable runs to fit.');
      return out.toString();
    }
    final n = xs.length;
    final mx = xs.reduce((a, b) => a + b) / n;
    final my = ys.reduce((a, b) => a + b) / n;
    var sxy = 0.0;
    var sxx = 0.0;
    for (var i = 0; i < n; i++) {
      sxy += (xs[i] - mx) * (ys[i] - my);
      sxx += (xs[i] - mx) * (xs[i] - mx);
    }
    if (sxx <= 0) {
      out.writeln('\nSTOP: every injection collapsed to one value.');
      return out.toString();
    }
    final slope = sxy / sxx;
    final intercept = my - slope * mx;
    // The intercept must agree with the un-injected baseline, not with zero:
    // at delta = 0 the measured median IS the device's latency, whatever it is.
    final tol = (a0Mad * 3).clamp(10.0, 60.0);
    final slopeOk = slope >= 0.9 && slope <= 1.1;
    final interceptOk = (intercept - m0).abs() <= tol;
    out.writeln('\nslope     ${slope.toStringAsFixed(3)}   expected 0.900-1.100'
        '  ${slopeOk ? 'PASS' : 'FAIL'}');
    out.writeln('intercept ${intercept.toStringAsFixed(1)} ms  expected '
        '${m0.toStringAsFixed(1)} +/- ${tol.toStringAsFixed(0)}'
        '  ${interceptOk ? 'PASS' : 'FAIL'}');

    if (!(slopeOk && interceptOk)) {
      out.writeln('\nGATE FAILED — step 1 not run. The instrument cannot '
          'measure a delay it inserted itself, so no reading from it means '
          'anything.');
      return out.toString();
    }

    // ── Step 1: the buffer and format sweep ─────────────────────────────────
    out.writeln('\nstep 1 — predicted: A-D differ by a STEP at the '
        'fast-path boundary, or not at all. Proportional to buffer = model '
        'wrong.');
    const arms = <(String, int, bool)>[
      ('A buf=16384 pcm16', 16384, false),
      ('D buf=1024  pcm16', 1024, false),
      ('B buf=8192  pcm16', 8192, false),
      ('E buf=1024  f32  ', 1024, true),
      ('C buf=4096  pcm16', 4096, false),
    ];
    final byArm = <String, List<double>>{};
    for (var pass = 0; pass < 3; pass++) {
      for (final (label, bytes, isFloat) in arms) {
        final s = await once('S1.$pass $label',
            bufferBytes: bytes, pcmFloat: isFloat);
        if (s != null) {
          (byArm[label] ??= <double>[]).add(s.medianMs);
        }
      }
    }
    out.writeln('\narm                 median   spread of repeats   n');
    for (final (label, _, _) in arms) {
      final v = byArm[label];
      if (v == null || v.isEmpty) {
        out.writeln('$label   —  (no usable run)');
        continue;
      }
      final med = _median(v);
      final mad = _median(v.map((x) => (x - med).abs()).toList());
      out.writeln('$label   ${med.toStringAsFixed(1)}'
          '        ${mad.toStringAsFixed(1)}           ${v.length}');
    }
    final a = byArm['A buf=16384 pcm16'];
    final d = byArm['D buf=1024  pcm16'];
    if (a != null && a.isNotEmpty && d != null && d.isNotEmpty) {
      out.writeln('\nA - D = ${(_median(a) - _median(d)).toStringAsFixed(1)} ms'
          '   (a common-mode anchor bias cancels here; an absolute value does '
          'NOT follow from it)');
    }
    return out.toString();
  }

  static double _median(List<double> v) {
    final s = List<double>.from(v)..sort();
    if (s.isEmpty) return 0;
    return s.length.isOdd
        ? s[s.length ~/ 2]
        : (s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2;
  }
}
