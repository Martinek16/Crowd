import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/unified_musical_state.dart';

void main() {
  group('MusicalStateEngine (UnifiedMusicalState)', () {
    test('Transitions silence -> groove -> buildup -> preDropBreath -> drop without resetting tensionMemory', () {
      final eng = MusicalStateEngine();
      eng.applyRemoteConfig({'ums_enabled': 1});
      expect(eng.enabled, isTrue);

      var t = 0.0;
      UnifiedMusicalState st = UnifiedMusicalState.initial;

      // 1. Silence (1 s)
      for (var i = 0; i < 50; i++, t += 20.0) {
        st = eng.update(
          nowMs: t,
          rawRms: 0.001,
          subBass: 0.001,
          highEnergy: 0.001,
          spectralCentroid: 0.2,
          bpm: 128.0,
          bmlConfidence: 0.0,
          bankSalience: 0.0,
          clockPhaseVariance: 0.25,
        );
      }
      expect(st.section, UnifiedSection.silence);

      // 2. Groove (3 s steady rhythmic music)
      for (var i = 0; i < 150; i++, t += 20.0) {
        st = eng.update(
          nowMs: t,
          rawRms: 0.30,
          subBass: 0.40,
          highEnergy: 0.20,
          spectralCentroid: 0.35,
          bpm: 128.0,
          bmlConfidence: 0.90,
          bankSalience: 3.5,
          clockPhaseVariance: 0.005,
        );
      }
      expect(st.section, UnifiedSection.groove);
      expect(st.isRhythmic, isTrue);

      // 3. Buildup (2.5 s: sub-bass stripped + high/centroid rising)
      for (var i = 0; i < 125; i++, t += 20.0) {
        st = eng.update(
          nowMs: t,
          rawRms: 0.28,
          subBass: 0.06,
          highEnergy: 0.65,
          spectralCentroid: 0.78,
          bpm: 128.0,
          bmlConfidence: 0.85,
          bankSalience: 3.0,
          clockPhaseVariance: 0.008,
        );
      }
      expect(st.section, UnifiedSection.buildup);
      expect(st.tensionMemory, greaterThan(0.50));

      // 4. Pre-drop breath (1.0 s micro-silence: MUST enter preDropBreath and retain tensionMemory!)
      for (var i = 0; i < 50; i++, t += 20.0) {
        st = eng.update(
          nowMs: t,
          rawRms: 0.04,
          subBass: 0.02,
          highEnergy: 0.05,
          spectralCentroid: 0.40,
          bpm: 128.0,
          bmlConfidence: 0.40,
          bankSalience: 1.5,
          clockPhaseVariance: 0.02,
        );
      }
      expect(st.section, UnifiedSection.preDropBreath);
      expect(st.tensionMemory, greaterThan(0.35));

      // 5. Drop impact (massive sub-bass + energy surge)
      st = eng.update(
        nowMs: t + 20.0,
        rawRms: 0.65,
        subBass: 0.85,
        highEnergy: 0.55,
        spectralCentroid: 0.50,
        bpm: 128.0,
        bmlConfidence: 0.95,
        bankSalience: 4.0,
        clockPhaseVariance: 0.004,
      );
      expect(st.section, UnifiedSection.drop);
      expect(st.isDropEdge, isTrue);
    });

    test('Pre-drop breath safely disarms after beat-scaled max duration without drop', () {
      final eng = MusicalStateEngine();
      eng.applyRemoteConfig({'ums_enabled': 1});
      var t = 0.0;
      UnifiedMusicalState st = UnifiedMusicalState.initial;

      // Seed groove -> buildup
      for (var i = 0; i < 100; i++, t += 20.0) {
        st = eng.update(
          nowMs: t,
          rawRms: 0.30,
          subBass: 0.45,
          highEnergy: 0.20,
          spectralCentroid: 0.35,
          bpm: 120.0,
          bmlConfidence: 0.9,
          bankSalience: 3.5,
          clockPhaseVariance: 0.005,
        );
      }
      for (var i = 0; i < 100; i++, t += 20.0) {
        st = eng.update(
          nowMs: t,
          rawRms: 0.28,
          subBass: 0.04,
          highEnergy: 0.70,
          spectralCentroid: 0.80,
          bpm: 120.0,
          bmlConfidence: 0.85,
          bankSalience: 3.0,
          clockPhaseVariance: 0.008,
        );
      }
      expect(st.section, UnifiedSection.buildup);

      // Hold silence for 4.5 s (> 8 * 0.5 s = 4.0 s max breath at 120 BPM)
      for (var i = 0; i < 225; i++, t += 20.0) {
        st = eng.update(
          nowMs: t,
          rawRms: 0.02,
          subBass: 0.01,
          highEnergy: 0.02,
          spectralCentroid: 0.30,
          bpm: 120.0,
          bmlConfidence: 0.1,
          bankSalience: 1.0,
          clockPhaseVariance: 0.2,
        );
      }
      expect(
        st.section,
        anyOf(UnifiedSection.introCalm, UnifiedSection.silence),
      );
    });
  });
}
