# issue-98 — Offline eval results in the webapp Lab

_Renumbered from issue-93 on 2026-12-10 (consolidation). Commits on tools/eval-upload still say issue-93._

## Problem
Config proposals are judged on the corpus (`tools/eval/eval.py`, arms under `eval/arm_*`), but the
results live only as local `score.json` files. The owner wants every proposal backed by numbers he
can open in the webapp: per track, baseline vs arm, and why.

## Change
- Supabase table `eval_runs` (applied 2026-12-09, service_role only): one row per run — name, kind
  (corpus | phone), app sha/branch/dirty, base config, overlay (`--set` keys), total, per-track
  score / components / metrics (lists cut to 50 items).
- `tools/eval/upload_runs.py`: uploads `eval/score.json` and every `eval/*/score.json`
  (idempotent: key = directory + file mtime). Reads the service key like `tools/cfg_write.sh`,
  never prints it. `CROWD_ROOT` points it at a tree that has `eval/`.
- Webapp Lab (C:/Crowd/webapp, feat/fleet-analysis) reads the table.

## Verification
First upload: 92 runs, 795 kB, 2026-09-30 … 2026-12-09.

## Revert
Delete the script; `drop table eval_runs`.
