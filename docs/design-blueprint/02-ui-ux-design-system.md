# 02 — UI/UX Design System & App Screen Blueprint

## 1. Screen-by-Screen & Component Audit Synthesis

Across `lib/features/` and `lib/app/`, the audit found **13 active full-screen routes**, **10 active modal bottom sheets**, **11 visualizer overlays/badges**, and **8 dead/unreachable UI artifacts**:

| Surface | Current State (Fact) | Key UX / Design Defect | Blueprint Action |
|---|---|---|---|
| **`StartupScreen`** (`startup_screen.dart:218`) | Dead/unreachable | Never mounted (`CrowdApp.home` boots `HomeScreen`). | **Delete widget**, keep clean coordinator logic. |
| **Force-Update Sheet** (`startup_screen.dart:90`) | Active broken gate | CTA simply calls `Navigator.pop()`—no store link, skips Home onboarding/discovery. | Wire `url_launcher` to Play/App Store URL + hard block when mandatory. |
| **`OnboardingSheet`** (`onboarding_sheet.dart`) | Active 3–4 slide full route | Combined with `_DemoPromptSheet` + Nearby perm + Intro + Battery sheet = **4–5 gates before 1st show**. Slide fade ignores `disableAnimations`. | Collapse into **1 clean 2-step flow** (Welcome/Safety + Mic). Defer Nearby/BLE until Hosting/Joining; remove Battery sheet. |
| **`HomeScreen`** (`home_screen.dart`, `home_tiles.dart`) | Active root hub | `HomeEffectCarousel` silently sets `EffectStyle.flow` on photo tap; `CrowdTile` has no visual press state; `wordmarkBand` clips at `1.6×` text scale; hero clips tiles at `420 px` split-screen; `_MisbuildBanner` lacks recovery. | Fix `HomeEffectCarousel` (labeled Effect Showcase or open Setup); add `0.97` press scale; scale `wordmarkBand`; add compact landscape metrics; fix splash dark mode (`#161513`). |
| **`SetupScreen`** (`setup_screen.dart`, `setup_cards.dart`) | Active host setup | **Forces `VisualizerRole.host` & Nearby permissions on every start** (Solo unreachable); `PaletteCard` (`r8`) clashes with `EffectCard` (`r12`); `_InviteButton` (`r8`) clashes with `SubpageButton` (`r12`); inverted dark QR risks scan failure; gold celebration text 1.9:1; `_effectLabelHeight` overflows at `1.6×`; `customColor3=#FFFFFF` leak. | Restore **Solo vs. Share with Crowd** mode; fix radii (`r12` unified); always render QR dark-on-light; fix dark gold ink; scale label box; remove `customColor3` leak; animate/split `Basic` card preview. |
| **`GroupModeScreen`** (`group_mode_screen.dart`) | **Dead / unreachable** | Only screen with manual 6-char code input & `bleHotspotJoinPending` listener—so guests **cannot enter a host's 6-char code**. | Retire dead screen chrome, **expose clean "Enter Code" sheet/field on Home/Nearby** + add OS Deep/Universal Links (`crowdapp.live/join/{CODE}`). |
| **`NearbyPage`** (`nearby_page.dart`) | Active multi-room list | Static room snapshot—vanished shows stay clickable until error. | Convert to live stream from `GroupController` + empty state if rooms expire. |
| **`EventInfoScreen` & `InvalidQrScreen`** | Active join screens | Built on separate **`JoinScaffold`** shell (dark top slab + different button typography) + repeats room name/count twice (`slab` + `ShowCard`). | **Retire `JoinScaffold`**, unify onto `CrowdSubpage` with a prominent room hero card and `CrowdButton`. |
| **`QRScannerScreen`** (`qr_scanner_screen.dart`) | Active camera scanner | Uses `arrow_back_ios_new_rounded` (wrong icon), hardcodes `CrowdTokens.light.error` & black, uncapped on tablets, no reticle guide, no explanation on temp camera denial. | Match `arrow_back_rounded`, add crisp reticle frame, cap width on tablets, show clear inline permission recovery. |
| **`Settings` / `About` / `Licences` / `Audio` / `Feedback`** | Active `CrowdSubpage` pages | `AudioPage` exposes broken Android-only calibration on iOS + `_statusLine` overlaps scroll content; `SettingsPage` lacks ripple on `_SettingRow` & real GDPR delete; 6 locales miss 15 keys. | Hide calibration on iOS; put `_statusLine` inside pinned bottom column; add `delete_device_data` RPC; complete 6 ARBs. |
| **`VisualizerScreen` & Overlays** | Active show screen | 3 clashing visual languages (`CrowdTokens` vs `AppColors` vs raw `#060606`); `_sessionStartHeldForIntro` fires audio/LIVE twice on 1st run; alternate exits trap `immersiveSticky`; `dispose()` locks `setLowRefreshRate()`; `inactive` tears down shows; `_GuestPhaseOverlay` lacks Exit during wait/pause & overflows in split-screen; 2 different mic-denied views; dead `_BeatFlashPainter`. | Fix all lifecycle bugs (`DisplayMode.auto`, `edgeToEdge` in `dispose`, `inactive` debounce); unify all overlays onto one `VisualizerOverlayTheme` (translucent `#161513` + `r12` + `Geist`); always show Exit button on guest hold screen; merge mic-denied UI. |

---

## 2. Unified UI/UX Design System Rules

### 2.1 One Shell, One Theme, Zero Split Systems
1. **Retire `AppColors` + `JoinScaffold`:** Drive `CrowdApp`'s `MaterialApp.theme` and `darkTheme` directly from `CrowdTokens` ("Warm Signal") so Material widgets, switches, dialogs, and custom pages inherit consistent light/dark ink and surfaces.
2. **One `CrowdSubpage` Shell:** Every secondary screen (`Setup`, `Nearby`, `EventInfo`, `InvalidQr`, `Audio`, `Settings`, `About`, `Feedback`) uses `CrowdSubpage` with identical back icon (`Icons.arrow_back_rounded`), `pageTitle` (`28/32 Geist 600`), `gutter = 16`, and `maxPageWidth = 520` (expanded to 2-column on tablets `>= 600 px`).
3. **Unified `CrowdButton` (replaces 4 button classes):** Single component with 4 semantic variants (`primary` Terracotta, `connect` Teal, `quiet` Surface, `destructive` Outlined), height `52 dp`, radius **`r12` (`12 px`)**, `Geist 600 15–16 px`, centered loading spinner slot (width-locked so buttons never jump).
4. **Strict Radius & Spacing Rhythm (`8 pt` base):**
   - `r8` (`8 px`): small badges, status chips, palette swatches, input fields, inline alerts.
   - `r12` (`12 px`): all cards, primary/secondary tiles, effect cards, and **every bottom-bar button** (fixes `_InviteButton` `r8` vs `SubpageButton` `r12` clash).
   - `r16` (`16 px`): draggable sheets and modal bottom sheets.
5. **Cohesive Microinteractions & Reduced Motion:**
   - Tactile press scale `0.97` (`120 ms` `CrowdTokens.fast`) + `HapticFeedback.lightImpact()` on every interactive tile/card/row.
   - Wire `CrowdTokens.medium` (`300 ms`) / `pageOut` (`250 ms`) into `appRoute` (`app_router.dart`).
   - Honor `MediaQuery.disableAnimationsOf(context)` everywhere—including `OnboardingSheet` slide transitions and `HeroBackground` rotation.

---

## 3. Streamlined "Open → Connect → Enjoy" User Journeys

```mermaid
flowchart LR
    H["Home Screen\n(Start · Nearby · Scan QR · Enter Code)"] -->|"Start Show"| S["Setup Show\n(Effect · Palette · Solo or Share Toggle)"]
    S -->|"Start (Solo — 0 radio perms)"| V["Visualizer\n(Local Audio Show + Optional 'Make Live' Upgrade)"]
    S -->|"Share with Crowd ON"| V_HOST["Visualizer Host\n(Nearby + QR + 6-Char Code)"]
    H -->|"Tap Nearby Room"| E["Join Preview\n(Unified CrowdSubpage)"]
    H -->|"Scan QR / Enter Code / Link"| E
    E -->|"1-Tap Auto Connect"| V_CLIENT["Visualizer Client\n(Synced + Exit Always Accessible)"]
```

- **First-Launch Flow (Max 2 Steps, Zero Permission Bombardment):**
  1. Single `OnboardingSheet`: Slide 1 (*"Every phone in the room, one light show"*), Slide 2 (*Photosensitivity acknowledgement + Microphone permission + optional non-blocking Diagnostics opt-in toggle*).
  2. Nearby / Bluetooth permissions are requested **only when the user turns on "Share with Crowd" or taps Nearby**, never unprompted on Home!
- **Explicit Solo vs. Crowd Host:** Users can start a Solo show in 1 tap with zero network/location prompts, or flip `"Share with Crowd"` on Setup (or tap `"Invite"` inside Visualizer) to open the room.
- **Unbroken Invite Loop:** Host shares `https://crowdapp.live/join/{CODE}` + 6-char `JetBrains Mono` code + dark-on-light QR. Guests can join via Nearby tap, QR camera, **Enter Code** sheet, or OS App Link tap.

---

## 4. Responsive Adaptation Rules (320 px → Foldables → Tablets)

- **Retire `lib/common/responsive.dart` (`dp`/`sp`):** Used in only 1 file (`microphone_permission_view.dart`) and creates competing sizing logic. Standardize on `CrowdTokens` spacing + breakpoint buckets:
  - **Compact (`< 360 px` width):** 1:1 equal action button splits (fixing `_BatteryOptimizationSheet` `"Skip for now"` clipping), scrollable containers on all overlays (`_GuestPhaseOverlay`), scaled `wordmarkBand` and `_effectLabelHeight` accounting for `textScaler`.
  - **Standard Phone (`360–599 px`):** Reference layout, cap tall `21:9` hero height (`max 42%` of screen height) so empty vertical voids do not push cards weirdly, and scale short split-screen (`height < 520 px`) into scrollable compact mode so `Start`/`Nearby`/`QR` never clip off-screen.
  - **Expanded / Foldable / Tablet (`>= 600 px`):** Instead of floating a narrow `440 px` column in empty space, allow **2-column responsive layout** on `SetupScreen` (Palettes + Effects left, Live Preview + Controls right) and `Settings`/`Audio`, while keeping `QRScannerScreen` and `_GuestPhaseOverlay` properly width-bounded (`maxPageWidth = 560`).
- **Accessibility Floor:** Keep global `textScaler` ceiling at **`2.0×`** (WCAG 1.4.4, replacing `1.6×` once containers scroll safely), add `Semantics(button: true, label: ...)` on all icon buttons and visualizer controls, and maintain ≥4.5:1 contrast on all body/hint copy.
