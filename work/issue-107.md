# issue-107 — UI fits every screen: no cut-off labels, no mid-word breaks

## Situation (owner, 2026-12-11)
Owner asked for a detailed UI pass so the app looks clean on every screen type (small and
large phones, foldables folded/open/landscape, tablets, Android 16 edge-to-edge, notches,
large text, 9 locales). `test/ui_shots` renders the real screens with the bundled fonts on
12 device profiles x text 1.0 / 1.3 / 2.0 x 9 locales x light/dark. No layout overflow
anywhere; foldable hinge, tablet and landscape layouts were already fine. Five findings:

1. Home tiles cut text with "…" in every non-English locale at 1.3x on a 320 dp phone
   ("Poišči šove v …", "Shows in der …"). Nearby label and both tile subtitles now get two
   lines; the tiles' existing scale-down keeps them inside the tile.
2. A word wider than its line broke mid-word: "Pertunjukanm / u" (page header, id) and
   "Bahas / a" (Settings, id). New `WordSafeText` wraps between words and shrinks the font
   only when one word cannot fit; used by `CrowdPageHeader` and the Settings row label. The
   Settings detail ("Bahasa Indonesia") now ellipsizes before the label loses its room.
3. Effect names under the Setup previews ellipsized ("Osnov…", "Pulsati…", "Bliska…");
   all four now shrink by the factor the longest name needs, so the row keeps one size
   (`setup_cards.dart` only — PR 7 owns `setup_screen.dart`).
4. "Help make Crowd better" title cut at two lines in de/fr/it/pt/id: three lines allowed.
5. Dark mode: the unselected palette swatch border was the card fill, so the black half of
   the black/white palette vanished. Unselected swatches get the faint ink hairline the
   effect cards already use.

UI layout only, no runtime show behaviour: no flag, no eval. Revert: `git revert <merge sha>`.
Fitting is measured (bisection, merged onto the inherited text style), not solved once:
Android 14+ scales text non-linearly. Review: qa-specialist PASS (3 minor, fixed: non-linear
scaler), brand-ui-designer: uniform effect-name size (done).
Tests: `home_pages_test.dart` "no mid-word breaks" (the widget cases fail on main for
id/sl/de at 1.3x) + a non-linear scaler case.

## Seen, not changed
- Android 16 (targetSdk 36) ignores the portrait lock on screens >= 600 dp, so tablets and
  open foldables rotate; Home, Settings and Setup render fine in landscape. The visualizer
  in landscape belongs to PR 7.
- On a folded cover screen (344 dp) at 2.0x text the Home wordmark's dot is clipped.
- Setup on a 360x640 phone with 3-button nav needs a scroll to reach "Public show".
