# 16 — Open Questions for the Founder

These questions **cannot be answered reliably by inspecting the repository** and directly determine P0–P2 scope and architecture decisions:

---

## A. Product Scope & Target Market
1. **Android-First Launch vs. Simultaneous iOS Launch:** Given that iOS has a Swift compile error (`BlePlugin.swift:114`), unhandled crash spam (`DeviceStatePlugin.swift`), audio tap truncation, and missing entitlements, do you want to commit strictly to **Android-only V1.0** (matching `NACRT_LANSIRANJE.md`) and defer iOS to P2, or is iOS mandatory for day-one mixed groups (e.g., iPhones at parties)?
2. **Solo Mode Removal — Intentional or Accidental?** `SetupScreen` currently forces every user into `VisualizerRole.host` (requesting Nearby/Location/BLE permissions). Should Crowd restore a clean **Solo Light Show** option alongside **Group Host**, or is every session intentionally group-capable by default?
3. **Manual 6-Character Invite Code & Deep Links:** Host UI generates and copies a 6-character code and `crowdapp.live/join/{CODE}` link, yet no screen lets a user type a code or open the link. Is manual code join required for V1.0?
4. **Target Group Size for V1.0:** Are you targeting **2–20 devices** (parties, small DJs, clubs—feasible after P1 click testing) for launch, or do you have an immediate commercial event requiring **50–100+ phones** (which requires P3 relay infrastructure)?

## B. Business Model & Launch Timing
5. **Commercial Priority vs. Thesis (`Diploma`) Milestone:** `NACRT_LANSIRANJE.md` (July 2026) referenced a thesis milestone alongside a Google Play release. What is the primary priority over the next 2–3 months—a clean thesis/beta proof with 12–30 testers, or commercial revenue from paid organizer events?
6. **Monetization Model Preference:** For future V1.1+/P3 monetization, do you prefer **per-event passes** (organizer pays once per event), **monthly venue/DJ subscriptions**, or keeping the app completely **free** during initial audience growth?
7. **Target Legal Entity & Play Store Account Type:** Are you still publishing under a **personal Google Play account** (requiring the 14-day / 12-tester closed test), or an organization account?

## C. Engineering, Eval & Operations
8. **Missing Real-Music Corpus Files (`corpus/real_*`):** 8 of 13 `real_*` tracks lack `audio.wav` and 5 fail SHA-256 checks, leaving `make eval` with 0 real tracks. Do you have the original reference audio files locally/backed up so we can restore real-music evaluation, or should we build a royalty-free real-music replacement set?
9. **Uncommitted Working Tree (Issues 72 & 73):** The repository currently has 37 modified files + 4 untracked files (`1.7.3+150`, Issues 72 & 73) uncommitted on `main`. Have you already tested these on physical devices, and should they be committed together or split after verification?
10. **Webapp Hosting & Access (`C:\Crowd\webapp`):** Will the observability webapp remain **strictly localhost-only** for you and AI agents, or do you want it deployed to the cloud (e.g., Vercel) behind authentication for remote field testing?
11. **Infrastructure Budget & Native Crash Tooling:** Are you comfortable adopting **Firebase Crashlytics** (free tier) or **Sentry** for native Kotlin/Swift crash + ANR visibility, and upgrading Supabase to Pro (~\$25/mo) once beta scales beyond free-tier limits/backups?
12. **Live `crowdapp.live` Domain & Legal Policies:** Who currently hosts `crowdapp.live`, and are the live `/privacy` and `/terms` pages already drafted/deployed or do they still need to be authored and published alongside the GDPR fixes?
