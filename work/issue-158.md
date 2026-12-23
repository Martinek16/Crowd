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
