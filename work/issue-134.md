# Issue 134 — Home v2.0 Dark Matte-Glass Redesign & Dark-Only App

## Goal
Implement the Crowd Home Screen v2.0 Dark Matte-Glass design and remove light mode app-wide across Flutter, Android, and iOS so the app has a single, intentional, high-craft dark identity with zero light-flash on cold boot and rock-solid layout geometry across all 6 device classes (Android 360dp 3-button, Android gesture, iPhone SE 3 <740pt, iPhone 16 Pro, iPhone 16 Pro Max, unfolded Foldable).

## Scope
1. **Dark-only across Flutter, Android, and iOS:**
   - Remove `CrowdTokens.light`, `darkModeProvider`, and Settings Dark Mode toggle.
   - Lock `CrowdApp` to `ThemeMode.dark` with `CrowdTokens.dark` (Warm Espresso / Charcoal `#161513` + matte Terracotta `#C4472F`).
   - Switch Android `values/styles.xml`, `values-v31/styles.xml`, `values/colors.xml` and iOS `Info.plist` (`UIUserInterfaceStyle=Dark`, `UIStatusBarStyleLightContent`) + `LaunchScreen.storyboard` to `#161513`.
   - Preserve high-contrast light paper (`CrowdTokens.qrPaper` / `CrowdTokens.darkInk`) only for scannable invite QR codes and bright color swatch ink.
2. **Dark Matte-Glass Material (`lib/common/matte_glass.dart`):**
   - Directional OKLCH-calibrated matte gradients (`L+0.017 → L-0.007`).
   - Subtle 2–3% top-edge specular gradient (no 4-sided 1px white borders, no neon glows, no `#000000` / `#FFFFFF`).
   - Pre-generated static 2.5% monochrome grain tile (`ui.Image` cached once in memory, zero per-frame allocation).
   - Native `RoundedSuperellipseBorder` (26px primary CTA, 22px tiles) + `ClipRSuperellipse`.
   - 90ms tactile press scale (`0.965`) with haptics in `CrowdPressable`.
3. **Home Screen v2.0 Layout & Components:**
   - Unified dark matte canvas (no separate sliding sheet).
   - `Crowd.` wordmark: `48–50 px Bold` (`44 px` when `H < 700 pt`, `-0.035em`), smoothly scaling to `36 px` in expanded state, no close arrow, 18% top protective scrim (`Surface 0` 45% → 0%).
   - Slogan `One beat. Every light.`: `17–18 px` (`500 Medium` `Text 1` + `400 Regular` `Text 2`, `-0.015em`), `16 px` directly above `Start the show`.
   - `Start the show` CTA: `(1.38 * U).clamp(136.0, 164.0)` height, asymmetric editorial layout (22px Play triangle with `+1.5px` optical offset inside 42px 12% circle top-right; 22px SemiBold sentence-case title bottom-left), no concentric ripples, no subtitle. Automatic compact 56px bar on `< 740 pt` screens when expanded.
   - `Nearby` (2×1): 2-zone layout with no dot and no arrows (top-left 12px sentence-case context, top-right 13px `tnum` counter, bottom-left 18px SemiBold active show title / 16px Medium empty state), 350ms tonal transition `Surface 1 → NearbyActive`, 3s scanning → listening phase in `HomeNearbyController`.
   - `QR` (1×1): label-free, `Surface 2` matte gradient, custom viewfinder + QR geometry `CustomPainter` sized `(0.40 * U).clamp(42.0, 50.0)` with optically tuned `2.5–2.7 px` stroke.
   - Expanded 3×3 grid (`G = 12`, `maxWidth = 430`, Option B thumb-zone priority): left column `Audio` (top) + `Settings` (bottom) beside 2×2 `Pulse` carousel; bottom row `Follow us` | `Website` | `Feedback` (speech bubble icon). All 1×1 icons uniform 22px on 24×24 grid with 1.75px stroke in `Text 2`.
   - `Pulse` 2×2 carousel: `ClipRSuperellipse(22)`, 10% `Surface 0` veil, 32% top scrim (30px), 5-stop 78% bottom scrim (48px), 2.5px segmented top bars (no dots, no arrow).
4. **Localization & Verification:**
   - Update all 9 ARB files (`en`, `sl`, `de`, `es`, `fr`, `hr`, `id`, `it`, `pt`) and run `flutter gen-l10n`.
   - Update tests and add 6-device-class layout + dark-only verification tests.
