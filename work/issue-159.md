# issue-159: screen faults found in the walk of build 186 (2026-12-22)

- Mic permission page had no Scaffold: yellow underlines, "blocked" snackbar invisible.
- "Start Light Show" cut at text scale 1.3: smaller vertical padding in `CrowdButton`.
- Delete buttons cut at large text: stacked above 1.15.
- First-show hint covered the waiting guest's Exit button.
- Audio values on Home tile cut in some languages: two lines.

Not fixed (design choice, owner): Your Show, Settings and the custom palette sheet scroll on a
320x568 screen.

Checked by widget renders and the full suite, not on a phone.

## Flash guest screen (2026-12-23)
A waiting or ended guest in Flash now has a pure black screen behind the words and Exit button (was warm charcoal). The first-run intro and the mic-permission page are not black.
