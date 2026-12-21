# Issue 142: Color Architecture, Screen Calibration, WCAG 2.2 Safety & Home/Settings Polish

**Owner, 2026-12-20:** Implement the full color architecture and screen calibration upgrade + Home/Settings polish:

1. **Shared pure-Dart color math (`lib/common/crowd_color_math.dart`)**:
   - IEC 61966-2-1 sRGB ↔ linear RGB, WCAG 2.x relative luminance, WCAG 2.2 linear saturated red, CIE 1976 UCS `(u', v')` & `Δu'v'`, OKLab / OKLCH (with gamut-preserving chroma clamp), APCA-W3 `0.0.98G`, and Machado (2009) 100% CVD simulation matrices.
2. **P0 — WCAG 2.2 `FlashLimiter` & `VisualSafetySeam`**:
   - Linear-RGB saturated red (`R_lin / (R_lin + G_lin + B_lin) >= 0.80`) + CIE 1976 UCS `Δu'v' > 0.20` with anti-staircase reference state (`_refU`, `_refV`, `_refSatRed`).
   - Red-flash transitions consume the shared `<= 3/s` budget even when `ΔY < 0.10`.
   - Remove runtime `clampSafeRed` color mutation so calibrated reds (e.g. Crimson Voltage `#DC142C`) stay true while strictly rate-limited.
3. **P0 — Hardware brightness lock (`brt_os_floor`) & iOS calibration**:
   - Raise `brt_os_floor` clamp from `0.8` to `1.0` (remains dark-launched at `0.0`). When `brt_os_floor >= 0.85`, deduplicate OS brightness writes (`_lastWrittenPanel`) so hardware brightness is written once on entry/cap change and dynamic dimming runs in `ContentDim`.
   - Add `UIWhitePointAdaptivityStyle = UIWhitePointAdaptivityStylePhoto` to `ios/Runner/Info.plist`.
   - Replace deprecated `UIScreen.main` in `ios/Runner/DeviceStatePlugin.swift` with `UIWindowScene.screen` + fallback.
4. **P1 — 7 Locked Concert Palettes + Matte UI Twins + APCA Living Brand + Go Live**:
   - Map the 7 calibrated concert palettes (Ember & Champagne default, Sunset Arena, Neon Club, Festival Pulse, Acid Rave, Crimson Voltage, Aurora Bloom) onto the 7 active `ColorPalette` slots without changing enum order/indices (group-wire compatible).
   - Separate stage colors (`paletteColors` / `resolveColors`) from matte UI preview twins (`paletteUiColors` / `resolveUiColors`).
   - Upgrade `HomePalette` with APCA-W3 (`|Lc| >= 60`) dynamic light/dark ink selection on the Start CTA, avoiding the OKLCH dead zone `L ∈ [0.610, 0.745]`.
   - Add 400 ms `goLiveRoute` transition (140 ms UI out → 100 ms dark breath → 160 ms stage rise; instant under Reduce Motion).
5. **P1 — OKLCH Custom Picker + 5-Stage Guardrail Engine**:
   - `lib/common/custom_palette_guardrails.dart`: visibility/purity (`L >= 0.48`, `C >= 0.10` or white zone `L >= 0.84`), rhythmic contrast (`OKLab ΔE >= 0.22`; if `ΔH < 55°` then `ΔL >= 0.24`), Machado CVD soft warning (`min(P,D,T) < 0.15`), targeted off-primary clamp (`max > 245 && min < 12` → 5–8% inward), WCAG 2.2 red-flash detection, and auto-contrast Color B suggestion.
   - Upgraded `CustomColorPickerSheet` with live ~115 BPM effect preview, 24 curated OKLCH hues + white zone + lightness slider, auto-contrast suggestion, and CVD hint (9 locales).
6. **Home & Settings UI polish (`feat/home-polish`)**:
   - Home: photo-only events, sound wave / quiet crowd of phones on Start, tighter card corners, ground covers the hero.
   - Settings (`settings_page.dart`): plain rows on the palette's ground in two sections ("Light show" and "General"), one printed "Help improve" card with plain accurate sharing text, refined type scale (page title 22, card title 17, rows 15, card text 13.5, values 13, section names/privacy note 12), "Delete my data" as a row.

## Dark launch & rollback
- `brt_os_floor` remains `0.0` (OFF) in Dart defaults; enable via `tools/cfg_write.sh set brt_os_floor=0.85` (or `1.0`) for A/B testing PWM banding vs LCD battery.
- `FlashLimiter` WCAG 2.2 red-flash safety is locally un-bypassable (viewer safety, never dark-launched OFF).
- Revert: revert the commit(s) for issue-142.
