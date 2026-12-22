# issue-147: status overlay on two taps, leaving only from inside it

**Ask (owner, 2026-12-22):** the show must not close by accident. Two taps show a status:
microphone, connected phones and connection (host), own connection (guest), and "tap 3x
to exit", icons before words. It replaces both the old Continue / Exit card and the first
version of this issue ("tap again to exit").

**Change:** `show_status_overlay.dart`. 2 taps (or Back) open it; 3 quick taps inside it
leave (Back again too). The opening taps do not count; a tap counts after 600 ms, and a
running burst keeps pushing that back. Single finger, short, still, off the edges; closes
after 5 s. Values are read every 0.5 s only while it is open; the host's link is probed
once per opening (`connection_probe.dart`, shared with the setup page). In Flash the panel
is lifted to 0.5 while it is shown. No flag: owner-requested UI change.

**Not covered:** hold-to-exit (`ui_hold_exit`, off in the live config) still leaves without
a confirmation; a wet screen or pocket producing a clean tap after a pause can confirm.

---

# issue-147 — force update can be revoked; wrong-type config values

Found by the 2026-12-22 read-only analysis of database-driven updates. Both proven
with a failing test before the fix.

1. **Force update could not be revoked.** The sheet cannot be dismissed, and the
   background config refresh ran only after it, so a phone that had cached
   `force_update` never read the database again. Now the sheet re-reads
   `remote_config` when it opens, on every return to the app and after the store
   button. Only an answered request lifts it (offline stays blocked). An answer
   with no rows is cached, so a deleted row is forgotten.
2. **Text where a number is expected aborted the config fan-out** (`as num?`
   throws). `DspConfigV2.sanitizeParams` turns values into finite numbers or drops
   them (consumer keeps its default). `alt_b` and `sync_click_devices` pass as is.

No remote flag: both are repairs of the config path itself, which a flag read
through that path could not protect. No audio/visual change for the live row
(all its values are numbers apart from the two exempt keys), so no eval run.

Tests: `test/features/startup/force_update_revoke_test.dart`,
`test/core/dsp_config_wrong_type_test.dart`.
