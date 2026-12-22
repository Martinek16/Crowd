---
name: test-campaign
description: Run Crowd's device + phone-trace test campaign (issue-15) — use when the owner says "zaženi teste", "nadaljuj testiranje", "test campaign", or asks what to test next / to queue tests on the phone and JBL. Picks the next lever from the runbook, runs the offline gate on recorded phone traces, builds one APK, queues the device A/Bs and reports once. Cheap by design.
---

# Test campaign (lead procedure)

**Paused (2026-12-19):** the owner has no Android device, so the device steps below cannot
run. Only the offline lever (step 2) applies; ask before relying on the `crowd_test` worktree.

Source of truth: `C:\Crowd\crowd_test\work\issue-15.md` → "Campaign runbook" (levers L1–L6, F, gates,
time). Worktree `C:\Crowd\crowd_test`, branch `feat/all-conditions`. Reply to the owner in Slovenian.

## 0. Where are we (≤ 3 tool calls)

- `git -C C:/Crowd/crowd_test log --oneline -5`, `bash tools/device/bench.sh status`,
  `ls eval/reports/` — which levers are done, which A/B reports exist, what is queued.
- The next lever = the first row of the runbook without a device verdict.

## 1. Bench (only if the owner is there or the bench is already up)

- `bash tools/device/bench.sh check`. FAIL lines the owner fixes physically: phone on USB with
  debugging, JBL on its charger and switched on. Never raise the volume above 0.50.
- Device work needs an APK that contains the levers to test:
  `bash scripts/build_apk.sh` (background, ~4 min), `adb install -r build/app/outputs/flutter-apk/app-release.apk`.
- Append the A/B lines to `eval/matrix_queue.txt`, e.g.
  `--batch ab_pr --plan ab --tracks 1,2,3,5 --conds near,crowd --arm-a bl_snap_hold_freq=1 --arm-b bl_snap_hold_freq=1,bl_pr=1`
  (A = every lever already kept, B = A + the new one; `--tracks` are matrix.py WINDOWS indexes).
- `bash tools/device/bench.sh start` — detached, survives this chat. Do NOT monitor cells; the
  runner writes `eval/reports/<batch>.md` per batch and exits when the queue is empty.

## 2. Offline lever (while the phone runs)

- One `visual-experience-specialist` (or the domain specialist) per lever, never several in parallel (the API
  session limit kills them and their work is lost). Give it: the issue file, the runbook gate, the
  data commands below, memory rules it needs, "short hand-back, numbers in eval/".
- Data, no speaker needed:
  - `python tools/eval/phone_eval.py --matrix base --name <arm> --set k=v` (42 real phone clips)
  - `... --matrix collect1 ...` (53 synth phone traces, exact truth)
  - `... --dir ../crowd_dyn/eval/devreal_P --marker-at start ...` (13 full real tracks)
  - offline gate: `python tools/eval/eval.py --out eval/<arm> --set ...` → `python eval/cmp.py eval/<arm>`
    (total ≥ base, no track −2), `tools/eval/field_eval.py` for anything that changes when the colour moves.
- Then `python .claude/hooks/verify.py`, `qa-specialist` (Level 2+ adversarial review), commit on the branch,
  build the APK, queue its A/B (step 1).

## 3. Verdict per lever (from `eval/reports/ab_<k>.md`)

- Keep if the target metric moves in ≥ 2/3 of cells beyond the A1–A2 / B1–B2 spread and no cell
  drops ≤ −10; otherwise revert (do not retune). Write the verdict into the lever's issue file.
- After the last lever: queue `--batch final --plan baseline --arm-b <all kept>` style final run
  (or set EXTRA_CFG), then the owner's field test by eye. Merges into main and fleet config
  changes only with the owner's OK.

## 4. Report (once, short, Slovenian)

What was tested, the numbers that decided it, what is queued, what the owner must do (switch on
JBL, merge OK). No per-cell updates.
