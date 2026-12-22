# issue-149: review of the test suite (2026-12-22)

Suite on main (1.0.0+183): 286 files, 3261 tests, about 3.5 min; test bodies about 2 min of CPU, the
rest is compiling one file at a time.

## Added
- `test/features/visualizer/show_lifecycle_test.dart`: start, call banner, background, exit.
- `test/features/visualizer/mic_recovery_test.dart`: busy mic, demo frames, recovery.

## Fixed (proved by tests that fail before the change)
1. Mic restarted while the app was in the background (watchdog not cancelled on pause).
2. Retry after a failed mic start did nothing (`start()` returned early on demo frames). The screen
   now also retries on return to the app and every 15 s while on demo frames.
3. Pause and resume during a start left two frame listeners.

Not checked on a phone.

## The 5 tests failing since 59aeb14 (1.0.0+182)
`draw_gate_test` (3), `pure_two_color_test`, `section_level_test`. `SwapEffect.paint` now takes the
1.8 s crossfade whenever `!_clock.leading && !_fsActive && _texturalNoveltyEnabled`, which is true
by default. SPEC R4 forbids crossfades, so the tests are right. Proposed fix: `slowBlendMode` uses
`_calmNow` only when UMS is off (checked: full suite green). Not applied; needs the owner's OK.
Solo and host Basic ARE affected live (`basic_show_enabled` is unset, so the clean-cut early path is
not taken). Synthetic probe with the bundled config: loud 70 and 128 BPM = sharp; quiet 128 BPM and
noise without a beat = crossfade; guest = sharp. So it blends without a confident beat or in a quiet
passage, not by tempo. Flow blends by design. Not checked on a phone.

## Also read, not fixed
- `fetchDspVersionConfig` has no timeout and `Future.wait` holds the whole config apply behind it.
- Flash unified drop edge records a torch toggle without `admitTorchToggle` (only with `ums_enabled`).
