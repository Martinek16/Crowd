# Crowd

Flutter app (Android + iOS) that turns phones into concert lights following the music: the mic
listens, one shared engine finds the beat, effects only draw it. Group mode syncs phones with no
internet. Deliberately simple: nothing for users to tune.

Talk to the owner in Slovenian, short, in everyday words.

## Never

- More than 3 flashes per second, on screen or torch (`visual_safety_seam.dart`).
- Store or send sound. Numbers only.
- Merge into `main`, or delete data, tests or files, without the owner's yes.
- Say something works on a phone without data from a phone.

App settings in `dsp_config` need no yes: when checks show a setting makes the app better, turn it
on, keep the way back and tell the owner. Other live database changes need the owner's yes.

A change to flash safety, the audio engine, group connection or data deletion needs a separate
review before you call it done.

## Checks

```bash
flutter analyze --no-pub   # no issues, infos included
flutter test               # while working: test/audio or the folder you touched
flutter gen-l10n           # after editing lib/l10n/app_*.arb (all 9 languages)
make eval                  # songs through the real engine; tools/eval/README.md
make eval-compare BRANCH=x # needed to merge audio/visual changes: total >= main, no song down > 2
```

Flutter is 3.41.1, as in CI. App builds only when the owner asks.

## Gotchas

- `docs/SPEC.md` is the target behaviour; only the owner edits it. Other docs are snapshots.
  Before trying an audio idea, search the Retired table in `docs/ab_flags.md`: it may have failed.
- Live settings are the table `dsp_config`, not the code. `tools/cfg_write.sh show` / `check` read;
  `set` changes every phone at once. A missing key means the Dart default, not off.
  `assets/dsp_config_default.json` is the fallback inside the app: keep it equal to the live row.
- No new switches. The way back is the previous version or an existing setting.
- `remote_cfg n` in the logs counts only keys in `DspParams`. Modules that read their own keys
  (`opg_*`, `toa_*`) are not in it, so it does not prove a key arrived.
- `goff` positive = our grid is late. `host_grid_steer.dart` uses the opposite sign.
- Engine code in `lib/audio` takes the time as a parameter; reading the clock breaks replays.
- Kotlin and Swift do the same audio work: change both, with the same keys and limits.
  `flutter test` compiles neither, so say "not compiled" until a build has run.
- `ios/Runner/WifiAwareStub.swift` is the real iOS group connection, not a stub.
- Phones on different app versions share a group: only append to messages in
  `lib/core/binary_protocol.dart`, and check lengths before reading.
- A plain `git worktree add` cannot run the eval; use `scripts/new_worktree.sh`.
