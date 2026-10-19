# Issue 30: Settings, About & Audio Subpages Visual Polish

## Problem
1. **Wooden, hard-bordered box styling on subpages (`home_pages.dart`)**:
   `SubpageGroup` and `_AudioFacts` used tight `r8` corners, semi-transparent `Color.lerp(t.bg, t.surface, 0.5)` fills, and explicit `1px` `t.optionCard` borders, making `SettingsPage`, `AboutPage`, and `AudioPage` feel like rigid tables compared to `HomeScreen` and `SetupScreen`.
2. **`SettingsPage` group fragmentation**:
   `About` lived in a separate single-row group beneath `Permissions`, adding extra vertical spacing above `BetaTile`.
3. **`AudioPage` visual presentation**:
   `_AudioFacts` lacked icon badges and status pills, and `SubpageExpandable` (`Advanced`) sat as bare text without a card surface.

## Changes
1. **Soft `r12` card surfaces (`lib/features/home/widgets/home_pages.dart`)**:
   - Updated `SubpageGroup` to use `t.cardFill` and `CrowdTokens.r12` without hard outer borders, matching `ShowCard` on `SetupScreen`.
   - Updated `_SettingRow` toggle knob to `t.cardFill`, reduced row text size to `14px` (`height: 19/14`), and added `CrowdTokens.s16` horizontal clearance before `CrowdToggle` so long labels (e.g. `Brightness follows the music` / `Svetlost sledi glasbi`) never touch the switch.
2. **`SettingsPage`, `BetaTile` & `AboutPage` structure (`lib/features/home/widgets/home_pages.dart`, `lib/features/home/widgets/home_tiles.dart`)**:
   - Kept the top Show group (`Brightness follows the music`, `Allow flashlight`) and General group (`Language`, `Dark mode`, `About`), removing the redundant `Permissions` row and single-row `About` box.
   - Redesigned `BetaTile` (`Help make Crowd better` / `Pomagaj izboljšati Crowd`) to be visually engaging rather than a monotonous text slab: added a `36×36` rounded `r8` header icon badge (`Icons.auto_awesome_rounded`), a subtle concentric corner wave (`_BetaGlowPainter`) and state-aware border (`AnimatedContainer`), grouped the telemetry disclosure rows inside a soft inset card with `24×24` icon badges, and separated the privacy guarantee (`Never your sound, name or location`) into a distinct highlighted trust pill with a border and `w600` typography.
   - Preserved `AboutPage` (`HomePage.about`) with the `CrowdMarkPainter` icon, `Crowd.` wordmark, version, tagline, and legal/contact links (`Privacy policy`, `Terms of use`, `Open-source licences`, `Contact`).
3. **`AudioPage` card polish & full `Advanced` breakdown (`lib/features/home/widgets/home_pages.dart`)**:
   - Styled `_AudioFacts` (`Key('audio-summary')`) with `t.cardFill`, `CrowdTokens.r12`, soft lilac icon badges (`t.tileAudio.withValues(alpha: 0.45)`), status pills, and helpful hints across all 3 rows (`Beat tracking`, `Speaker delay`, `Tuned to this phone`).
   - Wrapped `SubpageExpandable(label: l10n.audioAdvanced, ...)` in a soft `t.cardFill` card (`CrowdTokens.r12`), keeping all measurement details (`_detailBody`) and tuned DSP parameters (`_tweakBody` — `SETTINGS TUNED`) accessible to the user, and both bottom buttons (`Reset audio data` + `Measure` in `t.tileAudio`).
4. **Tests (`test/features/home/home_pages_test.dart`, `test/features/home/home_tiles_test.dart`)**:
   - Verified `SettingsPage` and `BetaTile` across `1.0x`–`2.0x` text scales and `360×640`–`430×932` screen sizes without overflow.
