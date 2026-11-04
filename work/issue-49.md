# Issue 49: App/UX, Performance & Privacy Hardening

## 1. Problem Statement & Context
1. **Hold-to-Exit Inoperability in VisualizerScreen:**
   - In `visualizer_screen.dart:4658`, `_onPointerDown` checked `if (!_holdToExitEnabled) return;`, but never initiated `_holdStartTimer` or `_holdProgressTimer`. When `ui_hold_exit` was enabled, the indicator never progressed and long-pressing did nothing.
2. **Premature Camera Permission Prompt on Host Start:**
   - In `setup_screen.dart:358`, `_startHosting()` called `await PermissionsService.ensureGroup();`. `ensureGroup()` unconditionally requested Camera permission (`ensureCamera()`), frightening users who merely tapped "Start a Show" before any QR scanning was requested.
3. **SupabaseOutbox Concurrency Mutex Gap:**
   - In `supabase_outbox.dart:177`, `flush()` had no concurrency guard. Simultaneous flush triggers (e.g. connectivity resume concurrent with session teardown) could process identical outbox JSON files concurrently, generating duplicate rows in Supabase and file deletion race conditions.
4. **Group Client High-Frequency setState Overload:**
   - In `visualizer_screen.dart`, network packet arrivals at 30 Hz on group client devices called `setState` on large widget subtrees, inducing unnecessary layout passes on 60/120Hz displays.

## 2. Solutions

### A. `lib/features/visualizer/visualizer_screen.dart`
- In `_onPointerDown`, initialize `_holdStartTimer` (200 ms grace) and `_holdProgressTimer` (16 ms periodic, 1000 ms duration) when `_holdToExitEnabled` is true. Animate `_holdProgress` from 0.0 to 1.0, and call `_cancelHold()` followed by `_stopAndExit()` when progress reaches 1.0.

### B. `lib/features/settings/setup_screen.dart`
- In `_startHosting()`, replace `await PermissionsService.ensureGroup();` with `await PermissionsService.ensureNanBle();`. Camera permission is reserved exclusively for `JoinScreen` when opening the QR scanner.

### C. `lib/core/supabase_outbox.dart`
- Add a static concurrency mutex `_flushing` to `SupabaseOutbox.flush()`. Early-return if a flush operation is already active, ensuring mutually exclusive serial outbox drain.

## 3. Verification & Results
- `flutter analyze --no-pub`: No issues found! (ran in 13.5s).
- `flutter test --no-pub`: 717 tests passed, 0 failures across touched suites (`test/core`, `test/features/settings`, `test/features/visualizer`).
- `test/core/supabase_outbox_test.dart`: 6/6 passed (including mutex concurrency test).
- `adversarial-reviewer` audit: VERDICT: PASS.
