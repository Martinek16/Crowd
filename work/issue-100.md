# issue-100 — Room status in the group telemetry (open room, nobody joined)

_Renumbered from issue-91 on 2026-12-10 (consolidation): issue-91 is the app icon branch. Commit messages before the rename still say issue-91._

## Problem
A host session logs only `role = host` and `peak_members`. "The room was open and nobody came"
cannot be told apart from "the room was never visible": the public flag, whether Wi-Fi Aware
published, which BLE path ran and how long the room took to come up are not recorded. The
owner's 7 sessions on 1.0.0+151 are all `host`, `peak_members = 1`, with no group events at all.
The guest join funnel already exists (`join_attempts`: result/reason, latency, transport), so
only the host side and the guest's discovery are missing.

## Change
- `lib/features/group_mode/room_status.dart` (new, pure Dart, injected time): records the host
  run (`pub`, `nan` = unsupported|off|published|failed, `ble` = hotspot|hotspot_failed|
  peripheral|skipped_on_wifi, `up_ms` = startHosting to the last channel up) and the guest's
  discovery (`seen` = udp|nan|ble|mdns channel of the first room, `seen_ms`, `rooms`).
  No room id, name or address leaves the phone.
- `group_repository.dart`: fills it at the existing channel steps; every room emit goes through
  `_emitRoom(room, channel)`.
- `visualizer_screen.dart`: adds `room` to the existing `sync_ctx` event.

## QA round 1 (CHANGES_REQUIRED, fixed)
- The repository outlives a session: each role now logs only its own side
  (`toMap(host: role == host)`), so a guest session never shows an earlier host run.
- Room ids come from unauthenticated LAN announces: the set is capped at 64.
- Hosting finishes unawaited (BLE hotspot can take seconds), so the first `sync_ctx` may miss
  `ble` / `up_ms`: the final state is also written into `sync_sum.room` at session end.
- Known limit: `seen_ms` counts from the first discovery start of the run (Home may sit idle
  first), not from the join tap; the join latency itself is in `join_attempts`.

## Dark launch
No new flag: `room` rides on `sync_ctx`, which is written only with `sync_tel_enabled` >= 0.5
(live 0) and only for host / guest sessions. Default: nothing changes.

## Expectation (field)
With `sync_tel_enabled = 1`, every host / guest session carries `sync_ctx.room`. Webapp: a
Group view of room visibility per device (nan/ble outcome), time to visible, and the guest's
first channel and delay next to `join_attempts`.

## Verification
- `test/features/group_mode/room_status_test.dart` (6 tests, incl. restart, re-entry, clock
  going backwards).
- verify.py: analyze clean, 1004 tests in the touched suites green.
- Eval gate: not applicable — telemetry only, no audio/visual decision touched (UNVERIFIED by
  `make eval-compare`; the worktree has no corpus audio).
- Real radios: untested. Owner field test: host on phone A with `sync_tel_enabled = 1`, open the
  room public, guest on phone B; read `sync_ctx.room` on both sessions.

## Revert
`git revert <sha>` or keep `sync_tel_enabled = 0`.


---

<!-- Merged on feat/v152: the telemetry fix (origin/fix/telemetry-event-cap) was also filed as issue-91. -->
