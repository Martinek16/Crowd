// test/features/visualizer/swap_stride_cap_test.dart
//
// Verification of bl_stride_cap in SwapEffect (Issue 37):
// - Default ON in SwapEffect (stride 1 for normal music up to 170 BPM)
// - Fast music (> 170 BPM) swaps on every second beat (stride 2)
// - Kill switch bl_stride_cap = 0 cleanly restores legacy dead-band behavior.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings =
    VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

AnalyzedAudio _frame(int t, {required double bpm, required bool kick}) {
  final beatMs = 60000.0 / bpm;
  final rms = kick ? 0.15 : 0.02;
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: 0.5,
      onset: kick ? 1.0 : 0.0,
      bands: [rms * 8, rms * 4, 0.2, 0.2],
      rms: rms,
      peak: 0.5,
      timestamp: t,
    ),
    normalizedEnv: 0.5,
    normalizedOnset: kick ? 1.0 : 0.0,
    normalizedRms: 0.5,
    gatedOnset: kick ? 1.0 : 0.0,
    bpm: bpm,
    bpmConfidence: 0.95,
    beatPhase: (t / beatMs) % 1.0,
    isBeat: kick,
    spectralCentroid: 0.5,
    energyLevel: 0.6,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: BeatConfidence.locked,
    beatInBar: (t / beatMs).floor() % 4,
    beatsPerBar: 4,
  );
}

void main() {
  test('SwapEffect defaults to strideCap: true (stride 1 at 128 BPM)', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
      });

    final swaps = <int>[];
    eff.onRotation = (t) => swaps.add(t);

    const bpm = 128.0;
    const beatMs = 60000.0 / bpm; // ~468.75 ms
    const frameMs = 20;

    // Run for 10 seconds (~21 beats)
    for (int t = 0; t < 10000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    // At 128 BPM for 10 s, there are ~21 beats.
    // Stride 1 gives ~18-21 swaps, whereas Stride 2 would give only ~10 swaps.
    expect(swaps.length, greaterThanOrEqualTo(18),
        reason: '128 BPM must swap on every beat (stride 1), got ${swaps.length}');
  });

  test('SwapEffect strideCap folds fast music (>170 BPM) to stride 2', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
      });

    final swaps = <int>[];
    eff.onRotation = (t) => swaps.add(t);

    const bpm = 180.0;
    const beatMs = 60000.0 / bpm; // 333.3 ms
    const frameMs = 20;

    // Run for 10 seconds (~30 beats)
    for (int t = 0; t < 10000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    // At 180 BPM for 10 s, there are ~30 beats.
    // With stride 2, swaps must be around 13-16 swaps.
    expect(swaps.length, inInclusiveRange(12, 17),
        reason: '180 BPM must fold to stride 2, got ${swaps.length}');
  });

  test('Kill switch bl_stride_cap: 0 restores legacy dead-band behavior', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
        'bl_stride_cap': 0,
      });

    final swaps = <int>[];
    eff.onRotation = (t) => swaps.add(t);

    const bpm = 135.0; // Inside dead band [120, 140], > 130 midpoint -> legacy picks stride 2
    const beatMs = 60000.0 / bpm; // 444.4 ms
    const frameMs = 20;

    // Run for 10 seconds (~22 beats)
    for (int t = 0; t < 10000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    // Legacy band0 picks stride 2 for 135 BPM -> ~10-12 swaps
    expect(swaps.length, inInclusiveRange(9, 13),
        reason: 'bl_stride_cap: 0 must restore legacy stride 2 for 135 BPM, got ${swaps.length}');
  });

  test('SwapEffect with strideCap: true and calm_enabled: 1 maintains stride 1 during active beats', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
        'calm_enabled': 1,
        'bl_stride_cap': 1,
      });

    final swaps = <int>[];
    eff.onRotation = (t) => swaps.add(t);

    const bpm = 128.0;
    const beatMs = 60000.0 / bpm; // ~468.75 ms
    const frameMs = 20;

    // Run for 10 seconds (~21 beats) with 2-band kick
    for (int t = 0; t < 10000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    expect(swaps.length, greaterThanOrEqualTo(18),
        reason: 'strideCap: 1 must maintain stride 1 (~20 swaps) even with calm_enabled: 1, got ${swaps.length}');
  });

  test('never-freeze: watchdog rescues color during music drought when bl_heard is enabled', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'bl_heard': 1,
        'se_wd_gap_hold': 1,
        'se_watchdog_max_hold_ms': 4500.0,
      });

    final paths = <String>[];
    eff.onSwapPath = paths.add;

    const bpm = 120.0;
    const frameMs = 20;

    // 1. Play active beats for 2 seconds
    for (int t = 0; t < 2000; t += frameMs) {
      final kick = (t % 500) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }
    paths.clear();

    // 2. Music continues (rms = 0.08, not silent!) but onsets drop out for 6 seconds (t = 2000 -> 8000)
    for (int t = 2000; t <= 8000; t += frameMs) {
      // Audio is music (rms 0.08), not silent, but no sharp kick onset
      eff.onAnalyzedAudio(
        AnalyzedAudio(
          raw: AudioFeatures(
            env: 0.3,
            onset: 0.0,
            bands: const [0.08, 0.08, 0.08, 0.08],
            rms: 0.08,
            peak: 0.3,
            timestamp: t,
          ),
          normalizedEnv: 0.3,
          normalizedOnset: 0.0,
          normalizedRms: 0.3,
          bpm: bpm,
          bpmConfidence: 0.85,
          beatPhase: (t / 500.0) % 1.0,
          isBeat: false,
          spectralCentroid: 0.5,
          energyLevel: 0.3,
          energyProfile: EnergyProfile.moderate,
          gainFactor: 1.0,
          beatClockState: BeatConfidence.locked,
          beatInBar: (t ~/ 500) % 4,
          beatsPerBar: 4,
        ),
        t,
        _settings,
      );
    }

    // Watchdog MUST fire rescue swap after 4.5 seconds to prevent permanent freeze during music
    expect(paths.contains('wd'), isTrue,
        reason: 'Hard Rule 7 mandate: watchdog must rescue show during music drought');
  });

  test('gridStride respects strideCap up to capBpm', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'bl_stride_cap': 1,
      });

    // Up to 170 BPM, gridStride returns 1 when active
    expect(eff.gridStride(120.0, 1), equals(1));
    expect(eff.gridStride(128.0, 1), equals(1));
    expect(eff.gridStride(140.0, 1), equals(1));
    expect(eff.gridStride(160.0, 1), equals(1));

    // Above 170 BPM, folds to stride 2 for photosensitivity
    expect(eff.gridStride(180.0, 1), equals(2));
  });

  test('applyHostSwap blocks swaps during silence', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'bl_stride_cap': 1,
      });

    expect(eff.isShowingA, isTrue);

    // 1. In silence (rms = 0.0), isSilent is true
    eff.onAnalyzedAudio(
      const AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.0,
          onset: 0.0,
          bands: [0.0, 0.0, 0.0, 0.0],
          rms: 0.0,
          peak: 0.0,
          timestamp: 1000,
        ),
        normalizedEnv: 0.0,
        normalizedOnset: 0.0,
        normalizedRms: 0.0,
        bpm: 0.0,
        bpmConfidence: 0.0,
        beatPhase: 0.0,
        isBeat: false,
        spectralCentroid: 0.0,
        energyLevel: 0.0,
        energyProfile: EnergyProfile.calm,
        gainFactor: 1.0,
        beatClockState: BeatConfidence.searching,
        beatInBar: 0,
        beatsPerBar: 4,
      ),
      1000,
      _settings,
    );

    expect(eff.isSilent, isTrue);
    final stateBefore = eff.isShowingA;

    // Calling applyHostSwap during silence must NOT flip the screen
    eff.applyHostSwap(!stateBefore, nowMs: 1000);
    expect(eff.isShowingA, equals(stateBefore),
        reason: 'applyHostSwap must not flip during silence');

    // 2. When active audio returns (rms = 0.1)
    eff.onAnalyzedAudio(_frame(2000, bpm: 120.0, kick: true), 2000, _settings);
    expect(eff.isSilent, isFalse);

    // applyHostSwap should now flip normally
    eff.applyHostSwap(!stateBefore, nowMs: 2000);
    expect(eff.isShowingA, equals(!stateBefore),
        reason: 'applyHostSwap should flip when active');
  });

  test('gridStride widens when OnsetDensityCadence is enabled with dense attacks', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'bl_stride_cap': 1,
        'bl_stride_cap_bpm': 170.0,
        'se_density_cadence': 1,
      });

    // Baseline: at 128 BPM without dense onsets, stride is 1
    expect(eff.gridStride(128.0, 1), equals(1));

    // Simulate dense 16th-note strumming (4 onsets per beat) over 4 seconds
    const bpm = 120.0;
    for (int t = 0; t <= 4000; t += 20) {
      // 16th notes: every 125 ms
      final bool onset = (t % 125) < 20;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: onset), t, _settings);
    }

    // High note density should widen stride beyond 1
    expect(eff.gridStride(bpm, 1), greaterThanOrEqualTo(2),
        reason: 'Dense 16th notes must widen gridStride to 2 or 4');
  });

  test('isDropEdge triggers immediate swap on the drop beat', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'bl_heard': 1,
        'bl_stride_cap': 1,
      });

    final swaps = <int>[];
    eff.onRotation = (t) => swaps.add(t);

    // Steady breakdown from 1000 to 2980 ms (soft breakdown without kick)
    for (int t = 1000; t < 3000; t += 20) {
      eff.onAnalyzedAudio(_frame(t, bpm: 128.0, kick: false), t, _settings);
    }

    // Drop arrives at t = 3000 with isDropEdge = true
    const dropAudio = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.9,
        onset: 0.95,
        bands: [0.9, 0.85, 0.3, 0.2, 0.1, 0.05],
        rms: 0.4,
        peak: 0.95,
        timestamp: 3000,
        nativeIsBeat: true,
      ),
      normalizedEnv: 0.9,
      normalizedOnset: 0.95,
      normalizedRms: 0.4,
      bpm: 128.0,
      bpmConfidence: 0.9,
      beatPhase: 0.0,
      isBeat: true,
      isDropEdge: true,
      spectralCentroid: 400.0,
      energyLevel: 0.9,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: 0,
      beatsPerBar: 4,
    );

    eff.onAnalyzedAudio(dropAudio, 3000, _settings);
    expect(swaps.contains(3000), isTrue,
        reason: 'isDropEdge must immediately trigger a swap on the drop beat');
  });

  test('SwapEffect with bl_symmetry_guard prevents rapid bounce back after drop hit', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_min_conf': 0.5,
        'bl_stride_cap': 1,
        'bl_symmetry_guard': 1,
      });

    final swaps = <int>[];
    eff.onRotation = (ms) => swaps.add(ms);

    // Steady breakdown from 1000 to 2980 ms (soft breakdown without kick)
    for (int t = 1000; t < 3000; t += 20) {
      eff.onAnalyzedAudio(_frame(t, bpm: 120.0, kick: false), t, _settings);
    }

    // Drop hits at t = 3000
    const dropAudio = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.9,
        onset: 0.95,
        bands: [0.9, 0.85, 0.3, 0.2, 0.1, 0.05],
        rms: 0.4,
        peak: 0.95,
        timestamp: 3000,
        nativeIsBeat: true,
      ),
      normalizedEnv: 0.9,
      normalizedOnset: 0.95,
      normalizedRms: 0.4,
      bpm: 120.0,
      bpmConfidence: 0.9,
      beatPhase: 0.0,
      isBeat: true,
      isDropEdge: true,
      spectralCentroid: 400.0,
      energyLevel: 0.9,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: 0,
      beatsPerBar: 4,
    );

    eff.onAnalyzedAudio(dropAudio, 3000, _settings);
    expect(swaps.contains(3000), isTrue, reason: 'Drop must swap');

    // Over the next 400ms (up to t = 3400ms, period = 500ms), no bounce back should occur
    final swapCountAtDrop = swaps.length;
    for (int t = 3020; t < 3400; t += 20) {
      eff.onAnalyzedAudio(_frame(t, bpm: 120, kick: false), t, _settings);
    }
    expect(swaps.length, equals(swapCountAtDrop),
        reason: 'Symmetry guard must prevent sub-beat bounce back');
  });

  test('SwapEffect suppresses second swap within 70% beat interval (no double flip on same beat)', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_min_conf': 0.5,
        'bl_symmetry_guard': 1,
      });

    final swaps = <int>[];
    eff.onRotation = (ms) => swaps.add(ms);

    // Warm up engine at 100 BPM (beatMs = 600 ms, minColorGap = 420 ms)
    for (int t = 1000; t < 2000; t += 20) {
      eff.onAnalyzedAudio(_frame(t, bpm: 100.0, kick: false), t, _settings);
    }

    // Hit 1 at t = 2000 ms
    const hit1 = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.9,
        onset: 0.95,
        bands: [0.8, 0.8, 0.3, 0.2, 0.1, 0.05],
        rms: 0.4,
        peak: 0.95,
        timestamp: 2000,
        nativeIsBeat: true,
      ),
      normalizedEnv: 0.9,
      normalizedOnset: 0.95,
      normalizedRms: 0.4,
      bpm: 100.0,
      bpmConfidence: 0.9,
      beatPhase: 0.0,
      isBeat: true,
      isDropEdge: true,
      spectralCentroid: 400.0,
      energyLevel: 0.9,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: 0,
      beatsPerBar: 4,
    );
    eff.onAnalyzedAudio(hit1, 2000, _settings);
    expect(swaps.contains(2000), isTrue, reason: 'First hit must swap at 2000 ms');

    // A secondary hit / grid edge arrives at t = 2350 ms (350 ms later, > 334 ms absolute floor,
    // but < 420 ms beat-relative 70% floor at 100 BPM).
    const hit2 = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.9,
        onset: 0.95,
        bands: [0.8, 0.8, 0.3, 0.2, 0.1, 0.05],
        rms: 0.4,
        peak: 0.95,
        timestamp: 2350,
        nativeIsBeat: true,
      ),
      normalizedEnv: 0.9,
      normalizedOnset: 0.95,
      normalizedRms: 0.4,
      bpm: 100.0,
      bpmConfidence: 0.9,
      beatPhase: 0.0,
      isBeat: true,
      isDropEdge: true,
      spectralCentroid: 400.0,
      energyLevel: 0.9,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: 0,
      beatsPerBar: 4,
    );
    eff.onAnalyzedAudio(hit2, 2350, _settings);

    // Must be suppressed!
    expect(swaps.contains(2350), isFalse,
        reason: 'Second swap at 350 ms on a 600 ms beat must be suppressed to prevent double-flip');
  });

  test('Issue 55: SwapEffect unconditionally suppresses sub-beat flip back without bl_symmetry_guard (preventing immediate swap-back on single drum beat)', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_min_conf': 0.5,
        // Notice: NO bl_symmetry_guard flag set!
      });

    final swaps = <int>[];
    eff.onRotation = (ms) => swaps.add(ms);

    // Warm up engine at 120 BPM (beatMs = 500 ms, minColorGap = 375 ms)
    for (int t = 1000; t < 2000; t += 20) {
      eff.onAnalyzedAudio(_frame(t, bpm: 120.0, kick: false), t, _settings);
    }

    // Hit 1 at t = 2000 ms (Beat 1)
    const hit1 = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.9,
        onset: 0.95,
        bands: [0.8, 0.8, 0.3, 0.2, 0.1, 0.05],
        rms: 0.4,
        peak: 0.95,
        timestamp: 2000,
        nativeIsBeat: true,
      ),
      normalizedEnv: 0.9,
      normalizedOnset: 0.95,
      normalizedRms: 0.4,
      bpm: 120.0,
      bpmConfidence: 0.9,
      beatPhase: 0.0,
      isBeat: true,
      isDropEdge: true,
      spectralCentroid: 400.0,
      energyLevel: 0.9,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: 0,
      beatsPerBar: 4,
    );
    eff.onAnalyzedAudio(hit1, 2000, _settings);
    expect(swaps.contains(2000), isTrue, reason: 'First hit must swap at 2000 ms');

    // A secondary hit arrives at t = 2340 ms (340 ms later, > 334 ms absolute floor,
    // but < 375 ms beat-relative 75% floor at 120 BPM).
    const hit2 = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.9,
        onset: 0.95,
        bands: [0.8, 0.8, 0.3, 0.2, 0.1, 0.05],
        rms: 0.4,
        peak: 0.95,
        timestamp: 2340,
        nativeIsBeat: true,
      ),
      normalizedEnv: 0.9,
      normalizedOnset: 0.95,
      normalizedRms: 0.4,
      bpm: 120.0,
      bpmConfidence: 0.9,
      beatPhase: 0.0,
      isBeat: true,
      isDropEdge: true,
      spectralCentroid: 400.0,
      energyLevel: 0.9,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: 0,
      beatsPerBar: 4,
    );
    eff.onAnalyzedAudio(hit2, 2340, _settings);

    // Must be suppressed!
    expect(swaps.contains(2340), isFalse,
        reason: 'Immediate flip-back at 340 ms without waiting for next beat at 2500 ms must be blocked');

    // Next real beat arrives at t = 2500 ms (Beat 2, 500 ms after Beat 1)
    const hit3 = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.9,
        onset: 0.95,
        bands: [0.8, 0.8, 0.3, 0.2, 0.1, 0.05],
        rms: 0.4,
        peak: 0.95,
        timestamp: 2500,
        nativeIsBeat: true,
      ),
      normalizedEnv: 0.9,
      normalizedOnset: 0.95,
      normalizedRms: 0.4,
      bpm: 120.0,
      bpmConfidence: 0.9,
      beatPhase: 0.0,
      isBeat: true,
      isDropEdge: true,
      spectralCentroid: 400.0,
      energyLevel: 0.9,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: 1,
      beatsPerBar: 4,
    );
    eff.onAnalyzedAudio(hit3, 2500, _settings);
    expect(swaps.contains(2500), isTrue,
        reason: 'Next beat at 2500 ms must cleanly swap to alternate color');
  });

  test('Issue 50: se_density_cadence widens BarCadence stride during dense guitar/piano strumming and suppresses off-grid blh', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
        'bl_stride_cap': 1,
        'se_density_cadence': 1,
        'bl_heard': 1,
        'bl_symmetry_guard': 1,
      });

    final swaps = <int>[];
    final paths = <String>[];
    eff.onRotation = swaps.add;
    eff.onSwapPath = paths.add;

    const bpm = 120.0;
    const beatMs = 500.0;
    const frameMs = 20;

    // Simulate 14 seconds of dense guitar strumming (5 strums per beat = 16th notes)
    // in drifting state with weak low-band energy (guitar/vocals, no heavy kick).
    for (int t = 0; t < 14000; t += frameMs) {
      final strum = (t % 100) < frameMs;
      final rms = strum ? 0.14 : 0.02;
      eff.onAnalyzedAudio(
        AnalyzedAudio(
          raw: AudioFeatures(
            env: 0.4,
            onset: strum ? 0.8 : 0.0,
            bands: const [0.04, 0.05, 0.25, 0.30],
            rms: rms,
            peak: 0.4,
            timestamp: t,
            nativeOsf: strum ? 0.65 : 0.05,
          ),
          normalizedEnv: 0.4,
          normalizedOnset: strum ? 0.8 : 0.0,
          normalizedRms: 0.4,
          gatedOnset: strum ? 0.8 : 0.0,
          gatedOsf: strum ? 0.65 : 0.05,
          bpm: bpm,
          bpmConfidence: 0.75,
          beatPhase: (t / beatMs) % 1.0,
          isBeat: (t % 500) < frameMs,
          spectralCentroid: 0.6,
          energyLevel: 0.4,
          energyProfile: EnergyProfile.moderate,
          gainFactor: 1.0,
          beatClockState: BeatConfidence.drifting,
          beatInBar: (t ~/ 500) % 4,
          beatsPerBar: 4,
        ),
        t,
        _settings,
      );
    }

    // After density builds up (t >= 5000 ms), BarCadence widens from stride 1 (500 ms)
    // to stride 2 (1000 ms) / stride 4 (2000 ms), so swaps are evenly spaced at >= 1000 ms
    // and never per-strum or per-beat; and no off-grid 'blh' swaps interrupt the grid.
    final lateSwaps = swaps.where((t) => t >= 4900).toList();
    expect(lateSwaps.length, greaterThanOrEqualTo(3));
    for (var i = 1; i < lateSwaps.length; i++) {
      expect(lateSwaps[i] - lateSwaps[i - 1], greaterThanOrEqualTo(950),
          reason: 'Dense strumming must widen BarCadence to stride >= 2 (>= 1000 ms at 120 BPM), got $lateSwaps');
    }
    expect(paths.where((p) => p == 'blh'), isEmpty,
        reason: 'Off-grid blh must not interrupt a leading BarCadence during non-kick guitar/vocal passages');
  });
}
