# issue-148 — ordinary phones can upload less

Full telemetry is about 0.8 MB per show hour; the free database (500 MB) would
fill in days with 1000 users. Switch in `remote_config`, off by default.

| `telemetry_upload_level` | uploads | webapp rating |
| --- | --- | --- |
| 0 (default) | everything | yes |
| 1 | session row, report, event log | yes |
| 2 | session row, report | **no** ("—") |

Measured with the webapp engine (rules v17) on its three fixture sessions: full
8.5 / 8.6 / 8.4, event log only 8.6 / 8.6 / 8.4, summary only no rating. Level 1
saves roughly the raw half (beat events, DSP log); the event log stays.

`telemetry_full_devices`: SHA-256 (lower-case device id) of each test phone,
which always sends everything. Empty or missing list = everyone full. Hashed
because `remote_config` is public to the app and `delete_device_data` takes a
plain device id. The device id changes after "delete my data" or a reinstall:
update the list then. Turning it on:

    device id -> echo -n "<id in lower case>" | sha256sum

Expiry: `remote_config` rows, no migration. No live change made.
Only builds with this code obey it. Crash reports, ratings and feedback are
unaffected.

Known limit: writes queued offline while a phone was still on level 0 (at most
one backlog, e.g. a first launch without network) are sent as they are.
