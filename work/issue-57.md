# Issue 57: Smooth Brightness Dynamics, Drop Headroom Burst & Pure 2-Color Solid Swaps

## 1. Problem Description
User field testing on build 1.7.0+137 noted significant improvements in rhythm and look ("ok veliko bolje na izgled"), but reported a brightness/color jerk issue:
> "kar se tice svetlosti je se motece ker trzne z drugo svetlostjo in izgleda kot da so drugi odtenki .. dajmo da to ne deluje na fps posvoje in glede na glasnost in tempo ... in tako naprej ... da potem znamo pridropu da se spusti na temnejso in potem butne a ne vedno ... in tako ..."

Key user requirements:
1. Stop brightness pulses on beats from jerking with a different brightness level that distorts colors into looking like different tints/shades ("trzne z drugo svetlostjo in izgleda kot da so drugi odtenki").
2. Brightness must not behave erratically per-frame ("ne deluje na fps posvoje").
3. Brightness dynamics should follow volume/loudness and tempo smoothly ("glede na glasnost in tempo"), dipping darker during breakdowns/pre-drop builds ("pridropu da se spusti na temnejso") and bursting on drop hits ("potem butne a ne vedno").

## 2. Root Cause Analysis
1. **Per-Beat Brightness Pulse Jerk (`_pulseGain` in `SwapEffect`):**
   - In Supabase row 10, `se_pulse_gain` was set to `0.15`.
   - On every beat/swap, `SwapEffect.paint` called `_vsm.advance(deltaTimeMs)`. Because `gain = 0.15`, for ~150 ms it computed `ColorSafety.brightenPreservingSaturation(base, boost)`.
   - For saturated colors whose `HSVColor.value` was already near 1.0, `brightenPreservingSaturation` exhausted its value headroom and executed `Color.lerp(boosted, const Color(0xFFFFFFFF), rest)`.
   - This mixed white into the saturated palette colors for ~150 ms, turning them into pale pastel tints on beat hits before fading back to full saturation, looking exactly like an unintended different shade.
2. **Missing Drop Dynamics & Dimming in `_updateAutoBrightness`:**
   - When `_brtEnv` is active (set to 1 in live config), `_updateAutoBrightness` returned early after calling `brtEnvTarget` and `brtEnvStep`.
   - The drop boost logic (`_dropBoostStartMs`) was in the legacy fallback branch and was NEVER executed under `_brtEnv`.
   - `brtEnvTarget` compressed its output range between `0.65 * ceiling` and `1.0 * ceiling`, meaning brightness never dropped below ~65% even during quiet breakdowns.

## 3. Changes Applied
1. **Live Remote Config (`dsp_config` row 10 & `tools/eval/config/1.7.0.json`):**
   - Updated `se_pulse_gain: 0.0`.
   - Permanently disabled canvas-level brightness pulse whitening on `SwapEffect`. The 2-color palette swaps cleanly and purely between the two solid saturated colors without shade distortion or per-frame flickering.
2. **Dynamic Brightness & Drop Headroom in `visualizer_screen.dart` (`_updateAutoBrightness`):**
   - Connected `_dropBoostStartMs` directly into `_brtEnv`:
     - When `audio.isDropEdge` fires, arms a +18% ceiling headroom boost (`effCeiling = min(ceiling + boost, 0.95 * _maxBrightness)`) decaying over 3.5s.
     - Target brightness punches directly up to `effCeiling * 1.0` with 3x faster attack (`effectiveDt = dt * 3.0`), creating an explosive drop punch ("butne").
   - Added dynamic breakdown dimming:
     - Scales target brightness with `envFactor = 0.6 * intensity + 0.4 * beatPresence`.
     - During quiet breakdowns or drumless builds before a drop, allows brightness to dip darker toward `floor` (`0.35 + 0.65 * envFactor`), creating high musical contrast for the drop.
   - Preserved smooth, non-stepped envelope smoothing during steady playback.

## 4. Verification
- `flutter analyze --no-pub`: No issues found (0 errors, 0 warnings, 0 infos).
- `flutter test test/features/visualizer`: All 359 tests passed.
- `flutter test test/audio`: All 1305 audio tests passed.
- Built release APK `1.7.0+138` via `scripts/build_apk.sh` and deployed to connected device `SM-G780G`.
