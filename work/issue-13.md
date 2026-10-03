# issue-13 — Home top area: start card, hero, navy dark mode (owner 2026-10-02)

**Status:** in the working tree on `fix/group-connect` (uncommitted, shares the tree with
issue-12). Seen on the phone (SM-G780G, debug build, both modes). Copy changes are deferred —
the owner wants to work on the wording separately.

## Symptom

Owner: the Start card's flat red has no connection to what the app does; the hero headline and
the wordmark compete; dark mode should be navy, not near-black ("light mode is not white either");
Follow us was green right under the green Nearby card.

## Evidence (read from code, measured)

- Start card subtitle: cream at alpha 0.85 on #C4472F = 3.33:1, under the 4.5:1 small text needs.
- `_FitHeadline` shrank `fontSize` but kept the absolute -2.5 tracking: at the 34 pt floor that is
  -7.4 %, letters touch.
- Hero headline 52 pt vs wordmark 42 pt: the headline outsized the brand.
- Hero backdrop was three blurred blobs of the card accents — nothing about phones or light.

## Change (no flag: static visual design, no runtime behaviour)

- `crowd_tokens.dart`: dark palette bg/surface/heroBg/textMuted/optionCard/lower tiles to the navy
  set from the `ui/home-palette` worktree (bg #111A24); dark `tileFollow` indigo #3A3F6E;
  `display` 44/46, tracking -2.1.
- `home_tiles.dart`: subtitles at full ink (Start, Nearby); `CrowdTile.background` slot;
  `StartTile` paints still concentric rings darkening toward the play disc (`_RipplePainter`).
- `home_hero.dart`: tracking scales with the fitted size.
- `hero_background.dart`: Setup's `CrowdScenePainter` (three phones, user's palette c1), still.
- `setup_cards.dart`: `CrowdScenePainter` / `BasicCutPainter` made public for reuse.

## Slogan (owner, 2026-10-02: "something more original, the app's slogan")

- `homeHeadline` in all 9 locales: two short sentences split by a line break — EN "One beat. /
  Every light.", SL "En utrip. / Vse luči." The beat first, then what it reaches. "Every", not
  "a thousand" (owner: it has to be true — a show is as many phones as are in the room). The two
  periods are two beats and echo the wordmark's "Crowd.".
- The break is written per locale; the greedy wrap had left "the" alone at a line end.
- Second line in the colour the hero's phones are lit in (`heroLitColor`), cream when that colour
  is under 3:1 on the hero (Opulence).
- Seen on the phone in EN and SL (Nature palette, dark).

## Not done

- Start card title/subtitle copy unchanged.
- Light-mode hero stays warm near-black #1C1B19; navy there too is an open owner choice.

## Revert

`git checkout -- lib/common/crowd_tokens.dart lib/features/home lib/features/settings/setup_cards.dart test/features/home/home_hero_test.dart`
(careful: the tree also carries issue-12 and another session's palette work — revert by hunk).
