# Issue 91 — Minimalist Warm Signal App Launcher Icon (Android & iOS)

Branch: `feat/minimalist-app-icon`
Base: `main` (`f017cf0`)
Date: 2026-12-06

## Problem
Android (`@mipmap/launcher_icon`, `@mipmap/ic_launcher`, `@drawable/ic_launcher_foreground`, `#0A8A96` background) and iOS (`AppIcon.appiconset`) still shipped the legacy pre-redesign cyan/teal gradient icon, clashing with Crowd's matte Warm Signal visual identity (`#EFE9D3` Warm Sand canvas + Sage `#4C875A` / Terracotta `#C4472F` / Warm Amber `#C06F1E` mark already used on Splash, Startup, and Invite QR).

## Solution
- Replaced Android & iOS launcher icons with a flat, minimalist composition built directly from `assets/icons/crowd_mark_1024.png` centered on solid matte Warm Sand (`#EFE9D3`, `CrowdTokens.light.bg` / `splash_background`) — zero gradients, zero gloss, zero text, seamless transition into the native splash screen.
- **Android Adaptive Icon (`mipmap-anydpi-v26/launcher_icon.xml`):**
  - `ic_launcher_background` updated to `#EFE9D3` in `android/app/src/main/res/values/colors.xml`.
  - `drawable-{mdpi..xxxhdpi}/ic_launcher_foreground.png` (`108..432` px RGBA) rendered with the trimmed mark centered at 43% of the 108dp canvas (~64.5% of the visible 72dp adaptive mask, matching iOS optical scale with generous margin inside circular masks).
  - Added Android 13+ themed icon support via `<monochrome android:drawable="@drawable/ic_launcher_monochrome"/>` (`drawable-{mdpi..xxxhdpi}/ic_launcher_monochrome.png`).
  - Updated legacy `mipmap-{mdpi..xxxhdpi}/{launcher_icon,ic_launcher}.png` (`48..192` px RGB).
- **iOS (`ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png`):**
  - Regenerated all 25 icon entries (21 PNG files, `20x20` through `1024x1024`) as opaque `RGB` PNGs (no alpha channel, App Store Connect compliant) on `#EFE9D3` with the trimmed mark centered at 62% width.

## Verification
- Verified dimensions and colour modes across all 15 Android PNGs and 20 unique iOS PNG files (`RGB` opaque on iOS, `RGBA` on Android adaptive foreground/monochrome).
- Visually inspected rendered masks (iOS squircle, Android circle, Android squircle, Android 13 monochrome) in preview sheet.
- `python .claude/hooks/verify.py`: `PASS`.
