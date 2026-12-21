# Issue 142: the other pages in Home's design, one at a time

**Owner, 2026-12-20:** redesign every page to match Home, starting with Settings: simpler, each
setting on its own, and "Help improve" thought through.

**Settings**
- Plain rows on the palette's ground, one setting per line, no cards and no icons, in two sections:
  "Light show" and "General".
- "Help improve" is the only card: what is shared and why in one paragraph, a smaller privacy note,
  and one button instead of a switch. Only the button is a target.
- The text follows the code: rows are keyed by a persistent random `device_id`, so nothing says
  "anonymous" any more, and the approximate location (PostHog GeoIP) is named. The first-launch
  prompt uses the same paragraph.
- Type scale (owner: everything was the same large size): page title 22, card title 17, rows 15,
  card text 13.5, values 13, section names and the privacy note 12. The page title is a token, so
  every subpage gets it.
- Every page now sits on the palette: `HomePalette.tokens()` turns the palette into the app's
  `CrowdTokens`, built in `app.dart`, so subpages, sheets and dialogs use the same ground and accent
  as Home. Shared section headings, groups and rows are plain, like Settings: no fills, no icons on
  About, small sentence-case headings, Audio's facts as rows.
- Join screen back to its 1.6 layout (owner): the show's name as the title, the host card unboxed and
  only for a found show (a typed code has nothing to show yet), Connect in the palette's accent, and
  a busy button keeps its colour instead of turning to mud.
- "Delete my data" is a row instead of a link in a sentence. The flow behind it is the same.
- Code: `settings_page.dart`, split out of `home_pages.dart`.

**Sheets, dialogs and the remaining pages (owner, 2026-12-21: "every screen, popups included")**
- Your show: the Guests block sits on the page, not in a card, with hairlines between its rows;
  row labels at 15/w500; the Flash warning is a plain line with a warning-coloured icon, no tinted
  box; the Connection sheet's header at 17, its paragraph and tips at 13.5, "Make it better" as a
  section heading; the Edit show sheet's title at 22.
- Every sheet title at 22 (confirm/delete, force update, first-launch prompt, audio check); the
  paragraph under a page or sheet title is one token, `CrowdTokens.intro` (13.5), and the smallest
  step is `CrowdTokens.note` (12).
- First-launch "Help improve" prompt: the Settings card's paragraph and privacy note, no icon list.
- Shows nearby and the code sheet's suggestions: plain rows with a hairline between them.
- Invalid QR and "Report sent": the text as the page's intro. The error screen: no card.
- Audio: fact labels 15/w500, values 13 muted without the old pill padding; Advanced headings
  sentence case.
- Show overlays (owner, 2026-12-21: "unify everything, leave the QR as it is"): no audio, host
  lost and microphone access sit on the dimmed show without a card, icon 32, title 22, text 13.5;
  the intro's icons lose their round chips; the guest hold screen's show name at 22; Reconnect, Exit and Paused at the body weight (500), so the
  ended show's Exit stands out by colour only. The tap hint
  and the hold-to-exit label keep their backing: they sit on the live lights and must stay legible.
- The Flash warning's "Enable" is in the page ink: amber text on the light ground was ~3.5:1.
- Not changed: the join screen (kept on 1.6), the QR scanner (owner), the custom-colour sheet
  (already 22 and plain).
- The `betaPoint*` strings are now unused; left in the ARB files.

**Eval (2026-12-21):** `eval-compare 0dd0ead vs 7c74fc0` (the overlay commit alone) on the three
tracks that moved: +0.00 on each. Against the branch's merge-base 037320f the total is +0.08 but
synth_song_11 drops 16 points; that comes from the 20 audio/effect commits the branch carries from
1.0.0+167..169 (issue-134..140), not from this UI work.

**Not a flag:** static screens, no audio or show behaviour; revert = revert this change.

**Next:** owner's look at the screenshots. Untested on a phone.
