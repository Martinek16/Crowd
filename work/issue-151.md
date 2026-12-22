# issue-151: Flash screen always pure black

Owner, 2026-12-22: in Flash the screen is pure black and stays the same in every state
(warm phone, low battery, quiet, drop, calm). Only the double tap shows the status.

- `FlashEffect.paint` draws black only; `thermalScreenFallback` and `fe_screen_black` removed.
- `visualizer_screen`: no brand overlay, signal badge, audio banner, hint or build strip in Flash;
  `_setupBrightness` writes panel 0 in Flash (entry and resume).
- Still shown: first-run intro and the guest waiting / ended messages (the show is not running).
  Hidden in Flash: the guest paused and host-lost overlays (the status overlay shows the link).
- The battery/thermal reading keeps running in Flash, so the torch comes back after a phone cools.
- With the rear LED disabled (thermal L2+) Flash gives no light at all.
- Tests: `flash_black_screen_test.dart` (whole screen), `flash_paint_test.dart`, `effects_v104_test.dart`.
- Version back to 1.0.0+185: 185-188 were built but no session reports them.
