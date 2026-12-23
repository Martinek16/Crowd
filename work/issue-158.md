# Issue 158: app icon and start-up screen

## Start-up screen
- Miha saw it on build 184: an empty screen, then "Crowd." popping in.
- iOS was already fixed in 185 (the launch image is the wordmark).
- Android still launched blank. Its launch drawables now hold the same
  wordmark, smaller so it fits the Android 12 icon circle.
- Unverified on an Android device (none available).

## App icon
- Miha picked D: "C." in dark ink with a terracotta dot on sand (#E9DFC8).
- All iOS sizes, Android launcher PNGs and the adaptive layers, drawn by
  `test/ui_shots/app_icon_gen_test.dart`.

## Follow-up: no colour jump at launch
- Miha saw the dot turn from grey into the palette colour and found it
  distracting. The OS launch screen is a fixed picture, so the launch screen no
  longer takes the palette at all: dark ground and the icon's terracotta dot
  from the first moment, then a fade into Home.
- Not chosen: a palette fixed ahead of time (iOS still could not show it).

## Follow-up 2 (build 187): old mark at start, start in the theme
- Miha still saw the old three-figure mark when opening. Nothing in 187 holds
  it; it was the launch image up to 183, so most likely iOS showed its saved
  copy (not provable without the phone). The launch storyboard and image have
  new names (`CrowdLaunch`, `LaunchWord`). Apple documents no way to refresh
  that copy, so this needs proof on the phone.
- The OS launch screen cannot take a runtime palette on iOS. It now shows
  "Crowd." with an ink dot; `LaunchOverlay` moves the word into Home's header in
  350 ms, the ground fades and the dot takes the palette colour.
- Picking the palette ahead of time does not help iOS; it is already picked
  before Flutter's first frame. Android 13+ could theme its splash
  (`setSplashScreenTheme`); not done, the launch screen carries no colour.
- Supersedes the fixed terracotta dot above.
- Miha wants the dot from the first screen: it is in ink there and takes the
  palette colour during the movement.
