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
