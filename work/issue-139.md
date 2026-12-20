# issue-139 — legal compliance pack (from "Crowd - Pravna skladnost", 2026-12-20)

Scope (owner OK 2026-12-20): PrivacyInfo.xcprivacy, iOS Info.plist cleanup, safety risk doc,
telemetry retention, consent proof. NOT in scope: stronger photosensitivity/flash warning
(goes to the intro screens later), terms/privacy web copy, store forms, trademark.

- iOS `PrivacyInfo.xcprivacy` added + wired into Runner Resources. Declares opt-in diagnostics
  (not linked, no tracking) and required-reason APIs CA92.1, C617.1, 35F9.1, E174.1.
  Unverified: no Xcode run here — check "Generate Privacy Report" on the Mac/CI build.
- Removed deprecated `NSBluetoothPeripheralUsageDescription`. `UIBackgroundModes`
  (bluetooth-central/peripheral) deliberately KEPT: removal changes BLE behaviour and needs a phone test.
- `ConsentRecord`: local proof (policy version, UTC time, app version, state); wiped by Delete my data.
- `supabase/20261220_telemetry_retention.sql`: `purge_old_telemetry(days, dry_run)`; NOT applied/scheduled.
- `docs/SAFETY_RISK_ASSESSMENT.md`.
