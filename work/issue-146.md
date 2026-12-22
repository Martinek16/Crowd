# issue-146: review of the test suite (2026-12-22)

Suite on main (1.0.0+183): 286 files, 3261 tests, about 3.5 min; test bodies about 2 min of CPU, the
rest is compiling one file at a time.

## Added
- `test/features/visualizer/show_lifecycle_test.dart`: start, call banner, background, exit.
- `test/features/visualizer/mic_recovery_test.dart`: busy mic, demo frames, recovery.

## Known bugs, tests written and skipped
1. Mic restarts while the app is in the background: the paused branch of
   `didChangeAppLifecycleState` does not cancel `_audioWatchdog`. Fix: cancel it there
   (checked: the skipped test passes with that one line).
2. Retry after a failed mic start does nothing: `AudioReactiveController.start()` returns early
   while `running`, also on demo frames. Fix: do not return early when `_isUsingFallback`.

## The 5 tests failing since 59aeb14 (1.0.0+182)
`draw_gate_test` (3), `pure_two_color_test`, `section_level_test`. `SwapEffect.paint` now takes the
1.8 s crossfade whenever `!_clock.leading && !_fsActive && _texturalNoveltyEnabled`, which is true
by default. SPEC R4 forbids crossfades, so the tests are right. Proposed fix: `slowBlendMode` uses
`_calmNow` only when UMS is off (checked: full suite green). Not applied; needs the owner's OK.
With `fe_basic_cadence` = 1 solo Basic takes an earlier path and is not affected.

## Also read, not fixed
- `fetchDspVersionConfig` has no timeout and `Future.wait` holds the whole config apply behind it.
- Flash unified drop edge records a torch toggle without `admitTorchToggle` (only with `ums_enabled`).
