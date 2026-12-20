# Issue 141: Home coloured by the "Your show" palette

**Owner, 2026-12-20:** build the approved Home reference in the app, coloured by the palette picked
in "Your show"; other pages and the palettes stay as they are. Replaces the Home look of issue-134.

- `home_palette.dart`: one OKLCH rule turns the two palette colours into Home's. A is the dark ground
  and cards, B the accent (Start, the wordmark's dot). Applies to every palette and to Custom; the
  pick is already stored, so Home opens in the last one.
- Backdrop: three photos cross-fading into the ground colour, standing in for the looping video.
- Start: a concert photo printed in one light ink on the card colour, with a beam of light passing
  over it, and a play disc (dot field, sound wave and phone grid were rejected by the owner). Nearby: the earlier copy with its meta line. QR: the Material icon.
- Events block (2x2) replaces the effect carousel: photos only, no text or gradient.
- Pulling the sheet up: the ground rises with the cards and slowly covers the photo and the headline,
  which stands still behind it. Before, the fade ended above the photo's lower edge, so the photo
  showed between the cards half way up.
- Motion stops under Reduce motion and while the app reports jank.

**Not a flag:** a static screen, no audio or show behaviour; revert = revert this change.

**Before a store release:** the event photos are placeholders, and the origin and licence of
`assets/images/carousel/*.jpg` are not recorded.

**Checks:** palette contrast >= 4.5:1 for all palettes and 729 custom pairs, layout on the device
classes, screenshots via `test/ui_shots`. Untested on a phone.
