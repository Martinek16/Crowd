# Issue 142: the other pages in Home's design, one at a time

**Owner, 2026-12-20:** redesign every page to match Home, starting with Settings: simpler, each
setting on its own, and "Help improve" thought through.

**Settings**
- Plain rows on the palette's ground, one setting per line, no cards and no icons (owner, after
  seeing a first version with a card per setting).
- "Help improve" is the only card: a concert print, one sentence, "We get" next to "Never", and one
  button instead of a switch. Only the button is a target.
- "Delete my data" is a row instead of a link in a sentence. The flow behind it is the same.
- Code: `settings_page.dart`, split out of `home_pages.dart`.

**Not a flag:** static screens, no audio or show behaviour; revert = revert this change.

**Next:** Audio, Feedback, About, Your show. Untested on a phone.
