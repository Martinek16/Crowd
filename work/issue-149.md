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

## The 5 colour tests (red since 1.0.0+182, updated 2026-12-22)
All five failed for one reason: a fresh `SwapEffect` has no sure beat, so it blends. Rule from the
owner (2026-12-22): soft when quiet or without a sure beat, sharp when loud with one. The behaviour
is unchanged; the tests now name the sharp path, and `basic_blend_rule_test` checks on synthetic
audio that a loud passage never blends. `docs/SPEC.md` R4 still says no crossfades (owner's file).
Guests stay sharp while the host blends (`fast_start` never hands over in follower mode).

## Also read, not fixed
- `fetchDspVersionConfig` has no timeout and `Future.wait` holds the whole config apply behind it.
- Flash unified drop edge records a torch toggle without `admitTorchToggle` (only with `ums_enabled`).
