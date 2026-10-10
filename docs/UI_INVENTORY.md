# UI Inventory — Crowd 1.6.7+81

> **Stale (2026-10-06).** Written before the 2026-10 redesign. `SettingsScreen`,
> `GroupSettingsScreen` and the Options sheet are gone (now `SetupScreen` and Home's pages),
> Home finds rooms itself (`NearbyTile` / `NearbyPage`; `GroupModeScreen` is no longer
> pushed). Read the code, not this file, for anything current.

Factual, read-only inventory of the shipped UI as of commit `dd9c50c`
(branch `feat/lighting-phase3-prep`). No code was changed to produce it.

Scope: everything a user can reach in the Flutter layer. The Kotlin/Swift
plugins contain no UI (audio capture, Wi-Fi Aware, BLE, torch only) — the only
native-facing UI surfaces are the system permission dialogs and the foreground
service notification.

Copy is quoted from `lib/l10n/app_en.arb` (English; 9 locales exist:
de, en, es, fr, hr, id, it, pt, sl).

---

## 1. Screens & navigation

### 1.1 Routes

There is no named-route table. Navigation is imperative `Navigator.push` with
two custom transitions from `lib/common/app_router.dart`:

| Helper | Transition |
|---|---|
| `appRoute()` | 280 ms fade + 3 % upward slide |
| `appRouteNoAnim()` | instant, no transition |

`MaterialApp.home` is `StartupScreen`. `PosthogObserver` is attached as a
navigator observer, so every route change is an analytics screen event.

| # | Screen (file) | Widget | Purpose | Entered from | Left by |
|---|---|---|---|---|---|
| 1 | `features/startup/startup_screen.dart` | `StartupScreen` | Invisible boot step: onboarding, mic prompt, device profiling, force-update gate. Native splash stays on top the whole time. | app launch | auto `pushReplacement` → Home |
| 2 | `features/startup/onboarding_sheet.dart` | `OnboardingSheet` | 3-slide first-launch intro + photosensitivity acknowledgement. Full-screen route (opaque, `barrierDismissible` n/a). | StartupScreen, first launch only (`onboarding_done`) | "Grant mic access" on slide 3 → pop |
| 3 | `features/home/home_screen.dart` | `HomeScreen` | App root. Two CTAs + options link. | StartupScreen (replace) | Start → Setup; Join Group → Group Mode; system back = exit app |
| 4 | `features/settings/settings_screen.dart` | `SettingsScreen` | "Setup" — effect, palette, host toggle. The only pre-show config for solo/host. | Home "Start the Show" | back arrow → Home; "Start Light Show" → Visualizer |
| 5 | `features/settings/group_settings_screen.dart` | `GroupSettingsScreen` | "Group Setup" — event name/icon, capacity, privacy, PIN, invite QR. | Setup → "Configure name and guest settings" (no animation) | back arrow; "Done" → re-start hosting, pop |
| 6 | `features/group_mode/group_mode_screen.dart` | `GroupModeScreen` | "Join Group" — live-room discovery list, optional search/QR row. Home design tokens. | Home "Join Group" | back arrow; room tap → Event Info |
| 7 | `features/group_mode/qr_scanner_screen.dart` | `QRScannerScreen` | Camera QR scan, validates `…/join/{CODE}` and waits for the room to appear in discovery. | Group Mode → "…" row → QR button | back; success pops with code; non-Crowd QR → `pushReplacement` Invalid QR |
| 8 | `features/group_mode/invalid_qr_screen.dart` | `InvalidQrScreen` | "Invalid QR code" dead end. | QR scanner (replace) | "Go back" / back arrow → Group Mode |
| 9 | `features/group_mode/event_info_screen.dart` | `EventInfoScreen` | Guest pre-join detail + Connect + PIN. | Group Mode (card, typed code, or scanned code) | back / "Cancel"; on JOIN_ACK → Visualizer (client) |
| 10 | `features/visualizer/visualizer_screen.dart` | `VisualizerScreen` | The live show. Full-screen black, immersive, wakelock on. | Setup (solo/host), Event Info (client) | triple-tap, system back, 3-min silence auto-close, 4 h cap |
| 11 | `features/org_event/my_events_screen.dart` | `MyEventsScreen` | Organizer event list. **Unreachable** — see 1.3. | — | — |
| 12 | `features/group_mode/org_dash_screen.dart` | `OrgDashScreen` | 7-tab organizer dashboard (6 686 lines). **Unreachable** — see 1.3. | — | — |

### 1.2 Modals / sheets (not routes with their own screens)

| Sheet | Shown from | Trigger |
|---|---|---|
| `_DemoPromptSheet` ("Join the Beta Programme") | HomeScreen | first frame, once (`demo_prompt_done`) |
| `SettingsSheet` ("Options") | HomeScreen footer | tap. Has 5 internal pages: main / privacy / feedback / audio-learning reset / speaker-timing calibration |
| `_CustomColorPickerSheet` | SettingsScreen | tap the Custom palette card |
| Invite-QR sheet | SettingsScreen (group on) and GroupSettingsScreen | tap the code row / "Show QR code" |
| `_ConnectionSheet` | EventInfoScreen | tap the Connection row |
| Connection-info sheet | GroupSettingsScreen | tap the "?" circle on the capacity card |
| `BatteryOptimizationPrompt` | VisualizerScreen | Android only, once per install |
| `_UsernameEntrySheet` | HomeScreen | org path only → unreachable |
| Force-update `AlertDialog` | StartupScreen | cached remote config says `force_update` or version < `min_app_version` |

### 1.3 Two dead branches

- **Organizer path.** `HomeScreen._orgEntryEnabled = false` (hard-coded
  constant). The 10-tap-on-logo gesture returns immediately, so
  `_UsernameEntrySheet`, `MyEventsScreen`, `EditEventSheet`, `OrgDashScreen`,
  `OrgDashPreset`, `OrgEnvTest`, `OrgInteraction` and ~180 `orgDash*` strings
  are compiled in but unreachable. `OrgDashScreen` alone is 6 686 lines — the
  single largest UI file in the repo.
- **Audience interactions.** `_AudienceOverlay` in the visualizer (raffle /
  poll / message cards for guests) only renders on interaction packets, and
  `sendInteraction` exists solely in `org_dash_screen.dart`. Dead as long as
  the organizer path is off.

Smaller dead entry points: `SettingsScreen(returnToVisualizer: true)` and
`GroupSettingsScreen(returnToVisualizer: true)` are never constructed — there
is no way back into Setup from a running show. `FeedbackSheet` (the standalone
modal wrapper) is referenced only by its test; the app embeds `FeedbackForm`
inside `SettingsSheet` instead.

### 1.4 Flow — host / solo

```
launch
 └ native splash
    └ StartupScreen (invisible)
       ├ first launch → OnboardingSheet (3 slides, photo-ack required)
       ├ PermissionsService.ensureMic()  ← system mic dialog
       ├ device profile (first launch) + runtime check
       └ force-update gate (cached config)
          └ HomeScreen
             ├ first launch → beta opt-in sheet
             ├ "Options" → SettingsSheet (privacy / feedback / learning / calibration)
             └ "Start the Show" → SettingsScreen  ("Setup")
                ├ effect (4 cards)  ├ palette (7 cards)  └ Host a group [toggle]
                │                                           ├ ON → hosting starts immediately
                │                                           │      (permissions, fresh 6-char code)
                │                                           ├ code row → invite QR sheet
                │                                           └ "Configure…" → GroupSettingsScreen
                │                                                 (name, icon colour, capacity,
                │                                                  private, PIN, QR) → "Done"
                └ "Start Light Show" → VisualizerScreen(host|solo)
                      ├ intro overlay (first run) → gesture hint pill (5 s)
                      ├ swipe = cycle Basic/Pulse/Flow · double-tap = status badge
                      ├ long-press = debug overlay
                      └ triple-tap / back / 3-min silence / 4 h → pop back to Setup
                           (host: session stays alive, guests get phase 3 "Paused")
```

### 1.5 Flow — guest

```
HomeScreen
 └ "Join Group" → GroupModeScreen
      ├ NAN/BLE (+ location on Android ≤12) permissions requested on entry
      ├ discovery starts, multicast lock held
      ├ list of live rooms  (pull to refresh)
      └ "…" reveals search field + QR button
           ├ QR → camera permission → QRScannerScreen → verify ≤3 s
           │     ├ found → pop with code
           │     ├ not found → "Try anyway"
           │     └ non-Crowd QR → InvalidQrScreen
           └ typed code → exact match only
      → EventInfoScreen (name, code pill, LIVE/PRIVATE pills, connection,
                          guests, access, description, flash warning, PIN)
           └ "Connect" → join handshake (30 s timeout)
                 ├ reject 0x01…0x05 → inline red banner, Connect doubles as retry
                 └ JOIN_ACK → VisualizerScreen(client)
                       ├ phase 0 waiting / 1 live / 2 ended / 3 paused overlays
                       ├ connection lost → "Reconnect" / "Exit"
                       └ triple-tap / back → pop back to EventInfoScreen
```

---

## 2. Elements per screen

Marks: **E** = essential (flow breaks without it), **U** = useful,
**R** = removable (unused, duplicate, debug, or rarely needed).

### 2.1 OnboardingSheet — first launch only

| # | Type | Copy | Behaviour | Visibility | Mark |
|---|---|---|---|---|---|
| 1 | PageView, 3 slides | — | horizontal swipe; locked on slide 3 until the checkbox is ticked | always | E |
| 2 | Slide 1 title + tagline | "Sound,\nseen." / "Music, turned to light." | static | slide 1 | U |
| 3 | Slide 2 title + tagline | "Feels\nthe beat." / "Live. On-device." | static | slide 2 | U |
| 4 | Slide 3 title + tagline | "Ready." / "We listen. Nothing leaves your phone." | static | slide 3 | U |
| 5 | Checkbox row | "Bright flashing lights. I'm okay with that." | gates the CTA | slide 3 | E — photosensitivity consent |
| 6 | Page dots (22×6 active, 6×6 idle) | — | animated | always | U |
| 7 | CTA button | "Continue" → "Grant mic access" on slide 3 | advances / pops (mic dialog fires right after in StartupScreen) | always | E |

There is no skip button; the sheet is a full route and cannot be dismissed
except through the CTA.

### 2.2 HomeScreen

| # | Type | Copy | Behaviour | Visibility | Mark |
|---|---|---|---|---|---|
| 1 | Wordmark, Oswald 90 sp, teal gradient `ShaderMask` | "Crowd" | 10-tap gesture attached but disabled (`_orgEntryEnabled = false`) | always | E (logo) / **R** (the tap gesture + `_tapCount` timer) |
| 2 | "BETA" superscript | "BETA" | — | only when analytics opt-in is on | U |
| 3 | Tagline `RichText` | "Turn your phone into a **light show**" | static | always | U |
| 4 | Primary card button | "Start the Show" / "Turn music into color" + 16∶7 gradient banner + play circle | haptic, `start_tapped`, → Setup | always | E |
| 5 | Secondary card button | "Join Group" / "Sync to a friend's show" + groups icon + chevron | haptic, `join_group_tapped`, → Group Mode | always | E |
| 6 | Red misbuild banner | "MISBUILD: no backend credentials…" | none | only when Supabase failed to init | U — dev safety net, invisible in a correct build |
| 7 | Trust row | ⊙ "WORKS OFFLINE"  ⊘ "NO LOGIN" | static | always | U |
| 8 | Text button | "Options" | opens SettingsSheet | always | E |

Note the label mismatch: the l10n key is `settingsAndPrivacy` but the string
is "Options".

### 2.3 SettingsSheet ("Options") — main page

| # | Type | Copy | Behaviour | Visibility | Mark |
|---|---|---|---|---|---|
| 1 | Header: back arrow + title | title follows the sub-page | back returns to main, then closes | always | E |
| 2 | Card: "BETA" chip + title + body + `Switch.adaptive` | "Help improve Crowd" / "Turn this on to help make Crowd better…" | ON immediately; OFF asks a full-screen confirm ("Stop sharing?") | always | E — the analytics consent control |
| 3 | 3 bullet rows | "You're testing an early version…", "Shares only anonymous crash and usage reports", "Never your audio, name, or anything personal" | static | always | U |
| 4 | Row | "Report a bug or send feedback" | → feedback page | always | U |
| 5 | Row | "Audio learning" | → reset page | always | U — explains + resets the per-device DSP learner |
| 6 | Row | "Speaker timing" | → calibration page | always | U |
| 7 | Row | "Privacy Policy" | → privacy page | always | E — legal |
| 8 | Footer text | "Crowd v1.6.7 · June 2026" | static | always | U — the date is a hardcoded l10n string (`settingsVersionDate`), not the build date |

Sub-pages: **feedback** (message field + optional contact + client-side spam
gate), **audio learning** (intro, status card with sessions / tweaks / beat-match
tiles, two-step reset), **speaker timing** (12-tone loopback measurement,
"Measure timing", save / save-anyway / clear, plus a **debug-only** "Run §17.1
sweep (dev, ~6 min)" button — **R** in release terms, `kDebugMode`-gated),
**privacy** (see §5).

### 2.4 SettingsScreen ("Setup")

Top-to-bottom:

| # | Type | Copy | Behaviour | Visibility | Mark |
|---|---|---|---|---|---|
| 1 | Header: back arrow, centred title | "Setup" | pop | always | E |
| 2 | Section label | "Effect style" | — | always | E |
| 3 | Row of 4 effect cards | "Basic", "Pulse", "Flow", "Flash" | select; each card draws its own static preview (gradient / concentric circles / 3 bands / flashlight with a hand-painted light cone) | always | E |
| 4 | Section label | "Color palette" | dimmed to 60 % when Flash is selected | always | E |
| 5 | 4×2 grid of 7 palette cards | **no labels** — colour stripes only | select; the Custom card shows an edit icon and opens the picker | greyed + non-interactive when Flash | E (grid) / U (per card) |
| 6 | Section label | "Group mode" | — | always | E |
| 7 | Card row: group icon + "Host a group" + `Switch.adaptive` | "Host a group"; event name replaces the subtitle once hosting | ON → permissions, fresh 6-char code, `startHosting()` immediately; OFF → stop | always | E |
| 8 | Code row (tappable) | "Join code" + 6 chars + "STARTING…"/"ONLINE" + lock icon + `n/max` | opens the invite QR sheet | only when the toggle is ON | E |
| 9 | Row | "Configure name and guest settings" + tune/chevron icons | → GroupSettingsScreen (no transition) | only when the toggle is ON | U |
| 10 | Fixed bottom `FilledButton` over a cream gradient scrim | "Start Light Show" | starts the show; spinner while `_isStarting` | always | E |

Not present although the code hints at it: an "Auto Brightness Toggle" comment
header with no widget under it (`autoBrightness` is a hard `true` getter), and
`qualityLevel` / `customColor3` have no UI at all. **R** — dead surface area.

**Custom colour picker sheet:** drag handle, "Custom colors" title, two colour
slot cards ("Color 1"/"Color 2"), 6×2 preset swatch grid, a hue bar
(horizontal = hue 0–300°, vertical drag = value), "Apply". Two guards reject a
pick with a haptic bump and no message: colours closer than RGB distance 110,
and WCAG-2.3.1 saturated red. The rejection is silent — there is no
explanatory text, although `settingsColorsMustDiffer` ("Pick two clearly
different colors") exists unused in the ARB.

### 2.5 GroupSettingsScreen ("Group Setup")

| # | Type | Copy | Behaviour | Visibility | Mark |
|---|---|---|---|---|---|
| 1 | Header: back arrow + title | "Group Setup" | pop | always | E |
| 2 | Section label | "Event name" | — | always | E |
| 3 | Event icon tile + name `TextField` | hint "Event name" | tap the icon cycles its colour; **16 taps unlocks a gold "Celebration" mode** (confetti, gold accents, guest cap 15→50 on Wi-Fi, 5→8 on NAN); double-tap exits it | always | icon **R** (easter egg), field E |
| 4 | Section label | "Capacity" | — | always | E |
| 5 | Capacity card, row 1 | "Up to N guests" + "Wi-Fi connected" / "No router — direct sync" / "No network detected"; "Connecting to best network…" while probing | tap the "?" circle → connection explainer sheet ("How it works" / "Keep it strong" / "Connect more") | always | U |
| 6 | Capacity card, row 2 | "Max guests" / "Limit how many can join" (or "N connected") | −/+ stepper | hidden when offline | U |
| 7 | Section label | "Security" | — | always | U |
| 8 | Switch row | "Private event" / "Join via QR or code only" ↔ "Visible to everyone nearby" | toggles listability | always | U |
| 9 | Switch row | "Lock with PIN" / "Guests need a 4-digit PIN" ↔ "Anyone with the code can join" | reveals the PIN field | always | U |
| 10 | 4-digit PIN `TextField` | error "Enter a 4-digit PIN" | validated on the bottom button | only when locked | E when locked |
| 11 | Section label + row | "Invite" / "Show QR code" / "Tap to open — scan to join instantly" | opens the invite sheet: "Invite friends", "Scan to join · tap to share", 280 px QR with the app icon inlaid, code line, screen brightness forced to 1.0 while open | always | U |
| 12 | Fixed bottom button | "Done" (from Setup) / "Start Light Show" (direct) / "Apply" (dead path) | validates PIN, rebuilds the session, restarts hosting | always | E |
| 13 | Confetti overlay | — | one-shot gold rain | Celebration only | R |

The page does not scroll unless the PIN field has focus (deliberate).

### 2.6 GroupModeScreen ("Join Group")

Built from `JoinScaffold` (`join_shell.dart`): a short dark slab over a pale sheet.

| # | Type | Copy | Behaviour | Visibility | Mark |
|---|---|---|---|---|---|
| 1 | Slab: back arrow, QR glyph, title, meta | "Join Group"; meta "Live events" or "No Wi-Fi — searching nearby devices directly" | back pops; QR → camera permission → scanner | always | E |
| 2 | Code field | hint "Enter group name or code" | filters the list; exact full code reveals a private room | always | U |
| 3 | Room tile (`CrowdTile`, join accent) | name + "{n} phones", lock glyph when a code is required | tap → Event Info | always | E |
| 3b | Demo room tile | "Demo Event · 12 phones" | design-walkthrough row, `kDemoRoom` (debug, or `--dart-define=crowd_demo_room=true`); Connect always fails | debug only | U |
| 4 | Empty line | "No groups found" / filtered: "No matching groups" | — | when the list is empty | E |
| 5 | Pull-to-refresh | — | `CupertinoSliverRefreshControl`, no indicator | always | U |
| 6 | Snackbars | BLE hotspot hand-off, network warnings from the repository | event-driven | conditional | U |

### 2.7 QRScannerScreen

Camera preview full-bleed; top bar with back arrow and "Scan QR Code"; bottom
status which is one of: hint "Point at a group QR code" (**E**), spinner +
"Checking…" (**E**), or a red card "This group isn't live — check the code or
try again" plus a "Try anyway" button (**U** — it bypasses the verification the
screen just performed).

### 2.8 InvalidQrScreen

Back arrow, 56 px error-tinted QR icon, "Invalid QR code", "This code doesn't
belong to a Crowd event.\nScan the QR code provided at the event.", full-width
"Go back". All **E** for the dead end, though the whole screen duplicates what
an inline error on the scanner could say — **R** as a separate route.

### 2.9 EventInfoScreen (guest pre-join)

| # | Type | Copy | Visibility | Mark |
|---|---|---|---|---|
| 1 | Back arrow only (no title) | — | always | E |
| 2 | 72 px hero icon (groups / lock) | — | always | U |
| 3 | Status pills | "LIVE" (only for a discovered room), "PRIVATE" | conditional | U |
| 4 | Event name, 24 sp w800 | host's name, or the code when unverified | always | E |
| 5 | Code pill | 6 chars, letter-spaced | always | U |
| 6 | Detail card row 1 | "Connection" + "Wi-Fi network" / "Nearby (Wi-Fi Aware)" / "Manual code" + status pill + chevron → `_ConnectionSheet` | always | U |
| 7 | Detail card row 2 | "Guests" + `members / capacity` | only when the beacon carries it | U |
| 8 | Detail card row 3 | "Access" + "PIN required" | only when locked | U |
| 9 | Description card | host's tagline | only when present | U |
| 10 | PIN field | "PIN required" / "Enter the 4-digit PIN" | locked rooms, or after a 0x01 reject | E |
| 11 | Flash warning strip | "This show may include flashing lights. Not suitable for photosensitive epilepsy." | default ON, corrected from JOIN_ACK | E — safety |
| 12 | Inline error banner | one of the 6 reject strings, the two "Host not responding…" timeouts, or "No network — connect to the same Wi-Fi…" | on failure | E |
| 13 | "Connect" `FilledButton` (spinner while joining) | doubles as Retry and clears the banner | always | E |
| 14 | "Cancel" text button | pop | always | U — the back arrow already does this |

`_ConnectionSheet` is a ~180-line explainer with three variants (manual code /
nearby / Wi-Fi), each 3 bullet rows plus a "Current" and "How to improve"
section. **U at best** — it is a lot of surface for a diagnostic the guest
usually does not act on.

### 2.10 VisualizerScreen (the show)

The base layer is a `CustomPaint` with one of four effects. Everything else is
a conditional overlay in the same `Stack`, listed in paint order:

| # | Overlay | Copy | Condition | Mark |
|---|---|---|---|---|
| 1 | Effect canvas | — | always | E |
| 2 | Beat-flash radial burst | — | every confirmed beat, except in Flash and Flow | U |
| 3 | Hidden camera brand (`BrandPainter`) | invisible "CROWD" via chroma flicker-fusion | `_brandActive` (capability-gated) | R — invisible to the user by design; pure marketing instrumentation |
| 4 | Sound-quality meter / legacy RMS meter | no text, 3 bars | only while the tap dots are up; two independent implementations selected by `_qIconEnabled` | U (one of them) / R (the other — two code paths for one indicator) |
| 5 | Triple-tap progress dots | 3 dots, bottom-centre | while tapping | U |
| 6 | Host count badge | `n` + NAN warning colour ≥7 | host, after a double-tap, 4 s | U |
| 7 | Client signal badge | bars from packet age | client, after a double-tap, 4 s | U |
| 8 | Guest phase overlay | "Paused" / "The host is adjusting settings" / "Show ended" / "Starting soon" / countdown + "Exit" | client, phase ≠ 1 | E |
| 9 | Connection-lost overlay | "Host not found" / "Host disconnected" + "The host may have left the session." / "They went offline or moved out of range." + "Reconnect" / "Exit" | client | E |
| 10 | Build-unidentified strip | "Build not identified — telemetry is OFF" | only when `GIT_SHA` is missing | R in production — dev instrumentation |
| 11 | `AudioStatusBanner` | "No audio detected" + one of 4 reasons + "Tap to hide for this session" | permission denied / blocked / backend busy / silence | E |
| 12 | Gesture hint pill | "Swipe to change" · "Tap 3× to exit" | 5 s on early sessions, once | U |
| 13 | `_AudienceOverlay` | raffle / poll / message cards | client + interaction packet → **never fires today** | R |
| 14 | `DebugOverlay` | A/B block label, BPM, confidence, frame time, group mode, packet loss, monospace 10 sp | long-press toggle | R for end users — see §7 |
| 15 | `VisualizerIntroOverlay` | "You're the host" / "You're in", "Swipe left or right to change the effect", "Tap the screen 3 times to exit", "Tap anywhere to start" | first run per role | E |
| 16 | `BatteryOptimizationPrompt` sheet | "Keep the show running" + body + "Allow background activity" / "Not now" | Android, once per install | U |

Gestures: single tap = count toward exit (+ haptic), double tap = reveal the
status badge (group roles only), **triple tap = exit**, long press = debug
overlay + telemetry mark, horizontal swipe = cycle Basic → Pulse → Flow (Flash
excluded). System back also exits. Auto-exits: 3 min of silence, 4 h hard cap.

**Hardcoded English in the visualizer layer:** `AudioStatusBanner` ("No audio
detected", all four reasons, "Tap to hide for this session") and the whole
battery sheet are not localised. Same for "Send feedback" and the feedback
form's error text.

---

## 3. States

| Screen | Empty | Loading / searching | Error | Permission denied | No session found |
|---|---|---|---|---|---|
| StartupScreen | n/a — never visible, native splash covers it | splash | force-update `AlertDialog`, "I updated, continue", not dismissible, re-runs startup | mic denial is silent here; the visualizer handles it later | n/a |
| HomeScreen | n/a | none | red misbuild banner only | n/a | n/a |
| SettingsSheet → calibration | "No tuning learned yet" / "It starts learning from your next show." | "Listening… stay quiet for a few seconds." | "Could not hear the test tones. Turn the media volume up, put the phone on a table and try again." + raw platform error; "The tones came back unevenly…" for a noisy pass | mic needed for calibration — request goes through `PermissionsService` | n/a |
| SettingsSheet → feedback | — | spinner in the Send button | inline "Could not send — check your connection"; spam gate rejects inline | n/a | n/a |
| SettingsScreen | — | "STARTING…" until hosting is connected, then "ONLINE"; spinner in the bottom button | none — a failed `startHosting` leaves "STARTING…" up indefinitely | mic: snackbar "Microphone access required" + "Settings" action; start is aborted | n/a |
| GroupSettingsScreen | — | "Connecting to best network…" | "No network detected" + "Solo only"; PIN error text | NAN/BLE denial is not surfaced here | n/a |
| GroupModeScreen | "No groups found" / "Pull down to refresh or enter a code above"; filtered: "No matching groups" / "Try a different name or enter a code" | skeleton shimmer cards (no spinner) | snackbar for network warnings; "No Wi-Fi — searching nearby devices directly" banner | camera denial just aborts the QR push with **no message**; NAN/BLE denial is silent | typing an unknown code shows nothing — the list simply goes to "No matching groups" |
| QRScannerScreen | — | "Checking…" + spinner (3 s window) | "This group isn't live — check the code or try again" + "Try anyway" | camera denial aborts before this screen opens | same red card |
| EventInfoScreen | — | spinner inside "Connect" | inline banner: wrong PIN / not found / full / late-join disabled / QR required / generic reject / 30 s timeout (two wordings, NAN vs Wi-Fi) / no network | n/a — a guest needs no mic | "Group not found — check the code" |
| VisualizerScreen | — | no explicit loading state; the show starts black until the first frame | `AudioStatusBanner` backend-failed: "Microphone is being used by another app." | `MicrophonePermissionView`: "Microphone access needed" + "Allow microphone" + "Go back"; banner variants for denied vs blocked | client: "Host not found" / "Host disconnected" |

Gaps worth naming rather than guessing: there is **no error state** for a
failed `startHosting()` in Setup, and camera/NAN permission denials in Group
Mode produce no user-visible feedback at all.

---

## 4. Session features

### 4.1 Starting a session

Solo: Home → Start → Setup → "Start Light Show". Mic is requested here if not
already granted.

Host: the same screen, but flipping **"Host a group"** starts hosting
*immediately* — it requests camera + NAN/BLE + mic, generates a fresh 6-char
code (`A–Z0–9`, `_generateSessionCode`), builds a `GroupSession` with
`roomId = room_<CODE>`, and calls `startHosting()`. The bottom button then only
navigates. The code and a generated event name are cached in SharedPreferences
for 4 h so backing out does not change them.

### 4.2 What the host can set, and where

| Setting | Where | Default |
|---|---|---|
| Effect style (Basic / Pulse / Flow / Flash) | Setup, and by swipe during the show (Flash excluded from the swipe cycle) | Basic |
| Colour palette (7, incl. Custom) | Setup. Disabled for Flash (torch has no colour) | — |
| Custom colours 1 & 2 | Setup → Custom card → picker sheet | — |
| Group mode on/off + role | Setup toggle | off |
| Event name | Group Setup text field | generated ("Party ABC123" as fallback) |
| Event icon colour | Group Setup, tap to cycle | random |
| Max guests | Group Setup stepper, capped by transport tier (Wi-Fi 15, beta 20, Celebration 50; NAN 5 / 8) | tier max |
| Private event | Group Setup switch | public |
| PIN lock (4 digits) | Group Setup switch + field | off |
| Allow guest effects | `GroupSession` field — **no UI outside the org dashboard** | — |

Not settable anywhere in the shipped UI: quality level, auto-brightness
(forced `true`), custom colour 3, scheduled start, holding effect, flash
warning text.

### 4.3 Join methods

| Method | How it works from the guest's side |
|---|---|
| **Local discovery** | Group Mode lists rooms announced over UDP broadcast (Wi-Fi) or Wi-Fi Aware. Tap a card → Event Info → Connect. Private rooms are excluded from the list. |
| **QR code** | "…" → QR button → camera permission → scan. Only `https://…/join/{CODE}` with a 4–12 char alphanumeric code is accepted; anything else lands on Invalid QR. The code is then verified against live discovery for 3 s before opening Event Info; "Try anyway" skips that check. |
| **Typed code** | "…" → search field. Doubles as a name filter. Only an **exact, full** code opens a room (so private rooms cannot be found by typing prefixes). A non-existent code shows no error, just an empty list. |
| **Share link** | The host's invite sheet shares `https://crowdapp.live/join/{CODE}` plus "Join my Crowd light show!". There is **no deep-link handler in the app** — the link only works by being shown as a QR or read manually. |
| **BLE hotspot hand-off** | Android host → iOS guest: credentials arrive over a BLE GATT characteristic and the guest sees a snackbar "Joining \"{ssid}\" — tap Join on the system prompt". Not a user-initiated method. |

### 4.4 What the guest sees

- **Before:** the Event Info screen (§2.9) — name, code, LIVE/PRIVATE, guests,
  connection quality, description, flash warning, PIN if required.
- **During:** full-screen black + the effect, driven by the host's sync
  packets. Phase overlays cover "waiting" (event name + countdown if
  scheduled), "Paused / The host is adjusting settings", and "Show ended".
  Double-tap shows a signal badge; triple-tap exits. A guest cannot change the
  effect (that is why the intro overlay shows them only the exit gesture) —
  unless the host set `allowGuestEffects`, which has no host-side UI.
- **After:** exiting pops back to the Event Info screen, where "Connect" is
  live again. There is no post-show screen, no summary, and no rating prompt —
  the `visBeatSyncQuestion` / `visBeatSyncHelp` / `visFeedbackHint` strings for
  one exist in the ARB but are referenced nowhere.

---

## 5. Settings, permissions & legal

### 5.1 Every setting

| Setting | Location | Persistence |
|---|---|---|
| Effect style | Setup / swipe | SharedPreferences (app state) |
| Palette, custom colours | Setup | SharedPreferences |
| Group mode on/off, role | Setup | app state (not persisted across launches — `main()` clears `pendingSession`) |
| Event name / icon / capacity / private / PIN | Group Setup | session + 4 h code cache |
| "Help improve Crowd" (analytics + telemetry opt-in) | Options sheet | `analytics_opt_in` |
| Reset audio learning | Options → Audio learning | `DeviceParamStore` |
| Speaker-timing calibration (measure / save / clear) | Options → Speaker timing | `LatencyCalibrationStore` |
| Battery-optimisation exemption | one-time sheet in the visualizer | `battery_opt_prompt_dismissed` + OS |
| Language | **none** — follows the device locale, falling back to English | — |

### 5.2 Permissions

| Permission | Asked when | Explanation the user sees |
|---|---|---|
| Microphone | `StartupScreen` right after onboarding; again in Setup when starting a show | iOS `NSMicrophoneUsageDescription`: "Crowd needs access to your microphone to create a light show that reacts to music and sound." Android shows the bare system dialog — the onboarding's last slide ("We listen. Nothing leaves your phone.") is the only pre-context. Permanently denied → snackbar "Microphone access required" + "Settings". |
| Camera | only when the user taps the QR button | iOS: "Crowd uses the camera to scan QR codes for joining group sessions." No in-app pre-prompt. |
| Nearby devices (`NEARBY_WIFI_DEVICES`, SDK 33+) | first entry into Group Mode | none in-app; system dialog only |
| Location (`ACCESS_FINE_LOCATION`, `maxSdkVersion=32`) | same call, Android ≤12 only | none in-app; the privacy policy explains it |
| Bluetooth advertise / connect / scan | same call | iOS: "Crowd uses Bluetooth to discover nearby Android devices hosting a light show when no Wi-Fi is available." |
| Local network (iOS) | implicitly on first UDP/mDNS use | "Crowd uses the local network to discover and sync with other devices for synchronized light shows." |
| Ignore battery optimisations | first visualizer session, Android | in-app sheet: "Keep the show running" / "Android may pause Crowd in the background to save battery…" |
| Notification policy (DND) | declared, used silently to mute ring/notification volume during a show | never explained in the UI |
| Flashlight | no runtime permission — the torch is driven through the camera API without a prompt | privacy policy mentions it |

`PermissionsService.ensureGroup()` (request everything at once) exists and is
called from the host toggle; its doc comment says it is "kept for the settings
screen 'request all permissions' action", which no longer exists.

### 5.3 Privacy, analytics, about

- **Privacy policy:** in-app only, `PrivacyContent` as a sub-page of the
  Options sheet. Four headers — "Permissions & Hardware Use" (mic, camera,
  flashlight, nearby devices & location, local network), "Beta", "Data &
  Analytics" (local storage, anonymous analytics, no ads / no data selling),
  "Your Rights" (children's privacy, data deletion) — then "Your choices" with
  a tappable "device settings" link, and "Contact" with a link to
  `crowdapp.live`. No external policy URL, no date, no version.
- **Analytics:** PostHog, opt-in only, off by default. `PosthogObserver`
  records screen changes; explicit events include `start_tapped`,
  `join_group_tapped`, `setup_viewed`, `setup_completed`, `palette_changed`,
  `permissions_requested`, `group_join_attempted/failed`, `app_crashed`,
  `app_first_open`. Crash reports also go to Supabase. Session DSP telemetry
  goes to Supabase via the outbox and is gated on the same opt-in.
- **About screen:** none. The only version display is the "Crowd v1.6.7 · June
  2026" footer in the Options sheet — and the date half of that is a static
  translated string, so it will drift.

---

## 6. Current visual system

### 6.1 Centralised

`lib/common/app_colors.dart` is the single source of truth and is genuinely
used across the app:

| Token | Value | Role |
|---|---|---|
| `brand` / `accent` | `#0F7C85` | teal, all primary CTAs |
| `brandDark` | `#0A2A2E` | ink, hero titles |
| `brandDeep` / `brandMid` / `brandLight` | `#0A5D66` / `#0F7C85` / `#B5D9DC` | hero gradients |
| `brandMuted` | `#5F8589` | muted brand text |
| `amber` | `#FF9F1C` | aurora accent (gradients only) |
| `surface` / `surfaceAlt` | `#F2EDE3` / `#FBF7EC` | cream canvas / paper |
| `textPrimary` / `textBody` / `textSecondary` / `textHint` / `textDisabled` | `#0A2A2E` / `#25282E` / `#5E6B73` / `#5F6B70` / `#A8ADAF` | 4-level hierarchy + disabled |
| `border` / `borderStrong` / `borderLight` | `#E4DED4` / `#D5CCBE` / `#F0F0F0` | warm hairlines |
| `shadowKey` / `shadowAmbient` | 6 % / 4 % ink | elevation |
| `warning` / `error` / `success` / `successDark` | `#F59E0B` / `#C23B3B` / `#1A8745` / `#136335` | semantic |
| `info` / `infoSurface` / `infoBorder` / `infoText` | `#0EA5E9` / `#E0F2FE` / `#BAE6FD` / `#075985` | info banners |

`AppRadius`: small 8, medium 12, large 16, pill 999.

**Fonts** (bundled variable fonts, `assets/fonts/`):

| Family | Used for |
|---|---|
| Oswald | the "Crowd" wordmark and its BETA tag — **and nothing else** |
| Roboto | every other text style; set explicitly on all 15 `TextTheme` entries |
| Outfit | declared in `pubspec.yaml`, **never referenced in code** — R |

**Theme** (`lib/app/app.dart`): Material 3 light only, seeded from `brand`.
Themed components: AppBar (transparent, centred, 18/w700), FilledButton (radius
16, min height 52, 15/w600), OutlinedButton (same, 1.5 px brand border), Card
(`surfaceAlt`, radius 16, border), InputDecoration (radius 12, filled
`surfaceAlt`), Divider (1 px `border`), Switch (white thumb on brand track).
There is **no dark theme** — the visualizer just paints its own black canvas.

**Responsive** (`lib/common/responsive.dart`): `context.dp(x)` scales
dimensions 80–130 %, `context.sp(x)` scales fonts 85–115 %, baseline 390 px,
plus `isTablet` (≥600) and `isSmallPhone` (<360). The app is portrait-locked.

**Icons:** Material Icons, `*_rounded` variants throughout — `groups_rounded`,
`lock_rounded`, `people_alt_rounded`, `chevron_right_rounded`,
`arrow_back_ios_new_rounded`, `qr_code_2_rounded`, `flashlight_on_rounded`,
`mic_off_rounded`, `volume_off_rounded`, `wifi_off_rounded`,
`sensors_rounded`, `swipe_rounded`, `touch_app_rounded`, etc. One bundled
image asset only: `assets/icons/crowd_mark_1024.png`
(inlaid in the invite QR).

**Animation vocabulary:**

| Pattern | Where |
|---|---|
| `AnimatedScale` 0.94–0.97 for 120 ms, `Curves.easeOut`, on press | every card and custom button |
| `AnimatedContainer` 100–200 ms for selection borders | palette, effect, preset swatches |
| `AnimatedOpacity` 350–700 ms | visualizer overlays, Setup fade-in (400 ms) |
| Route transition 280 ms fade + slide | `appRoute` |
| Shimmer skeleton | Group Mode list |
| Confetti ticker | Celebration easter egg |
| Custom painters | flashlight rays, beat flash, hidden brand, confetti, all four show effects |
| Haptics | `selectionClick` on picks, `mediumImpact` on CTAs, `heavyImpact` on exit / reject, `lightImpact` on validation failures |

### 6.2 Hardcoded despite the theme

These are real, not stylistic nitpicks — each is a value the theme already
defines:

- `Colors.white` as a card fill instead of `surfaceAlt`: Setup group card,
  Group Setup cards, `GroupCard`, Options rows, Event Info cards.
- `Colors.black12` / `Colors.black26` / `Colors.black54` for borders, drag
  handles and barriers instead of `border` / `shadow*`.
- Ad-hoc hex literals: `#5E6B73` re-declared as a private `_subtitleColor` in
  both `settings_sheet.dart` and `privacy_sheet.dart` (it is `textSecondary`);
  `#F0F4F6`, `#52646B`, `#BBCDD3` for the capacity stepper; `#D4A017` gold;
  `#060606` guest-phase black; `#111111` audience card; `#0F7C85` re-typed as a
  literal inside `_AudienceOverlay`; `#DDDDDD` picker handle; `#62AAAF` in the
  Flow preview; `#B3261E` misbuild banner; `#B00020` build-unidentified strip.
- Radii outside `AppRadius`: 9, 14, 18, 20, 22, 24, 28 appear literally in
  sheets, cards and pills.
- Font sizes: most screens pass literal `fontSize: 13/14/15/18/20/22/24`
  directly rather than using the `TextTheme`; only some go through
  `context.sp()`. `SettingsScreen` and `HomeScreen` use `context.sp`;
  `EventInfoScreen`, `GroupSettingsScreen` and the visualizer overlays mostly
  do not.
- Spacing is all literal `SizedBox` / `EdgeInsets` values — there is no spacing
  scale.

---

## 7. Debug / dev UI

| Surface | Trigger | Gating |
|---|---|---|
| `DebugOverlay` | **long-press anywhere during a show** | `kDebugOverlayAllowed` — debug builds, or `--dart-define=crowd_debug_overlay=true` (field-test APK); store builds log only the `mark` (2026-10-10) |
| A/B block label inside it | same | none; it is the first line and renders before any audio arrives |
| "Build not identified — telemetry is OFF" strip | missing `GIT_SHA` | none |
| "MISBUILD: no backend credentials…" banner | Supabase not initialised | none |
| "Run §17.1 sweep (dev, ~6 min)" | Options → Speaker timing | `kDebugMode` |
| `prefs.remove('analytics_first_open_done')` on every launch | — | `kDebugMode` |
| `_logDeviceInfo` ASCII box in the console | every launch | `dev.log`, console only |
| Simulated audio source (`isUsingFallback`) | no mic backend | shown only as an "sim" flag in the debug overlay |
| Celebration/gold easter egg | 16 taps on the event icon | none — raises the real guest cap to 50 |
| Org dashboard + My Events | 10 taps on the wordmark | `_orgEntryEnabled = false`, so unreachable |

`DebugOverlay` shows: A/B block label (13 sp bold), then monospace 10 sp lines
with BPM, confidence, beat phase, energy, frame time, simulated flag, group
role and packet loss. It is the most user-visible dev artefact in the app: any
long press during a show puts a black telemetry panel over the light show.

---

## The 5 heaviest complexity-for-value items

1. **The unreachable organizer stack.** `OrgDashScreen` (6 686 lines, 7 tabs),
   `MyEventsScreen`, `EditEventSheet`, `OrgDashPreset`, `OrgEnvTest`,
   `OrgInteraction`, the guest-side `_AudienceOverlay`, and roughly 180
   `orgDash*` strings translated into 9 locales — all behind a constant that is
   `false`. Zero user value today, and it is the largest single block of UI in
   the codebase.
2. **The long-press debug overlay in release builds.** A black monospace
   telemetry panel that any user can summon mid-show by holding a finger down,
   over a product whose whole premise is "no tuning UI for end users".
3. **The connection-explainer surfaces.** `_ConnectionSheet` on Event Info plus
   the "?" sheet on Group Setup: two separate multi-variant explainers
   (~40 distinct strings — range, capacity, "How to improve", "Keep it
   strong") about a transport choice the user cannot make. One line of status
   would carry the same information.
4. **Two configuration screens for one setup.** Setup and Group Setup split
   nine host settings across two screens with two bottom buttons whose labels
   change by entry path ("Start Light Show" / "Done" / "Apply", one of which is
   unreachable), a code that regenerates on toggle, and hosting that starts on
   a switch rather than on the button labelled "Start".
5. **Hidden gestures carrying real behaviour.** Triple-tap to exit, double-tap
   for the badge, long-press for debug, 16 taps for a gold mode that changes
   the guest cap, 10 taps for a disabled organizer path — five undiscoverable
   gestures, of which only two are ever explained to the user.

Runners-up worth listing, since they are cheap to remove: the duplicate
sound-quality meter (`_qIconEnabled` selects between two implementations of the
same three bars), the `Outfit` font that is bundled but never used, the
`FeedbackSheet` wrapper used only by its test, and `customColor3` /
`qualityLevel` / `autoBrightness`, which exist in the model with no UI.
