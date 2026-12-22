# Issue 158: app icon and start-up screen

## Start-up screen
- Miha saw it on build 184: an empty screen, then "Crowd." popping in.
- iOS was already fixed in 185 (the launch image is the wordmark).
- Android still launched blank. Its launch drawables now hold the same
  wordmark, smaller so it fits the Android 12 icon circle.
- Unverified on an Android device (none available).

## App icon
- One fixed "C." mark (as in the invite QR), ground not white.
- Variants: `test/ui_shots/app_icon_gen_test.dart`. Waiting for Miha's pick.
