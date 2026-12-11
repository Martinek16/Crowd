# issue-108 — A clean clone builds on a Mac with no extra files

## Situation (owner, 2026-12-11)
Owner wants to hand the repo to Claude on his MacBook and get the app on his iPhone with no
separate keys or setup, and to make the repo private.

A clean clone could not build: `dart_defines/prod.json` was gitignored (the IPA workflow
needed a repository secret), and `Runner.entitlements` asks for Wi-Fi Aware, multicast and
hotspot, which a free Apple ID (personal team) cannot sign, so Xcode refuses the build.

## Change
- `dart_defines/prod.json` is tracked. Checked 2026-12-11: it holds only `SUPABASE_URL`,
  `SUPABASE_KEY` (JWT role `anon`) and `POSTHOG_KEY` (`phc_` project key) — all ship inside
  every APK/IPA already. The service_role key stays in the untracked `.env.local`.
- Runner target: `CODE_SIGN_ENTITLEMENTS = $(CROWD_ENTITLEMENTS)`,
  `PRODUCT_BUNDLE_IDENTIFIER = $(CROWD_BUNDLE_ID)`; defaults in `ios/Flutter/{Debug,Release}.xcconfig`
  are unchanged values, then `#include? "Signing.xcconfig"` (gitignored) may override.
- `ios/Runner/RunnerFree.entitlements` (empty) + `scripts/ios_mac_install.sh`: finds the Xcode
  team, writes Signing.xcconfig (team, free entitlements, bundle id `com.crowd.lightshow.<team>`),
  pod install, release build with prod.json + GIT_SHA, installs via `xcrun devicectl`.
- `ios-ipa.yml`: uses the tracked prod.json (secret still overrides) and checks that the
  default and the Signing.xcconfig override both resolve.
- `BUILD_MAC.md`: Slovenian steps.

No runtime behaviour change, no flag, no eval (build plumbing only).

## Verify
ios-ipa workflow from a clean checkout on this branch (no secret needed).
