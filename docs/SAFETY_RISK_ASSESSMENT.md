# Safety risk assessment — flashing light (photosensitivity)

Evidence file for EU PLD 2024/2853 (art. 7, 9, 10). Update on every release that touches
`flash_limiter.dart`, `visual_safety_seam.dart` or the effects. Owner edits the sign-off line.

## Hazard
Full-screen colour changes and the rear LED torch in dark venues can trigger photosensitive
seizures in a small share of people, including bystanders who did not open the app.

## Controls in the code (measured from source, 2026-12-20, build 1.0.0+167)
| Control | Value | Where | Tests |
|---|---|---|---|
| Screen: max general flashes per sliding 1000 ms | hard cap 3, remote may only lower (1..3) | `FlashLimiter`, `VisualSafetySeam.hardMaxFlashesPerSecond` | `test/features/visualizer/flash_limiter_test.dart`, `visual_safety_seam_test.dart` |
| Screen: relative-luminance step counted as a flash | 0.10 (remote may only lower to 0.02) | `FlashLimiter` | same |
| Saturated red (R/(R+G+B) >= 0.80) | clamped to 0.77 at the render seam | `FlashLimiter.clampSafeRed` | same |
| Rear torch: minimum gap between toggles | hard floor 334 ms (<= 3 Hz); default 700 ms (~1.4 Hz) | `VisualSafetySeam` | `visual_safety_seam_test.dart` |
| Remote config cannot disable the guard | `fl_enabled=0` is ignored, a notice is emitted | `FlashLimiter.applyRemoteConfig` | `flash_limiter_test.dart` |
| On a block the previous colour is held, never black | never-freeze mandate | `FlashLimiter` | same |
| User notice before the first show | one line (`introFlashNotice`, 9 locales) | `visualizer_intro_overlay.dart` | — |

## Known residual risk / open items
- The torch floor of 334 ms equals exactly 3 Hz; the default 700 ms keeps a margin. A margin
  below 3 Hz on the hard floor (e.g. 400 ms) is a decision for the owner.
- The luminance rule is measured on screen colours, not on torch lux; the torch is covered by rate only.
- The notice is a single line without an acknowledgement. A stronger warning (acknowledge button,
  separate Flash warning, Settings -> Safety & Legal) is planned with the intro screens.
- Translations of the notice were not reviewed by a professional translator (PLD art. 7(2)(a)).
- Sequences longer than 5 s of continuous flashing are not separately capped.

## Dependencies (SBOM source)
`pubspec.lock` is the authoritative list; flutter 3.41.1 (ios-ipa workflow). Regenerate per release.

## Sign-off
Reviewed by: ______  Date: ______  Build: ______
