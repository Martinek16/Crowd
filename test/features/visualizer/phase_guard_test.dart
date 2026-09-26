// test/features/visualizer/phase_guard_test.dart
//
// Mid-beat phase guard (2026-07-18) + FlashEffect trusted-beat gate.
// Pure-logic tests: no music, no device (CLAUDE.md rule 8).

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

AnalyzedAudio frame({
  required int timestampMs,
  double bpm = 120,
  double bpmConf = 0.6,
  BeatConfidence state = BeatConfidence.locked,
  double clarity = 0.7,
  bool isBeat = false,
  bool isPulse = false,
  double beatPhase = 0.0,
}) {
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: 0.5,
      onset: 0.5,
      bands: const [0.5, 0.3, 0.3, 0.3],
      rms: 0.05,
      peak: 0.5,
      timestamp: timestampMs,
    ),
    normalizedEnv: 0.5,
    normalizedOnset: 0.5,
    normalizedRms: 0.5,
    bpm: bpm,
    bpmConfidence: bpmConf,
    beatPhase: beatPhase,
    isBeat: isBeat,
    spectralCentroid: 0.5,
    energyLevel: 0.5,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: state,
    clarity: clarity,
    isPulse: isPulse,
  );
}

/// Below the 0.005 gated-RMS floor every effect treats as silence.
AnalyzedAudio silentFrame(int timestampMs) => AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.0,
        onset: 0.0,
        bands: const [0.0, 0.0, 0.0, 0.0],
        rms: 0.001,
        peak: 0.0,
        timestamp: timestampMs,
      ),
      normalizedEnv: 0.0,
      normalizedOnset: 0.0,
      normalizedRms: 0.0,
      bpm: 0.0,
      bpmConfidence: 0.0,
      beatPhase: 0.0,
      isBeat: false,
      spectralCentroid: 0.5,
      energyLevel: 0.0,
      energyProfile: EnergyProfile.calm,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.searching,
    );

void main() {
  setUp(() => clarEnabled = true);
  tearDownAll(() => clarEnabled = true);

  group('onBeatPhaseWithin', () {
    test('edges pass, mid-beat rejected at prox 0.25', () {
      expect(onBeatPhaseWithin(0.0, 0.25), isTrue);
      expect(onBeatPhaseWithin(0.25, 0.25), isTrue);
      expect(onBeatPhaseWithin(0.75, 0.25), isTrue);
      expect(onBeatPhaseWithin(1.0, 0.25), isTrue);
      expect(onBeatPhaseWithin(0.26, 0.25), isFalse);
      expect(onBeatPhaseWithin(0.5, 0.25), isFalse);
      expect(onBeatPhaseWithin(0.74, 0.25), isFalse);
    });
  });

  group('commitWindowHit (asymmetric trailing half)', () {
    test('null proxLate is the symmetric 1.4.9 window', () {
      expect(commitWindowHit(0.20, 0.25, null), isTrue);
      expect(commitWindowHit(0.80, 0.25, null), isTrue);
      expect(commitWindowHit(0.50, 0.25, null), isFalse);
    });
    test('a tight trailing half rejects the late side only', () {
      // 0.20 past the beat is 111 ms late at 108 BPM — the visible hump.
      expect(commitWindowHit(0.20, 0.25, 0.05), isFalse);
      // The same distance BEFORE the beat still commits: early is not seen.
      expect(commitWindowHit(0.80, 0.25, 0.05), isTrue);
    });
    test('exactly on the beat always commits', () {
      expect(commitWindowHit(0.0, 0.25, 0.0), isTrue);
      expect(commitWindowHit(1.0, 0.25, 0.0), isTrue);
    });
  });

  group('phaseGuardDefers', () {
    test('a late-side FIRE defers once the trailing half is tightened', () {
      expect(
        phaseGuardDefers(
            enabled: true,
            locked: true,
            isBeat: false,
            phase: 0.20,
            prox: 0.25,
            proxLate: 0.05),
        isTrue,
      );
      // Same frame under the symmetric window commits — this is the A/B delta.
      expect(
        phaseGuardDefers(
            enabled: true, locked: true, isBeat: false, phase: 0.20, prox: 0.25),
        isFalse,
      );
    });

    test('mid-beat locked FIRE without a beat edge defers', () {
      expect(
        phaseGuardDefers(
            enabled: true, locked: true, isBeat: false, phase: 0.5, prox: 0.25),
        isTrue,
      );
    });
    test('an explicit PLL beat edge always commits', () {
      expect(
        phaseGuardDefers(
            enabled: true, locked: true, isBeat: true, phase: 0.5, prox: 0.25),
        isFalse,
      );
    });
    test('on-edge phase commits', () {
      expect(
        phaseGuardDefers(
            enabled: true, locked: true, isBeat: false, phase: 0.9, prox: 0.25),
        isFalse,
      );
    });
    test('unlocked clock is never judged (drifting phase not trustworthy)', () {
      expect(
        phaseGuardDefers(
            enabled: true, locked: false, isBeat: false, phase: 0.5, prox: 0.25),
        isFalse,
      );
    });
    test('kill switch restores legacy commit-always', () {
      expect(
        phaseGuardDefers(
            enabled: false, locked: true, isBeat: false, phase: 0.5, prox: 0.25),
        isFalse,
      );
    });
  });

  group('phaseGuardCommitDue', () {
    test('commits on beat edge', () {
      expect(
        phaseGuardCommitDue(
            isBeat: true,
            phase: 0.5,
            prox: 0.25,
            nowMs: 1000,
            pendingSinceMs: 900,
            beatMs: 500,
            expiryBeats: 1.5),
        isTrue,
      );
    });
    test('commits on phase edge', () {
      expect(
        phaseGuardCommitDue(
            isBeat: false,
            phase: 0.05,
            prox: 0.25,
            nowMs: 1000,
            pendingSinceMs: 900,
            beatMs: 500,
            expiryBeats: 1.5),
        isTrue,
      );
    });
    test('holds mid-beat before expiry', () {
      expect(
        phaseGuardCommitDue(
            isBeat: false,
            phase: 0.5,
            prox: 0.25,
            nowMs: 1600,
            pendingSinceMs: 1000,
            beatMs: 500,
            expiryBeats: 1.5),
        isFalse,
      );
    });
    test('expiry commits unconditionally (never-freeze)', () {
      expect(
        phaseGuardCommitDue(
            isBeat: false,
            phase: 0.5,
            prox: 0.25,
            nowMs: 1750,
            pendingSinceMs: 1000,
            beatMs: 500,
            expiryBeats: 1.5),
        isTrue,
      );
    });
  });

  group('parkParityAllows (cm_park_keep_parity)', () {
    bool allows(double sinceLastSwapMs, {int stride = 2, bool enabled = true}) =>
        parkParityAllows(
            enabled: enabled,
            stride: stride,
            sinceLastSwapMs: sinceLastSwapMs,
            beatMs: 500);

    test('disabled is inert — every edge commits', () {
      for (final e in [0.0, 500.0, 750.0, 1000.0]) {
        expect(allows(e, enabled: false), isTrue, reason: 'elapsed $e');
      }
    });

    test('stride 1 has no parity to keep', () {
      expect(allows(500, stride: 1), isTrue);
      expect(allows(750, stride: 1), isTrue);
    });

    test('stride 2 admits only even gaps — a 3-beat gap cannot occur', () {
      expect(allows(0), isTrue);        // sub-beat, folds to 0
      expect(allows(500), isFalse);     // 1 beat
      expect(allows(1000), isTrue);     // 2 beats
      expect(allows(1500), isFalse);    // 3 beats — the gap being removed
      expect(allows(2000), isTrue);     // 4 beats
    });

    test('jitter inside a beat does not change the verdict', () {
      expect(allows(900), isTrue);
      expect(allows(1100), isTrue);
      expect(allows(1400), isFalse);
      expect(allows(1600), isFalse);
    });

    test('stride 3 keeps multiples of 3', () {
      expect(allows(500, stride: 3), isFalse);
      expect(allows(1000, stride: 3), isFalse);
      expect(allows(1500, stride: 3), isTrue);
    });

    test('a degenerate beat length cannot block the commit', () {
      expect(
        parkParityAllows(
            enabled: true, stride: 2, sinceLastSwapMs: 500, beatMs: 0),
        isTrue,
      );
    });
  });

  group('FlashEffect trusted-beat gate', () {
    final settings = VisualizerSettings(
        palette: ColorPalette.monochrome, style: EffectStyle.flash);

    /// Feed [flash] a low-tier heuristic pulse (searching clock, low conf,
    /// high clarity) every [stepMs] for [totalMs]; count state changes.
    int untrustedToggles(FlashEffect flash,
        {int stepMs = 300, int totalMs = 4500}) {
      var toggles = 0;
      var prev = flash.active;
      for (var t = stepMs; t <= totalMs; t += stepMs) {
        flash.onAnalyzedAudio(
          frame(
              timestampMs: t,
              bpmConf: 0.1,
              state: BeatConfidence.searching,
              clarity: 0.7,
              isPulse: true),
          t,
          settings,
        );
        if (flash.active != prev) {
          toggles++;
          prev = flash.active;
        }
      }
      return toggles;
    }

    test('untrusted pulses toggle at the slow keep-alive cadence only', () {
      final flash = FlashEffect();
      // 4.5 s of noisy pulses: with the 1500 ms keep-alive floor at most
      // 3 toggles are possible (t=1500, 3000, 4500) — legacy allowed 6.
      final toggles = untrustedToggles(flash);
      expect(toggles, lessThanOrEqualTo(3));
      expect(toggles, greaterThan(0)); // never-freeze: still breathes
    });

    test('fe_trust_gate=0.0 restores legacy stride pumping', () {
      final flash = FlashEffect();
      flash.applyRemoteConfig({'fe_trust_gate': 0.0});
      // Legacy: every pulse advances the stride, toggles at the 700 ms floor →
      // strictly more toggles than the gated path in the same window.
      final toggles = untrustedToggles(flash);
      expect(toggles, greaterThan(3));
    });

    test('trusted grid beats keep the every-2-beats concert cadence', () {
      final flash = FlashEffect();
      var toggles = 0;
      var prev = flash.active;
      // Locked clock, confident bpm, beat edge every 500 ms (120 BPM).
      for (var beat = 1; beat <= 8; beat++) {
        final t = beat * 500;
        flash.onAnalyzedAudio(
          frame(timestampMs: t, isBeat: true, bpmConf: 0.6), t, settings);
        if (flash.active != prev) {
          toggles++;
          prev = flash.active;
        }
      }
      // 8 beats / stride 2 → 4 stride hits; the 700 ms gap floor may defer a
      // hit to the following beat but the cadence must stay in that band.
      expect(toggles, inInclusiveRange(3, 4));
    });
  });

  // ── Group parity: host vs guest on the same music (2026-09-21) ───────────
  // Before beatClockState rode in the sync payload, a guest's AnalyzedAudio
  // defaulted to `searching`, so the trust gate sent it down the 1500 ms
  // keep-alive path while the host ran the every-2-beats concert cadence.
  // [guestState] models what the guest decodes: searching = the old bug,
  // the host's real state = the fix.
  group('FlashEffect host/guest parity', () {
    final settings = VisualizerSettings(
        palette: ColorPalette.monochrome, style: EffectStyle.flash);

    /// 12 locked beats at 120 BPM, reported with [state]. Returns toggles.
    int run(BeatConfidence state) {
      final flash = FlashEffect();
      var toggles = 0;
      var prev = flash.active;
      for (var beat = 1; beat <= 12; beat++) {
        final t = beat * 500;
        flash.onAnalyzedAudio(
          frame(timestampMs: t, isBeat: true, bpmConf: 0.6, state: state),
          t,
          settings,
        );
        if (flash.active != prev) {
          toggles++;
          prev = flash.active;
        }
      }
      return toggles;
    }

    test('a guest that decodes the host state toggles like the host', () {
      expect(run(BeatConfidence.locked), run(BeatConfidence.locked));
      // 12 beats, stride 2, 700 ms floor at 500 ms/beat → one toggle per
      // 2 beats: 6. The number matters less than host == guest.
      expect(run(BeatConfidence.locked), 6);
    });

    test('the old default (searching) desyncs the guest from the host', () {
      // Regression witness: this is what shipped before the flags-byte fix.
      expect(run(BeatConfidence.searching),
          isNot(equals(run(BeatConfidence.locked))));
    });

    test('drifting is trusted too, so a drifting host keeps the guest in step',
        () {
      expect(run(BeatConfidence.drifting), run(BeatConfidence.locked));
    });
  });

  // ── Never-freeze keep-alive (2026-09-21) ────────────────────────────────
  // The untrusted keep-alive used to sit INSIDE `if (_anticipator.step(...))`,
  // so it only ran on frames where `beatTrigger` produced an edge. In its low
  // tier beatTrigger returns false outright (clarity and gridTrust both under
  // their floors, bpmConfidence < 0.28) — the exact passage the keep-alive is
  // for. Flash held one state forever there.
  group('FlashEffect keep-alive survives a beatTrigger HOLD', () {
    final settings = VisualizerSettings(
        palette: ColorPalette.monochrome, style: EffectStyle.flash);

    /// A frame in beatTrigger's HOLD tier: no clarity, no grid trust, no
    /// confidence, no edge of any kind — but audible.
    AnalyzedAudio holdFrame(int t) => frame(
          timestampMs: t,
          bpmConf: 0.1,
          state: BeatConfidence.searching,
          clarity: 0.0,
          isPulse: false,
        );

    test('beatTrigger really does HOLD on these frames', () {
      // Guards the premise: if this ever starts returning true the test below
      // stops proving anything.
      expect(beatTrigger(holdFrame(1000)), isFalse);
    });

    test('10 s of unclear audio still toggles at the keep-alive cadence', () {
      final flash = FlashEffect();
      var toggles = 0;
      var prev = flash.active;
      for (var t = 100; t <= 10000; t += 100) {
        flash.onAnalyzedAudio(holdFrame(t), t, settings);
        if (flash.active != prev) {
          toggles++;
          prev = flash.active;
        }
      }
      // 1500 ms floor over 10 s → 6. Before the fix this was 0.
      expect(toggles, greaterThanOrEqualTo(6));
    });

    test('silence still outranks the keep-alive: no toggles, torch off', () {
      final flash = FlashEffect();
      // Start lit so a failure to switch off would be visible.
      flash.onAnalyzedAudio(
          frame(timestampMs: 100, isBeat: true, bpmConf: 0.6), 100, settings);
      var toggles = 0;
      var prev = flash.active;
      for (var t = 1000; t <= 11000; t += 100) {
        flash.onAnalyzedAudio(silentFrame(t), t, settings);
        if (flash.active != prev) {
          toggles++;
          prev = flash.active;
        }
      }
      // The 1.5 s silence watchdog may switch it OFF once; it must never
      // toggle back on, and it must end dark.
      expect(toggles, lessThanOrEqualTo(1));
      expect(flash.active, isFalse);
    });
  });

  test('pulse_cap: no BarCadence pulses when on, untouched when off', () {
    expect(pulseCapAllows(enabled: false), isTrue);
    expect(pulseCapAllows(enabled: true), isFalse);
  });
}
