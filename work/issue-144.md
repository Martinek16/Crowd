# issue-144 — Text cleanup (l10n)

Source: text inventory 2026-12-20.

- Removed 208 ARB keys unused anywhere in lib/, test/, tool/ (all 9 locales).
- `Party {code}` fallback event name -> `defaultEventName` (9 locales).
- Android foreground-service notification text + channel name/description -> `res/values*/strings.xml` (9 locales).
- No behaviour, flag or audio/visual change (eval gate n/a).
- Not done: random event-name word list (`group_session.dart`), "Nearby Group" (repo layer, no context).
