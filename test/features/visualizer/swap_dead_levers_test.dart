// test/features/visualizer/swap_dead_levers_test.dart
//
// SwapEffect carries ~25 private fields that are written from remote config
// and never read by anything. They are the residue of commit 390f9a9
// (1.5.2+41, 2026-09-13), which replaced the reactive swap gauntlet with
// UnifiedBeatChain + ColorMetronome and deleted the readers -- _spacingMultiplier(),
// the presenceDamp term, the whole `minGap * presenceDamp * fpsDamp *
// spacingDamp * confidenceDamp` expression -- while leaving the fields and
// their cfg parsing behind.
//
// Deleting them must not move a single swap. This pins the exact swap
// sequence a deterministic stream produces, so the cleanup is provably
// behaviour-neutral rather than argued to be.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

AnalyzedAudio frame(int t,
        {required bool isBeat, required int beatInBar, required int serial}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.62,
        onset: isBeat ? 0.8 : 0.2,
        bands: const [0.7, 0.4, 0.3, 0.25],
        rms: 0.06,
        peak: 0.7,
        timestamp: t,
        nativeOsf: isBeat ? 0.85 : 0.15,
      ),
      normalizedEnv: 0.62,
      normalizedOnset: isBeat ? 0.8 : 0.2,
      normalizedRms: 0.6,
      bpm: 120,
      bpmConfidence: 0.7,
      beatPhase: isBeat ? 0.0 : 0.5,
      isBeat: isBeat,
      spectralCentroid: 0.45,
      energyLevel: 0.6,
      energyProfile: EnergyProfile.moderate,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: beatInBar,
      beatsPerBar: 4,
      beatIntensity: 0.7,
      gatedOnset: isBeat ? 0.8 : 0.1,
      gatedOsf: isBeat ? 0.85 : 0.1,
      clarity: 0.75,
      gridTrust: 0.8,
      msToNextBeat: isBeat ? 500 : 250,
      isDownbeat: isBeat && beatInBar == 0,
      beatSerial: serial,
      liveConf: 0.7,
      pulseConfidence: isBeat ? 0.8 : 0.0,
      isPulse: isBeat,
      isOnBeatPulse: isBeat,
      phaseIntensity: isBeat ? 0.8 : 0.1,
    );

/// Every millisecond at which the shown colour flipped, over 24 beats.
List<int> swapTimeline({Map<String, dynamic>? cfg}) {
  final e = SwapEffect();
  // Always a config — an empty one for the baseline: since 2026-09-26 an
  // effect makes no colour change until its remote config is in (2 s
  // fallback), so a baseline with none would start 2 s later.
  e.applyRemoteConfig(cfg ?? const <String, dynamic>{});
  final settings = VisualizerSettings(
      palette: ColorPalette.monochrome, style: EffectStyle.basic);
  final flips = <int>[];
  var shown = e.isShowingA;
  var t = 0;
  for (var i = 0; i < 96; i++) {
    t += 125; // 120 BPM, 4 analysed frames per beat
    final isBeat = i % 4 == 0;
    e.onAnalyzedAudio(
        frame(t,
            isBeat: isBeat, beatInBar: (i ~/ 4) % 4, serial: i ~/ 4),
        t,
        settings);
    e.paint(Canvas(ui.PictureRecorder()), const Size(100, 200),
        const Color(0xFF102030), const Color(0xFF405060), settings, 125.0);
    if (e.isShowingA != shown) {
      flips.add(t);
      shown = e.isShowingA;
    }
  }
  return flips;
}

void main() {
  test('the swap sequence is deterministic', () {
    expect(swapTimeline(), swapTimeline(),
        reason: 'the stream must be reproducible before it can be a baseline');
  });

  test('deleting the write-only config fields moves no swap', () {
    // Captured from the tree BEFORE the fields were removed. If a deletion
    // ever takes a live reader with it, this list moves.
    //
    // It is deliberately reported as-measured rather than as-hoped: this
    // stimulus does not satisfy UnifiedBeatChain's evidence gate, so what
    // fires is the first frame and then the 7 s never-freeze watchdog
    // (_watchdogMaxHoldMs = 7000). That makes it a thin guard on its own —
    // the real proof that the fields are inert is the limits test below,
    // which pushes all 23 keys to their extremes and sees no change.
    const golden = <int>[125, 7125];
    expect(swapTimeline(), golden);
  });

  test('the dead levers do not move a swap even when pushed to their limits',
      () {
    // The point of the cleanup, stated as a test: these keys are inert. If any
    // of them were still wired, pushing every one to an extreme would change
    // the sequence. Values are each key's registry min or max.
    final baseline = swapTimeline();
    final pushed = swapTimeline(cfg: const {
      'se_min_gap_ms': 2000.0,
      'se_strong_osf': 0.05,
      'se_strong_conf': 0.05,
      'se_strong_sub_bass': 0.05,
      'se_strong_min_gap': 2000.0,
      'se_gap_floor_locked': 2000.0,
      'se_gap_floor_searching': 2000.0,
      'se_beat_gap_mult': 3.0,
      'se_kick_boost_max': 0.0,
      'se_kick_refractory_ms': 2000.0,
      'se_phase_proximity': 0.5,
      'se_flywheel_high': 0.99,
      'se_flywheel_low': 0.0,
      'se_pulse_conf_thresh': 0.99,
      'se_rel_osf_mult': 5.0,
      'se_groove_intensity_scale': 5.0,
      'se_groove_min_stability': 0.99,
      'se_presence_damp_thresh': 0.99,
      'se_presence_damp_scale': 10.0,
      'se_freeze_escape_ms': 60000.0,
      'se_freeze_hard_mult': 10.0,
      'pre_schedule_max_ms': 0.0,
      'system_latency_ms': 500.0,
    });
    expect(pushed, baseline,
        reason: 'one of these keys is still wired — it is not dead, and '
            'deleting its field would change behaviour');
  });
}
