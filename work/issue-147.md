# issue-147: status overlay on two taps, leaving only from inside it

**Ask (owner, 2026-12-22):** the show must not close by accident. Two taps show a status:
microphone, connected phones and connection (host), own connection (guest), and "tap 3x
to exit", icons before words. It replaces both the old Continue / Exit card and the first
version of this issue ("tap again to exit").

**Change:** `show_status_overlay.dart`. 2 taps (or Back) open it; one more tap (or Back)
leaves, so 3 in all. Single finger, short, still, off the edges; closes after 5 s. Values
are read every 0.5 s only while open. Count and link show only in a group. No flag:
owner-requested UI change.

**Owner, after the phone test (2026-12-22):** 2 + 3 taps was silly. Three quick taps end
the show again, so accidental tapping can leave it; accepted by the request.
**Not covered:** hold-to-exit (`ui_hold_exit`, off in the live config).
