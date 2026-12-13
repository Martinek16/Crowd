# issue-121 — iPhone field traces: arm and pull FieldTrace on iOS

## Field / owner
Plan phase 0.3 (owner 2026-12-13): every show runs on the iPhone 12, but the offline replay
(`phone_eval.py`, `tools/run_field_trace.sh`) only has Samsung traces. The 27 iPhone show logs
(~19 h, builds 151/154/155) are decision logs, not native `features` frames, so they cannot be
replayed. `FieldTrace` (Dart, `lib/core/field_trace.dart`) already records `features` on iOS
into the app's Documents, but nobody could create the `trace_on` marker or take the files off
the phone: Documents was not exposed.

## Change
- `ios/Runner/Info.plist`: `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace` = true.
  The app's Documents shows in Files (On My iPhone > Crowd) and in the Windows Apple Devices app.
- `FieldTrace.markerPresent`: `trace_on` counts as a file OR a folder — Files can make a folder,
  not an empty file, so a trace can be armed on the phone itself.

## How to record (owner)
The Files app on the iPhone hides an app folder until the app has written a real file into
Documents, and a fresh install writes none. So the first time goes over the cable:
1. iPhone on the Windows PC by cable > Apple Devices (or iTunes) > Files / File Sharing > Crowd >
   drag in a file or folder named `trace_on`.
2. Kill and restart Crowd (the marker is read once per app run), play the show.
3. Take `trace_<n>.jsonl` off the phone the same way. From the first trace on, the Crowd folder
   also shows in Files on the iPhone (On My iPhone > Crowd), where `trace_on` can be a folder.
4. Delete `trace_on` when done. 12 MB per ~7 min, the newest 10 files are kept.

## Side effects
- Also visible in Files: `supabase_outbox/` (pending telemetry) and the beat-probe files. A user
  who deletes them loses unsent telemetry only. Revisit before the App Store release (Phase 4):
  move the outbox to Application Support or drop file sharing.
- No runtime behaviour changes without the marker; no config key (debug tool, like the probe).

## Not verified
- Not run on an iPhone. Swift's `features` map lacks a few Kotlin keys (`nativeTempoStale`,
  `dspOctaveHalves`); whether `tools/replay_show.dart` reads an iOS trace cleanly is checked on
  the first real trace.

## Tests
`test/core/field_trace_marker_test.dart` (4: none, file, folder, similar names do not arm).

## Revert
`git revert` of the issue-121 commit.
