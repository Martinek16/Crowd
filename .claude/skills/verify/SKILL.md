---
name: verify
description: Run Crowd's scoped validation for the current changes (flutter analyze, owning test suites, Kotlin harness compile, diff hygiene) and report the result.
argument-hint: "[--full] [--base <ref>]"
disable-model-invocation: true
---

Run `python .claude/hooks/verify.py $ARGUMENTS` from the repo root (it can take 2-5 minutes;
run it in the background and wait for the notification).

Then report in Slovenian, short:
- each FAIL with the decisive error line and the file:line to fix;
- each WARN, UNVERIFIED and REQUIRED line verbatim (they are not failures, but they are not
  verified either — never call them verified);
- the final `verify: OK/FAIL` line.

If something FAILED, diagnose the root cause and propose (do not apply) the fix unless the owner
asked you to fix it.
