# issue-139 — UI redesign to Design System v1.0, phase F1 (foundation)

## Owner ask (2026-12-18)
Miha's "CROWD Master UI/UX Design System v1.0" (PDF in the project files) is the UI brief.
Plan F1 foundation → F2 Home → F3 Your Show → F4 subpages, one branch, screenshots before each
next phase, merge only with his OK. Decisions: keep Geist but name the font once (Switzer later
with one line); no onboarding/consent screen (instant Home, just-in-time permissions,
diagnostics opt-in in Settings, default OFF); Home video comes later into a slot (F2).
Effect behaviour is out of scope.

## F1 change
- `CrowdTokens` rebuilt as the "Dark Matte" system: dark-only, five tonal themes (terracotta 34°,
  indigo 266°, sage 152°, amber 74°, carmine 14°) with S0/S1/S2, top-lit S1/S2 gradients,
  Text 1/2/3, stage/UI/pressed accent, NearbyActive gradient, on-accent by the APCA rule
  (L >= 0.665 → dark ink). Presets are `const` literals equal to `CrowdTokens.generate(hue)`
  (OKLCH formula, `lib/common/oklch.dart`); old role names (`bg`, `accentStart`, …) map onto
  the new levels so screens compile unchanged until F2–F4 rebuild them.
- Living Brand: `CrowdApp` picks the theme nearest the show palette's lit colour
  (`CrowdTokens.forColor`), cross-fading in 350 ms easeInOutCubic. Mono keeps terracotta.
- Dark mode switch, `darkModeProvider` and `settingsDarkMode` (9 locales) removed.
- `CrowdTokens.fontFamily` is the one place the UI typeface is named; spec type scale added
  as `spec*` roles (applied screen by screen in F2–F4).
- Squircle radii (`RoundedSuperellipseBorder`, 26/22/20/12); `CrowdTile` uses it, draws S1 as
  its gradient and S2 while pressed; `CrowdPressable` 0.965 / 90 ms down, spring (bounce 0.10,
  220 ms) up; tile haptic lightImpact.
- Grain: `assets/textures/grain_128.png` + `CrowdGrain` (2.5 %, soft-light, static) over Home's
  canvas and the Start tile.
- `smartBottomPadding` (§2.2) from the stable `viewPadding.bottom`, split by platform (the
  spec's inset-only rows overlap at 30–36 and would drop 11 px); `gestureBottomReserve` uses it.
- Android `MainActivity`: `window.isNavigationBarContrastEnforced = false` (API 29+).
- Card borders: `hairline` is transparent; the custom-colour slider handle lost its shadow.
- QR codes keep fixed paper/ink (`CrowdTokens.paper*`), dark on light, so they still scan.

## Not a remote flag
Static UI theme, not show behaviour; no runtime DSP/visual effect changes. Revert = revert the
branch commits.

## Tests
`test/common/crowd_tokens_test.dart` (21): generator reproduces all five presets within one
8-bit step; APCA polarity; contrast in every theme; no #000/#FFF/purple; Living Brand mapping
incl. hue wrap and grey fallback; smartBottomPadding table, monotone per platform, reads
viewPadding not viewInsets. Breaking test caught the spec table's 30–36 overlap (iOS vs Android).
`test/common/crowd_grain_test.dart`: grain is inert to taps and paints after decode.

## Verified / unverified
analyze clean, all non-DSP suites green (1700). Screenshots via `test/ui_shots`
(`SHOTS_PALETTE=<palette>`). UNVERIFIED: MainActivity change compiles only in an app build;
nothing seen on a phone yet.

## Review (qa-specialist + brand-ui-designer, round 1: CHANGES_REQUIRED → fixed)
- Snackbar action was Surface 2 on Surface 1 (invisible) → `text1`.
- Show-path overlays had silently re-themed (NAN dot teal → terracotta, 7+ phones amber badge
  lost) → pinned to `ShowInk.legacy` (the old fixed values) in `visualizer_overlay_theme.dart`.
- Nearby idle copy used the on-accent ink (invisible in amber) → `text1`.
- `CrowdPressable`: reduce motion now keeps the pressed callback (S1 → S2) and drops only the
  scale; disabled mid-press releases (`test/common/crowd_pressable_test.dart`).
- Calibration "ok" line uses `statusOk` instead of the accent.
Deferred by phase: Start tile rings/play disc and Nearby NearbyActive gradient (F2); selected
swatch/effect outlines and the 20 px Go live CTA (F3; small labels on the accent are ~4:1, the
spec's 20 px CTA makes them large text); boxed subpage groups and outlined buttons (F4).
UNVERIFIED: the 350 ms theme cross-fade when a guest receives the host palette at join (one
lerp under the visualizer route) — check for jank on the phone.
