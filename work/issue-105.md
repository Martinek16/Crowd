# issue-105 — Screen layer: Android 16 full screen, panel-brightness floor

## Situation (owner, 2026-12-11)
Owner handed a research report on colour, WCAG, brightness, full screen, mic indicator and
notifications and asked to implement what makes the app work best. Each point was checked
against the code (main + issue-104 branch).

## Implemented
1. **Android 16 full screen** (`ui_native_bars`, default ON, kill = 0). Flutter's docs: an app
   targeting API 36 (Flutter 3.41 default `targetSdkVersion = 36`) has `immersiveSticky`
   ignored on Android 16, so status and navigation bars drew over the show. `DeviceStatePlugin`
   `setShowBarsHidden` hides `systemBars()` via `WindowInsetsController`
   (swipe shows them transiently), only on API >= 36; called on enter, on resume, restored on
   exit/dispose. Default ON because it restores what `_enterFullscreen` already asks for (owner to accept:
   the kill switch only acts after the config fetch).
2. **Panel-brightness floor** (`brt_os_floor`, dark, 0–0.8 of the cap). The show ran the panel
   at 15–22 % in quiet parts; OLED PWM at low brightness makes dark bands on phone videos.
   With the floor the panel stays >= floor and the rest of the dim is one `BlendMode.modulate`
   pass over the finished frame (`ContentDim.modulateGrey`, in `VisualizerPainter`), so pulses,
   blooms, rings and wipes all dim alike. Effects and the FlashLimiter seam still see the
   undimmed colours. Telemetry/show log keep the effective value. Not in Flash.

## Checked, no change needed
| Point | Finding |
|---|---|
| FlashLimiter off / bypassed | Always armed since earlier work; red clamp (R share >= 0.8) is stricter than WCAG's red pair test |
| iOS home indicator | Flutter's immersiveSticky hides the bottom overlay on iOS, which auto-hides the home indicator |
| Nav-bar contrast scrim | `systemNavigationBarContrastEnforced: false` already set (app.dart, home) |
| Notifications | Android already mutes ring/notification and sets DND when access is granted (`muteForVisualizer`); iOS has no API |
| Cutout | Android 15+ forces ALWAYS; `shortEdges` covers portrait on older devices |
| HDR/EDR, Display P3 | Not used; colours stay sRGB (`ColorSafety`) |

## Rejected
- Mic only on the host: guests run Pulse/Val locally from their own audio; a protocol change, not a fix.
- The report's 7 palettes (Club/Techno, Ice/White …) are not Crowd's palettes. Owner: colours later.
- Perceptual brightness slider: Crowd has no user tuning UI by design.

## Unverified
Not built; `setShowBarsHidden` not run on an Android 16 phone. Panel brightness → light is not
linear on every OEM, so `brt_os_floor` may shift perceived brightness a little: field check.

## A/B
`brt_os_floor=0.5`: film the screen with a phone at 1/250 s in a quiet passage, compare bands
with 0. Mean effective brightness (show log) must not change.

## Revert
`ui_native_bars=0`, `brt_os_floor=0`; code `git revert`.
