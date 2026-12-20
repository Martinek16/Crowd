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

**Not a flag:** static screens, no audio or show behaviour; revert = revert this change.

**Next:** Audio, Feedback, About, Your show. Untested on a phone.
