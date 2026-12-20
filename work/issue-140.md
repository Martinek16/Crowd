# issue-140 — Text cleanup (l10n)

Source: text inventory 2026-12-20 (Excel in project files `besedila/`).

- Removed 186 ARB keys unused anywhere in lib/, test/, tool/ (all 9 locales; 444 → 259 + `defaultEventName`).
- `Party {code}` fallback event name now `defaultEventName` (9 locales).
- Android foreground-service notification text + channel name/description moved to `res/values*/strings.xml` (9 locales).
- No behaviour change, no flags, no audio/visual change (eval gate n/a).
- Not done: iOS Info.plist permission texts (needs Xcode pbxproj/InfoPlist.strings, unverifiable here); random event-name word list (`group_session.dart`) and "Nearby Group" (repo layer, no context) stay English.
