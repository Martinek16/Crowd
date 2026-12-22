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

**Accidental exit now needs** 5 clean taps: 2 quick, a pause, 3 quick.
**Not covered:** hold-to-exit (`ui_hold_exit`, off in the live config); Back twice.
