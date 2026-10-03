# issue-14 — "Your show" page: palette, custom colours, effect previews, guests card (owner 2026-10-02)

**Status:** in the working tree on `fix/group-connect`, UI only, not field-tested. The tree also
carries issue-12 and issue-13 (Home top area, another session); revert by hunk.

## Request

- Colours: the grid had an empty seventh cell — add a palette.
- Custom tile and the custom-colour sheet: make them usable and in the page's design language.
- Effects: the selected preview should show the effect in an audience, not three phones; the Flash
  still should show an iPhone Pro camera layout (black, same animation).
- The Flash note ("uses the flashlight, no colours"): find the right place, or drop it.
- Guests card: "open" first; drop rows that are not about connecting phones.
- Light mode: the guests card and the custom tile used the khaki `optionCard` fill.

## Changes (no flag: static setup-page design, no show-runtime behaviour)

- `models.dart`: `ColorPalette.lagoon` appended (emerald `#1F8A70` + pink `#EE9AB6`, dL 0.251,
  red share 0.41). An older guest clamps the new index to its last value and draws Coral.
- `setup_screen.dart`:
  - Lagoon fills the seventh cell.
  - The Flash note moved from under the effects row onto the dimmed palette grid, so picking
    Flash no longer reflows the page.
  - Guests card: only the Public switch. Removed: "Brightness follows the music" (a per-phone
    setting that settingsSync does not carry; still on Home's settings page) and "Guest effects".
    The session sends `allowGuestEffects=false`, which older guests read as "follow the host".
- `org_dash_screen.dart`: the preset palette list mirrors the Setup grid again (retired Aurora
  out, Coral and Lagoon in).
- `show_card.dart`: in light mode the filled card uses `surface` with a hairline border, not
  `optionCard`. Dark mode is unchanged. Setup is the only `filled` caller today.
- `setup_cards.dart`:
  - `AudienceScenePainter` draws the selected effect: rows of silhouettes, with nine raised phones
    in sync.
  - The Flash still has an iPhone Pro bump.
  - The Custom tile and the custom-colour sheet are redesigned.

## Link tiers (owner 2026-10-02, second pass)

- `LinkTier` and `tierMaxGuests` (setup_screen):

  | tier | condition | cap |
  |---|---|---|
  | excellent | on Wi-Fi | 20 |
  | good | no Wi-Fi, NAN available and `nan_data_path_enabled` | 12 |
  | poor | NAN messages only | 8 |
  | offline | no NAN | 8 |

  Evidence comes from the network agent's read of the code: messages keep 5 Hz up to 12 peers,
  and the data-path chip limit is unmeasured. The 8 and 12 are not measured.
- Kill switch `link_tier_caps` (table `remote_config`, row added by
  `supabase/remote_config_link_tier_caps_migration.sql`, applied 2026-10-02, value 1): absent
  means ON, `0` means a flat 20. Pull it with
  `update public.remote_config set value='0'::jsonb where key='link_tier_caps'`.
- The cap is set in the session at hosting start. The card and the sheet show the enforced
  number. If the tier changes mid-hosting, `_configDirty` is set and Start re-hosts.
- The Connection sheet copy and tips are in the `net*` keys, 9 locales.
- `cachedRemoteConfigValue` (di.dart) is shared with `nan_data_path_enabled`.

Field test (owner): an Android host with Wi-Fi off and 9 guests. The 9th gets "full", and the
card reads 8/8. Then join Wi-Fi, return to the page, press Start: the card reads x/20.

## Owner decisions

- Offline means there is no link, so group mode stays off: the Public switch is disabled and
  opens the Connection sheet. The BLE + LocalOnlyHotspot path would only reach iPhones and
  Android 9 or older, and it was never field-tested. Any tier that works, even for a handful
  of phones, stays on.

The guests card keeps only Public. No door, approval, list or brightness rows.

## Not built (proposal, rejected by owner)

"Let new phones in" switch: current guests stay, nobody new joins. The repository has the
`allowLateJoin` reject path. A live toggle needs a mutable flag in `GroupRepository` instead of a
re-host, because a re-host resets the roster and drops current guests.

Product review: build it only with a field need. An approval queue ("ask before joining") is
out: per-guest moderation is social-app behaviour.

## Revert

By hunk in the files above; `ColorPalette.lagoon` must stay in the enum once any build has
shipped it. `CrowdScenePainter`/`BasicCutPainter` are public for issue-13's Home hero
(`hero_background.dart`) — keep them public when reverting `setup_cards.dart`. New l10n key
`settingsSwapColors` (9 locales).
