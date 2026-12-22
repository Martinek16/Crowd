# issue-147: leaving the show needs one clear confirmation

**Ask (owner, 2026-12-22):** the show must not close by accident; after 3 quick taps show
a short, simple message, and one more tap anywhere closes it. The old card with two small
text buttons was ugly and easy to miss.

**Change:** `exit_confirm_overlay.dart` replaces the Stage Mode card. 3 taps (or Back) open
it; a tap counts after 600 ms without other taps, single finger, short, still, off the
edges; it goes away after 4 s. In Flash the panel is lifted to 0.5 while it is shown.
No flag: owner-requested UI change.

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
