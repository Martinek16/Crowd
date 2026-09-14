import 'dart:convert';

import 'audio_analyzer.dart' show AnalyzedAudio;
import 'attack_detector.dart';
import 'grid_engine.dart';
import 'musical_section.dart' show MusicalSection;

/// A recorded FEATURE trace — the golden format of §14.1.
///
/// ```
/// once, by tool:   WAV -> real Kotlin pipeline -> native events -> JSONL
///                  JSONL -> real AudioAnalyzer -> GridTrace JSON
/// in tests, always: GridTrace -> GridEngine -> compare epochs and swaps
/// ```
///
/// **The golden is not audio and it is not GridInput.** Not audio, because a
/// test that decodes and analyses a WAV would need a Dart copy of the DSP, and
/// a second implementation of a DSP block always drifts from the first — the
/// test would then check the copy (§14.1). Not `GridInput`, because the
/// features-to-`GridInput` mapping is a decision that is still being made, and
/// freezing it into thousands of recorded frames would mean recapturing every
/// trace the first time it changes. A trace records what the pipeline SAW; the
/// mapping is applied on the way out, in one place, in [toGridInput].
class GridTraceFrame {
  const GridTraceFrame({
    required this.tUs,
    this.bpm = 0,
    this.bpmConfidence = 0,
    this.isBeat = false,
    this.beatIntensity = 0,
    this.beatInBar = -1,
    this.beatsPerBar = 4,
    this.isDownbeat = false,
    this.energyLevel = 0,
    this.gainFactor = 1,
    this.gatedOnset = 0,
    this.gatedOsf = 0,
    this.nativeOsf = 0,
    this.osfTrigger = 0,
    this.subBassTrigger = 0,
    this.onsetThreshold = 0,
    this.isPulse = false,
    this.gateSnr = 0,
    this.gatingMask = 1,
    this.gateNoiseFloor = 0,
    this.clarity = 0,
    this.gridTrust = 0,
    this.accentContrast = 0,
    this.isDropEdge = false,
    this.section = MusicalSection.steady,
    this.captureLatencyUs = 0,
  });

  final int tUs;
  final double bpm;
  final double bpmConfidence;
  final bool isBeat;
  final double beatIntensity;

  /// -1 when the bar position is unknown.
  final int beatInBar;
  final int beatsPerBar;
  final bool isDownbeat;
  final double energyLevel;
  final double gainFactor;
  final double gatedOnset;
  final double gatedOsf;

  /// The mel-weighted OSF as the native pipeline produced it, before the venue
  /// gate and before any device normalisation.
  ///
  /// Recorded because §4.3's attack rule is defined on exactly this signal and
  /// nothing else: an absolute floor of 0.25, a local maximum over +/-3 frames,
  /// a 1.6x median test, and a decay within 3 frames. No module owns that rule
  /// yet (phase 4), so a trace captured without this column could not be used
  /// to build or tune it — every trace would have to be recaptured, and a
  /// capture needs a device. One column now, or six sessions again later.
  final double nativeOsf;
  final double osfTrigger;
  final double subBassTrigger;
  final double onsetThreshold;
  final bool isPulse;
  final double gateSnr;
  final double gatingMask;
  final double gateNoiseFloor;
  final double clarity;
  final double gridTrust;
  final double accentContrast;
  final bool isDropEdge;
  final MusicalSection section;
  final int captureLatencyUs;

  factory GridTraceFrame.fromAnalyzed(
    AnalyzedAudio a, {
    int captureLatencyUs = 0,
  }) =>
      GridTraceFrame(
        tUs: a.raw.timestamp * 1000,
        bpm: a.bpm,
        bpmConfidence: a.bpmConfidence,
        isBeat: a.isBeat,
        beatIntensity: a.beatIntensity,
        beatInBar: a.beatInBar,
        beatsPerBar: a.beatsPerBar,
        isDownbeat: a.isDownbeat,
        energyLevel: a.energyLevel,
        gainFactor: a.gainFactor,
        gatedOnset: a.gatedOnset,
        gatedOsf: a.gatedOsf,
        nativeOsf: a.raw.nativeOsf ?? 0,
        osfTrigger: a.osfTrigger,
        subBassTrigger: a.subBassTrigger,
        onsetThreshold: a.onsetThreshold,
        isPulse: a.isPulse,
        gateSnr: a.gateSnr,
        gatingMask: a.gatingMask,
        gateNoiseFloor: a.gateNoiseFloor,
        clarity: a.clarity,
        gridTrust: a.gridTrust,
        accentContrast: a.accentContrast,
        isDropEdge: a.isDropEdge,
        section: a.musicalSection,
        captureLatencyUs: captureLatencyUs,
      );

  /// **PROVISIONAL — the single place the mapping lives (§3.1.1).**
  ///
  /// Every line below is a judgement that phase 4 will confirm or replace, and
  /// the reason the trace stores raw features rather than the result: changing
  /// a line here re-derives every existing golden instead of invalidating it.
  /// [attackDetected] replaces the stand-in below when a real `AttackDetector`
  /// has judged this frame. One seam, in the one place the mapping lives — a
  /// caller building its own `GridInput` would be a second copy of every line
  /// here, and the first of them to drift would do it silently.
  GridInput toGridInput({bool? attackDetected, double? attackStrength}) =>
      GridInput(
        nowUs: tUs,
        bpm: bpm,
        bpmConfidence: bpmConfidence,
        // gateSnr is a ratio, not dB: rms / (noiseFloor + eps). 30x is the
        // point past which the gate stops suppressing anything.
        snrNorm: (gateSnr / 30.0).clamp(0.0, 1.0),
        energy: energyLevel,
        // The gate reaching zero means the frame sits under the venue noise
        // floor, which is what "silent" means in a loud room. The absolute
        // energy test catches a genuinely dead microphone, where the noise
        // floor itself has collapsed and the mask says nothing.
        isSilent: gatingMask <= 0.0 || energyLevel <= 0.02,
        beatDetected: isBeat,
        beatStrength: beatIntensity.clamp(0.0, 1.0),
        // §4.3 says the analyser applies all four clauses including the
        // absolute floor, and today it does not — no module owns "attack" yet.
        // osfTrigger is already device-normalised and already above the
        // absolute floor, so the threshold crossing is the closest honest
        // stand-in. It is NOT the rule; it is the part of the rule that exists.
        attackDetected:
            attackDetected ?? (osfTrigger > onsetThreshold && gatingMask > 0.0),
        // The measure's phase needs it (§6.5-d); nothing else does. The
        // detector's own value when there is one, the raw OSF otherwise.
        attackStrength: attackStrength ?? nativeOsf,
        beatInBar: beatInBar >= 0 ? beatInBar : null,
        meter: _meterOf(beatsPerBar),
        section: section,
        // §6.3: a rupture SIGN, not a swap trigger. A drop edge is the one
        // textural event the pipeline already marks.
        texturalNovelty: isDropEdge,
        captureLatencyUs: captureLatencyUs,
      );

  static Meter _meterOf(int beatsPerBar) => switch (beatsPerBar) {
        4 => Meter.fourFour,
        3 => Meter.threeFour,
        6 => Meter.sixEight,
        _ => Meter.unknown,
      };

  Map<String, dynamic> toJson() => <String, dynamic>{
        't': tUs,
        'bpm': bpm,
        'conf': bpmConfidence,
        'beat': isBeat,
        'bi': beatIntensity,
        'bib': beatInBar,
        'bpb': beatsPerBar,
        'down': isDownbeat,
        'e': energyLevel,
        'gain': gainFactor,
        'gonset': gatedOnset,
        'gosf': gatedOsf,
        'osf': nativeOsf,
        'osfTrig': osfTrigger,
        'subTrig': subBassTrigger,
        'thresh': onsetThreshold,
        'pulse': isPulse,
        'snr': gateSnr,
        'mask': gatingMask,
        'floor': gateNoiseFloor,
        'clarity': clarity,
        'trust': gridTrust,
        'accent': accentContrast,
        'drop': isDropEdge,
        'section': section.name,
        'lat': captureLatencyUs,
      };

  factory GridTraceFrame.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] as num?)?.toDouble() ?? 0.0;
    bool b(String k) => j[k] as bool? ?? false;
    int i(String k, int fallback) => (j[k] as num?)?.toInt() ?? fallback;
    return GridTraceFrame(
      tUs: i('t', 0),
      bpm: d('bpm'),
      bpmConfidence: d('conf'),
      isBeat: b('beat'),
      beatIntensity: d('bi'),
      beatInBar: i('bib', -1),
      beatsPerBar: i('bpb', 4),
      isDownbeat: b('down'),
      energyLevel: d('e'),
      gainFactor: d('gain'),
      gatedOnset: d('gonset'),
      gatedOsf: d('gosf'),
      nativeOsf: d('osf'),
      osfTrigger: d('osfTrig'),
      subBassTrigger: d('subTrig'),
      onsetThreshold: d('thresh'),
      isPulse: b('pulse'),
      gateSnr: d('snr'),
      gatingMask: d('mask'),
      gateNoiseFloor: d('floor'),
      clarity: d('clarity'),
      gridTrust: d('trust'),
      accentContrast: d('accent'),
      isDropEdge: b('drop'),
      section: MusicalSection.values.firstWhere(
        (s) => s.name == j['section'],
        orElse: () => MusicalSection.steady,
      ),
      captureLatencyUs: i('lat', 0),
    );
  }
}

/// How the audio reached the microphone. §14.1 requires this to be recorded,
/// because the two paths are not the same signal: `speakerToMic` carries the
/// room and the microphone with it, `nativeFile` carries neither.
enum TraceCapture { nativeFile, speakerToMic, synthetic }

class GridTrace {
  const GridTrace({
    required this.name,
    required this.capture,
    required this.frames,
    this.device = 'unknown',
    this.appVersion = 'unknown',
    this.micSource = 'unknown',
    this.notes = '',
  });

  final String name;
  final TraceCapture capture;
  final List<GridTraceFrame> frames;
  final String device;
  final String appVersion;
  final String micSource;
  final String notes;

  String toJsonString() => const JsonEncoder.withIndent('  ').convert(
        <String, dynamic>{
          'name': name,
          'capture': capture.name,
          'device': device,
          'appVersion': appVersion,
          'micSource': micSource,
          'notes': notes,
          'frames': frames.map((f) => f.toJson()).toList(),
        },
      );

  factory GridTrace.fromJsonString(String s) {
    final j = jsonDecode(s) as Map<String, dynamic>;
    return GridTrace(
      name: j['name'] as String? ?? 'unnamed',
      capture: TraceCapture.values.firstWhere(
        (c) => c.name == j['capture'],
        orElse: () => TraceCapture.synthetic,
      ),
      device: j['device'] as String? ?? 'unknown',
      appVersion: j['appVersion'] as String? ?? 'unknown',
      micSource: j['micSource'] as String? ?? 'unknown',
      notes: j['notes'] as String? ?? '',
      frames: <GridTraceFrame>[
        for (final f in (j['frames'] as List<dynamic>))
          GridTraceFrame.fromJson(f as Map<String, dynamic>),
      ],
    );
  }
}

/// What a trace produced when it was run through the grid — the thing tests 29
/// and 30 compare.
/// One second of the PARALLEL measurement (§6.5-e): what the density guard and
/// the explanatory measure each said about the same material, with neither one
/// moving the picture.
class GridParallelSample {
  const GridParallelSample({
    required this.tUs,
    required this.densityHolding,
    required this.score,
    required this.precision,
    required this.bpm,
  });

  final int tUs;
  final bool densityHolding;
  final double score;
  final double precision;
  final double bpm;
}

class GridTraceResult {
  const GridTraceResult({
    required this.swapUs,
    required this.epochIds,
    required this.finalEpoch,
    required this.modeChanges,
    this.substitutes = const <String>[],
    this.parallel = const <GridParallelSample>[],
  });

  /// One sample a second of the two verdicts, for the comparison that has to
  /// happen before either mechanism is removed.
  final List<GridParallelSample> parallel;

  /// §14.1b. Every clause of the spec that this replay served with an
  /// APPROXIMATION rather than the real rule, named on the spot.
  ///
  /// Empty is the only value that may appear in a claim about conformance. A
  /// replay that substitutes any clause is not a replay of the rule; it is a
  /// replay of something else, and every number it produces is about that
  /// something else.
  final List<String> substitutes;

  /// Every instant the shown COLOUR changed, to the microsecond.
  final List<int> swapUs;
  final List<int> epochIds;
  final GridEpoch finalEpoch;

  /// `(tUs, mode)` for each state transition.
  final List<(int, GridMode)> modeChanges;

  List<int> get intervalsUs => <int>[
        for (var i = 1; i < swapUs.length; i++) swapUs[i] - swapUs[i - 1],
      ];
}

/// Replay a trace through a grid, recording what the viewer saw.
///
/// Swaps are bisected between frames, never read back afterwards: the engine
/// keeps no history, so asking it after the run what colour was showing at some
/// past instant is answered by extending the CURRENT epoch backwards — an even
/// grid whatever actually happened (§14.0).
GridTraceResult replayTrace(
  GridTrace trace, {
  GridEngine? into,
  AttackDetector? attacks,
  bool allowStandIns = false,
}) {
  final g = into ?? GridEngine();

  // §14.1b — the REAL rule by default, the stand-in only when asked for.
  //
  // This used to call `toGridInput()` with no detector, which falls back to
  // `osfTrigger > onsetThreshold`. That stand-in is a LEVEL test, so one drum
  // hit registers as several consecutive attacks, and §4.3's four clauses —
  // absolute floor, local maximum over +/-3 frames, 1.6x the median of the
  // previous five, decay below half within three — were not applied at all.
  // The density guard then latched on material no real detector would call
  // dense, and every shadow number taken that way was about the stand-in.
  //
  // The code knew: the comment on that fallback says "It is NOT the rule".
  // The caller did not, because nothing made it say so out loud.
  final substitutes = <String>[];
  final det = attacks ??
      (allowStandIns
          ? null
          : (AttackDetector()
            ..applyRemoteConfig(<String, dynamic>{'atk_enabled': 1})));
  if (det == null) {
    substitutes.add(
        'attackDetected: osfTrigger > onsetThreshold (level test, not §4.3)');
  }

  // §4.3 confirms an attack three frames after it happened, so the engine is
  // fed three frames behind the detector — the same delay `GridShadowRunner`
  // uses on the live path, for the same reason.
  final feed = <(GridTraceFrame, bool, double)>[];
  if (det != null) {
    final pending = <GridTraceFrame>[];
    final flags = <bool>[];
    final strengths = <double>[];
    for (final f in trace.frames) {
      final hit = det.ingest(tUs: f.tUs, osf: f.nativeOsf);
      pending.add(f);
      flags.add(hit != null);
      strengths.add(hit?.strength ?? 0.0);
      if (pending.length <= AttackDetector.lookaheadFrames) continue;
      feed.add((
        pending.removeAt(0),
        flags.removeAt(0),
        strengths.removeAt(0),
      ));
    }
  } else {
    for (final f in trace.frames) {
      feed.add((f, false, 0.0));
    }
  }

  final swaps = <int>[];
  final ids = <int>[];
  final modes = <(int, GridMode)>[];
  final parallel = <GridParallelSample>[];
  var nextSampleUs = 0;
  int? prevFrameUs;
  bool? prevColorB;
  var prevMode = g.mode;

  for (final (f, wasAttack, strength) in feed) {
    g.ingest(det != null
        ? f.toGridInput(attackDetected: wasAttack, attackStrength: strength)
        : f.toGridInput());
    final nowB = g.isColorBAt(f.tUs);
    if (prevFrameUs != null && prevColorB != null && nowB != prevColorB) {
      // At most one tick can fall inside a frame: the absolute floor is 334 ms
      // and a frame is ~10 ms.
      var lo = prevFrameUs;
      var hi = f.tUs;
      while (hi - lo > 1) {
        final mid = lo + (hi - lo) ~/ 2;
        if (g.isColorBAt(mid) == prevColorB) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      swaps.add(hi);
    }
    if (ids.isEmpty || ids.last != g.epoch.id) ids.add(g.epoch.id);
    if (g.mode != prevMode) {
      modes.add((f.tUs, g.mode));
      prevMode = g.mode;
    }
    prevColorB = nowB;
    prevFrameUs = f.tUs;

    if (f.tUs >= nextSampleUs) {
      nextSampleUs = f.tUs + 1000000;
      final e = g.explanation;
      parallel.add(GridParallelSample(
        tUs: f.tUs,
        densityHolding: g.densityHolding,
        score: e?.score ?? 0,
        precision: e?.precision ?? 0,
        bpm: e?.bpm ?? 0,
      ));
    }
  }

  return GridTraceResult(
    swapUs: swaps,
    epochIds: ids,
    finalEpoch: g.epoch,
    modeChanges: modes,
    substitutes: substitutes,
    parallel: parallel,
  );
}
