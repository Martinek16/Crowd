# issue-151: Flash screen always pure black

Owner, 2026-12-22: in Flash the screen is pure black and stays the same in every state
(warm phone, low battery, quiet, drop, calm). Only the double tap shows the status.

- `FlashEffect.paint` draws black only; `thermalScreenFallback` and `fe_screen_black` removed.
- `visualizer_screen`: no brand overlay, signal badge, audio banner, hint or build strip in Flash;
  `_setupBrightness` writes panel 0 in Flash (entry and resume).
- Still shown: first-run intro and the guest waiting / ended messages (the show is not running).
  Hidden in Flash: the guest paused and host-lost overlays (the status overlay shows the link).
- The battery/thermal reading keeps running in Flash, so the torch comes back after a phone cools.
- Owner's own fix (branch claude/project-thread-w9x8ve): the rear torch keeps flashing when the
  phone is warm and stops only at the critical level (was L2+). Merged here.
- iOS may take the torch away earlier on its own: AppDelegate then answers `torch_unavailable`
  instead of switching it on (which could crash); the next beat tries again.
- When the light cannot come on (critical heat, the phone refusing, or no flashlight) the two-tap
  status shows a crossed-out light icon and one line. Setup already says "No flashlight".
- Tests: `flash_black_screen_test.dart` (whole screen), `flash_paint_test.dart`, `effects_v104_test.dart`.
- Version back to 1.0.0+185: 185-188 were built but no session reports them.
- Build 185 report "Flash is the same as Basic": comfort mode was on and swapped Flash for Basic.
  Owner: Flash stays Flash. Comfort mode now slows only the light (`calm_torch.dart`, one change
  per 2 s on a beat edge, forced off at once for heat). No other effect is swapped. Tests:
  `calm_torch_test.dart`, `flash_black_screen_test.dart`, `setup_comfort_flash_test.dart`.
- Build 185: the Pulse ring stayed over Your Show during the way back. `VisualizerPainter` did
  not clip; now it does (all effects, all exits). Test: `show_exit_transition_test.dart`.
