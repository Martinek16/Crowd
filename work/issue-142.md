# Issue 142: the other pages in Home's design, one at a time

**Owner, 2026-12-20:** redesign every page to match Home, starting with Settings: each setting in its
own card, simpler, and "Help improve" thought through.

**Settings**
- Home's grid, gaps, corners and colours (the palette picked in "Your show").
- Brightness and flashlight are switch cards that light up while on; language and About are cards
  that show what is picked now.
- "Help improve": one sentence, then "We get" next to "Never" as two short lists, instead of four
  icon rows. Only the switch is a target.
- "Delete my data" is a card of its own instead of a link in a sentence. The flow behind it is the same.
- Code: `settings_page.dart`, split out of `home_pages.dart`.

**Not a flag:** static screens, no audio or show behaviour; revert = revert this change.

**Next:** Audio, Feedback, About, Your show. Untested on a phone.
