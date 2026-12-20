# issue-140 — colour/screen report follow-ups

Source: Miha's colour/screen report (2026-12-20), analysed in the thread "Preglej poročilo o barvah in zaslonih".

Done here (no flag: both are static safety, not runtime behaviour):
1. iOS `UIWhitePointAdaptivityStyle = UIWhitePointAdaptivityStyleVideo` in Info.plist — weaker True Tone white-point adaptation. UNVERIFIED on a phone.
2. Custom colour picker refuses colours with OKLab L < 0.45 (`ColorSafety.isTooDark`), same haptic wall as the too-similar / saturated-red guards.

Palette review: pending Miha's OK of a proposed set.
