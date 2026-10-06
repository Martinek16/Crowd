# issue-26 — show picks survive a restart; "No audio detected" banner localised (owner 2026-10-06)

**Status:** on `fix/ui-banner-l10n-persist`, tests green, not seen on a phone.

## Request

From the UI review of 2026-10-06, points 2 and 3 (point 1, the long-press debug overlay, stays
as it is for now).

## Evidence (read from code)

- `AudioStatusBanner` held its copy as English literals: "No audio detected", four reasons and
  "Tap to hide for this session". It is the overlay a user sees whenever the mic is denied,
  blocked, taken by another app or hears nothing, and the app ships 9 locales.
- `AppStateNotifier` kept palette, effect and custom colours in memory only. Every launch opened
  on Fire & Ice + Basic and custom colours were lost. Only the join code and show name were
  stored (Setup, 4 h cache).

## Change (no flag: a stored UI preference and translated copy, no show-runtime behaviour)

- `lib/l10n/app_*.arb` + generated files: `visNoAudio`, `visNoAudioBlocked`,
  `visNoAudioPermission`, `visNoAudioMicBusy`, `visNoAudioPlayMusic`, `visNoAudioTapHide` in all
  9 locales.
- `audio_status_banner.dart`: reads them through `AppLocalizations`.
- `app_state.dart`: `AppStateNotifier(prefs)` loads `settings_show` (the existing
  `VisualizerSettings.toJson`) once and writes it on `setPalette`, `setStyle`, `setCustomColors`.
  A stored value that does not parse, a retired palette or a Custom pick without both colours
  loads as Fire & Ice / the defaults. Group mode is not stored.
- `di.dart`: the provider passes `sharedPreferencesProvider`.
- `models.dart`: `VisualizerSettings.fromJson` maps an unknown palette name to the default
  (`nature`) instead of `prestige`. It had no other caller.
- A swipe during a solo or host show calls `setStyle`, so the effect a user swiped to is the one
  the next launch opens on.
- Guest: the host's `settingsSync` (every change + every 5 s) and a guest's swipe call the
  setters with `persist: false` (`visualizer_screen.dart` `_applyHostSettings`,
  `_handleHorizontalSwipe`). Each write stores only the field it sets, on top of what is stored,
  so host values still in memory after a guest session never reach the stored pick. Found by the
  adversarial review of the first commit (it stored the host's palette, and a white-on-white
  Custom, on every resync).

## Tests

- `test/common/app_state_test.dart`: round trip, guest session never stored, custom colours kept when leaving Custom, group
  mode not stored, retired palette, incomplete Custom, unknown name, six malformed values, a
  non-string value under the key.
- `test/features/visualizer/audio_status_banner_test.dart`: every locale × every status shows its
  own reason and tap hint.

## Second batch (owner 2026-10-06: "the rest, do what you think is best")

- Banner tap hint follows `_handleTap`: blocked → "Tap to open Settings", denied → "Tap to allow
  the microphone", mic busy → "Tap to try again", silent → "Tap to hide for this session"
  (3 new keys, 9 locales). Hint brightened white24 → white54.
- Guest swipe: `_handleHorizontalSwipe` returns when the role is client and the host has not
  allowed guest effects. Before, the swipe switched the effect locally and the next settings
  resync (≤ 5 s) switched it back. The hint pill hides its "Swipe to change" half for such a
  guest (the intro overlay already did).
- Host count badge: "phone"/"phones" literals → `homeNearbyPhones(count)`.
- Guest phase screens on #060606: #555/#666/#777 → `_phaseTextDim` #8C8C8C (6.0:1).
  Connection-lost secondary lines white38 → white54.
- `docs/UI_INVENTORY.md` marked stale.
- `homeNearbyPhones` sl/hr use the language's plural categories (sl had "3 telefonov", now
  "3 telefoni"; hr "21 telefon"). Used by Home's nearby card and the host badge.

Left out on purpose: the long-press debug overlay (owner: keep), dead `GroupModeScreen` / org
stack (owner: keep), `FlashLimiter` field state (`fl_enabled = 0`, a show-behaviour decision that
needs eval + A/B, not a UI fix), moving every visualizer font size to `context.sp`.

## Revert

`git revert <commit>` — the stored `settings_show` key is then ignored and harmless.
